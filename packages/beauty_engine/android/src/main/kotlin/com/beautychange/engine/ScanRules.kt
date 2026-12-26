package com.beautychange.engine

import android.media.MediaCodecInfo.CodecProfileLevel
import android.media.MediaFormat

/** 영상 훑기의 순수 규칙 (JVM 에서 시험한다). */
internal object ScanRules {
    /**
     * 돌비 비전 해독기가 없는 폰에서 대신 풀 종류. 바탕 그림이 보통 HEVC·H.264 인 것만이고, 없으면 null.
     *
     * 아이폰 HDR 영상(프로필 8)은 MediaExtractor 가 video/dolby-vision 으로 알려 준다 (AOSP MPEG4Extractor 의 dvvC).
     * 고르는 규칙은 Media3 MediaCodecUtil.getAlternativeCodecMimeType 과 같다.
     */
    fun baseOf(mime: String, profile: Int?): String? = when {
        mime != MediaFormat.MIMETYPE_VIDEO_DOLBY_VISION -> null
        profile == CodecProfileLevel.DolbyVisionProfileDvheSt ||
            profile == CodecProfileLevel.DolbyVisionProfileDvheDtr -> MediaFormat.MIMETYPE_VIDEO_HEVC
        profile == CodecProfileLevel.DolbyVisionProfileDvavSe -> MediaFormat.MIMETYPE_VIDEO_AVC
        else -> null
    }
}
