package com.beautychange.engine

import android.content.Context
import android.opengl.GLES20
import androidx.annotation.OptIn
import androidx.media3.common.VideoFrameProcessingException
import androidx.media3.common.util.GlProgram
import androidx.media3.common.util.GlUtil
import androidx.media3.common.util.Size
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.BaseGlShaderProgram
import androidx.media3.effect.GlEffect
import androidx.media3.effect.GlShaderProgram
import com.beautychange.engine.gen.PixelsMsg
import com.beautychange.engine.gen.VideoRenderMsg
import java.nio.ByteBuffer

/** 카메라 느낌 한 벌 (셰이더: assets/beauty_engine/video_look.frag, 원본은 shaders/video_look.frag.in). */
@OptIn(UnstableApi::class)
internal class VideoLookEffect(
    private val request: VideoRenderMsg,
    private val overlay: VideoHost.Overlay?,
) : GlEffect {
    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram =
        VideoLookProgram(context, request, overlay)
}

@OptIn(UnstableApi::class)
private class VideoLookProgram(
    context: Context,
    private val request: VideoRenderMsg,
    private val overlay: VideoHost.Overlay?,
) : BaseGlShaderProgram(false, 1) {
    private val program: GlProgram
    private val textures = LinkedHashMap<String, Int>()
    private var overlayStep = -1L

    /** 겹침은 1초에 30번 온다 → 그림 자리와 버퍼를 하나씩만 두고 갈아 끼운다. */
    private var overSize = 0L to 0L
    private var overBytes: ByteBuffer? = null
    private val grain: FloatArray

    init {
        try {
            val fragment = context.assets.open(FRAGMENT).use { it.readBytes().decodeToString() }
            program = GlProgram(VERTEX, fragment)
            program.setBufferAttribute(
                "aFramePosition",
                GlUtil.getNormalizedCoordinateBounds(),
                GlUtil.HOMOGENEOUS_COORDINATE_VECTOR_SIZE,
            )
            for ((name, p) in listOf(
                "uLutLeft" to request.lut,
                "uDodge" to request.dodge,
                "uTone" to request.tone,
                "uStamp" to request.stamp,
                "uOver" to PLAIN_PAIR,
                "uGrainGray" to request.grainGray,
                "uGrainColor" to request.grainColor,
            )) {
                textures[name] = GlUtil.generateTexture().also { upload(it, p) }
            }
            val v = FloatArray(request.params.size) { request.params[it].toFloat() }
            fun four(at: Int) = v.copyOfRange(at, at + 4)
            program.setFloatsUniform(
                "uMain",
                floatArrayOf(
                    (request.width * request.inner[2]).toFloat(),
                    (request.height * request.inner[3]).toFloat(),
                    v[0],
                    v[16],
                ),
            )
            program.setFloatsUniform("uInner", FloatArray(4) { request.inner[it].toFloat() })
            program.setFloatsUniform("uLeft", four(1))
            program.setFloatsUniform("uSkin", four(5))
            program.setFloatsUniform("uFx", four(9))
            grain = floatArrayOf(v[13], v[14], v[15], 0f)
            // 자를 자리는 위가 0, GL 그림은 아래가 0 이라 위아래를 뒤집어 읽는다. 거울이면 오른쪽에서 왼쪽으로.
            val (l, t, w, h) = List(4) { request.crop[it].toFloat() }
            program.setFloatsUniform(
                "uFrom",
                floatArrayOf(if (request.mirror) l + w else l, 1f - t, if (request.mirror) -w else w, 0f),
            )
            program.setFloatsUniform("uDown", floatArrayOf(0f, -h, 0f, 0f))
            setPair(2f)
            for (i in 0 until EYES) program.setFloatsUniform("uEye$i", FloatArray(4))
        } catch (e: Exception) {
            throw VideoFrameProcessingException(e)
        }
    }

    private fun setPair(overWidth: Float) = program.setFloatsUniform(
        "uPair",
        floatArrayOf(1f / request.tone.width, 1f / request.stamp.width, 1f / overWidth, 0f),
    )

    override fun configure(inputWidth: Int, inputHeight: Int): Size =
        Size(request.width.toInt(), request.height.toInt())

    override fun drawFrame(inputTexId: Int, presentationTimeUs: Long) {
        try {
            if (overlay != null) {
                val step = overlay.step(presentationTimeUs)
                if (step != overlayStep) {
                    overlayStep = step
                    overlay.at(step)?.let {
                        replaceOver(it)
                        setPair(it.width.toFloat())
                    }
                }
            }
            program.use()
            program.setSamplerTexIdUniform("uImage", inputTexId, 0)
            textures.entries.forEachIndexed { i, (name, id) -> program.setSamplerTexIdUniform(name, id, i + 1) }
            // 셰이더에 눈 칸이 없으면(전부 0) 아무 일도 안 한다.
            val eyes = request.eyes
            val cells = eyes.size / EYE_CELL
            if (cells > 0) {
                val cell = ((presentationTimeUs * request.eyesFps + 500_000) / 1_000_000).coerceIn(0, cells - 1L).toInt()
                for (i in 0 until EYES) {
                    val at = cell * EYE_CELL + i * 4
                    program.setFloatsUniform("uEye$i", FloatArray(4) { eyes[at + it].toFloat() })
                }
            }
            grain[3] = (presentationTimeUs * GRAIN_FPS / 1_000_000 % GRAIN_LOOP).toFloat()
            program.setFloatsUniform("uGrain", grain)
            program.bindAttributesAndUniforms()
            GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
            GlUtil.checkGlError()
        } catch (e: Exception) {
            throw VideoFrameProcessingException(e, presentationTimeUs)
        }
    }

    private fun replaceOver(p: PixelsMsg) {
        val texture = textures.getValue("uOver")
        val size = p.width to p.height
        val bytes = overBytes?.takeIf { it.capacity() == p.rgba.size }
        if (bytes == null || size != overSize) {
            overBytes = upload(texture, p)
            overSize = size
            return
        }
        bytes.clear()
        bytes.put(p.rgba)
        bytes.rewind()
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
        GlUtil.bindTexture(GLES20.GL_TEXTURE_2D, texture, GLES20.GL_LINEAR)
        GLES20.glPixelStorei(GLES20.GL_UNPACK_ALIGNMENT, 1)
        GLES20.glTexSubImage2D(
            GLES20.GL_TEXTURE_2D, 0, 0, 0, p.width.toInt(), p.height.toInt(),
            GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, bytes,
        )
        GlUtil.checkGlError()
    }

    private fun upload(texture: Int, p: PixelsMsg): ByteBuffer {
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
        GlUtil.bindTexture(GLES20.GL_TEXTURE_2D, texture, GLES20.GL_LINEAR)
        GLES20.glPixelStorei(GLES20.GL_UNPACK_ALIGNMENT, 1)
        val bytes = ByteBuffer.allocateDirect(p.rgba.size)
        bytes.put(p.rgba)
        bytes.rewind()
        GLES20.glTexImage2D(
            GLES20.GL_TEXTURE_2D, 0, GLES20.GL_RGBA, p.width.toInt(), p.height.toInt(), 0,
            GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, bytes,
        )
        GlUtil.checkGlError()
        return bytes
    }

    override fun release() {
        super.release()
        overBytes = null
        try {
            program.delete()
            textures.values.forEach(GlUtil::deleteTexture)
        } catch (e: GlUtil.GlException) {
            throw VideoFrameProcessingException(e)
        }
    }

    private companion object {
        const val FRAGMENT = "beauty_engine/video_look.frag"
        const val EYES = 6
        const val EYE_CELL = EYES * 4
        const val GRAIN_FPS = 12L
        const val GRAIN_LOOP = 240L

        /** 아무것도 안 바꾸는 겹침 그림 (검정 | 흰색). */
        val PLAIN_PAIR = PixelsMsg(2, 1, byteArrayOf(0, 0, 0, -1, -1, -1, -1, -1))

        const val VERTEX = """
            attribute vec4 aFramePosition;
            varying highp vec2 vPos;
            void main() {
              gl_Position = aFramePosition;
              vPos = vec2(aFramePosition.x * 0.5 + 0.5, 0.5 - aFramePosition.y * 0.5);
            }
        """
    }
}
