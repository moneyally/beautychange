package com.beautychange.engine

import android.app.ActivityManager
import android.content.Context
import android.os.Build
import android.os.PowerManager
import com.beautychange.engine.gen.DeviceHostApi
import com.beautychange.engine.gen.DeviceInfoMsg

/**
 * 카메라 실시간 보정 등급을 고르는 기기 정보 (설계서 15.1). 등급 규칙은 앱 Dart 쪽 하나(device_tier.dart).
 *
 * - MEDIA_PERFORMANCE_CLASS: API 31+ (developer.android.com/reference/android/os/Build.VERSION), 없으면 0.
 * - totalMem·isLowRamDevice: ActivityManager.
 * - currentThermalStatus: PowerManager API 29+ (minSdk 29). 0~6 을 0 정상 ~ 3 위험으로 접는다.
 */
internal class DeviceHost(private val context: Context) : DeviceHostApi {
    override fun info(): DeviceInfoMsg {
        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val mem = ActivityManager.MemoryInfo().also { am.getMemoryInfo(it) }
        val mpc = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) Build.VERSION.MEDIA_PERFORMANCE_CLASS else 0
        val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
        val thermal = when (pm.currentThermalStatus) {
            PowerManager.THERMAL_STATUS_NONE, PowerManager.THERMAL_STATUS_LIGHT -> 0L
            PowerManager.THERMAL_STATUS_MODERATE -> 1L
            PowerManager.THERMAL_STATUS_SEVERE -> 2L
            else -> 3L
        }
        return DeviceInfoMsg(
            platform = "android",
            mediaPerformanceClass = mpc.toLong(),
            totalMemoryMb = mem.totalMem / (1024L * 1024L),
            lowRamDevice = am.isLowRamDevice,
            thermalLevel = thermal,
        )
    }
}
