package com.beautychange.engine

import android.content.Context
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.audio.SpeedProvider
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.DefaultVideoFrameProcessor
import androidx.media3.effect.FrameDropEffect
import androidx.media3.transformer.Composition
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.InAppMp4Muxer
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import androidx.media3.transformer.VideoEncoderSettings
import com.beautychange.engine.gen.ClipMsg
import com.beautychange.engine.gen.FlutterError
import com.beautychange.engine.gen.PixelsMsg
import com.beautychange.engine.gen.VideoFlutterApi
import com.beautychange.engine.gen.VideoHostApi
import com.beautychange.engine.gen.VideoRenderMsg
import com.beautychange.engine.gen.VideoResultMsg
import java.io.File
import java.util.concurrent.CompletableFuture
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/**
 * 찍은 동영상에 카메라 느낌을 입혀 다시 굽는다 (ADR 0048). Media3 Transformer 로 풀고·그리고·H.264 로 묶는다 — 셋 다 기기의
 * 하드웨어를 쓴다. 소리는 다시 굽지 않고 그대로 옮긴다.
 *
 * Transformer 는 만든 스레드(메인)에서만 만질 수 있고, 그리기는 자기 GL 스레드에서 돈다.
 */
@OptIn(UnstableApi::class)
internal class VideoHost(private val context: Context, private val flutter: VideoFlutterApi) : VideoHostApi {
    private class Work(val transformer: Transformer, val overlay: Overlay?, val fail: (Throwable) -> Unit)

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var work: Work? = null
    private var starting = false

    override suspend fun render(request: VideoRenderMsg): VideoResultMsg = withContext(Dispatchers.Main.immediate) {
        if (work != null || starting) throw FlutterError("busy", "a video is already rendering", null)
        val source = File(request.sourcePath)
        if (!source.isFile) throw FlutterError("decode", "file not found", null)
        starting = true
        val out = File(request.outPath)
        out.parentFile?.mkdirs()
        var ticker: Job? = null
        try {
            suspendCancellableCoroutine { done ->
                val overlay = if (request.overlayFps > 0) Overlay(request.overlayFps) else null
                fun finish(block: () -> Unit) {
                    ticker?.cancel()
                    overlay?.stop()
                    work = null
                    if (done.isActive) block()
                }
                val listener = object : Transformer.Listener {
                    override fun onCompleted(composition: Composition, exportResult: ExportResult) = finish {
                        done.resume(
                            VideoResultMsg(
                                out.path,
                                request.width,
                                request.height,
                                exportResult.approximateDurationMs.coerceAtLeast(0),
                            ),
                        )
                    }

                    override fun onError(
                        composition: Composition,
                        exportResult: ExportResult,
                        exportException: ExportException,
                    ) = finish { done.resumeWithException(errorOf(exportException)) }
                }
                val transformer = Transformer.Builder(context)
                    .setVideoMimeType(MimeTypes.VIDEO_H264)
                    // 느린 폰은 첫 장이 나오기까지 10초(기본값)를 넘길 수 있다. 오래 걸리면 사용자가 [그만두기]로 멈춘다.
                    .setMaxDelayBetweenMuxerSamplesMs(MUXER_WAIT_MS)
                    .setEncoderFactory(
                        DefaultEncoderFactory.Builder(context)
                            .setRequestedVideoEncoderSettings(
                                VideoEncoderSettings.Builder().setBitrate(request.bitrate.toInt()).build(),
                            )
                            .build(),
                    )
                    .setMuxerFactory(InAppMp4Muxer.Factory(::dropPlace))
                    // 색을 바꾸지 않고(감마 그대로) 셰이더에 준다 — 미리보기 셰이더가 보는 값과 같다.
                    .setVideoFrameProcessorFactory(
                        DefaultVideoFrameProcessor.Factory.Builder()
                            .setSdrWorkingColorSpace(DefaultVideoFrameProcessor.WORKING_COLOR_SPACE_ORIGINAL)
                            .build(),
                    )
                    .addListener(listener)
                    .build()
                work = Work(transformer, overlay) { e -> finish { done.resumeWithException(e) } }
                done.invokeOnCancellation { scope.launch { cancel() } }
                val range = MediaItem.ClippingConfiguration.Builder().setStartPositionMs(request.startMs)
                if (request.endMs > 0) range.setEndPositionMs(request.endMs)
                val clip = MediaItem.Builder()
                    .setUri(source.toURI().toString())
                    .setClippingConfiguration(range.build())
                    .build()
                val drops = if (request.maxFps > 0) {
                    listOf(FrameDropEffect.createDefaultFrameDropEffect(request.maxFps.toFloat()))
                } else {
                    emptyList()
                }
                val builder = EditedMediaItem.Builder(clip)
                    .setRemoveAudio(!request.sound)
                    .setEffects(Effects(emptyList(), drops + VideoLookEffect(request, overlay)))
                // 빠르기는 파일을 읽는 단계에서 바뀐다 (SpeedChangingMediaSource) → 장 빼기와 느낌은 바뀐 시각으로 돈다.
                if (request.speed != 1.0) builder.setSpeed(constantSpeed(request.speed.toFloat()))
                val item = builder.build()
                val line = listOf(item).let {
                    if (request.sound) {
                        EditedMediaItemSequence.withAudioAndVideoFrom(it)
                    } else {
                        EditedMediaItemSequence.withVideoFrom(it)
                    }
                }
                // 셰이더는 일반 색만 안다 → HDR(아이폰·갤럭시 앨범 영상)은 일반 색으로 바꿔서 준다.
                val composition = Composition.Builder(line)
                    .setHdrMode(Composition.HDR_MODE_TONE_MAP_HDR_TO_SDR_USING_OPEN_GL)
                    .build()
                transformer.start(composition, out.path)
                ticker = scope.launch {
                    val holder = ProgressHolder()
                    while (isActive) {
                        delay(PROGRESS_MS)
                        if (transformer.getProgress(holder) == Transformer.PROGRESS_STATE_AVAILABLE) {
                            runCatching { flutter.onProgress(holder.progress / 100.0) }
                        }
                    }
                }
            }
        } catch (e: Throwable) {
            out.delete()
            throw e
        } finally {
            starting = false
        }
    }

    override suspend fun clip(request: ClipMsg): VideoResultMsg = withContext(Dispatchers.Default) {
        val length = ClipWriter.write(request, this)
        VideoResultMsg(request.outPath, request.width, request.height, length)
    }

    override fun cancel() {
        val w = work ?: return
        // GL 스레드가 겹침 그림을 기다리고 있으면 먼저 풀어 준다 — 안 그러면 메인이 GL 을, GL 이 메인을 기다린다.
        w.overlay?.stop()
        w.transformer.cancel()
        w.fail(FlutterError("cancelled", null, null))
    }

    private fun errorOf(e: ExportException): FlutterError = FlutterError(
        when (e.errorCode) {
            ExportException.ERROR_CODE_IO_FILE_NOT_FOUND,
            ExportException.ERROR_CODE_DECODER_INIT_FAILED,
            ExportException.ERROR_CODE_DECODING_FAILED,
            ExportException.ERROR_CODE_DECODING_FORMAT_UNSUPPORTED,
            -> "decode"
            ExportException.ERROR_CODE_VIDEO_FRAME_PROCESSING_FAILED -> "gpu_lost"
            else -> "unknown"
        },
        "${e.errorCodeName}: ${e.cause?.message ?: e.message}",
        null,
    )

    /** 움직이는 겹침(얼굴 효과·반짝이) 그림을 앱(Dart)에 물어 온다. GL 스레드가 부르고 그동안 기다린다. */
    inner class Overlay(private val fps: Long) {
        @Volatile private var stopped = false
        @Volatile private var pending: CompletableFuture<PixelsMsg>? = null

        /** 가장 가까운 칸. 버림으로 세면 66.66ms 가 1.9999번째라 앞 칸과 겹쳐 세 장에 한 장꼴로 멈칫한다. */
        fun step(timeUs: Long): Long = (timeUs * fps + 500_000) / 1_000_000

        fun at(step: Long): PixelsMsg? {
            if (stopped) return null
            val f = CompletableFuture<PixelsMsg>()
            pending = f
            scope.launch {
                try {
                    f.complete(flutter.overlayAt(step * 1000 / fps))
                } catch (e: Throwable) {
                    f.completeExceptionally(e)
                }
            }
            return try {
                f.get(OVERLAY_WAIT_SEC, TimeUnit.SECONDS)
            } catch (e: Exception) {
                if (stopped) null else throw e
            } finally {
                pending = null
            }
        }

        fun stop() {
            stopped = true
            pending?.cancel(true)
        }
    }

    private fun constantSpeed(value: Float) = object : SpeedProvider {
        override fun getSpeed(timeUs: Long) = value

        override fun getNextSpeedChangeTimeUs(timeUs: Long) = C.TIME_UNSET
    }

    private companion object {
        const val PROGRESS_MS = 150L
        const val MUXER_WAIT_MS = 60_000L
        const val OVERLAY_WAIT_SEC = 10L
    }
}
