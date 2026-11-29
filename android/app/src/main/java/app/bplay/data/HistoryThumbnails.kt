package app.bplay.data

import android.content.Context
import java.io.File

/** Stores one cached frame per history item, keyed by a stable hash of its uri+title. */
class HistoryThumbnails(private val context: Context) {
    private val dir: File = File(context.filesDir, "history-thumbs").apply { mkdirs() }

    private fun key(uri: String, title: String): String = hash("$uri|$title")

    private fun hash(raw: String): String {
        var h = 2166136261u
        for (b in raw.toByteArray()) {
            h = (h xor b.toUInt()) * 16777619u
        }
        return h.toString(16).padStart(8, '0')
    }

    fun file(uri: String, title: String): File = File(dir, "${key(uri, title)}.jpg")

    /** Look up by exact uri+title, then fall back to a filename+title match.
     *  The latter survives a share being re-added with a different id. */
    fun get(uri: String, title: String): File? {
        file(uri, title).takeIf { it.isFile && it.length() > 0 }?.let { return it }
        val name = uri.substringAfterLast('/', "")
        if (name.isBlank()) return null
        val fallbackName = "${hash("$name|$title")}.jpg"
        return File(dir, fallbackName).takeIf { it.isFile && it.length() > 0 }
    }

    /** Write a thumbnail, also writing a filename-based alias so it can be
     *  found again if the share id changes. */
    fun put(uri: String, title: String, jpeg: ByteArray): File {
        val primary = file(uri, title)
        primary.writeBytes(jpeg)
        val name = uri.substringAfterLast('/', "")
        if (name.isNotBlank()) {
            File(dir, "${hash("$name|$title")}.jpg").writeBytes(jpeg)
        }
        return primary
    }

    /** Keeps only thumbnails for the given keys, deleting the rest. */
    fun prune(known: Set<String>) {
        dir.listFiles()?.forEach { f ->
            if (f.isFile && f.name.substringBeforeLast('.') !in known) f.delete()
        }
    }
}
