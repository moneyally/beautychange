package com.beautychange.engine

import android.graphics.SurfaceTexture
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLSurface
import android.opengl.GLES11Ext
import android.opengl.GLES20
import android.os.Handler
import android.os.HandlerThread
import android.os.SystemClock
import android.util.Log
import android.view.Surface
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CompletableDeferred

/**
 * 폰 카메라의 그래픽 칩 일 (ADR 0072). 자기 스레드 하나에서만 GL 을 부른다.
 *
 * 카메라 → 우리 SurfaceTexture(외부 텍스처) → 장면마다
 * 1. 바로 세워 Flutter 텍스처(SurfaceProducer 의 Surface)에 그린다.
 * 2. 앱이 원하면 줄여서 NV21 로 바꿔 읽는다 (그래픽 칩이 네 점씩 한 칸에 담아 CPU 는 복사만 한다).
 * 3. 찍기를 부탁받으면 원래 크기로 바로 세워 자른 BGRA 를 읽는다 (BMP 로 바로 쓸 수 있게 아래 줄부터).
 */
internal class CameraGl(
    /** 줄인 장면 하나 (GL 스레드에서 부른다). true 면 받았다 → [frameDone] 전까지 다음 장을 안 만든다. */
    private val onFrame: (width: Int, height: Int, timeUs: Long, nv21: ByteArray) -> Boolean,
    private val onLost: (String) -> Unit,
) {
    private val thread = HandlerThread("bc-camera-gl").apply { start() }
    val handler = Handler(thread.looper)

    private var display: EGLDisplay = EGL14.EGL_NO_DISPLAY
    private var context: EGLContext = EGL14.EGL_NO_CONTEXT
    private var config: EGLConfig? = null
    private var idle: EGLSurface = EGL14.EGL_NO_SURFACE
    private var window: EGLSurface = EGL14.EGL_NO_SURFACE
    private var windowSize = Pair(0, 0)

    private var oes = 0
    var surfaceTexture: SurfaceTexture? = null
        private set
    private val st = FloatArray(16)
    private var hasImage = false
    private var lastTimeUs = 0L

    private var showProg = 0
    private var packProg = 0
    private val quad: FloatBuffer = ByteBuffer.allocateDirect(8 * 4).order(ByteOrder.nativeOrder()).asFloatBuffer()
        .apply { put(floatArrayOf(-1f, -1f, 1f, -1f, -1f, 1f, 1f, 1f)); position(0) }

    // ── GL 스레드만 만지는 값 ──
    private var bufferW = 0
    private var bufferH = 0

    /** 센서 버퍼 → 바로 선 그림까지 전체 회전 (크기를 정한다). */
    private var totalRotation = 0
    private var uprightToBuffer = CameraGeometry.Affine.IDENTITY

    /** 0 = 장면을 안 보낸다. */
    @Volatile var frameEdge = 0
    @Volatile private var waiting = false

    /** [waiting] 을 건 때. 답이 사라져도 장면이 영영 멈추지 않게 [STUCK_MS] 지나면 푼다. */
    @Volatile private var waitingSince = 0L

    // 점검용 셈 (5초마다 기록 한 줄).
    private var packed = 0
    @Volatile private var done = 0
    private var countedAt = 0L

    private var packFbo = 0
    private var packTex = 0
    private var packSize = Pair(0, 0)
    private var packOut: ByteBuffer? = null

    private var dead = false

    /**
     * 첫 장면을 실제로 받아 그렸으면 true, 그리기가 [DRAW_FAILS] 번 연달아 실패하면 false (그 전엔 안 끝난다).
     * 여는 쪽이 false 를 보면 이 폰에선 폰 카메라를 안 쓴다 — 까만 화면 대신 플러그인으로 (2026-12-27 흉내 갤럭시에서 본 것).
     */
    val firstDraw = CompletableDeferred<Boolean>()
    private var drawFails = 0

    /**
     * GL 을 띄운다 (외부 텍스처·SurfaceTexture 까지). 실패하면 false.
     * 반드시 GL 스레드에서 — 부른 스레드(앱 메인)에서 만들면 판이 거기 붙어 GL 스레드가 못 쓰고(EGL_BAD_ACCESS) 화면이 까맣다.
     */
    fun start(): Boolean = sync(START_WAIT_SEC) {
        try {
            setUpEgl()
            oes = texture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES)
            surfaceTexture = SurfaceTexture(oes).apply {
                setOnFrameAvailableListener({ drawFrame() }, handler)
            }
            showProg = program(VERTEX, SHOW)
            packProg = program(PACK_VERTEX, PACK)
            true
        } catch (e: RuntimeException) {
            Log.w(TAG, "gl start", e)
            false
        }
    } ?: false

    /**
     * 카메라 버퍼 크기, 센서 → 바로 선 그림까지 전체 회전 [total](크기용), 셰이더가 표시 버퍼에 더 걸 회전 [remaining]·거울
     * (CameraGeometry.remaining). CameraX 가 알려 줄 때마다.
     */
    fun setSource(width: Int, height: Int, total: Int, remaining: Int, mirrored: Boolean) {
        handler.post {
            bufferW = width
            bufferH = height
            totalRotation = total
            uprightToBuffer = CameraGeometry.uprightToBuffer(remaining, mirrored)
            surfaceTexture?.setDefaultBufferSize(width, height)
        }
    }

    private fun uprightSize(): Pair<Int, Int> = CameraGeometry.uprightSize(bufferW, bufferH, totalRotation)

    /** Flutter 가 준 그릴 곳. null 이면 그리기를 멈춘다(앱이 뒤로 가서 Flutter 가 거둬 간다). 끝날 때까지 기다린다. */
    fun setWindow(surface: Surface?, width: Int, height: Int) = sync {
        if (window != EGL14.EGL_NO_SURFACE) {
            EGL14.eglMakeCurrent(display, idle, idle, context)
            EGL14.eglDestroySurface(display, window)
            window = EGL14.EGL_NO_SURFACE
        }
        if (surface != null && surface.isValid) {
            window = EGL14.eglCreateWindowSurface(display, config, surface, intArrayOf(EGL14.EGL_NONE), 0)
            if (window == EGL14.EGL_NO_SURFACE) Log.w(TAG, "window: ${EGL14.eglGetError()}")
            windowSize = Pair(width, height)
            if (hasImage) show()
        }
    }

    /** 앱이 앞 장면을 다 썼다. */
    fun frameDone() {
        done++
        waiting = false
    }

    private fun drawFrame() {
        if (dead) return
        val tex = surfaceTexture ?: return
        try {
            EGL14.eglMakeCurrent(display, idle, idle, context)
            tex.updateTexImage()
            tex.getTransformMatrix(st)
            lastTimeUs = tex.timestamp / 1000
            hasImage = true
            drawFails = 0
            firstDraw.complete(true)
            show()
            val edge = frameEdge
            val now = SystemClock.uptimeMillis()
            if (waiting && now - waitingSince > STUCK_MS) {
                Log.w(TAG, "frame reply lost — resuming")
                waiting = false
            }
            if (edge > 0 && !waiting) pack(edge)
            if (now - countedAt >= 5_000) {
                if (countedAt != 0L) Log.i(TAG, "frames edge=$edge packed=$packed done=$done waiting=$waiting")
                countedAt = now
            }
        } catch (e: RuntimeException) {
            // updateTexImage 는 카메라가 떨어지면 던진다 — 다음 장면을 기다린다. 처음부터 계속이면 이 폰의 그래픽 문제다.
            Log.w(TAG, "frame", e)
            if (++drawFails >= DRAW_FAILS) firstDraw.complete(false)
        }
        checkLost()
    }

    private fun show() {
        if (window == EGL14.EGL_NO_SURFACE) return
        if (!EGL14.eglMakeCurrent(display, window, window, context)) return
        val (w, h) = windowSize
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, 0)
        GLES20.glViewport(0, 0, w, h)
        draw(showProg, uprightToBuffer, swap = false)
        EGL14.eglSwapBuffers(display, window)
        EGL14.eglMakeCurrent(display, idle, idle, context)
    }

    /** 바로 선 그림을 [edge] 로 줄여 NV21 로 읽는다. */
    private fun pack(edge: Int) {
        val (uw, uh) = uprightSize()
        if (uw <= 0 || uh <= 0) return
        val (w, h) = CameraGeometry.frameSize(uw, uh, edge)
        val texW = w / 4
        val texH = h * 3 / 2
        if (packSize != Pair(texW, texH)) {
            deletePack()
            packTex = texture(GLES20.GL_TEXTURE_2D)
            GLES20.glTexImage2D(GLES20.GL_TEXTURE_2D, 0, GLES20.GL_RGBA, texW, texH, 0, GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, null)
            packFbo = framebuffer(packTex)
            packSize = Pair(texW, texH)
            packOut = ByteBuffer.allocateDirect(texW * texH * 4).order(ByteOrder.nativeOrder())
        }
        val out = packOut ?: return
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, packFbo)
        GLES20.glViewport(0, 0, texW, texH)
        GLES20.glUseProgram(packProg)
        GLES20.glUniform2f(GLES20.glGetUniformLocation(packProg, "uSize"), w.toFloat(), h.toFloat())
        draw(packProg, uprightToBuffer, swap = false)
        out.position(0)
        GLES20.glReadPixels(0, 0, texW, texH, GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, out)
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, 0)
        val bytes = ByteArray(w * h * 3 / 2)
        out.position(0)
        out.get(bytes)
        // 보내기 전에 건다 — 앱 답(frameDone)이 먼저 오면 뒤에 건 표시가 영영 안 풀려 장면이 멈춘다.
        waiting = true
        waitingSince = SystemClock.uptimeMillis()
        packed++
        if (!onFrame(w, h, lastTimeUs, bytes)) waiting = false
    }

    /**
     * 지금 장면을 원래 크기로: 바로 세워 [aspect] 로 가운데 자르고 [flip] 이면 좌우를 뒤집은 B·G·R·A, 아래 줄부터.
     * 아직 장면이 없거나 GL 이 죽었으면 null.
     */
    fun grab(aspect: Double, flip: Boolean): Triple<Int, Int, ByteBuffer>? = sync {
        if (!hasImage || dead) return@sync null
        val (uw, uh) = uprightSize()
        val (w, h, crop) = CameraGeometry.centerCrop(uw, uh, aspect)
        val tex = texture(GLES20.GL_TEXTURE_2D)
        GLES20.glTexImage2D(GLES20.GL_TEXTURE_2D, 0, GLES20.GL_RGBA, w, h, 0, GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, null)
        val fbo = framebuffer(tex)
        try {
            EGL14.eglMakeCurrent(display, idle, idle, context)
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, fbo)
            GLES20.glViewport(0, 0, w, h)
            draw(showProg, uprightToBuffer.after(CameraGeometry.cropToUpright(crop, flip)), swap = true)
            val out = ByteBuffer.allocateDirect(w * h * 4).order(ByteOrder.nativeOrder())
            GLES20.glReadPixels(0, 0, w, h, GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, out)
            out.position(0)
            Triple(w, h, out)
        } finally {
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, 0)
            GLES20.glDeleteFramebuffers(1, intArrayOf(fbo), 0)
            GLES20.glDeleteTextures(1, intArrayOf(tex), 0)
        }
    }

    private fun draw(prog: Int, map: CameraGeometry.Affine, swap: Boolean) {
        GLES20.glUseProgram(prog)
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
        GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, oes)
        GLES20.glUniform1i(GLES20.glGetUniformLocation(prog, "uTex"), 0)
        GLES20.glUniformMatrix4fv(GLES20.glGetUniformLocation(prog, "uST"), 1, false, st, 0)
        GLES20.glUniformMatrix3fv(GLES20.glGetUniformLocation(prog, "uA"), 1, false, map.toMat3(), 0)
        val swapAt = GLES20.glGetUniformLocation(prog, "uSwap")
        if (swapAt >= 0) GLES20.glUniform1f(swapAt, if (swap) 1f else 0f)
        val pos = GLES20.glGetAttribLocation(prog, "aPos")
        GLES20.glEnableVertexAttribArray(pos)
        quad.position(0)
        GLES20.glVertexAttribPointer(pos, 2, GLES20.GL_FLOAT, false, 0, quad)
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        GLES20.glDisableVertexAttribArray(pos)
    }

    /** 다 놓는다. 다시 못 쓴다. */
    fun release() {
        sync {
            dead = true
            surfaceTexture?.setOnFrameAvailableListener(null)
            surfaceTexture?.release()
            surfaceTexture = null
            if (display != EGL14.EGL_NO_DISPLAY) {
                EGL14.eglMakeCurrent(display, idle, idle, context)
                deletePack()
                if (oes != 0) GLES20.glDeleteTextures(1, intArrayOf(oes), 0)
                for (p in listOf(showProg, packProg)) if (p != 0) GLES20.glDeleteProgram(p)
                if (window != EGL14.EGL_NO_SURFACE) EGL14.eglDestroySurface(display, window)
                EGL14.eglMakeCurrent(display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
                if (idle != EGL14.EGL_NO_SURFACE) EGL14.eglDestroySurface(display, idle)
                EGL14.eglDestroyContext(display, context)
                EGL14.eglReleaseThread()
                EGL14.eglTerminate(display)
            }
            display = EGL14.EGL_NO_DISPLAY
            window = EGL14.EGL_NO_SURFACE
            Unit
        }
        thread.quitSafely()
    }

    private fun deletePack() {
        if (packFbo != 0) GLES20.glDeleteFramebuffers(1, intArrayOf(packFbo), 0)
        if (packTex != 0) GLES20.glDeleteTextures(1, intArrayOf(packTex), 0)
        packFbo = 0
        packTex = 0
        packSize = Pair(0, 0)
        packOut = null
    }

    private fun checkLost() {
        val e = EGL14.eglGetError()
        if (e == EGL14.EGL_CONTEXT_LOST && !dead) {
            dead = true
            onLost("gpu_lost")
        }
    }

    /** GL 스레드에서 돌리고 결과를 기다린다 ([waitSec] 넘으면 포기 — 카메라 화면이 멈춰 있지 않게). */
    private fun <T> sync(waitSec: Long = 2, job: () -> T): T? {
        if (Thread.currentThread() == thread) return job()
        var out: T? = null
        var error: Throwable? = null
        val done = CountDownLatch(1)
        if (!handler.post {
                try {
                    out = job()
                } catch (e: Throwable) {
                    error = e
                } finally {
                    done.countDown()
                }
            }
        ) {
            return null
        }
        if (!done.await(waitSec, TimeUnit.SECONDS)) return null
        error?.let { throw it }
        return out
    }

    private fun setUpEgl() {
        display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
        check(display != EGL14.EGL_NO_DISPLAY) { "no display" }
        val version = IntArray(2)
        check(EGL14.eglInitialize(display, version, 0, version, 1)) { "egl init ${EGL14.eglGetError()}" }
        val attrs = intArrayOf(
            EGL14.EGL_RED_SIZE, 8, EGL14.EGL_GREEN_SIZE, 8, EGL14.EGL_BLUE_SIZE, 8, EGL14.EGL_ALPHA_SIZE, 8,
            EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
            EGL14.EGL_SURFACE_TYPE, EGL14.EGL_WINDOW_BIT or EGL14.EGL_PBUFFER_BIT,
            EGL14.EGL_NONE,
        )
        val configs = arrayOfNulls<EGLConfig>(1)
        val count = IntArray(1)
        check(EGL14.eglChooseConfig(display, attrs, 0, configs, 0, 1, count, 0) && count[0] > 0) { "no egl config" }
        config = configs[0]
        context = EGL14.eglCreateContext(
            display, config, EGL14.EGL_NO_CONTEXT, intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE), 0,
        )
        check(context != EGL14.EGL_NO_CONTEXT) { "no egl context ${EGL14.eglGetError()}" }
        idle = EGL14.eglCreatePbufferSurface(display, config, intArrayOf(EGL14.EGL_WIDTH, 1, EGL14.EGL_HEIGHT, 1, EGL14.EGL_NONE), 0)
        check(EGL14.eglMakeCurrent(display, idle, idle, context)) { "egl current ${EGL14.eglGetError()}" }
    }

    private fun texture(target: Int): Int {
        val id = IntArray(1)
        GLES20.glGenTextures(1, id, 0)
        GLES20.glBindTexture(target, id[0])
        GLES20.glTexParameteri(target, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
        GLES20.glTexParameteri(target, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
        GLES20.glTexParameteri(target, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(target, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
        return id[0]
    }

    private fun framebuffer(tex: Int): Int {
        val id = IntArray(1)
        GLES20.glGenFramebuffers(1, id, 0)
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, id[0])
        GLES20.glFramebufferTexture2D(GLES20.GL_FRAMEBUFFER, GLES20.GL_COLOR_ATTACHMENT0, GLES20.GL_TEXTURE_2D, tex, 0)
        val status = GLES20.glCheckFramebufferStatus(GLES20.GL_FRAMEBUFFER)
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, 0)
        check(status == GLES20.GL_FRAMEBUFFER_COMPLETE) { "fbo $status" }
        return id[0]
    }

    private fun program(vertex: String, fragment: String): Int {
        fun shader(type: Int, src: String): Int {
            val s = GLES20.glCreateShader(type)
            GLES20.glShaderSource(s, src)
            GLES20.glCompileShader(s)
            val ok = IntArray(1)
            GLES20.glGetShaderiv(s, GLES20.GL_COMPILE_STATUS, ok, 0)
            check(ok[0] != 0) { "shader: ${GLES20.glGetShaderInfoLog(s)}" }
            return s
        }
        val p = GLES20.glCreateProgram()
        GLES20.glAttachShader(p, shader(GLES20.GL_VERTEX_SHADER, vertex))
        GLES20.glAttachShader(p, shader(GLES20.GL_FRAGMENT_SHADER, fragment))
        GLES20.glLinkProgram(p)
        val ok = IntArray(1)
        GLES20.glGetProgramiv(p, GLES20.GL_LINK_STATUS, ok, 0)
        check(ok[0] != 0) { "link: ${GLES20.glGetProgramInfoLog(p)}" }
        return p
    }

    private companion object {
        const val TAG = "bc.camera.gl"

        /** 띄울 때는 셰이더 굽기까지라 넉넉히 (흉내 폰은 느리다). */
        const val START_WAIT_SEC = 5L

        /** 처음부터 이만큼 연달아 못 그리면 그리기가 안 되는 폰으로 본다. */
        const val DRAW_FAILS = 3

        /** 앱이 장면 하나에 이보다 오래 답이 없으면 답을 잃은 것으로 본다. */
        const val STUCK_MS = 1_000L

        /** 바로 선 자리(0~1) → [uA] 로 표시 버퍼 자리 → [uST](SurfaceTexture 변환)로 텍스처 자리. 짝맞춤이라 꼭짓점에서 해도 같다. */
        const val VERTEX = """
attribute vec2 aPos;
uniform mat4 uST;
uniform mat3 uA;
varying vec2 vTex;
void main() {
  vec2 up = aPos * 0.5 + 0.5;
  vec2 b = (uA * vec3(up, 1.0)).xy;
  vTex = (uST * vec4(b, 0.0, 1.0)).xy;
  gl_Position = vec4(aPos, 0.0, 1.0);
}
"""

        /** 화면·찍기. 찍기는 B·G·R·A 로 읽으려고 바꿔 담는다 (BMP 화소 차례). */
        const val SHOW = """
#extension GL_OES_EGL_image_external : require
precision mediump float;
uniform samplerExternalOES uTex;
uniform float uSwap;
varying vec2 vTex;
void main() {
  vec3 c = texture2D(uTex, vTex).rgb;
  gl_FragColor = uSwap > 0.5 ? vec4(c.b, c.g, c.r, 1.0) : vec4(c, 1.0);
}
"""

        const val PACK_VERTEX = """
attribute vec2 aPos;
void main() { gl_Position = vec4(aPos, 0.0, 1.0); }
"""

        /**
         * 줄인 NV21. 받는 칸 한 줄 = 바이트 W 개 = 칸 W/4 개. 위 H 줄은 밝기(한 칸에 네 점), 아래 H/2 줄은 V·U 두 쌍.
         * 읽으면 아래 줄(gl y=0)부터 오므로 gl y 를 '위에서 몇째 줄'로 쓴다. 색은 BT.601 전범위 (앱 CameraFrame 과 같은 식).
         */
        const val PACK = """
#extension GL_OES_EGL_image_external : require
precision highp float;
uniform samplerExternalOES uTex;
uniform mat4 uST;
uniform mat3 uA;
uniform vec2 uSize;
vec3 at(vec2 up) {
  vec2 b = (uA * vec3(up, 1.0)).xy;
  return texture2D(uTex, (uST * vec4(b, 0.0, 1.0)).xy).rgb;
}
// 받는 그림의 점 (x, 위에서 y) 둘레를 네 번 떠서 고르게 (줄일 때 자글거리지 않게).
vec3 area(float x, float y, float spread) {
  vec2 c = vec2(x / uSize.x, 1.0 - y / uSize.y);
  vec2 d = spread / uSize;
  return 0.25 * (at(c + vec2(-d.x, -d.y)) + at(c + vec2(d.x, -d.y)) + at(c + vec2(-d.x, d.y)) + at(c + d));
}
float luma(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }
float cb(vec3 c) { return dot(c, vec3(-0.168736, -0.331264, 0.5)) + 0.5; }
float cr(vec3 c) { return dot(c, vec3(0.5, -0.418688, -0.081312)) + 0.5; }
void main() {
  float col = floor(gl_FragCoord.x);
  float row = floor(gl_FragCoord.y);
  float x0 = col * 4.0;
  if (row < uSize.y) {
    float y = row + 0.5;
    gl_FragColor = vec4(
      luma(area(x0 + 0.5, y, 0.25)), luma(area(x0 + 1.5, y, 0.25)),
      luma(area(x0 + 2.5, y, 0.25)), luma(area(x0 + 3.5, y, 0.25)));
  } else {
    float y = (row - uSize.y) * 2.0 + 1.0;
    vec3 a = area(x0 + 1.0, y, 0.5);
    vec3 b = area(x0 + 3.0, y, 0.5);
    gl_FragColor = vec4(cr(a), cb(a), cr(b), cb(b));
  }
}
"""
    }
}
