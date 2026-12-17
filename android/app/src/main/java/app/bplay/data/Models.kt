package app.bplay.data

/** True for a dotted-quad IPv4 literal (the core's TCP.connect needs one). */
private val ipv4Pattern = Regex("""^\d{1,3}(\.\d{1,3}){3}$""")
fun looksLikeIpv4(value: String): Boolean = ipv4Pattern.matches(value.trim())

/** A shader in the playback chain. `path` is the local file mpv reads. */
data class Shader(
    val id: String,
    val name: String,
    val source: String,
    val path: String,
    val enabled: Boolean = true,
    val builtIn: Boolean = false,
)

/**
 * Resolved connection parameters for one media URI, used by the native SMB
 * stream (libsmb2) so playback does not have to go through the HTTP proxy.
 */
data class SmbInfo(
    val scheme: String,
    val host: String,
    val share: String,
    val path: String,
    val user: String,
    val pass: String,
    val domain: String,
)

/** A saved network share as reported by the core. */
data class Share(
    val id: String,
    val name: String,
    val scheme: String,
    val host: String,
    val hostName: String = "",
    val share: String = "",
    val path: String = "",
    val user: String? = null,
    val domain: String? = null,
    val hasPass: Boolean = false,
) {
    /** What the user typed, plus the port that was saved with the share. */
    val displayHost: String
        get() {
            val (resolved, port) = ShareDraft.splitHostPort(host)
            val base = hostName.ifBlank { resolved }
            return if (port.isEmpty()) base else "$base:$port"
        }

    /** The address the core connects to, when it differs from the typed host. */
    val resolvedHost: String?
        get() {
            val (resolved, _) = ShareDraft.splitHostPort(host)
            return resolved.takeIf { hostName.isNotBlank() && it != hostName }
        }
}

/** Form data for adding or testing a share. */
data class ShareDraft(
    val name: String = "",
    val scheme: String = "smb",
    val host: String = "",
    val port: String = "",
    val share: String = "",
    val path: String = "",
    val user: String = "",
    val pass: String = "",
    val domain: String = "",
) {
    fun toFields(): Map<String, String> = mapOf(
        "name" to name,
        "scheme" to scheme,
        "host" to host,
        "port" to port,
        "share" to share,
        "path" to path,
        "user" to user,
        "pass" to pass,
        "domain" to domain,
    )

    companion object {
        /** Separate "host:port" so autofill only ever sees the bare host. */
        fun splitHostPort(value: String): Pair<String, String> {
            val i = value.lastIndexOf(':')
            if (i <= 0 || i == value.length - 1) return value to ""
            val port = value.substring(i + 1)
            return if (port.all(Char::isDigit)) value.substring(0, i) to port else value to ""
        }

        fun fromShare(s: Share): ShareDraft {
            val (resolved, port) = splitHostPort(s.host)
            return ShareDraft(
                name = s.name, scheme = s.scheme,
                host = s.hostName.ifBlank { resolved }, port = port,
                share = s.share, path = s.path, user = s.user.orEmpty(),
                pass = "", domain = s.domain.orEmpty(),
            )
        }
    }
}

data class TestResult(val ok: Boolean, val message: String)

/** A share whose credentials are needed after a guest attempt failed. */
data class PendingShareAuth(val oldId: String, val draft: ShareDraft)

data class Entry(
    val name: String,
    val uri: String,
    val dir: Boolean,
    val size: Long = 0,
    val kind: String = "other",
    /** Unix seconds; 0 when the source does not report a modification time. */
    val mtime: Long = 0,
) {
    val isPlayable: Boolean get() = !dir && (kind == "video" || kind == "audio")
}

data class SubtitleRef(val name: String, val uri: String)

/** One lyric line with its timestamp in seconds (parsed by core/lrc.bend). */
data class LyricLine(val time: Double, val text: String)

data class DiscoverHost(val name: String, val addr: String, val kind: String = "smb")

data class HistoryItem(
    val uri: String,
    val title: String,
    val pos: Double,
    val dur: Double,
    val at: Long,
) {
    val progress: Float
        get() = if (dur <= 0.0) 0f else (pos / dur).coerceIn(0.0, 1.0).toFloat()
}

data class PlaylistEntry(val uri: String, val title: String, val duration: Double = 0.0)

/** A bookmarked media item or folder (e.g. an audio-book series folder). */
data class Favourite(
    val uri: String,
    val title: String,
    val kind: String = "other",
    val addedAt: Long = 0L,
)

/** One folder source inside a user-defined [MediaLibrary] (local phone path or network path). */
data class LibraryFolder(
    val uri: String,
    val label: String,
) {
    /** Network connection key ("scheme://shareId"), or "" for local phone folders. */
    val connectionKey: String
        get() {
            val trimmed = uri.trim()
            val idx = trimmed.indexOf("://")
            if (idx <= 0) return ""
            val scheme = trimmed.substring(0, idx).lowercase(java.util.Locale.US)
            if (scheme !in setOf("smb", "ftp", "ftps", "http", "https")) return ""
            val rest = trimmed.substring(idx + 3)
            val id = rest.substringBefore('/')
            return if (id.isBlank()) "" else "$scheme://$id"
        }

    val isLocal: Boolean get() = connectionKey.isEmpty()

    val shareId: String?
        get() {
            val key = connectionKey
            return if (key.isEmpty()) null else key.substringAfter("://")
        }
}

/**
 * Folders inside a [MediaLibrary] grouped by underlying connection.
 * Multiple folders on the same network share collapse into one group so the
 * backend opens a single connection per share instead of one per folder.
 */
data class LibraryConnectionGroup(
    val key: String,
    val shareId: String?,
    val isLocal: Boolean,
    val folders: List<LibraryFolder>,
)

/** A user-defined media library backed by local phone folders and/or network folders. */
data class MediaLibrary(
    val id: String,
    val name: String,
    val kind: String = "mixed",
    val folders: List<LibraryFolder> = emptyList(),
) {
    /** Group folders so all paths under the same network share share one connection group. */
    val connectionGroups: List<LibraryConnectionGroup>
        get() {
            val grouped = LinkedHashMap<String, MutableList<LibraryFolder>>()
            for (f in folders) {
                val key = f.connectionKey.ifEmpty { "local" }
                val list = grouped.getOrPut(key) { mutableListOf() }
                if (list.none { it.uri == f.uri }) list += f
            }
            return grouped.map { (key, fs) ->
                val local = key == "local"
                LibraryConnectionGroup(
                    key = key,
                    shareId = if (local) null else key.substringAfter("://"),
                    isLocal = local,
                    folders = fs,
                )
            }
        }

    val networkConnectionGroups: List<LibraryConnectionGroup>
        get() = connectionGroups.filter { !it.isLocal }

    val networkConnectionCount: Int get() = networkConnectionGroups.size

    val localFolderCount: Int get() = folders.count { it.isLocal }

    fun summaryText(): String {
        if (folders.isEmpty()) return "no folders"
        if (folders.size == 1) return folders[0].label
        val netConns = networkConnectionCount
        val locCount = localFolderCount
        val parts = mutableListOf<String>()
        if (netConns > 0) parts += if (netConns == 1) "1 share" else "$netConns shares"
        if (locCount > 0) parts += "phone"
        return if (parts.isEmpty()) "${folders.size} folders"
        else "${folders.size} folders · ${parts.joinToString(" + ")}"
    }
}

/** Metadata for a library item, from a custom provider or the internet. */
data class MediaMetadata(
    val title: String = "",
    val year: String = "",
    val overview: String = "",
    val posterUrl: String = "",
    val rating: String = "",
)

data class CoreInfo(val name: String, val version: String, val proto: Int)

/** A media item that can be played. */
data class MediaItem(
    val uri: String,
    val title: String,
    val kind: String = "video",
    val viaCore: Boolean = true,
)

data class Crumb(val label: String, val target: String)

data class BrowseResponse(val uri: String, val entries: List<Entry>)

data class ResumePrompt(val item: MediaItem, val position: Double)

data class QueueState(val items: List<MediaItem> = emptyList(), val index: Int = -1) {
    val current: MediaItem? get() = items.getOrNull(index)
    val hasNext: Boolean get() = index >= 0 && index < items.size - 1
    val hasPrev: Boolean get() = index > 0
}

sealed interface Screen {
    data object Home : Screen
    data object Library : Screen
    data object Shares : Screen
    data class Browser(val title: String, val local: Boolean = false) : Screen
    data object Settings : Screen
    data object Player : Screen
}

enum class CorePhase { Starting, Online, Offline }

data class CoreUiState(
    val phase: CorePhase = CorePhase.Starting,
    val info: CoreInfo? = null,
    val error: String? = null,
)

data class BrowseUiState(
    val loading: Boolean = false,
    val uri: String = "",
    val entries: List<Entry> = emptyList(),
    val crumbs: List<Crumb> = emptyList(),
    val error: String? = null,
)
