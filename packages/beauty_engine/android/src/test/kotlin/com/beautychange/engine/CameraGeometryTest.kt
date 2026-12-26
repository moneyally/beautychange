package com.beautychange.engine

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class CameraGeometryTest {
    private fun near(want: Pair<Float, Float>, got: Pair<Float, Float>) {
        assertEquals(want.first, got.first, 1e-5f)
        assertEquals(want.second, got.second, 1e-5f)
    }

    @Test fun 돌리지_않으면_바로_선_자리가_버퍼_자리다() {
        val m = CameraGeometry.uprightToBuffer(0, false)
        near(0.2f to 0.7f, m.map(0.2f, 0.7f))
    }

    @Test fun 시계_방향_90도면_바로_선_왼쪽_위는_버퍼의_왼쪽_아래다() {
        // 그림을 시계 방향으로 돌리면 왼쪽 아래 모서리가 왼쪽 위로 온다.
        val m = CameraGeometry.uprightToBuffer(90, false)
        near(0f to 0f, m.map(0f, 1f))
        near(1f to 1f, m.map(1f, 0f))
        // 바로 선 오른쪽 위 = 버퍼 왼쪽 위.
        near(0f to 1f, m.map(1f, 1f))
    }

    @Test fun 시계_방향_270도면_90도의_반대다() {
        val a = CameraGeometry.uprightToBuffer(90, false)
        val b = CameraGeometry.uprightToBuffer(270, false)
        // 반대로 돌린 두 그림은 가운데를 두고 점대칭.
        val (ax, ay) = a.map(0.1f, 0.3f)
        val (bx, by) = b.map(0.9f, 0.7f)
        assertEquals(ax, bx, 1e-5f)
        assertEquals(ay, by, 1e-5f)
        near(1f to 1f, b.map(0f, 1f))
    }

    @Test fun 거울은_돌린_뒤에_건다() {
        // 버퍼를 시계 90 → 그림 U, 그 뒤 좌우 뒤집기. U 의 오른쪽 위는 버퍼 왼쪽 위였다 → 뒤집은 그림의 왼쪽 위.
        val m = CameraGeometry.uprightToBuffer(90, true)
        near(0f to 1f, m.map(0f, 1f))
    }

    @Test fun 네_회전_모두_모서리를_서로_다른_모서리로_보낸다() {
        val corners = listOf(0f to 0f, 1f to 0f, 0f to 1f, 1f to 1f)
        for (r in listOf(0, 90, 180, 270, -90, 450)) {
            for (mirror in listOf(false, true)) {
                val m = CameraGeometry.uprightToBuffer(r, mirror)
                val got = corners.map { (u, v) -> m.map(u, v).let { (x, y) -> Math.round(x) to Math.round(y) } }.toSet()
                assertEquals("r=$r mirror=$mirror", 4, got.size)
            }
        }
    }

    @Test fun 이어붙이기는_오른쪽_것을_먼저_한다() {
        val shift = CameraGeometry.Affine(1f, 0f, 0.5f, 0f, 1f, 0f)
        val half = CameraGeometry.Affine(0.5f, 0f, 0f, 0f, 0.5f, 0f)
        // 먼저 반으로 줄이고 나서 옮긴다.
        near(0.75f to 0.5f, shift.after(half).map(0.5f, 1f))
    }

    @Test fun 셰이더_행렬은_열_우선이다() {
        val m = CameraGeometry.Affine(1f, 2f, 3f, 4f, 5f, 6f)
        val g = m.toMat3()
        // GLSL: (mat3 * vec3(u, v, 1)).x = g[0]·u + g[3]·v + g[6].
        val (u, v) = 0.3f to 0.8f
        assertEquals(m.map(u, v).first, g[0] * u + g[3] * v + g[6], 1e-5f)
        assertEquals(m.map(u, v).second, g[1] * u + g[4] * v + g[7], 1e-5f)
    }

    @Test fun 같은_비율이면_자르지_않는다() {
        val (w, h, crop) = CameraGeometry.centerCrop(1080, 1440, 3.0 / 4)
        assertEquals(1080, w)
        assertEquals(1440, h)
        assertEquals(CameraGeometry.Rect01(0f, 0f, 1f, 1f), crop)
    }

    @Test fun 정사각형은_가운데를_자른다() {
        val (w, h, crop) = CameraGeometry.centerCrop(1080, 1440, 1.0)
        assertEquals(1080, w)
        assertEquals(1080, h)
        assertEquals(0.125f, crop.bottom, 1e-5f)
        assertEquals(0.875f, crop.top, 1e-5f)
    }

    @Test fun 길쭉한_비율은_옆을_자른다() {
        val (w, h, crop) = CameraGeometry.centerCrop(1080, 1440, 9.0 / 16)
        assertEquals(810, w)
        assertEquals(1440, h)
        assertEquals(135f / 1080, crop.left, 1e-5f)
    }

    @Test fun 자른_자리를_펼치고_뒤집는다() {
        val crop = CameraGeometry.Rect01(0.25f, 0f, 0.75f, 1f)
        near(0.25f to 0f, CameraGeometry.cropToUpright(crop, false).map(0f, 0f))
        near(0.75f to 0f, CameraGeometry.cropToUpright(crop, true).map(0f, 0f))
        near(0.25f to 1f, CameraGeometry.cropToUpright(crop, true).map(1f, 1f))
    }

    @Test fun 줄인_장면은_가로_8의_배수_세로_짝수이고_키우지_않는다() {
        assertEquals(480 to 640, CameraGeometry.frameSize(1080, 1440, 640))
        assertEquals(360 to 640, CameraGeometry.frameSize(1080, 1920, 640))
        val (w, h) = CameraGeometry.frameSize(1001, 1337, 640)
        assertEquals(0, w % 8)
        assertEquals(0, h % 2)
        assertTrue(maxOf(w, h) <= 640)
        assertEquals(96 to 128, CameraGeometry.frameSize(100, 128, 640))
    }

    @Test fun 바로_선_크기는_90도면_가로세로를_바꾼다() {
        assertEquals(1080 to 1440, CameraGeometry.uprightSize(1440, 1080, 90))
        assertEquals(1080 to 1440, CameraGeometry.uprightSize(1440, 1080, 270))
        assertEquals(1440 to 1080, CameraGeometry.uprightSize(1440, 1080, 180))
    }

    @Test fun 카메라_변환이_들어_있으면_화면_회전만_남는다() {
        // CameraX TransformationInfo 문서: hasCameraTransform 이면 Surface 변환만, 아니면 getRotationDegrees + isMirroring.
        assertEquals(0 to false, CameraGeometry.remaining(true, 270, true, 0))
        assertEquals(90 to false, CameraGeometry.remaining(true, 90, false, 90))
        assertEquals(270 to true, CameraGeometry.remaining(false, 270, true, 0))
        assertEquals(90 to false, CameraGeometry.remaining(false, 90, false, 0))
    }

    @Test fun 길쭉한_비율만_16대9_장면으로_연다() {
        assertTrue(CameraGeometry.wantsFourThree(3.0 / 4))
        assertTrue(CameraGeometry.wantsFourThree(1.0))
        assertTrue(CameraGeometry.wantsFourThree(4.0 / 5))
        assertFalse(CameraGeometry.wantsFourThree(9.0 / 16))
    }

    @Test fun BMP_머리는_32비트_아래줄부터() {
        val h = CameraGeometry.bmpHeader(3, 2)
        fun int(at: Int) = (h[at].toInt() and 0xff) or ((h[at + 1].toInt() and 0xff) shl 8) or
            ((h[at + 2].toInt() and 0xff) shl 16) or ((h[at + 3].toInt() and 0xff) shl 24)
        assertEquals('B'.code.toByte(), h[0])
        assertEquals('M'.code.toByte(), h[1])
        assertEquals(54 + 3 * 2 * 4, int(2))
        assertEquals(54, int(10))
        assertEquals(3, int(18))
        // 양수 높이 = 아래 줄부터 (GL 이 읽어 주는 차례).
        assertEquals(2, int(22))
        assertEquals(32, (h[28].toInt() and 0xff))
        assertEquals(0, int(30))
    }
}
