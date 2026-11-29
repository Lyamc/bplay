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

    /** Copies a content:// document into cacheDir/local and returns the file. */
    suspend fun copyToCache(context: Context, uri: Uri, onName: (String) -> Unit = {}): File? =
        withContext(Dispatchers.IO) {
            try {
                val name = displayName(context, uri) ?: "local-${System.currentTimeMillis()}"
                onName(name)
                val dir = File(context.cacheDir, "local").apply { mkdirs() }
                val safe = name.replace(Regex("[^A-Za-z0-9._ -]"), "_")
                val dest = File(dir, safe)
                if (dest.exists() && dest.length() > 0 && dest.length() == sizeOf(context, uri)) {
                    return@withContext dest
                }
                context.contentResolver.openInputStream(uri)?.use { input ->
                    dest.outputStream().use { output -> input.copyTo(output, 256 * 1024) }
                } ?: return@withContext null
                dest
            } catch (_: Exception) {
                null
            }
        }

    /**
     * Copies an mpv screenshot into the gallery. Returns a human readable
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
