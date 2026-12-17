package app.bplay.data

import android.net.Uri

/**
 * Turns a stream URL or a percent-encoded file name into the text a person
 * should read. "My%20Show.mkv" and a localhost stream URL both become
 * "My Show.mkv". A name that is already readable is left as it is.
 */
object DisplayNames {
    private val percent = Regex("%[0-9A-Fa-f]{2}")

    fun humanize(raw: String): String {
        val trimmed = raw.trim()
        if (trimmed.isEmpty()) return trimmed
        // Pure Bend owns the rule; the local copy below is only the fallback
        // while the in-process engine is offline or busy.
        BendApi.displayName(trimmed)?.let { return it }
        return decodePercents(extractMediaName(trimmed)).ifBlank { trimmed }
    }

    private fun extractMediaName(raw: String): String {
        val query = raw.substringAfter("uri=", missingDelimiterValue = "")
        if (query.isNotEmpty()) {
            val path = decodePercents(query.substringBefore('&').substringBefore('#'))
            val name = path.substringAfterLast('/').substringAfterLast('\\')
            if (name.isNotBlank()) return name
        }
        val head = raw.substringBefore('?')
        if (head.startsWith("http://") || head.startsWith("https://") ||
            head.startsWith("smb://") || head.startsWith("file://")
        ) {
            val path = decodePercents(head.substringBefore('#'))
            val name = path.substringAfterLast('/')
            if (name.isNotBlank()) return name
        }
        return raw
    }

    private fun decodePercents(raw: String): String {
        var cur = raw
        repeat(3) {
            if (!percent.containsMatchIn(cur)) return cur
            val next = runCatching { Uri.decode(cur) }.getOrDefault(cur)
            if (next == cur) return cur
            cur = next
        }
        return cur
    }
}
