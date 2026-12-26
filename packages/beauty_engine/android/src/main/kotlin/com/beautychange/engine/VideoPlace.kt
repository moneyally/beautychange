package com.beautychange.engine

import androidx.annotation.OptIn
import androidx.media3.common.Metadata
import androidx.media3.common.util.UnstableApi
import androidx.media3.container.MdtaMetadataEntry
import androidx.media3.container.Mp4LocationData
import androidx.media3.container.XmpData

/**
 * 구운 영상에 찍은 곳을 남기지 않는다 (개인정보 처리방침 제1조 4항). Media3 는 원본 영상의 정보를 새 파일로 그대로 옮긴다
 * (SampleExporter → MuxerWrapper.addMetadataEntry). 찍은 곳이 드는 자리: 안드로이드 `©xyz`, 아이폰
 * `com.apple.quicktime.location.*`, XMP.
 */
@OptIn(UnstableApi::class)
internal fun dropPlace(entries: MutableSet<Metadata.Entry>) {
    entries.removeAll {
        it is Mp4LocationData || it is XmpData ||
            (it is MdtaMetadataEntry && it.key.contains("location", ignoreCase = true))
    }
}
