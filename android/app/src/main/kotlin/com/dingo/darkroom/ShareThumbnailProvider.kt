package com.dingo.darkroom

import android.content.res.AssetFileDescriptor
import android.database.Cursor
import android.database.MatrixCursor
import android.graphics.Bitmap
import android.graphics.Point
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Bundle
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract
import androidx.core.content.FileProvider
import java.io.File

/**
 * Replaces share_plus's FileProvider (same authority, see AndroidManifest.xml)
 * so the Android share sheet can show a picture for videos.
 *
 * The sheet asks the provider for an image version of each shared file.
 * A plain FileProvider can only answer that for images, so videos showed up
 * as a bare file name. Here a video answers with a JPEG of its first frame,
 * and says so beforehand: the sheet only asks for the picture after
 * [getStreamTypes] lists an image, or [query]'s flags promise a thumbnail
 * (Android 13 and older). Without those (1.3.0 to 2.6.14) it never asked.
 */
class ShareThumbnailProvider : FileProvider() {

    override fun getStreamTypes(uri: Uri, mimeTypeFilter: String): Array<String>? {
        val wantsImage = mimeTypeFilter == "*/*" || mimeTypeFilter.startsWith("image/")
        return if (wantsImage && isVideo(uri)) arrayOf("image/jpeg") else super.getStreamTypes(uri, mimeTypeFilter)
    }

    override fun query(
        uri: Uri,
        projection: Array<out String>?,
        selection: String?,
        selectionArgs: Array<out String>?,
        sortOrder: String?,
    ): Cursor {
        val plain = super.query(uri, projection, selection, selectionArgs, sortOrder)
        val flags = DocumentsContract.Document.COLUMN_FLAGS
        if (projection == null || flags !in projection || !isVideo(uri)) return plain
        // (FileProvider leaves out every column but the name and the size)
        return plain.use { from ->
            val out = MatrixCursor(from.columnNames + flags, 1)
            if (from.moveToFirst()) {
                val row = out.newRow()
                for (i in 0 until from.columnCount) {
                    row.add(if (from.getType(i) == Cursor.FIELD_TYPE_INTEGER) from.getLong(i) else from.getString(i))
                }
                row.add(DocumentsContract.Document.FLAG_SUPPORTS_THUMBNAIL)
            }
            out
        }
    }

    private fun isVideo(uri: Uri): Boolean = getType(uri)?.startsWith("video/") == true

    override fun openTypedAssetFile(uri: Uri, mimeTypeFilter: String, opts: Bundle?): AssetFileDescriptor? {
        if (isVideo(uri) && mimeTypeFilter.startsWith("image/")) {
            try {
                videoThumbnail(uri, opts)?.let { return it }
            } catch (e: Exception) {
                // Fall through: no preview is better than a failed share.
            }
        }
        return super.openTypedAssetFile(uri, mimeTypeFilter, opts)
    }

    private fun videoThumbnail(uri: Uri, opts: Bundle?): AssetFileDescriptor? {
        val ctx = context ?: return null
        val pfd = openFile(uri, "r") ?: return null
        val frame = pfd.use { fd ->
            val retriever = MediaMetadataRetriever()
            try {
                retriever.setDataSource(fd.fileDescriptor)
                retriever.getFrameAtTime(0, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
            } finally {
                retriever.release()
            }
        } ?: return null

        // ContentResolver.EXTRA_SIZE (API 29+): the size the sheet wants.
        @Suppress("DEPRECATION")
        val want = opts?.getParcelable<Point>("android.content.extra.SIZE")
        val longEdge = maxOf(want?.x ?: 512, want?.y ?: 512).coerceIn(96, 1024)
        val scale = longEdge.toFloat() / maxOf(frame.width, frame.height)
        val thumb = if (scale < 1f) {
            Bitmap.createScaledBitmap(
                frame,
                (frame.width * scale).toInt().coerceAtLeast(1),
                (frame.height * scale).toInt().coerceAtLeast(1),
                true,
            )
        } else {
            frame
        }

        val dir = File(ctx.cacheDir, "share_thumbs").apply { mkdirs() }
        val out = File(dir, "${uri.toString().hashCode()}.jpg")
        out.outputStream().use { thumb.compress(Bitmap.CompressFormat.JPEG, 85, it) }
        return AssetFileDescriptor(
            ParcelFileDescriptor.open(out, ParcelFileDescriptor.MODE_READ_ONLY),
            0,
            AssetFileDescriptor.UNKNOWN_LENGTH,
        )
    }
}
