package app.bplay.data

import android.content.Context
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import androidx.documentfile.provider.DocumentFile
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.util.Locale

/**
 * Helpers for opening SAF documents and browsing local phone folders.
 * libmpv has no ContentResolver access, so local content:// documents are
 * opened as seekable descriptors and handed to the native `bpfd://` stream.
 */
object LocalMedia {

    private val VIDEO_EXTS = setOf("mkv", "mp4", "m4v", "avi", "mov", "webm", "ts", "m2ts", "wmv", "flv", "mpg", "mpeg", "ogv")
    private val AUDIO_EXTS = setOf("mp3", "flac", "aac", "m4a", "ogg", "opus", "wav", "wma", "alac", "ape", "dsf")
    private val SUB_EXTS = setOf("srt", "ass", "ssa", "vtt", "sub", "lrc")
    private val IMAGE_EXTS = setOf("jpg", "jpeg", "png", "webp", "gif", "bmp", "avif")

    fun isLocalUri(uri: String): Boolean {
        val lo = uri.trim().lowercase(Locale.US)
        return lo.startsWith("content://") || lo.startsWith("file://")
    }

    fun kindForFile(name: String, mime: String? = null): String {
        val ext = name.substringAfterLast('.', "").lowercase(Locale.US)
        if (ext in VIDEO_EXTS) return "video"
        if (ext in AUDIO_EXTS) return "audio"
        if (ext in SUB_EXTS) return "sub"
        if (ext in IMAGE_EXTS) return "image"
        val m = mime?.lowercase(Locale.US).orEmpty()
        return when {
            m.startsWith("video/") -> "video"
            m.startsWith("audio/") -> "audio"
            m.startsWith("image/") -> "image"
            else -> "other"
        }
    }

    /** Human-readable label for a SAF tree URI picked via OpenDocumentTree. */
    fun treeDisplayLabel(context: Context, treeUri: Uri): String {
        val docId = runCatching { DocumentsContract.getTreeDocumentId(treeUri) }.getOrNull().orEmpty()
        if (docId.isNotBlank()) {
            val vol = docId.substringBefore(':', "")
            val rel = docId.substringAfter(':', "").trim('/')
            val prefix = if (vol.equals("primary", ignoreCase = true) || vol.isBlank()) "Phone" else "SD ($vol)"
            return if (rel.isEmpty()) prefix else "$prefix / $rel"
        }
        val name = runCatching { DocumentFile.fromTreeUri(context, treeUri)?.name }.getOrNull()
        return if (!name.isNullOrBlank()) "Phone / $name" else "Phone Folder"
    }

    /** List entries inside a local SAF tree/document URI or file:// directory. */
    suspend fun browseLocalUri(context: Context, uriStr: String): BrowseResponse = withContext(Dispatchers.IO) {
        val uri = Uri.parse(uriStr)
        if (uri.scheme.equals("file", ignoreCase = true)) {
            val dir = File(uri.path ?: "")
            val children = dir.listFiles().orEmpty()
                .filter { !it.name.startsWith(".") }
                .map { f ->
                    val isDir = f.isDirectory
                    Entry(
                        name = f.name,
                        uri = Uri.fromFile(f).toString(),
                        dir = isDir,
                        size = if (isDir) 0L else f.length(),
                        kind = if (isDir) "dir" else kindForFile(f.name),
                        mtime = f.lastModified() / 1000L,
                    )
                }
            return@withContext BrowseResponse(uriStr, children)
        }

        val treeDocId = DocumentsContract.getTreeDocumentId(uri)
        val currentDocId = runCatching { DocumentsContract.getDocumentId(uri) }
            .getOrNull()
            ?.takeIf { it.isNotBlank() }
            ?: treeDocId
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(uri, currentDocId)
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED,
        )
        val out = mutableListOf<Entry>()
        context.contentResolver.query(childrenUri, projection, null, null, null)?.use { c ->
            val idIdx = c.getColumnIndex(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
            val nameIdx = c.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
            val mimeIdx = c.getColumnIndex(DocumentsContract.Document.COLUMN_MIME_TYPE)
            val sizeIdx = c.getColumnIndex(DocumentsContract.Document.COLUMN_SIZE)
            val mtimeIdx = c.getColumnIndex(DocumentsContract.Document.COLUMN_LAST_MODIFIED)
            while (c.moveToNext()) {
                val childId = if (idIdx >= 0) c.getString(idIdx) else null
                val name = if (nameIdx >= 0) c.getString(nameIdx) else null
                if (childId.isNullOrBlank() || name.isNullOrBlank() || name.startsWith(".")) continue
                val mime = if (mimeIdx >= 0) c.getString(mimeIdx) else null
                val isDir = mime == DocumentsContract.Document.MIME_TYPE_DIR
                val size = if (!isDir && sizeIdx >= 0 && !c.isNull(sizeIdx)) c.getLong(sizeIdx) else 0L
                val mtime = if (mtimeIdx >= 0 && !c.isNull(mtimeIdx)) c.getLong(mtimeIdx) / 1000L else 0L
                val childUri = DocumentsContract.buildDocumentUriUsingTree(uri, childId)
                out += Entry(
                    name = name,
                    uri = childUri.toString(),
                    dir = isDir,
                    size = size,
                    kind = if (isDir) "dir" else kindForFile(name, mime),
                    mtime = mtime,
                )
            }
        }
        BrowseResponse(uriStr, out)
    }

    /** Parent folder URI within the same SAF tree (or null if already at tree root). */
    fun localParentUri(uriStr: String): String? {
        val uri = Uri.parse(uriStr)
        if (uri.scheme.equals("file", ignoreCase = true)) {
            val parent = File(uri.path ?: return null).parentFile ?: return null
            return Uri.fromFile(parent).toString()
        }
        val treeDocId = runCatching { DocumentsContract.getTreeDocumentId(uri) }.getOrNull() ?: return null
        val docId = runCatching { DocumentsContract.getDocumentId(uri) }.getOrNull() ?: return null
        if (docId == treeDocId) return null
        val colon = docId.indexOf(':')
        val prefix = if (colon >= 0) docId.substring(0, colon + 1) else ""
        val rel = (if (colon >= 0) docId.substring(colon + 1) else docId).trimEnd('/')
        val slash = rel.lastIndexOf('/')
        val parentDocId = if (slash >= 0) prefix + rel.substring(0, slash) else prefix
        if (!parentDocId.startsWith(treeDocId)) return null
        return if (parentDocId == treeDocId) {
            DocumentsContract.buildDocumentUriUsingTree(uri, treeDocId).toString()
        } else {
            DocumentsContract.buildDocumentUriUsingTree(uri, parentDocId).toString()
        }
    }

    /** Breadcrumb (label, uri) segments from SAF tree root down to the current folder. */
    fun localBreadcrumbs(context: Context, uriStr: String): List<Pair<String, String>> {
        val uri = Uri.parse(uriStr)
        if (uri.scheme.equals("file", ignoreCase = true)) {
            val file = File(uri.path ?: return emptyList())
            val segs = file.absolutePath.trim('/').split('/').filter { it.isNotEmpty() }
            val out = mutableListOf<Pair<String, String>>()
            val acc = StringBuilder()
            for (s in segs) {
                acc.append('/').append(s)
                out += s to Uri.fromFile(File(acc.toString())).toString()
            }
            return out
        }
        val treeDocId = runCatching { DocumentsContract.getTreeDocumentId(uri) }.getOrNull() ?: return emptyList()
        val docId = runCatching { DocumentsContract.getDocumentId(uri) }.getOrNull() ?: treeDocId
        val rootUri = DocumentsContract.buildDocumentUriUsingTree(uri, treeDocId).toString()
        val rootName = treeDisplayLabel(context, uri).substringAfterLast(" / ").ifBlank { "Phone" }
        val crumbs = mutableListOf(rootName to rootUri)
        if (docId != treeDocId && docId.startsWith(treeDocId)) {
            val extra = docId.removePrefix(treeDocId).trim('/')
            val segs = extra.split('/').filter { it.isNotEmpty() }
            var acc = treeDocId.trimEnd('/')
            val sep = if (acc.endsWith(':')) "" else "/"
            segs.forEachIndexed { idx, seg ->
                acc = if (idx == 0) "$acc$sep$seg" else "$acc/$seg"
                val segUri = DocumentsContract.buildDocumentUriUsingTree(uri, acc).toString()
                crumbs += seg to segUri
            }
        }
        return crumbs
    }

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
