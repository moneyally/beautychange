package com.beautychange.engine

import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * 폰 카메라(ADR 0072)의 자리 계산. 안드로이드 없이 시험한다 (`CameraGeometryTest`).
 *
 * 좌표는 전부 GL 식: 0~1, **왼쪽 아래**가 (0, 0).
 * - 표시 버퍼 좌표: SurfaceTexture 변환을 거친 뒤의 그림 (TextureView 가 그냥 그리면 보이는 그림).
 * - 바로 선 좌표: 화면에 보일 그림 (CameraX 문서: 표시 버퍼를 시계 방향으로 [rotation] 돌린 뒤 [mirror] 면 좌우를 뒤집은 것).
 */
internal object CameraGeometry {
    /** 2×3 짝맞춤 (x = a·u + b·v + c, y = d·u + e·v + f). GLSL mat3(열 우선)으로 넘길 땐 [toMat3]. */
    data class Affine(val a: Float, val b: Float, val c: Float, val d: Float, val e: Float, val f: Float) {
        fun map(u: Float, v: Float): Pair<Float, Float> = Pair(a * u + b * v + c, d * u + e * v + f)

        /** this ∘ other: 먼저 [other], 다음 this. */
        fun after(other: Affine): Affine = Affine(
            a * other.a + b * other.d, a * other.b + b * other.e, a * other.c + b * other.f + c,
            d * other.a + e * other.d, d * other.b + e * other.e, d * other.c + e * other.f + f,
        )

        /** GLSL `mat3` (열 우선): 셋째 열이 옮김. `(m * vec3(u, v, 1)).xy`. */
        fun toMat3(): FloatArray = floatArrayOf(a, d, 0f, b, e, 0f, c, f, 1f)

        companion object {
            val IDENTITY = Affine(1f, 0f, 0f, 0f, 1f, 0f)
        }
    }

    /**
     * 바로 선 좌표 → 표시 버퍼 좌표. 표시 버퍼를 시계 방향 [rotation] 만큼 돌리고 [mirror] 면 뒤집어야 바로 서는 그림일 때.
     * 거울은 돌린 뒤에 건다 (CameraX `isMirroring` 문서) → 거꾸로 갈 땐 먼저 풀고 돌린다.
     */
    fun uprightToBuffer(rotation: Int, mirror: Boolean): Affine {
        // 먼저 거울 풀기: u' = 1 − u.
        val unmirror = if (mirror) Affine(-1f, 0f, 1f, 0f, 1f, 0f) else Affine.IDENTITY
        // 시계 방향으로 r 돌린 그림의 (u, v) 는 원래 그림의 어디였나.
        val unrotate = when (normalize(rotation)) {
            90 -> Affine(0f, -1f, 1f, 1f, 0f, 0f) // (1 − v, u)
            180 -> Affine(-1f, 0f, 1f, 0f, -1f, 1f) // (1 − u, 1 − v)
            270 -> Affine(0f, 1f, 0f, -1f, 0f, 1f) // (v, 1 − u)
            else -> Affine.IDENTITY
        }
        return unrotate.after(unmirror)
    }

    /** 바로 선 그림의 [crop] 자리(0~1, 왼쪽 아래 원점)를 0~1 전체로 펼친다. [flip] 이면 그 안에서 좌우를 뒤집는다. */
    fun cropToUpright(crop: Rect01, flip: Boolean): Affine {
        val w = crop.right - crop.left
        val h = crop.top - crop.bottom
        return if (flip) Affine(-w, 0f, crop.right, 0f, h, crop.bottom)
        else Affine(w, 0f, crop.left, 0f, h, crop.bottom)
    }

    data class Rect01(val left: Float, val bottom: Float, val right: Float, val top: Float)

    /** 바로 선 [width]×[height] 그림에서 가로÷세로 [aspect] 로 가운데를 자른 크기와 자리. 짝수로 맞춘다. */
    fun centerCrop(width: Int, height: Int, aspect: Double): Triple<Int, Int, Rect01> {
        if (aspect <= 0.0 || width <= 0 || height <= 0) return Triple(width, height, Rect01(0f, 0f, 1f, 1f))
        val have = width.toDouble() / height
        var w = width
        var h = height
        if (abs(have - aspect) > 1e-3) {
            if (have > aspect) w = (height * aspect).roundToInt() else h = (width / aspect).roundToInt()
        }
        w = (w and 1.inv()).coerceAtLeast(2)
        h = (h and 1.inv()).coerceAtLeast(2)
        val l = (width - w) / 2f / width
        val b = (height - h) / 2f / height
        return Triple(w, h, Rect01(l, b, l + w.toFloat() / width, b + h.toFloat() / height))
    }

    /** 바로 선 크기: 센서 버퍼를 [rotation] 만큼 돌리면 가로·세로가 바뀌나. */
    fun uprightSize(bufferWidth: Int, bufferHeight: Int, rotation: Int): Pair<Int, Int> =
        if (normalize(rotation) % 180 == 90) Pair(bufferHeight, bufferWidth) else Pair(bufferWidth, bufferHeight)

    /**
     * 앱에 넘길 줄인 장면 크기: 긴 변을 [longEdge] 이하로, 가로 8 의 배수·세로 짝수 (NV21 을 그래픽 칩에서 네 점씩 담는다).
     * 원래보다 키우지 않는다.
     */
    fun frameSize(width: Int, height: Int, longEdge: Int): Pair<Int, Int> {
        val long = maxOf(width, height)
        val k = if (longEdge <= 0 || long <= longEdge) 1.0 else longEdge.toDouble() / long
        val w = ((width * k).toInt() and 7.inv()).coerceAtLeast(8)
        val h = ((height * k).toInt() and 1.inv()).coerceAtLeast(2)
        return Pair(w, h)
    }

    /**
     * 표시 버퍼를 바로 세우는 데 남은 회전·거울 (CameraX `SurfaceRequest.TransformationInfo` 문서 그대로).
     * - 카메라 변환이 들어 있으면(SurfaceTexture 가 카메라에 바로 붙음) 화면 회전만 남는다. 전면 거울은 카메라가 이미 했다.
     * - 아니면(CameraX 가 GL 로 옮겨 그림) [rotationDegrees] 를 돌리고 [isMirroring] 이면 뒤집는다.
     */
    fun remaining(
        hasCameraTransform: Boolean,
        rotationDegrees: Int,
        isMirroring: Boolean,
        displayRotationDegrees: Int,
    ): Pair<Int, Boolean> =
        if (hasCameraTransform) Pair(normalize(displayRotationDegrees), false)
        else Pair(normalize(rotationDegrees), isMirroring)

    /** 가로÷세로 → 4:3 장면이면 true (3:4·1:1·4:5), 16:9 장면이면 false (9:16 처럼 더 길쭉한 비율). */
    fun wantsFourThree(aspect: Double): Boolean = aspect <= 0.0 || aspect >= 0.66

    fun normalize(degrees: Int): Int = ((degrees % 360) + 360) % 360

    /**
     * BMP 머리 (BITMAPFILEHEADER + BITMAPINFOHEADER, 32비트 BI_RGB, 아래 줄부터). GL 이 아래 줄부터 읽어 주므로 그대로 이어 쓴다.
     * 화소는 B·G·R·A (A = 255).
     */
    fun bmpHeader(width: Int, height: Int): ByteArray {
        val pixels = width * height * 4
        val out = ByteArray(54)
        fun put16(at: Int, v: Int) { out[at] = v.toByte(); out[at + 1] = (v shr 8).toByte() }
        fun put32(at: Int, v: Int) { put16(at, v and 0xffff); put16(at + 2, (v ushr 16) and 0xffff) }
        out[0] = 'B'.code.toByte()
        out[1] = 'M'.code.toByte()
        put32(2, 54 + pixels)
        put32(10, 54)
        put32(14, 40)
        put32(18, width)
        put32(22, height)
        put16(26, 1)
        put16(28, 32)
        put32(30, 0)
        put32(34, pixels)
        put32(38, 2835)
        put32(42, 2835)
        return out
    }
}
