package com.beautychange.engine

import androidx.media3.common.Metadata
import androidx.media3.container.MdtaMetadataEntry
import androidx.media3.container.Mp4LocationData
import androidx.media3.container.Mp4OrientationData
import androidx.media3.container.XmpData
import org.junit.Assert.assertEquals
import org.junit.Test

/** 구운 영상에 찍은 곳이 따라가지 않는다. 파일로 견주는 것은 tool/device/video_probe/check.py. */
class VideoPlaceTest {
    private fun text(key: String) =
        MdtaMetadataEntry(key, "x".toByteArray(), MdtaMetadataEntry.TYPE_INDICATOR_STRING)

    @Test fun 찍은_곳이_드는_것만_빼고_나머지는_둔다() {
        val turn = Mp4OrientationData(90)
        val made = text("com.apple.quicktime.make")
        val entries = mutableSetOf<Metadata.Entry>(
            Mp4LocationData(37.5f, 126.9f),
            text("com.apple.quicktime.location.ISO6709"),
            XmpData(byteArrayOf(1)),
            turn,
            made,
        )
        dropPlace(entries)
        assertEquals(setOf<Metadata.Entry>(turn, made), entries)
    }
}
