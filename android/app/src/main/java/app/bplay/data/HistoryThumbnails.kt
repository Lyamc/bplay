package app.bplay.data

import android.content.Context
import java.io.File

/** Stores one cached frame per history item, keyed by a stable hash of its uri+title. */
class HistoryThumbnails(private val context: Context) {
    private val dir: File = File(context.filesDir, "history-thumbs").apply { mkdirs() }

    /** Primary name plus the filename alias, from pure Bend when available. */
    private fun names(uri: String, title: String): Pair<String, String?> {
        BendApi.thumbNames(uri, title)?.let { (primary, alias) ->
            return primary to alias.ifBlank { null }
        }
        val name = uri.substringAfterLast('/', "")
        return "${hash("$uri|$title")}.jpg" to
            name.takeIf { it.isNotBlank() }?.let { "${hash("$it|$title")}.jpg" }
    }

    private fun hash(raw: String): String {
        var h = 2166136261u
        for (b in raw.toByteArray()) {
            h = (h xor b.toUInt()) * 16777619u
        }
        return h.toString(16).padStart(8, '0')
    }

    fun file(uri: String, title: String): File = File(dir, names(uri, title).first)

    /** Look up by exact uri+title, then fall back to a filename+title match.
     *  The latter survives a share being re-added with a different id. */
    fun get(uri: String, title: String): File? {
        val (primary, alias) = names(uri, title)
        File(dir, primary).takeIf { it.isFile && it.length() > 0 }?.let { return it }
        if (alias == null) return null
        return File(dir, alias).takeIf { it.isFile && it.length() > 0 }
    }

    /** Write a thumbnail, also writing a filename-based alias so it can be
     *  found again if the share id changes. */
    fun put(uri: String, title: String, jpeg: ByteArray): File {
        val (primary, alias) = names(uri, title)
        val file = File(dir, primary)
        file.writeBytes(jpeg)
        if (alias != null) File(dir, alias).writeBytes(jpeg)
        return file
    }

    /** Keeps only thumbnails for the given keys, deleting the rest. */
    fun prune(known: Set<String>) {
        dir.listFiles()?.forEach { f ->
            if (f.isFile && f.name.substringBeforeLast('.') !in known) f.delete()
        }
    }
}
