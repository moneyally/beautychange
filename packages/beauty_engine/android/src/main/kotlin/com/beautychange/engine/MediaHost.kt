package com.beautychange.engine

import android.content.ContentValues
import android.content.Context
import android.os.Environment
import android.provider.MediaStore
import com.beautychange.engine.gen.FlutterError
import com.beautychange.engine.gen.MediaHostApi
import java.io.File
import java.io.IOException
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
