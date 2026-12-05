package app.bplay.data

import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File

/**
 * Helpers for opening SAF documents. libmpv has no ContentResolver access, so
 * content:// documents are copied into the app cache before playback.
 */
object LocalMedia {

    fun displayName(context: Context, uri: Uri): String? {
        if (uri.scheme == "file") return File(uri.path ?: "").name
        return try {
            context.contentResolver.query(uri, null, null, null, null)?.use { c ->
                val idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (idx >= 0 && c.moveToFirst()) c.getString(idx) else null
            }
        } catch (_: Exception) {
            null
        }
    }

    fun sizeOf(context: Context, uri: Uri): Long {
        return try {
            context.contentResolver.query(uri, null, null, null, null)?.use { c ->
                val idx = c.getColumnIndex(OpenableColumns.SIZE)
                if (idx >= 0 && c.moveToFirst() && !c.isNull(idx)) c.getLong(idx) else 0L
            } ?: 0L
        } catch (_: Exception) {
            0L
        }
    }

    /**
     * A seekable descriptor for a SAF document. The caller detaches it and
     * hands the number to the native `bpfd://` stream; no full-file copy.
     */
    fun openFd(context: Context, uri: Uri): android.os.ParcelFileDescriptor? {
        return try {
            if (uri.scheme == "file") {
                val path = uri.path ?: return null
                android.os.ParcelFileDescriptor.open(
                    File(path),
                    android.os.ParcelFileDescriptor.MODE_READ_ONLY,
                )
            } else {
                context.contentResolver.openFileDescriptor(uri, "r")
            }
        } catch (_: Exception) {
            null
        }
    }

    /**
     * Copies a screenshot into the gallery. Returns a human readable
     * description of the destination.
     */
    suspend fun publishScreenshot(context: Context, file: File): String? =
        withContext(Dispatchers.IO) {
            if (android.os.Build.VERSION.SDK_INT < android.os.Build.VERSION_CODES.Q) {
                return@withContext "Screenshot saved to ${file.absolutePath}"
            }
            try {
                val values = android.content.ContentValues().apply {
                    put(android.provider.MediaStore.Images.Media.DISPLAY_NAME, file.name)
                    put(android.provider.MediaStore.Images.Media.MIME_TYPE, "image/png")
                    put(
                        android.provider.MediaStore.Images.Media.RELATIVE_PATH,
                        "Pictures/bplay",
                    )
                }
                val resolver = context.contentResolver
                val target = resolver.insert(
                    android.provider.MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                    values,
                ) ?: return@withContext null
                resolver.openOutputStream(target)?.use { out ->
                    file.inputStream().use { it.copyTo(out) }
                }
                "Screenshot saved to Pictures/bplay"
            } catch (e: Exception) {
                "Screenshot failed: ${e.message}"
            }
        }
}
