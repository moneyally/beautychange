package com.beautychange.engine

import android.graphics.ImageFormat
import android.media.Image
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaExtractor
import android.media.MediaFormat
import com.beautychange.engine.gen.FlutterError
import com.beautychange.engine.gen.VideoScanFlutterApi
import com.beautychange.engine.gen.VideoScanHostApi
import com.beautychange.engine.gen.VideoScanMsg
import com.beautychange.engine.gen.VideoSceneMsg
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext

/**
 * 앨범 영상을 훑으며 장면을 작게 줄여 앱(Dart)에 차례로 넘긴다 (얼굴 찾기, ADR 0065).
 *
 * 시각마다 새로 찾아가지 않고 앞에서부터 한 번에 푼다 — 뒤로 갈수록 느려지지 않는다. 앱이 답할 때까지 기다려서 장면이 쌓이지 않는다.
 */
internal class VideoScan(private val flutter: VideoScanFlutterApi) : VideoScanHostApi {
    private val leash = Leash()

    /** 플러그인이 떨어졌다 → 훑던 것을 끊어 해독기를 놓게 한다. */
    fun close() = leash.cut()

    override suspend fun scan(request: VideoScanMsg): Long = leash.hold { read(request) }

    private suspend fun read(request: VideoScanMsg): Long = withContext(Dispatchers.Default) {
        if (!File(request.sourcePath).isFile) throw FlutterError("decode", "file not found", null)
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            extractor.setDataSource(request.sourcePath)
            val track = (0 until extractor.trackCount).firstOrNull {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("video/") == true
            } ?: throw FlutterError("decode", "no video track", null)
            extractor.selectTrack(track)
            val format = extractor.getTrackFormat(track)
            val rotation = if (format.containsKey(MediaFormat.KEY_ROTATION)) format.getInteger(MediaFormat.KEY_ROTATION) else 0
            val start = request.startMs * 1000
            val end = request.endMs * 1000
            extractor.seekTo(start, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            format.setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible)
            codec = MediaCodec.createDecoderByType(playable(format))
            codec.configure(format, null, null, 0)
            codec.start()
            val info = MediaCodec.BufferInfo()
            val step = 1_000_000L / request.fps.coerceAtLeast(1)
            // 원하는 때와 가장 가까운 장면 (30장짜리 영상의 반 장 어긋남까지 봐준다. 더 봐주면 늘 앞 장면이 걸린다).
            val slack = minOf(step / 2, 17_000L)
            var next = start
            var sent = 0L
            var fed = false
            while (true) {
                ensureActive()
                if (!fed) {
                    val i = codec.dequeueInputBuffer(WAIT_US)
                    if (i >= 0) {
                        val size = extractor.readSampleData(codec.getInputBuffer(i)!!, 0)
                        if (size < 0) {
                            codec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            fed = true
                        } else {
                            codec.queueInputBuffer(i, 0, size, extractor.sampleTime, 0)
                            extractor.advance()
                        }
                    }
                }
                val o = codec.dequeueOutputBuffer(info, WAIT_US)
                if (o < 0) continue
                val at = info.presentationTimeUs
                val last = info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
                // 화면 재생이 아니라서 시각을 지킬 필요가 없다.
                val wanted = info.size > 0 && at < end && at + slack >= next
                val scene = if (wanted) codec.getOutputImage(o)?.let { shrink(it, at, rotation, request.longEdge.toInt()) } else null
                codec.releaseOutputBuffer(o, false)
                if (scene != null) {
                    while (next <= at + slack) next += step
                    sent++
                    if (!withContext(Dispatchers.Main) { flutter.sceneAt(scene) }) return@withContext sent
                }
                if (last || at >= end) return@withContext sent
            }
            @Suppress("UNREACHABLE_CODE")
            sent
        } catch (e: MediaCodec.CodecException) {
            throw FlutterError("decode", e.diagnosticInfo, null)
        } catch (e: java.io.IOException) {
            throw FlutterError("decode", e.message, null)
        } catch (e: IllegalArgumentException) {
            throw FlutterError("decode", e.message, null)
        } catch (e: IllegalStateException) {
            // 취소(CancellationException)도 이 갈래라 그대로 올려 보낸다.
            throw if (e is kotlinx.coroutines.CancellationException) e else FlutterError("decode", e.message, null)
        } finally {
            codec?.release()
            extractor.release()
        }
    }

    /** 이 폰이 풀 수 있는 종류. 돌비 비전 해독기가 없으면 [format] 을 바탕 그림 것으로 바꾼다. */
    private fun playable(format: MediaFormat): String {
        val mime = format.getString(MediaFormat.KEY_MIME)!!
        val profile =
            if (format.containsKey(MediaFormat.KEY_PROFILE)) format.getInteger(MediaFormat.KEY_PROFILE) else null
        val base = ScanRules.baseOf(mime, profile) ?: return mime
        val known = MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.any { c ->
            !c.isEncoder && c.supportedTypes.any { it.equals(mime, ignoreCase = true) }
        }
        if (known) return mime
        format.setString(MediaFormat.KEY_MIME, base)
        // 돌비 비전만의 값: 프로필·레벨 번호와 dvcC/dvvC 상자.
        for (key in listOf(MediaFormat.KEY_PROFILE, MediaFormat.KEY_LEVEL, "csd-2")) format.removeKey(key)
        return base
    }

    /** 보이는 자리만 골라 점을 뽑아 NV21 로. 얼굴을 찾을 만큼만이라 섞지 않고 가까운 점을 쓴다. */
    private fun shrink(image: Image, atUs: Long, rotation: Int, longEdge: Int): VideoSceneMsg {
        val crop = image.cropRect
        val k = minOf(1f, longEdge.toFloat() / maxOf(crop.width(), crop.height()))
        val w = (crop.width() * k).toInt() and 1.inv()
        val h = (crop.height() * k).toInt() and 1.inv()
        val (y, u, v) = image.planes
        // 10비트 영상은 두 바이트에 담겨 온다 (작은 자리 먼저) → 윗자리 바이트만.
        val high = if (image.format == ImageFormat.YCBCR_P010) 1 else 0
        val out = ByteArray(w * h * 3 / 2)
        for (row in 0 until h) {
            val sy = crop.top + ((row + 0.5f) / k).toInt().coerceAtMost(crop.height() - 1)
            val from = sy * y.rowStride + high
            for (x in 0 until w) {
                val sx = crop.left + ((x + 0.5f) / k).toInt().coerceAtMost(crop.width() - 1)
                out[row * w + x] = y.buffer.get(from + sx * y.pixelStride)
            }
        }
        var to = w * h
        for (row in 0 until h / 2) {
            val sy = (crop.top + ((row * 2 + 1) / k).toInt().coerceAtMost(crop.height() - 1)) / 2
            for (x in 0 until w / 2) {
                val sx = (crop.left + ((x * 2 + 1) / k).toInt().coerceAtMost(crop.width() - 1)) / 2
                out[to++] = v.buffer.get(sy * v.rowStride + sx * v.pixelStride + high)
                out[to++] = u.buffer.get(sy * u.rowStride + sx * u.pixelStride + high)
            }
        }
        return VideoSceneMsg(atUs / 1000, w.toLong(), h.toLong(), w.toLong(), rotation.toLong(), false, out)
    }

    private companion object {
        const val WAIT_US = 5_000L
    }
}
