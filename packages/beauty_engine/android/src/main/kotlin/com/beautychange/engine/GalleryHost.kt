package com.beautychange.engine

import android.content.ContentResolver
import android.content.ContentUris
import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import android.util.Size
import com.beautychange.engine.gen.FlutterError
import com.beautychange.engine.gen.GalleryHostApi
import com.beautychange.engine.gen.PhotoAssetMsg
import java.io.File
import java.io.IOException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * 사진 보관함 읽기 (카메라 왼쪽 아래 최근 사진·사진 격자).
 *
 * 권한(READ_MEDIA_IMAGES 또는 Android 14+ '선택한 사진만' READ_MEDIA_VISUAL_USER_SELECTED)은
 * 앱이 먼저 확인한다. '선택한 사진만'이면 MediaStore 가 허용된 사진만 돌려준다.
 * 썸네일·원본은 픽셀을 채널로 넘기지 않고 캐시 폴더 파일 경로로 준다.
 */
internal class GalleryHost(private val context: Context) : GalleryHostApi {
    private val resolver get() = context.contentResolver
    private val collection: Uri =
        MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)

    override suspend fun recent(offset: Long, limit: Long): List<PhotoAssetMsg> =
        withContext(Dispatchers.IO) {
            val projection = arrayOf(
                MediaStore.Images.Media._ID,
                MediaStore.Images.Media.WIDTH,
                MediaStore.Images.Media.HEIGHT,
                MediaStore.Images.Media.DATE_TAKEN,
                MediaStore.Images.Media.DATE_ADDED,
            )
            val skip = offset.toInt().coerceAtLeast(0)
            val most = limit.toInt().coerceIn(1, 200)
            val args = Bundle().apply {
                putInt(ContentResolver.QUERY_ARG_OFFSET, skip)
                putInt(ContentResolver.QUERY_ARG_LIMIT, most)
                putStringArray(
                    ContentResolver.QUERY_ARG_SORT_COLUMNS,
                    arrayOf(MediaStore.Images.Media.DATE_ADDED),
                )
                putInt(
                    ContentResolver.QUERY_ARG_SORT_DIRECTION,
                    ContentResolver.QUERY_SORT_DIRECTION_DESCENDING,
                )
                // 쓰는 중(IS_PENDING)·휴지통 항목은 MediaStore 가 기본으로 뺀다.
            }
            val out = mutableListOf<PhotoAssetMsg>()
            try {
                resolver.query(collection, projection, args, null)?.use { c ->
                    val id = c.getColumnIndexOrThrow(MediaStore.Images.Media._ID)
                    val w = c.getColumnIndexOrThrow(MediaStore.Images.Media.WIDTH)
                    val h = c.getColumnIndexOrThrow(MediaStore.Images.Media.HEIGHT)
                    val taken = c.getColumnIndexOrThrow(MediaStore.Images.Media.DATE_TAKEN)
                    val added = c.getColumnIndexOrThrow(MediaStore.Images.Media.DATE_ADDED)
                    for (row in GalleryRules.page(Build.VERSION.SDK_INT, c.count, skip, most)) {
                        if (!c.moveToPosition(row)) break
                        val uri = ContentUris.withAppendedId(collection, c.getLong(id))
                        val takenMs = c.getLong(taken).takeIf { it > 0 } ?: (c.getLong(added) * 1000)
                        out += PhotoAssetMsg(
                            id = uri.toString(),
                            width = c.getLong(w),
                            height = c.getLong(h),
                            takenAtMs = takenMs,
                        )
                    }
                }
            } catch (e: SecurityException) {
                throw FlutterError("unknown", "photo library access revoked", null)
            }
            out
        }

    override suspend fun thumbnail(id: String, size: Long): String = withContext(Dispatchers.IO) {
        val px = size.toInt().coerceIn(32, 1024)
        val uri = Uri.parse(id)
        val file: File
        val bitmap = try {
            file = File(dir("gallery_thumbs"), GalleryRules.thumbName(id, px, modifiedAt(uri)))
            if (file.isFile && file.length() > 0) return@withContext file.path
            resolver.loadThumbnail(uri, Size(px, px), null)
        } catch (e: IOException) {
            throw FlutterError("decode", e.message, null)
        } catch (e: SecurityException) {
            throw FlutterError("unknown", "photo library access revoked", null)
        }
        val square = centerSquare(bitmap, px)
        val tmp = File(file.parentFile, "${file.name}.tmp")
        tmp.outputStream().use { square.compress(Bitmap.CompressFormat.JPEG, 85, it) }
        if (square !== bitmap) square.recycle()
        bitmap.recycle()
        if (!tmp.renameTo(file)) throw FlutterError("unknown", "thumbnail write failed", null)
        file.path
    }

    override suspend fun exportOriginal(id: String): String = withContext(Dispatchers.IO) {
        val uri = Uri.parse(id)
        val dir = dir("gallery_pick")
        // 편집기가 원본을 앱 폴더로 다시 복사하므로 하루 지난 임시 파일은 지운다.
        val cutoff = System.currentTimeMillis() - 24L * 60 * 60 * 1000
        dir.listFiles()?.filter { it.lastModified() < cutoff }?.forEach { it.delete() }
        val ext = when (resolver.getType(uri)) {
            "image/png" -> "png"
            "image/heic", "image/heif" -> "heic"
            "image/webp" -> "webp"
            else -> "jpg"
        }
        val out = File(dir, "${GalleryRules.hash(id)}.$ext")
        try {
            val input = resolver.openInputStream(uri) ?: throw IOException("openInputStream returned null")
            input.use { i -> out.outputStream().use { i.copyTo(it) } }
        } catch (e: IOException) {
            out.delete()
            throw FlutterError("decode", e.message, null)
        } catch (e: SecurityException) {
            out.delete()
            throw FlutterError("unknown", "photo library access revoked", null)
        }
        out.path
    }

    /** 마지막으로 고친 시각 (초). 모르면 0. */
    private fun modifiedAt(uri: Uri): Long =
        resolver.query(uri, arrayOf(MediaStore.MediaColumns.DATE_MODIFIED), null, null, null)
            ?.use { if (it.moveToFirst()) it.getLong(0) else 0 } ?: 0

    private fun dir(name: String): File = File(context.cacheDir, name).apply { mkdirs() }

    private fun centerSquare(src: Bitmap, px: Int): Bitmap {
        val side = minOf(src.width, src.height)
        val x = (src.width - side) / 2
        val y = (src.height - side) / 2
        val cropped = Bitmap.createBitmap(src, x, y, side, side)
        if (side == px) return cropped
        val scaled = Bitmap.createScaledBitmap(cropped, px, px, true)
        if (scaled !== cropped && cropped !== src) cropped.recycle()
        return scaled
    }
}
