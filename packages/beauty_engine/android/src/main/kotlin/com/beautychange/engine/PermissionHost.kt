package com.beautychange.engine

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.SystemClock
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.beautychange.engine.gen.FlutterError
import com.beautychange.engine.gen.PermissionHostApi
import com.beautychange.engine.gen.PermissionKindMsg
import com.beautychange.engine.gen.PermissionStateMsg
import com.beautychange.engine.gen.PermissionTable
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.PluginRegistry
import kotlinx.coroutines.CancellableContinuation
import kotlinx.coroutines.suspendCancellableCoroutine
import java.io.File
import kotlin.coroutines.resume

/**
 * 런타임 권한. 요청할 권한 이름과 SDK 범위는 bc_tool 이 만든 [PermissionTable] 만 쓴다.
 *
 * Android 는 '다시 묻지 않음' 상태를 직접 알려주지 않는다. 판정 규칙은 [PermissionVerdict] 하나,
 * '거부한 적 있음' 기록은 백업되지 않는 폴더(noBackupFilesDir)에 둔다 — 새 폰으로 옮겨 가지 않게.
 */
internal class PermissionHost(private val context: Context) :
    PermissionHostApi, PluginRegistry.RequestPermissionsResultListener {

    private var binding: ActivityPluginBinding? = null
    private var pending: CancellableContinuation<Unit>? = null
    private val denied = DeniedLog(context)

    fun attach(binding: ActivityPluginBinding) {
        this.binding = binding
        binding.addRequestPermissionsResultListener(this)
    }

    fun detach() {
        binding?.removeRequestPermissionsResultListener(this)
        binding = null
        pending?.cancel()
        pending = null
    }

    override suspend fun status(kind: PermissionKindMsg): PermissionStateMsg = currentState(kind)

    override suspend fun request(kind: PermissionKindMsg): PermissionStateMsg {
        val state = currentState(kind)
        // 영구 거부로 보여도 한 번은 요청해 본다: 설정에서 '매번 묻기'로 바꿨거나 기록이 낡았으면 창이 뜬다.
        // 정말 막혔으면 창 없이 바로 돌아와 PERMANENTLY_DENIED (PermissionVerdict.afterRequest).
        if (state != PermissionStateMsg.DENIED && state != PermissionStateMsg.PERMANENTLY_DENIED) return state
        val activity = binding?.activity
            ?: throw FlutterError("no_activity", "권한 요청에는 화면이 필요합니다", null)
        val names = PermissionTable.forSdk(key(kind), Build.VERSION.SDK_INT)
        if (pending != null) throw FlutterError("busy", "이미 권한을 요청하는 중입니다", null)
        val rationaleBefore = rationale(activity, names)
        val started = SystemClock.elapsedRealtime()
        suspendCancellableCoroutine { cont ->
            pending = cont
            cont.invokeOnCancellation { pending = null }
            ActivityCompat.requestPermissions(activity, names.toTypedArray(), REQUEST_CODE)
        }
        val prompted = SystemClock.elapsedRealtime() - started >= PermissionVerdict.PROMPT_MIN_MS
        grantedState(kind, names)?.let { return it }
        val verdict = PermissionVerdict.afterRequest(
            rationaleBefore = rationaleBefore,
            rationaleAfter = rationale(binding?.activity ?: activity, names),
            deniedBefore = denied.has(key(kind)),
            prompted = prompted,
        )
        denied.set(key(kind), verdict.deniedBefore)
        return verdict.result.toMsg()
    }

    override fun openAppSettings(): Boolean {
        val intent = Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.fromParts("package", context.packageName, null),
        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        return runCatching { context.startActivity(intent) }.isSuccess
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQUEST_CODE) return false
        pending?.resume(Unit)
        pending = null
        return true
    }

    private fun currentState(kind: PermissionKindMsg): PermissionStateMsg {
        val sdk = Build.VERSION.SDK_INT
        if (kind == PermissionKindMsg.NOTIFICATIONS && sdk < Build.VERSION_CODES.TIRAMISU) {
            // Android 12 이하는 런타임 권한이 없고 설정에서만 끌 수 있다.
            return if (NotificationManagerCompat.from(context).areNotificationsEnabled()) {
                PermissionStateMsg.GRANTED
            } else {
                PermissionStateMsg.PERMANENTLY_DENIED
            }
        }
        val names = PermissionTable.forSdk(key(kind), sdk)
        if (names.isEmpty()) return PermissionStateMsg.NOT_REQUIRED
        grantedState(kind, names)?.let { return it }
        return PermissionVerdict.status(
            rationale = binding?.activity?.let { rationale(it, names) },
            deniedBefore = denied.has(key(kind)),
        ).toMsg()
    }

    /** 허용(또는 사진 일부 허용)이면 그 상태. 허용을 봤으면 '거부한 적 있음'을 지운다 — 나중에 설정에서 꺼도 다시 묻게. */
    private fun grantedState(kind: PermissionKindMsg, names: List<String>): PermissionStateMsg? {
        val state = when (PermissionVerdict.access(names, ::granted, USER_SELECTED)) {
            PermissionVerdict.Access.FULL -> PermissionStateMsg.GRANTED
            PermissionVerdict.Access.PARTIAL -> PermissionStateMsg.LIMITED
            null -> return null
        }
        denied.set(key(kind), false)
        return state
    }

    private fun rationale(activity: Activity, names: List<String>): Boolean =
        names.any { ActivityCompat.shouldShowRequestPermissionRationale(activity, it) }

    private fun granted(name: String): Boolean =
        ContextCompat.checkSelfPermission(context, name) == PackageManager.PERMISSION_GRANTED

    private companion object {
        /** '선택한 사진만' (Android 14+). 권한표는 SDK 34 부터만 이 이름을 넣는다. */
        const val USER_SELECTED = "android.permission.READ_MEDIA_VISUAL_USER_SELECTED"
        const val REQUEST_CODE = 0x4243

        /** ssot/permissions.yaml 의 kind id. */
        fun key(kind: PermissionKindMsg): String = when (kind) {
            PermissionKindMsg.CAMERA -> "camera"
            PermissionKindMsg.MICROPHONE -> "microphone"
            PermissionKindMsg.PHOTOS_FULL -> "photosFull"
            PermissionKindMsg.PHOTOS_ADD -> "photosAdd"
            PermissionKindMsg.NOTIFICATIONS -> "notifications"
            PermissionKindMsg.TRACKING -> "tracking"
        }
    }
}

private fun PermissionVerdict.Result.toMsg(): PermissionStateMsg = when (this) {
    PermissionVerdict.Result.DENIED -> PermissionStateMsg.DENIED
    PermissionVerdict.Result.PERMANENTLY_DENIED -> PermissionStateMsg.PERMANENTLY_DENIED
}

/**
 * 사용자가 실제로 거부한 권한 목록. 백업되지 않는 폴더(Context.getNoBackupFilesDir — 자동 백업·기기 이동에서 빠짐)에
 * 한 줄에 하나. 예전 기록(SharedPreferences 'beauty_engine.permissions', 백업에 실려 새 폰을 막던 것)은 지운다.
 */
private class DeniedLog(context: Context) {
    private val file = File(context.noBackupFilesDir, "beauty_engine_denied_permissions")
    private val keys: MutableSet<String> =
        runCatching { file.readLines().filter { it.isNotBlank() }.toMutableSet() }
            .getOrDefault(mutableSetOf())

    init {
        runCatching { context.deleteSharedPreferences("beauty_engine.permissions") }
    }

    fun has(key: String): Boolean = key in keys

    fun set(key: String, on: Boolean) {
        val changed = if (on) keys.add(key) else keys.remove(key)
        if (changed) runCatching { file.writeText(keys.joinToString("\n")) }
    }
}
