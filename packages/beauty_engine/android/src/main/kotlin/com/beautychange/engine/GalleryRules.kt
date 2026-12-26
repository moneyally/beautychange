package com.beautychange.engine

import java.security.MessageDigest

/** 사진 보관함 읽기의 순수 규칙. 안드로이드 API 를 부르지 않아 JVM 에서 시험한다. */
internal object GalleryRules {
    /**
     * 돌아온 [rows] 줄 가운데 읽을 자리.
     *
     * Android 10 의 MediaProvider 는 QUERY_ARG_LIMIT·OFFSET 을 읽지 않고 전부 돌려준다 (AOSP android10-release
     * MediaProvider.queryInternal). 11 부터는 잘라서 준다 (android11-release DatabaseUtils.resolveQueryArgs).
     */
    fun page(sdk: Int, rows: Int, offset: Int, limit: Int): IntRange {
        val from = if (sdk < 30) offset else 0
        return from until minOf(rows.toLong(), from.toLong() + limit).toInt()
    }

    /** 썸네일 파일 이름. 사진 앱에서 고치면 id 는 그대로고 고친 시각만 바뀐다. */
    fun thumbName(id: String, px: Int, modified: Long): String = "${hash("$id#$px#$modified")}.jpg"

    fun hash(s: String): String =
        MessageDigest.getInstance("SHA-1").digest(s.toByteArray()).joinToString("") { "%02x".format(it) }
}
