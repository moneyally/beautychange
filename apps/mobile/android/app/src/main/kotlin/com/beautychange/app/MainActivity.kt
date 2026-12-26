package com.beautychange.app

import android.os.Build
import android.os.Bundle
import android.view.Display
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        preferFastestRefresh()
    }

    // 화면을 돌리거나 다른 화면에 붙이면 고를 수 있는 모드가 바뀐다.
    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) preferFastestRefresh()
    }

    /**
     * 이 기기가 지금 해상도에서 낼 수 있는 가장 빠른 화면 주사율을 바란다고 알린다.
     *
     * Flutter 엔진은 주사율을 스스로 청하지 않는다(flutter/flutter#35162). 그래서 '적응형' 화면인
     * 폰(갤럭시 등)은 이 앱을 60Hz 로 두고, 120Hz 로 도는 다른 앱보다 모든 화면이 끊겨 보였다.
     * 해상도는 바꾸지 않으니 preferredRefreshRate 로 충분하다 (Android 화면 주사율 안내:
     * https://developer.android.com/media/optimize/performance/frame-rate). 절전 모드면 기기가 알아서 낮춘다.
     */
    private fun preferFastestRefresh() {
        val display: Display = (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) display else null)
            ?: @Suppress("DEPRECATION") windowManager.defaultDisplay
            ?: return
        val now = display.mode
        val fastest = display.supportedModes
            .filter { it.physicalWidth == now.physicalWidth && it.physicalHeight == now.physicalHeight }
            .maxOfOrNull { it.refreshRate } ?: return
        val params = window.attributes
        if (params.preferredRefreshRate == fastest) return
        params.preferredRefreshRate = fastest
        window.attributes = params
    }
}
