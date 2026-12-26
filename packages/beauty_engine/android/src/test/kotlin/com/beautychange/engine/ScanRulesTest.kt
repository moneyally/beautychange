package com.beautychange.engine

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ScanRulesTest {
    private val dolby = "video/dolby-vision"

    @Test fun 아이폰_HDR_영상은_해독기가_없으면_HEVC로_푼다() {
        assertEquals("video/hevc", ScanRules.baseOf(dolby, 0x100)) // 프로필 8 (DvheSt)
        assertEquals("video/hevc", ScanRules.baseOf(dolby, 0x10)) // 프로필 4 (DvheDtr)
        assertEquals("video/avc", ScanRules.baseOf(dolby, 0x200)) // 프로필 9 (DvavSe)
    }

    @Test fun 바탕_그림이_보통_영상이_아니거나_돌비_비전이_아니면_안_바꾼다() {
        assertNull(ScanRules.baseOf(dolby, 0x20)) // 프로필 5 (DvheStn)
        assertNull(ScanRules.baseOf(dolby, null))
        assertNull(ScanRules.baseOf("video/hevc", 0x100))
    }
}
