package com.beautychange.engine

import android.graphics.BitmapFactory
import com.beautychange.engine.gen.SubjectHostApi
import com.beautychange.engine.gen.SubjectMaskMsg
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.segmentation.subject.SubjectSegmentation
import com.google.mlkit.vision.segmentation.subject.SubjectSegmenterOptions
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * 사진에서 눈에 띄는 것 통째로 찾기 (ML Kit subject segmentation, 시험판).
 *
 * 모델은 Play 서비스가 앱을 깔 때 받아 둔다(매니페스트 DEPENDENCIES). 아직 안 받았거나 Play 서비스가 없는 폰,
 * 시간 초과는 모두 null — 앱은 사람 지도로 대신한다.
 */
internal class SubjectHost : SubjectHostApi {
    override suspend fun find(path: String): SubjectMaskMsg? = withContext(Dispatchers.IO) {
        try {
            val bitmap = BitmapFactory.decodeFile(path) ?: return@withContext null
            val options = SubjectSegmenterOptions.Builder().enableForegroundConfidenceMask().build()
            SubjectSegmentation.getClient(options).use { client ->
                val task = client.process(InputImage.fromBitmap(bitmap, 0))
                val mask = Tasks.await(task, TIMEOUT_SEC, TimeUnit.SECONDS).foregroundConfidenceMask
                    ?: return@withContext null
                mask.rewind()
                val n = bitmap.width * bitmap.height
                if (mask.remaining() < n) return@withContext null
                val out = ByteArray(n) { (mask.get() * 255f + 0.5f).toInt().coerceIn(0, 255).toByte() }
                SubjectMaskMsg(bitmap.width.toLong(), bitmap.height.toLong(), out)
            }
        } catch (e: Exception) {
            null
        }
    }

    private companion object {
        const val TIMEOUT_SEC = 8L
    }
}
