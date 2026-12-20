package com.beautychange.engine

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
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
import kotlin.coroutines.resume

/**
 * 런타임 권한. 요청할 권한 이름과 SDK 범위는 bc_tool 이 만든 [PermissionTable] 만 쓴다.
 *
 * Android 는 '다시 묻지 않음' 상태를 직접 알려주지 않는다. 한 번 요청한 적이 있고
 * shouldShowRequestPermissionRationale 이 false 이면 영구 거부로 본다.
 */
internal class PermissionHost(private val context: Context) :
    PermissionHostApi, PluginRegistry.RequestPermissionsResultListener {

    private var binding: ActivityPluginBinding? = null
    private var pending: CancellableContinuation<Unit>? = null
    private val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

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
        if (state != PermissionStateMsg.DENIED) return state
        val activity = binding?.activity
            ?: throw FlutterError("no_activity", "권한 요청에는 화면이 필요합니다", null)
        val names = PermissionTable.forSdk(key(kind), Build.VERSION.SDK_INT)
        if (pending != null) throw FlutterError("busy", "이미 권한을 요청하는 중입니다", null)
        suspendCancellableCoroutine { cont ->
            pending = cont
            cont.invokeOnCancellation { pending = null }
            ActivityCompat.requestPermissions(activity, names.toTypedArray(), REQUEST_CODE)
        }
        prefs.edit().putBoolean(askedKey(kind), true).apply()
        return currentState(kind)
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
        if (names.all(::granted)) return PermissionStateMsg.GRANTED
        if (kind == PermissionKindMsg.PHOTOS_FULL && sdk >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE &&
            granted(Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED)
        ) {
            return PermissionStateMsg.LIMITED
        }
        val activity: Activity? = binding?.activity
        val asked = prefs.getBoolean(askedKey(kind), false)
        val canAskAgain = activity != null &&
            names.any { ActivityCompat.shouldShowRequestPermissionRationale(activity, it) }
        return if (asked && activity != null && !canAskAgain) {
            PermissionStateMsg.PERMANENTLY_DENIED
        } else {
            PermissionStateMsg.DENIED
        }
    }

    private fun granted(name: String): Boolean =
        ContextCompat.checkSelfPermission(context, name) == PackageManager.PERMISSION_GRANTED

    private companion object {
        const val REQUEST_CODE = 0x4243
        const val PREFS = "beauty_engine.permissions"

        /** ssot/permissions.yaml 의 kind id. */
        fun key(kind: PermissionKindMsg): String = when (kind) {
            PermissionKindMsg.CAMERA -> "camera"
            PermissionKindMsg.MICROPHONE -> "microphone"
            PermissionKindMsg.PHOTOS_FULL -> "photosFull"
            PermissionKindMsg.PHOTOS_ADD -> "photosAdd"
            PermissionKindMsg.NOTIFICATIONS -> "notifications"
            PermissionKindMsg.TRACKING -> "tracking"
        }

        fun askedKey(kind: PermissionKindMsg) = "asked.${key(kind)}"
    }
}
