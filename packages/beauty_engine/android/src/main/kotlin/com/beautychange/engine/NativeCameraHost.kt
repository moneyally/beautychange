package com.beautychange.engine

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.display.DisplayManager
import android.hardware.camera2.CaptureRequest
import android.media.MediaActionSound
import android.util.Log
import android.util.Range
import android.util.Size
import android.view.Display
import android.view.Surface
import androidx.camera.camera2.interop.Camera2CameraControl
import androidx.camera.camera2.interop.CaptureRequestOptions
import androidx.camera.camera2.interop.ExperimentalCamera2Interop
import androidx.camera.core.Camera
import androidx.camera.core.CameraInfo
import androidx.camera.core.CameraSelector
import androidx.camera.core.CameraState
import androidx.camera.core.DisplayOrientedMeteringPointFactory
import androidx.camera.core.FocusMeteringAction
import androidx.camera.core.ImageCapture
import androidx.camera.core.ImageCaptureException
import androidx.camera.core.Preview
import androidx.camera.core.SurfaceRequest
import androidx.camera.core.UseCase
import androidx.camera.core.resolutionselector.AspectRatioStrategy
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.video.FallbackStrategy
import androidx.camera.video.FileOutputOptions
import androidx.camera.video.Quality
import androidx.camera.video.QualitySelector
import androidx.camera.video.Recorder
import androidx.camera.video.Recording
import androidx.camera.video.VideoCapture
import androidx.camera.video.VideoRecordEvent
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import com.beautychange.engine.gen.FlutterError
import com.beautychange.engine.gen.LensMsg
import com.beautychange.engine.gen.NativeCameraFlutterApi
import com.beautychange.engine.gen.NativeCameraHostApi
import com.beautychange.engine.gen.NativeClipMsg
import com.beautychange.engine.gen.NativeFrameMsg
import com.beautychange.engine.gen.NativeInfoMsg
import com.beautychange.engine.gen.NativeOpenMsg
import com.beautychange.engine.gen.NativeShotMsg
import io.flutter.view.TextureRegistry
import java.io.BufferedOutputStream
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/**
 * 폰 카메라 (ADR 0072): CameraX 미리보기를 우리 GL([CameraGl])이 받아 바로 세워 Flutter 텍스처에 그리고,
 * 앱이 원할 때만 줄인 장면을 넘긴다. 필터·효과는 앱이 그린다 (수식은 앱 한 곳).
 *
 * 모든 CameraX 호출은 화면 스레드에서 (CameraX 규칙). GL 은 [CameraGl] 자기 스레드.
 */
internal class NativeCameraHost(
    private val context: Context,
    private val textures: TextureRegistry,
    private val flutter: NativeCameraFlutterApi,
) : NativeCameraHostApi {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val main = ContextCompat.getMainExecutor(context)

    private var owner: Owner? = null
    private var provider: ProcessCameraProvider? = null
    private var camera: Camera? = null
    private var preview: Preview? = null
    private var video: VideoCapture<Recorder>? = null
    private var photo: ImageCapture? = null
    private var producer: TextureRegistry.SurfaceProducer? = null
    private var gl: CameraGl? = null

    private var lens = LensMsg.REAR
    private var fourThree = true
    private var wantsPhoto = false
    private var wantsSound = false
    private var aspect = 3.0 / 4

    /** 세 칸(미리보기·영상·사진)을 다 못 받는 폰에서 영상 칸을 먼저 붙인다 (찍으려고 다시 열 때). */
    private var preferVideo = false
    private var resolution: Size? = null
    private var transform: SurfaceRequest.TransformationInfo? = null
    private var shown = Pair(0, 0)
    private var firstSurface: CompletableDeferred<Unit>? = null

    private var recording: Recording? = null
    private var finished: CompletableDeferred<VideoRecordEvent.Finalize>? = null
    private var recordingPath: String? = null

    override suspend fun open(request: NativeOpenMsg): NativeInfoMsg {
        closeNow()
        lens = request.lens
        fourThree = CameraGeometry.wantsFourThree(request.aspectRatio)
        wantsPhoto = request.photo
        wantsSound = request.sound
        aspect = request.aspectRatio
        val provider = provider ?: awaitProvider().also { provider = it }
        val gl = CameraGl(onFrame = ::sendFrame, onLost = ::lost)
        if (!gl.start()) {
            gl.release()
            throw FlutterError("unsupported", "gl", null)
        }
        this.gl = gl
        val producer = textures.createSurfaceProducer()
        this.producer = producer
        producer.setCallback(object : TextureRegistry.SurfaceProducer.Callback {
            override fun onSurfaceAvailable() = attachWindow()

            override fun onSurfaceCleanup() {
                // Flutter 가 이 뒤에 Surface 를 거둔다 → 그리기를 먼저 멈춘다 (기다린다).
                this@NativeCameraHost.gl?.setWindow(null, 0, 0)
            }
        })
        owner = Owner().also { it.start() }
        try {
            bind(provider)
        } catch (e: FlutterError) {
            closeNow()
            throw e
        }
        return info()
    }

    override suspend fun setAspectRatio(ratio: Double): NativeInfoMsg? {
        if (camera == null || CameraGeometry.wantsFourThree(ratio) == fourThree) return null
        // 장면 모양이 바뀌면 통째로 다시 연다: 같은 SurfaceTexture 를 새 주문에 바로 다시 붙이면, 앞 주문이 놓기 전이라
        // 붙지 않는 폰이 있다 (CameraX 는 앞 Surface 를 놓을 때까지 기다리지 않는다).
        return open(NativeOpenMsg(lens, ratio, wantsSound, wantsPhoto))
    }

    override fun frames(longEdge: Long) {
        gl?.frameEdge = longEdge.toInt().coerceIn(0, 4096)
    }

    override suspend fun grab(path: String, aspectRatio: Double, mirror: Boolean): NativeShotMsg {
        val gl = gl ?: throw FlutterError("busy", "closed", null)
        return withContext(Dispatchers.IO) {
            val (w, h, pixels) = gl.grab(aspectRatio, mirror) ?: throw FlutterError("busy", "no frame", null)
            BufferedOutputStream(FileOutputStream(path), 1 shl 16).use { out ->
                out.write(CameraGeometry.bmpHeader(w, h))
                val row = ByteArray(w * 4)
                for (y in 0 until h) {
                    pixels.get(row)
                    out.write(row)
                }
            }
            NativeShotMsg(path, w.toLong(), h.toLong())
        }
    }

    override suspend fun takePicture(path: String): String {
        val capture = photo ?: throw FlutterError("unsupported", "photo not bound", null)
        // 지역 규정이 셔터음을 요구하면 낸다 (CameraX 가 스스로 내지 않는다 — CameraInfo.mustPlayShutterSound 문서).
        if (CameraInfo.mustPlayShutterSound()) MediaActionSound().play(MediaActionSound.SHUTTER_CLICK)
        return suspendCancellableCoroutine { done ->
            capture.takePicture(
                ImageCapture.OutputFileOptions.Builder(File(path)).build(),
                main,
                object : ImageCapture.OnImageSavedCallback {
                    override fun onImageSaved(output: ImageCapture.OutputFileResults) = done.resume(path)

                    override fun onError(exception: ImageCaptureException) =
                        done.resumeWithException(FlutterError(errorOf(exception.imageCaptureError), exception.message, null))
                },
            )
        }
    }

    override suspend fun startVideo(path: String, sound: Boolean) {
        if (recording != null) throw FlutterError("busy", "recording", null)
        if (provider == null) throw FlutterError("busy", "closed", null)
        if (video == null) {
            // 처음 묶을 때 영상 칸을 못 붙였던 폰 — 영상 칸을 먼저 붙여 다시 연다 (화면이 한 번 깜빡인다).
            preferVideo = true
            open(NativeOpenMsg(lens, aspect, wantsSound, wantsPhoto))
        }
        val capture = video ?: throw FlutterError("unsupported", "video", null)
        val ready = CompletableDeferred<Unit>()
        val end = CompletableDeferred<VideoRecordEvent.Finalize>()
        finished = end
        recordingPath = path
        val pending = capture.output.prepareRecording(context, FileOutputOptions.Builder(File(path)).build())
        if (sound &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
        ) {
            pending.withAudioEnabled()
        }
        recording = pending.start(main) { event ->
            when (event) {
                is VideoRecordEvent.Start -> ready.complete(Unit)
                is VideoRecordEvent.Finalize -> {
                    ready.complete(Unit)
                    end.complete(event)
                }
                else -> Unit
            }
        }
        withTimeoutOrNull(START_WAIT_MS) { ready.await() }
        if (end.isCompleted) {
            recording = null
            val e = end.await()
            throw FlutterError("busy", "record ${e.error}", null)
        }
    }

    override suspend fun stopVideo(): NativeClipMsg {
        val r = recording ?: throw FlutterError("busy", "not recording", null)
        val end = finished ?: throw FlutterError("busy", "not recording", null)
        val path = recordingPath ?: throw FlutterError("busy", "not recording", null)
        r.stop()
        val event = withTimeoutOrNull(STOP_WAIT_MS) { end.await() }
        recording = null
        finished = null
        recordingPath = null
        // 너무 짧아 아무것도 안 담긴 것만 실패 (나머지 오류는 파일이 남아 있으면 쓴다 — CameraX 문서: Finalize 오류여도 파일이 있을 수 있다).
        if (event == null || event.error == VideoRecordEvent.Finalize.ERROR_NO_VALID_DATA || !File(path).isFile) {
            throw FlutterError("busy", "record ${event?.error}", null)
        }
        // 전면도 거울 없이 담는다 (VideoCapture 기본 MIRROR_MODE_OFF).
        return NativeClipMsg(path, false)
    }

    override fun setZoom(ratio: Double) {
        camera?.cameraControl?.setZoomRatio(ratio.toFloat())
    }

    override fun setFocusPoint(x: Double, y: Double) {
        val cam = camera ?: return
        val display = display() ?: return
        // 화면 방향·전면 거울까지 따져 센서 자리로 (camera 플러그인과 같은 길).
        val point = DisplayOrientedMeteringPointFactory(display, cam.cameraInfo, 1f, 1f)
            .createPoint(x.toFloat().coerceIn(0f, 1f), y.toFloat().coerceIn(0f, 1f))
        val action = FocusMeteringAction.Builder(point, FocusMeteringAction.FLAG_AF or FocusMeteringAction.FLAG_AE)
            .setAutoCancelDuration(5, TimeUnit.SECONDS)
            .build()
        if (cam.cameraInfo.isFocusMeteringSupported(action)) cam.cameraControl.startFocusAndMetering(action)
    }

    override suspend fun close() = closeNow()

    /** 플러그인이 떨어진다. */
    fun dispose() {
        closeNow()
        scope.cancel()
    }

    // ───── 묶기 ─────

    private suspend fun bind(provider: ProcessCameraProvider) {
        val owner = owner ?: throw FlutterError("busy", "closed", null)
        val gl = gl ?: throw FlutterError("busy", "closed", null)
        val selector = selectorFor(provider)
        provider.unbindAll()
        resolution = null
        transform = null
        val first = CompletableDeferred<Unit>()
        firstSurface = first
        val rotation = display()?.rotation ?: Surface.ROTATION_0
        val shape = ResolutionSelector.Builder()
            .setAspectRatioStrategy(
                if (fourThree) AspectRatioStrategy.RATIO_4_3_FALLBACK_AUTO_STRATEGY
                else AspectRatioStrategy.RATIO_16_9_FALLBACK_AUTO_STRATEGY,
            )
            .setResolutionStrategy(
                ResolutionStrategy(
                    if (fourThree) Size(1440, 1080) else Size(1920, 1080),
                    ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER,
                ),
            )
            .build()
        val p = Preview.Builder().setResolutionSelector(shape).setTargetRotation(rotation).build()
        p.setSurfaceProvider(main) { request -> provide(request, gl) }
        val v = VideoCapture.Builder(
            Recorder.Builder()
                // FHD 가 기본. HD 도 없는 카메라(흉내 폰, 오래된 폰)는 'Unable to find selected quality' 로 영상 칸을 못 붙인다
                // (기기 시험 2026-12-28 logcat) → 가진 것 중 SD 에 가장 가까운 것까지 받는다 (CameraX 영상 문서의 순서 목록 예).
                .setQualitySelector(
                    QualitySelector.fromOrderedList(
                        listOf(Quality.FHD, Quality.HD, Quality.SD),
                        FallbackStrategy.lowerQualityOrHigherThan(Quality.SD),
                    ),
                )
                .build(),
        ).setTargetRotation(rotation).build()
        val shot = if (wantsPhoto) {
            ImageCapture.Builder()
                .setCaptureMode(ImageCapture.CAPTURE_MODE_MINIMIZE_LATENCY)
                .setTargetRotation(rotation)
                .setResolutionSelector(
                    // 2400만 화소 근처 (ADR 0073). 보통 목록에 없으면 폰이 따로 내주는 고화소 목록까지 본다 — 찍는 데 조금 더 걸릴 수
                    // 있다(ResolutionSelector.PREFER_HIGHER_RESOLUTION_OVER_CAPTURE_RATE 문서). 그보다 큰 것(5000만)만 있으면 그것을
                    // 받아 저장 때 줄이고, 없으면 가장 큰 것.
                    ResolutionSelector.Builder()
                        .setAllowedResolutionMode(ResolutionSelector.PREFER_HIGHER_RESOLUTION_OVER_CAPTURE_RATE)
                        .setAspectRatioStrategy(
                            if (fourThree) AspectRatioStrategy.RATIO_4_3_FALLBACK_AUTO_STRATEGY
                            else AspectRatioStrategy.RATIO_16_9_FALLBACK_AUTO_STRATEGY,
                        )
                        .setResolutionStrategy(
                            ResolutionStrategy(
                                if (fourThree) PHOTO_4_3 else PHOTO_16_9,
                                ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER,
                            ),
                        )
                        .build(),
                )
                .build()
        } else {
            null
        }
        // 영상 칸까지 한 번에 묶어 꾹 누를 때 화면이 안 끊기게. 이 폰이 셋을 못 받으면 영상 칸 없이 (찍을 때 다시 묶는다).
        // 고화질 촬영을 켰으면 사진 칸이 먼저, 영상을 찍으려고 다시 연 때는 영상 칸이 먼저.
        val tries = listOf(listOfNotNull(p, v, shot)) +
            if (preferVideo) listOf(listOf(p, v), listOfNotNull(p, shot)) else listOf(listOfNotNull(p, shot), listOf(p, v))
        var bound: List<UseCase> = emptyList()
        var cam: Camera? = null
        for (set in tries.distinct()) {
            cam = bindSafely(provider, owner, selector, set)
            if (cam != null) {
                bound = set
                break
            }
        }
        if (cam == null) throw FlutterError("unsupported", "bind", null)
        camera = cam
        preview = p
        video = if (v in bound) v else null
        photo = if (shot != null && shot in bound) shot else null
        steadyFps(cam)
        cam.cameraInfo.cameraState.observe(owner) { state -> state.error?.let { onCameraError(it.code) } }
        // 첫 장면 크기를 알아야 앱이 텍스처 크기를 안다.
        if (withTimeoutOrNull(OPEN_WAIT_MS) { first.await() } == null) {
            throw FlutterError("camera_disconnected", "no surface", null)
        }
        // 장면은 오는데 그래픽이 못 그리면 화면이 까맣다 → 이 폰에선 폰 카메라를 안 쓴다(앱이 플러그인으로 바꾼다).
        // 그냥 느린 것(기다림이 끝남)은 실패로 보지 않는다.
        if (withTimeoutOrNull(FIRST_DRAW_WAIT_MS) { gl.firstDraw.await() } == false) {
            throw FlutterError("unsupported", "gl draw", null)
        }
    }

    private fun bindSafely(
        provider: ProcessCameraProvider,
        owner: Owner,
        selector: CameraSelector,
        useCases: List<UseCase>,
    ): Camera? = try {
        provider.unbindAll()
        provider.bindToLifecycle(owner, selector, *useCases.toTypedArray())
    } catch (e: IllegalArgumentException) {
        // 이 폰이 이 조합을 못 받는다.
        Log.w(TAG, "bind ${useCases.size}", e)
        null
    }

    /**
     * 어두운 곳에서도 1초 30장을 지키게: 어두우면 폰이 한 장을 오래 받아(1초 15장) 조금만 움직여도 뭉갠다
     * (camera 플러그인 때 오너 갤럭시, 2026-12-26). 30~30 을 받는 카메라에서만.
     */
    @androidx.annotation.OptIn(markerClass = [ExperimentalCamera2Interop::class])
    private fun steadyFps(cam: Camera) {
        val thirty = Range(30, 30)
        if (!cam.cameraInfo.supportedFrameRateRanges.contains(thirty)) return
        Camera2CameraControl.from(cam.cameraControl).addCaptureRequestOptions(
            CaptureRequestOptions.Builder().setCaptureRequestOption(CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE, thirty).build(),
        )
    }

    private fun selectorFor(provider: ProcessCameraProvider): CameraSelector {
        val want = if (lens == LensMsg.FRONT) CameraSelector.DEFAULT_FRONT_CAMERA else CameraSelector.DEFAULT_BACK_CAMERA
        if (has(provider, want)) return want
        val other = if (lens == LensMsg.FRONT) CameraSelector.DEFAULT_BACK_CAMERA else CameraSelector.DEFAULT_FRONT_CAMERA
        if (has(provider, other)) {
            lens = if (lens == LensMsg.FRONT) LensMsg.REAR else LensMsg.FRONT
            return other
        }
        throw FlutterError("unsupported", "no camera", null)
    }

    private fun has(provider: ProcessCameraProvider, selector: CameraSelector) =
        try {
            provider.hasCamera(selector)
        } catch (e: androidx.camera.core.CameraInfoUnavailableException) {
            false
        }

    /** CameraX 가 그릴 곳을 달라고 한다 → 우리 SurfaceTexture. */
    private fun provide(request: SurfaceRequest, gl: CameraGl) {
        val texture = gl.surfaceTexture
        if (texture == null) {
            request.willNotProvideSurface()
            return
        }
        resolution = request.resolution
        texture.setDefaultBufferSize(request.resolution.width, request.resolution.height)
        request.setTransformationInfoListener(main) { info ->
            transform = info
            updateSource()
        }
        val surface = Surface(texture)
        request.provideSurface(surface, main) { surface.release() }
    }

    /** 버퍼 크기·회전이 정해지면 GL·Flutter 텍스처 크기를 맞춘다. */
    private fun updateSource() {
        val res = resolution ?: return
        val info = transform ?: return
        val gl = gl ?: return
        val displayDegrees = (display()?.rotation ?: Surface.ROTATION_0) * 90
        val (remaining, mirror) =
            CameraGeometry.remaining(info.hasCameraTransform(), info.rotationDegrees, info.isMirroring, displayDegrees)
        gl.setSource(res.width, res.height, info.rotationDegrees, remaining, mirror)
        shown = CameraGeometry.uprightSize(res.width, res.height, info.rotationDegrees)
        attachWindow()
        firstSurface?.complete(Unit)
    }

    private fun attachWindow() {
        val producer = producer ?: return
        val gl = gl ?: return
        val (w, h) = shown
        if (w <= 0 || h <= 0) return
        producer.setSize(w, h)
        gl.setWindow(producer.surface, w, h)
    }

    private fun info(): NativeInfoMsg {
        val cam = camera ?: throw FlutterError("busy", "closed", null)
        val (w, h) = shown
        return NativeInfoMsg(
            textureId = producer?.id() ?: -1,
            width = w.toLong(),
            height = h.toLong(),
            lens = lens,
            maxZoom = (cam.cameraInfo.zoomState.value?.maxZoomRatio ?: 1f).toDouble(),
            hasFlash = cam.cameraInfo.hasFlashUnit(),
        )
    }

    // ───── 장면 보내기 ─────

    /** GL 스레드에서. 앱 답이 오면 [CameraGl.frameDone]. */
    private fun sendFrame(width: Int, height: Int, timeUs: Long, nv21: ByteArray): Boolean {
        val gl = gl ?: return false
        scope.launch {
            try {
                flutter.onFrame(NativeFrameMsg(width.toLong(), height.toLong(), timeUs, nv21))
            } catch (e: Exception) {
                // 앱 쪽이 아직 받을 준비가 안 됐다 — 다음 장에서 다시.
                Log.d(TAG, "frame not taken: ${e.message}")
            } finally {
                gl.frameDone()
            }
        }
        return true
    }

    private fun lost(code: String) {
        scope.launch { report(code, "gpu") }
    }

    private fun onCameraError(code: Int) {
        val wire = when (code) {
            CameraState.ERROR_CAMERA_IN_USE, CameraState.ERROR_MAX_CAMERAS_IN_USE -> "camera_in_use"
            CameraState.ERROR_CAMERA_DISABLED, CameraState.ERROR_DO_NOT_DISTURB_MODE_ENABLED -> "unsupported"
            else -> "camera_disconnected"
        }
        scope.launch { report(wire, "camera $code") }
    }

    private suspend fun report(code: String, message: String) {
        try {
            flutter.onError(code, message)
        } catch (e: Exception) {
            Log.d(TAG, "error not taken: ${e.message}")
        }
    }

    private fun closeNow() {
        recording?.stop()
        recording = null
        finished = null
        recordingPath = null
        try {
            provider?.unbindAll()
        } catch (e: IllegalStateException) {
            Log.w(TAG, "unbind", e)
        }
        owner?.stop()
        owner = null
        camera = null
        preview = null
        video = null
        photo = null
        firstSurface?.cancel()
        firstSurface = null
        gl?.release()
        gl = null
        producer?.setCallback(null)
        producer?.release()
        producer = null
        resolution = null
        transform = null
        shown = Pair(0, 0)
    }

    private fun display(): Display? =
        (context.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager).getDisplay(Display.DEFAULT_DISPLAY)

    private suspend fun awaitProvider(): ProcessCameraProvider = suspendCancellableCoroutine { done ->
        val future = ProcessCameraProvider.getInstance(context)
        future.addListener({
            try {
                done.resume(future.get())
            } catch (e: Exception) {
                done.resumeWithException(FlutterError("unsupported", e.message, null))
            }
        }, main)
    }

    private fun errorOf(code: Int) = when (code) {
        ImageCapture.ERROR_CAMERA_CLOSED -> "camera_disconnected"
        ImageCapture.ERROR_CAPTURE_FAILED -> "busy"
        else -> "busy"
    }

    /** 우리가 켜고 끄는 생명 주기 (화면이 뒤로 가면 앱이 카메라를 닫는다 — camera_page). */
    private class Owner : LifecycleOwner {
        private val registry = LifecycleRegistry(this)
        override val lifecycle: Lifecycle get() = registry

        fun start() {
            registry.currentState = Lifecycle.State.RESUMED
        }

        fun stop() {
            registry.currentState = Lifecycle.State.DESTROYED
        }
    }

    private companion object {
        const val TAG = "bc.camera"
        const val OPEN_WAIT_MS = 5_000L

        /** 첫 장면을 그렸는지 기다리는 시간. 넘으면 느린 폰으로 보고 그대로 연다. */
        const val FIRST_DRAW_WAIT_MS = 3_000L
        const val START_WAIT_MS = 2_000L
        const val STOP_WAIT_MS = 5_000L

        /** 2400만 화소 (아이폰 기본과 같은 5712×4284 근처). 16:9 는 같은 화소의 6528×3672. */
        val PHOTO_4_3 = Size(5712, 4284)
        val PHOTO_16_9 = Size(6528, 3672)
    }
}
