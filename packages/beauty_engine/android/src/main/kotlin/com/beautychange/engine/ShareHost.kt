package com.beautychange.engine

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Telephony
import androidx.core.content.FileProvider
import com.beautychange.engine.gen.FlutterError
import com.beautychange.engine.gen.ShareHostApi
import java.io.File

/**
 * 결과 사진 공유. 바로가기 앱은 ssot/permissions.yaml queries 에 있는 패키지만 확인한다
 * (Android 11 패키지 공개 범위, QUERY_ALL_PACKAGES 없음). 문자는 기기의 기본 문자 앱.
 */
internal class ShareHost(private val context: Context) : ShareHostApi {
    private val packages = mapOf(
        "kakaotalk" to "com.kakao.talk",
        "telegram" to "org.telegram.messenger",
        "whatsapp" to "com.whatsapp",
        "messenger" to "com.facebook.orca",
        "instagram" to "com.instagram.android",
    )

    private fun packageOf(target: String): String? =
        if (target == "sms") Telephony.Sms.getDefaultSmsPackage(context) else packages[target]

    private fun installed(pkg: String): Boolean = try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.packageManager.getPackageInfo(pkg, PackageManager.PackageInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            context.packageManager.getPackageInfo(pkg, 0)
        }
        true
    } catch (e: PackageManager.NameNotFoundException) {
        false
    }

    override fun installedTargets(): List<String> =
        listOf("kakaotalk", "telegram", "sms", "whatsapp", "messenger", "instagram")
            .filter { t -> packageOf(t)?.let(::installed) == true }

    override suspend fun share(path: String, mime: String, target: String?): Boolean {
        val file = File(path)
        if (!file.isFile) throw FlutterError("decode", "file not found", null)
        val uri = FileProvider.getUriForFile(context, "${context.packageName}.beautychange.share", file)
        val send = Intent(Intent.ACTION_SEND).apply {
            type = mime
            putExtra(Intent.EXTRA_STREAM, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        val pkg = target?.let(::packageOf)
        val intent = if (pkg != null) {
            Intent(send).setPackage(pkg)
        } else {
            Intent.createChooser(send, null)
        }.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        return try {
            context.startActivity(intent)
            true
        } catch (e: ActivityNotFoundException) {
            // 앱이 그 사이 지워졌으면 시스템 공유 창으로.
            context.startActivity(
                Intent.createChooser(send, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
            true
        }
    }
}
