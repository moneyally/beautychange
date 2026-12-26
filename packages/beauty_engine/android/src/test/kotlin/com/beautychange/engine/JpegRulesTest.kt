package com.beautychange.engine

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class JpegRulesTest {
    @Test
    fun `2400만 화소 원시 파일은 한 픽셀 4바이트`() {
        assertEquals(5712L * 4284 * 4, JpegRules.rawBytes(5712, 4284))
    }

    @Test
    fun `0 이나 너무 큰 크기는 굽지 않는다`() {
        assertNull(JpegRules.rawBytes(0, 100))
        assertNull(JpegRules.rawBytes(100, -1))
        assertNull(JpegRules.rawBytes(20000, 100))
    }

    @Test
    fun `화질은 1에서 100 사이로 자른다`() {
        assertEquals(1, JpegRules.quality(0))
        assertEquals(92, JpegRules.quality(92))
        assertEquals(100, JpegRules.quality(400))
    }
}
