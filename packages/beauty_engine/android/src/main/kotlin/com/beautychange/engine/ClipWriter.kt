package com.beautychange.engine

import android.media.Image
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMuxer
import com.beautychange.engine.gen.ClipMsg
import com.beautychange.engine.gen.FlutterError
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.channels.FileChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ensureActive

/**
 * 카메라 장면(NV12)을 정한 차례대로 H.264 로 묶는다 (왔다갔다 찍기, ADR 0063).
 *
 * 장면은 파일을 메모리처럼 읽는다(mmap) — 스무 장 넘는 그림을 한꺼번에 들고 있지 않는다. 화면(Surface) 대신 바이트로 넣는 건
 * 장마다 시각을 정확히 적기 위해서다.
 */
internal object ClipWriter {
    private const val WAIT_US = 10_000L

    /** 영상 길이(밀리초). [scope] 가 멈추면 그만둔다. */
    fun write(r: ClipMsg, scope: CoroutineScope): Long {
        val w = r.width.toInt()
        val h = r.height.toInt()
        val fps = r.fps.toInt()
        val one = w * h * 3 / 2
        val source = File(r.framesPath)
        val have = if (source.isFile) source.length() / one else 0
        if (w % 2 != 0 || h % 2 != 0 || fps <= 0 || r.order.isEmpty() || r.order.any { it < 0 || it >= have }) {
            throw FlutterError("decode", "bad frames", null)
        }
        val out = File(r.outPath)
        out.parentFile?.mkdirs()
        val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, w, h).apply {
            setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible)
            setInteger(MediaFormat.KEY_BIT_RATE, r.bitrate.toInt())
            setInteger(MediaFormat.KEY_FRAME_RATE, fps)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
            setInteger(MediaFormat.KEY_COLOR_STANDARD, MediaFormat.COLOR_STANDARD_BT709)
            setInteger(MediaFormat.KEY_COLOR_RANGE, MediaFormat.COLOR_RANGE_LIMITED)
            setInteger(MediaFormat.KEY_COLOR_TRANSFER, MediaFormat.COLOR_TRANSFER_SDR_VIDEO)
        }
        val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
        val muxer = MediaMuxer(out.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        var started = false
        try {
            codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            codec.start()
            RandomAccessFile(source, "r").use { file ->
                val frames = file.channel.map(FileChannel.MapMode.READ_ONLY, 0, have * one)
                val info = MediaCodec.BufferInfo()
                var track = -1
                var next = 0
                var done = false
                while (!done) {
                    scope.ensureActive()
                    if (next <= r.order.size) {
                        val i = codec.dequeueInputBuffer(if (next < r.order.size) WAIT_US else 0)
                        if (i >= 0) {
                            val at = next * 1_000_000L / fps
                            if (next == r.order.size) {
                                codec.queueInputBuffer(i, 0, 0, at, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            } else {
                                val room = codec.getInputBuffer(i)!!.capacity()
                                val image = codec.getInputImage(i) ?: throw FlutterError("unknown", "no input image", null)
                                fill(image, frames, r.order[next] * one, w, h)
                                codec.queueInputBuffer(i, 0, room, at, 0)
                            }
                            next++
                        }
                    }
                    var o = codec.dequeueOutputBuffer(info, if (next > r.order.size) WAIT_US else 0)
                    while (o != MediaCodec.INFO_TRY_AGAIN_LATER) {
                        if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                            track = muxer.addTrack(codec.outputFormat)
                            muxer.start()
                            started = true
                        } else if (o >= 0) {
                            val config = info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
                            if (!config && info.size > 0) muxer.writeSampleData(track, codec.getOutputBuffer(o)!!, info)
                            codec.releaseOutputBuffer(o, false)
                            if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) {
                                done = true
                                break
                            }
                        }
                        o = codec.dequeueOutputBuffer(info, 0)
                    }
                }
            }
            if (started) muxer.stop()
            return r.order.size * 1000L / fps
        } catch (e: Throwable) {
            out.delete()
            throw if (e is MediaCodec.CodecException) FlutterError("unknown", e.diagnosticInfo, null) else e
        } finally {
            codec.release()
            runCatching { muxer.release() }
        }
    }

    /** 기기마다 다른 줄 간격·색 배치에 맞춰 옮긴다. */
    private fun fill(image: Image, src: ByteBuffer, at: Int, w: Int, h: Int) {
        val (y, u, v) = image.planes
        val line = ByteArray(w)
        val from = src.duplicate()
        for (row in 0 until h) {
            from.position(at + row * w)
            from.get(line)
            y.buffer.position(row * y.rowStride)
            if (y.pixelStride == 1) {
                y.buffer.put(line)
            } else {
                for (x in 0 until w) y.buffer.put(row * y.rowStride + x * y.pixelStride, line[x])
            }
        }
        val colors = at + w * h
        for (row in 0 until h / 2) {
            from.position(colors + row * w)
            from.get(line)
            val ur = row * u.rowStride
            val vr = row * v.rowStride
            for (x in 0 until w / 2) {
                u.buffer.put(ur + x * u.pixelStride, line[x * 2])
                v.buffer.put(vr + x * v.pixelStride, line[x * 2 + 1])
            }
        }
    }
}
