package com.beautychange.engine

import android.content.ContentValues
import android.content.Context
import android.graphics.Bitmap
import android.os.Environment
import android.provider.MediaStore
import com.beautychange.engine.gen.FlutterError
import com.beautychange.engine.gen.MediaHostApi
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.RandomAccessFile
import java.nio.channels.FileChannel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * 사진·동영상 보관함 저장 (확장자로 가른다). minSdk 29 라서 MediaStore(RELATIVE_PATH, IS_PENDING)만 쓰고
 * WRITE_EXTERNAL_STORAGE 권한은 선언하지 않는다 (ssot/permissions.yaml never 목록).
 *
 * IS_PENDING 으로 넣고 다 쓴 뒤 0 으로 바꿔서, 쓰는 도중의 파일이 갤러리에 보이지 않게 한다.
 * 실패하면 만든 항목을 지운다.
 */
internal class MediaHost(private val context: Context) : MediaHostApi {
    override suspend fun saveToLibrary(path: String, album: String): String =
        withContext(Dispatchers.IO) {
            val file = File(path)
            if (!file.isFile) throw FlutterError("decode", "file not found", null)
            val resolver = context.contentResolver
            val mime = mimeOf(file)
            val video = mime.startsWith("video/")
            // 동영상은 Movies, 사진은 Pictures 아래에만 넣을 수 있다 (MediaStore 규칙).
            val collection = if (video) {
                MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            } else {
                MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            }
            val folder = if (video) Environment.DIRECTORY_MOVIES else Environment.DIRECTORY_PICTURES
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, file.name)
                put(MediaStore.MediaColumns.MIME_TYPE, mime)
                put(MediaStore.MediaColumns.RELATIVE_PATH, "$folder/${safeAlbum(album)}")
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val uri = resolver.insert(collection, values)
                ?: throw FlutterError("unknown", "MediaStore insert failed", null)
            try {
                val out = resolver.openOutputStream(uri)
                    ?: throw IOException("openOutputStream returned null")
                out.use { o -> file.inputStream().use { it.copyTo(o) } }
                resolver.update(
                    uri,
                    ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) },
                    null,
                    null,
                )
                uri.toString()
            } catch (e: IOException) {
                resolver.delete(uri, null, null)
                throw FlutterError("unknown", e.message, null)
            }
        }

    /**
     * RGBA 원시 파일 → JPEG. 파일을 메모리에 그대로 비춰(map) 자바 힙에 96MB 를 올리지 않고 비트맵(네이티브 메모리)으로 옮긴다.
     * Bitmap.compress 는 SIMD 압축기라 Dart 로 굽는 것보다 몇 배 빠르다 (= 덜 뜨겁다, ADR 0073).
     * Flutter 의 원시 픽셀은 premultiplied RGBA, ARGB_8888 비트맵의 메모리 순서도 premultiplied RGBA 라 그대로 옮긴다.
     */
    override suspend fun encodeJpeg(
        rawPath: String,
        width: Long,
        height: Long,
        quality: Long,
        outPath: String,
    ) = withContext(Dispatchers.IO) {
        val need = JpegRules.rawBytes(width, height)
            ?: throw FlutterError("decode", "bad size", null)
        val raw = File(rawPath)
        if (raw.length() < need) throw FlutterError("decode", "raw too short", null)
        val out = File(outPath)
        try {
            RandomAccessFile(raw, "r").use { file ->
                val pixels = file.channel.map(FileChannel.MapMode.READ_ONLY, 0, need)
                val bitmap = Bitmap.createBitmap(width.toInt(), height.toInt(), Bitmap.Config.ARGB_8888)
                try {
                    bitmap.copyPixelsFromBuffer(pixels)
                    FileOutputStream(out).use { o ->
                        if (!bitmap.compress(Bitmap.CompressFormat.JPEG, JpegRules.quality(quality), o)) {
                            throw IOException("compress failed")
                        }
                    }
                } finally {
                    bitmap.recycle()
                }
            }
        } catch (e: FlutterError) {
            out.delete()
            throw e
        } catch (e: Throwable) {
            // OutOfMemoryError 까지 받아 앱이 Dart 로 다시 굽게 한다.
            out.delete()
            throw FlutterError("unknown", e.message ?: e.javaClass.simpleName, null)
        }
    }

    private fun mimeOf(file: File): String = when (file.extension.lowercase()) {
        "png" -> "image/png"
        "heic", "heif" -> "image/heic"
        "mp4" -> "video/mp4"
        "mov" -> "video/quicktime"
        else -> "image/jpeg"
    }

    /** 폴더 이름에 쓸 수 없는 문자를 뺀다. 비면 앱 기본 폴더. */
    private fun safeAlbum(album: String): String =
        album.replace(Regex("[\\\\/:*?\"<>|]"), "").trim().ifEmpty { "Beautychange" }
}

/** JPEG 굽기 값 검사 (단위 시험용으로 따로). */
internal object JpegRules {
    /** 한 변 상한 — Bitmap 이 받는 크기 안, 2400만 화소보다 넉넉히. */
    const val MAX_SIDE = 16384L

    /** 원시 파일에 있어야 하는 바이트 수. 크기가 이상하면 null. */
    fun rawBytes(width: Long, height: Long): Long? =
        if (width in 1..MAX_SIDE && height in 1..MAX_SIDE) width * height * 4 else null

    fun quality(q: Long): Int = q.coerceIn(1, 100).toInt()
}
