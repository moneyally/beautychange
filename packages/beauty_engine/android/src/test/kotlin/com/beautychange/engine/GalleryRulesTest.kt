package com.beautychange.engine

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Test

class GalleryRulesTest {
    @Test fun 안드로이드_10은_전부_돌아오니_여기서_잘라_읽는다() {
        assertEquals(60 until 120, GalleryRules.page(sdk = 29, rows = 5000, offset = 60, limit = 60))
        assertEquals(0 until 1, GalleryRules.page(sdk = 29, rows = 5000, offset = 0, limit = 1))
    }

    @Test fun 안드로이드_10_마지막_쪽은_남은_만큼이고_그_뒤는_비었다() {
        assertEquals(20, GalleryRules.page(sdk = 29, rows = 80, offset = 60, limit = 60).count())
        assertEquals(0, GalleryRules.page(sdk = 29, rows = 60, offset = 60, limit = 60).count())
    }

    @Test fun 안드로이드_11부터는_이미_잘려_와서_처음부터_읽는다() {
        assertEquals(0 until 60, GalleryRules.page(sdk = 30, rows = 60, offset = 120, limit = 60))
        assertEquals(0 until 7, GalleryRules.page(sdk = 37, rows = 7, offset = 120, limit = 60))
    }

    @Test fun 사진을_고치면_썸네일_이름이_바뀐다() {
        val before = GalleryRules.thumbName("content://media/1", 320, 100)
        assertEquals(before, GalleryRules.thumbName("content://media/1", 320, 100))
        assertNotEquals(before, GalleryRules.thumbName("content://media/1", 320, 101))
        assertNotEquals(before, GalleryRules.thumbName("content://media/1", 128, 100))
    }
}
