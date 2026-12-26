package com.beautychange.engine

import com.beautychange.engine.gen.CameraHostApi
import com.beautychange.engine.gen.DeviceHostApi
import com.beautychange.engine.gen.GalleryHostApi
import com.beautychange.engine.gen.MediaHostApi
import com.beautychange.engine.gen.NativeCameraFlutterApi
import com.beautychange.engine.gen.NativeCameraHostApi
import com.beautychange.engine.gen.PermissionHostApi
import com.beautychange.engine.gen.RenderHostApi
import com.beautychange.engine.gen.ShareHostApi
import com.beautychange.engine.gen.SubjectHostApi
import com.beautychange.engine.gen.VideoFlutterApi
import com.beautychange.engine.gen.VideoHostApi
import com.beautychange.engine.gen.VideoScanFlutterApi
import com.beautychange.engine.gen.VideoScanHostApi
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding

/**
 * 엔진 플러그인 진입점. 채널 계약은 pigeons/engine_api.dart 가 원본이다.
 *
 * 권한·사진 저장·보관함 읽기·폰 카메라(장면 받기, ADR 0072)는 실제 구현, 필터까지 그리는 카메라·렌더는 GPU 엔진이 들어올 때까지 [UnsupportedCameraHost] 가
 * `unsupported` 오류를 돌려준다. 앱은 이 오류를 받으면 errorEngineUnavailable 문구를 보여준다.
 */
class BeautyEnginePlugin : FlutterPlugin, ActivityAware {
    private var permissions: PermissionHost? = null
    private var video: VideoHost? = null
    private var scan: VideoScan? = null
    private var camera: NativeCameraHost? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val host = PermissionHost(binding.applicationContext)
        permissions = host
        PermissionHostApi.setUp(binding.binaryMessenger, host)
        CameraHostApi.setUp(binding.binaryMessenger, UnsupportedCameraHost())
        // 폰 카메라 (ADR 0072): 장면은 여기서 쥐고, 앱엔 바로 세워 줄인 것만.
        val nativeCamera = NativeCameraHost(
            binding.applicationContext,
            binding.textureRegistry,
            NativeCameraFlutterApi(binding.binaryMessenger),
        )
        camera = nativeCamera
        NativeCameraHostApi.setUp(binding.binaryMessenger, nativeCamera)
        RenderHostApi.setUp(binding.binaryMessenger, UnsupportedRenderHost())
        MediaHostApi.setUp(binding.binaryMessenger, MediaHost(binding.applicationContext))
        GalleryHostApi.setUp(binding.binaryMessenger, GalleryHost(binding.applicationContext))
        ShareHostApi.setUp(binding.binaryMessenger, ShareHost(binding.applicationContext))
        DeviceHostApi.setUp(binding.binaryMessenger, DeviceHost(binding.applicationContext))
        SubjectHostApi.setUp(binding.binaryMessenger, SubjectHost())
        val videoHost = VideoHost(binding.applicationContext, VideoFlutterApi(binding.binaryMessenger))
        video = videoHost
        VideoHostApi.setUp(binding.binaryMessenger, videoHost)
        val videoScan = VideoScan(VideoScanFlutterApi(binding.binaryMessenger))
        scan = videoScan
        VideoScanHostApi.setUp(binding.binaryMessenger, videoScan)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        PermissionHostApi.setUp(binding.binaryMessenger, null)
        CameraHostApi.setUp(binding.binaryMessenger, null)
        NativeCameraHostApi.setUp(binding.binaryMessenger, null)
        camera?.dispose()
        camera = null
        RenderHostApi.setUp(binding.binaryMessenger, null)
        MediaHostApi.setUp(binding.binaryMessenger, null)
        GalleryHostApi.setUp(binding.binaryMessenger, null)
        ShareHostApi.setUp(binding.binaryMessenger, null)
        DeviceHostApi.setUp(binding.binaryMessenger, null)
        SubjectHostApi.setUp(binding.binaryMessenger, null)
        VideoHostApi.setUp(binding.binaryMessenger, null)
        VideoScanHostApi.setUp(binding.binaryMessenger, null)
        video?.cancel()
        video = null
        scan?.close()
        scan = null
        permissions = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        permissions?.attach(binding)
    }

    override fun onDetachedFromActivityForConfigChanges() {
        permissions?.detach()
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        permissions?.attach(binding)
    }

    override fun onDetachedFromActivity() {
        permissions?.detach()
    }
}
