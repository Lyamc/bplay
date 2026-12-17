package app.bplay.data

import org.json.JSONArray
import org.json.JSONObject

enum class BackupMode { MERGE, OVERWRITE, SKIP }

enum class BackupCategory(val key: String, val label: String, val description: String) {
    SHARES("shares", "Network shares", "SMB / FTP / WebDAV share definitions (passwords are not included)"),
    NETWORK("network", "Network & cache", "Bandwidth, read-ahead, cache mode and core network settings"),
    HISTORY("history", "Recently played history", "The full watch list with titles and timestamps"),
    PROGRESS("progress", "Playback positions", "Resume positions for files already in history"),
    PLAYLIST("playlist", "Playlist", "The saved queue"),
    PREFERENCES("preferences", "App preferences", "Appearance, playback, video, audio, subtitle and lyrics settings"),
    PROFILES("profiles", "Quality profiles", "User-created quality presets"),
    FAVOURITES("favourites", "Favourites", "Bookmarked files and folders"),
    PER_FILE("perFile", "Per-file preferences", "Remembered tracks, chip overrides and duration corrections"),
    ;

    companion object { val all = entries.toList() }
}

data class BackupLine(val label: String, val detail: String)
data class BackupSummary(
    val lines: List<BackupLine>,
    val warnings: List<String>,
    val included: Set<BackupCategory>,
)

/** Export/import of app and core data with per-category merge/overwrite/skip. */
class BackupManager(
    private val prefs: AppPrefs,
    private val profiles: ProfileStore,
) {
    private suspend fun sharesData(): List<Share> = BendApi.shares()
    private suspend fun historyData(limit: Int): List<HistoryItem> = BendApi.history(limit)
    private suspend fun playlistData(): List<PlaylistEntry> = BendApi.playlist()

    companion object {
        const val FORMAT = "bplay-backup"
        const val VERSION = 1
        private val PER_FILE_KEYS = setOf("chipFiles", "trackPrefs", "durationFixes")
        private val FAVOURITES_KEYS = setOf("favourites")
        private val NETWORK_KEYS = setOf(
            "bandwidthLimitEnabled", "bandwidthLimitKbps", "networkReadaheadSecs",
            "cacheRefreshMode", "cachePaceKbps", "cachePaceFixed", "networkCacheMode",
            "cacheMb", "allowSmb1", "allowNtlmv1",
        )
        private val LIBRARY_KEYS = setOf(
            "libraryInternetMetadata", "libraryMetadataServer", "libraryMetadataApiKey",
        )
    }

    private fun keysFor(c: BackupCategory): Set<String> = when (c) {
        BackupCategory.PER_FILE -> PER_FILE_KEYS
        BackupCategory.FAVOURITES -> FAVOURITES_KEYS
        BackupCategory.NETWORK -> NETWORK_KEYS
        BackupCategory.PREFERENCES -> prefs.snapshot().keys -
            (PER_FILE_KEYS + FAVOURITES_KEYS + NETWORK_KEYS + LIBRARY_KEYS)
        else -> emptySet()
    }

    suspend fun export(categories: Set<BackupCategory>): String {
        val root = JSONObject()
            .put("format", FORMAT)
            .put("version", VERSION)
            .put("created", System.currentTimeMillis())
        val snapshot = prefs.snapshot()
        val sections = JSONObject()
        categories.forEach { c ->
            val section = JSONObject()
            val ks = keysFor(c)
            if (ks.isNotEmpty()) {
                val obj = JSONObject()
                ks.forEach { k -> snapshot[k]?.let { obj.put(k, it) } }
                section.put("keys", obj)
            }
            when (c) {
                BackupCategory.SHARES -> {
                    val arr = JSONArray()
                    sharesData().forEach { s ->
                        arr.put(JSONObject().apply {
                            put("id", s.id); put("name", s.name); put("scheme", s.scheme)
                            put("host", s.host); put("hostName", s.hostName)
                            put("share", s.share); put("path", s.path)
                            put("user", s.user.orEmpty()); put("domain", s.domain.orEmpty())
                        })
                    }
                    section.put("items", arr)
                }
                BackupCategory.NETWORK -> section.put("config", JSONObject(BendApi.config()))
                BackupCategory.HISTORY -> {
                    val arr = JSONArray()
                    historyData(1000).forEach { h ->
                        arr.put(JSONObject().apply {
                            put("uri", h.uri); put("title", h.title); put("pos", h.pos)
                            put("dur", h.dur); put("at", h.at)
                        })
                    }
                    section.put("items", arr)
                }
                BackupCategory.PROGRESS -> {
                    val arr = JSONArray()
                    historyData(1000).forEach { h ->
                        arr.put(JSONObject().apply {
                            put("uri", h.uri); put("pos", h.pos); put("dur", h.dur)
                        })
                    }
                    section.put("items", arr)
                }
                BackupCategory.PLAYLIST -> {
                    val arr = JSONArray()
                    playlistData().forEach { p ->
                        arr.put(JSONObject().apply {
                            put("uri", p.uri); put("title", p.title); put("duration", p.duration)
                        })
                    }
                    section.put("items", arr)
                }
                BackupCategory.PROFILES -> {
                    val raw = profiles.raw()
                    if (!raw.isNullOrBlank()) {
                        runCatching { section.put("items", JSONArray(raw)) }
                    }
                }
                else -> Unit
            }
            sections.put(c.key, section)
        }
        root.put("sections", sections)
        runCatching { root.put("bendRecords", JSONArray(BendApi.backupExport())) }
        return root.toString(2)
    }

    fun parse(raw: String): Set<BackupCategory> {
        val root = JSONObject(raw)
        require(root.optString("format") == FORMAT) { "Not an bplay backup" }
        val sections = root.optJSONObject("sections") ?: JSONObject()
        return BackupCategory.all.filter { sections.has(it.key) }.toSet()
    }

    suspend fun summarize(raw: String, modes: Map<BackupCategory, BackupMode>): BackupSummary {
        val sections = JSONObject(raw).optJSONObject("sections") ?: JSONObject()
        val lines = mutableListOf<BackupLine>()
        val warnings = mutableListOf<String>()
        val currentShares = sharesData()
        val currentHistory = historyData(1000)
        val currentPlaylist = playlistData()
        val currentPrefs = prefs.snapshot()

        BackupCategory.all.forEach { c ->
            val mode = modes[c] ?: BackupMode.MERGE
            if (mode == BackupMode.SKIP || !sections.has(c.key)) return@forEach
            val section = sections.optJSONObject(c.key) ?: return@forEach
            val items = section.optJSONArray("items")
            val keys = section.optJSONObject("keys")
            when (c) {
                BackupCategory.SHARES -> {
                    val incoming = items?.objects().orEmpty()
                    val ids = incoming.map { it.optString("id") }.toSet()
                    val detail = when (mode) {
                        BackupMode.MERGE ->
                            "${incoming.count { ids.contains(it.optString("id")) && currentShares.any { s -> s.id == it.optString("id") } }} updated, " +
                                "${incoming.count { !currentShares.any { s -> s.id == it.optString("id") } }} added"
                        BackupMode.OVERWRITE -> "replaces ${currentShares.size} current shares with ${incoming.size}"
                        BackupMode.SKIP -> "unchanged"
                    }
                    lines += BackupLine(c.label, "$detail · ${incoming.size} in file")
                    warnings += "Share passwords are never exported. Re-enter them after import."
                }
                BackupCategory.HISTORY -> {
                    val incoming = items?.objects().orEmpty()
                    val detail = when (mode) {
                        BackupMode.MERGE -> "${incoming.size} entries added or refreshed"
                        BackupMode.OVERWRITE -> "replaces ${currentHistory.size} current entries with ${incoming.size}"
                        BackupMode.SKIP -> "unchanged"
                    }
                    lines += BackupLine(c.label, detail)
                }
                BackupCategory.PROGRESS -> {
                    val incoming = items?.objects().orEmpty()
                    val uris = incoming.map { it.optString("uri") }.toSet()
                    val matched = currentHistory.count { uris.contains(it.uri) }
                    lines += BackupLine(c.label,
                        when (mode) {
                            BackupMode.MERGE, BackupMode.OVERWRITE ->
                                "updates $matched of ${incoming.size} positions already in history"
                            BackupMode.SKIP -> "unchanged"
                        })
                }
                BackupCategory.PLAYLIST -> {
                    val incoming = items?.objects().orEmpty()
                    lines += BackupLine(c.label, when (mode) {
                        BackupMode.MERGE -> "adds up to ${incoming.size} items (existing URIs skipped)"
                        BackupMode.OVERWRITE -> "replaces ${currentPlaylist.size} items with ${incoming.size}"
                        BackupMode.SKIP -> "unchanged"
                    })
                }
                BackupCategory.PREFERENCES, BackupCategory.NETWORK, BackupCategory.PER_FILE -> {
                    val obj = keys ?: JSONObject()
                    val changed = obj.keys().asSequence().count { k ->
                        currentPrefs[k]?.toString() != obj.opt(k)?.toString()
                    }
                    lines += BackupLine(c.label, when (mode) {
                        BackupMode.MERGE -> "$changed of ${obj.length()} values will change"
                        BackupMode.OVERWRITE -> "replaces this group with ${obj.length()} values"
                        BackupMode.SKIP -> "unchanged"
                    })
                    if (c == BackupCategory.NETWORK) {
                        val cfg = section.optJSONObject("config")
                        if (cfg != null) lines += BackupLine("Core network config",
                            "${cfg.length()} values · $mode")
                    }
                }
                BackupCategory.PROFILES -> {
                    val arr = items ?: JSONArray()
                    lines += BackupLine(c.label, when (mode) {
                        BackupMode.MERGE -> "adds or refreshes ${arr.length()} profiles by id"
                        BackupMode.OVERWRITE -> "replaces all user profiles with ${arr.length()}"
                        BackupMode.SKIP -> "unchanged"
                    })
                }
                BackupCategory.FAVOURITES -> {
                    val rawFav = section.optJSONObject("keys")?.optString("favourites").orEmpty()
                    val count = runCatching { JSONArray(rawFav).length() }.getOrDefault(0)
                    lines += BackupLine(c.label, when (mode) {
                        BackupMode.MERGE -> "adds up to $count favourites (existing URIs kept)"
                        BackupMode.OVERWRITE -> "replaces favourites with $count items"
                        BackupMode.SKIP -> "unchanged"
                    })
                }
            }
        }
        if (lines.isEmpty()) lines += BackupLine("Nothing to import", "No categories selected")
        return BackupSummary(lines, warnings.distinct(), parse(raw))
    }

    suspend fun apply(raw: String, modes: Map<BackupCategory, BackupMode>) {
        val sections = JSONObject(raw).optJSONObject("sections") ?: JSONObject()
        val snapshot = prefs.snapshot().toMutableMap()

        BackupCategory.all.forEach { c ->
            val mode = modes[c] ?: BackupMode.MERGE
            if (mode == BackupMode.SKIP || !sections.has(c.key)) return@forEach
            val section = sections.optJSONObject(c.key) ?: return@forEach
            val ks = keysFor(c)
            if (ks.isNotEmpty()) {
                val obj = section.optJSONObject("keys") ?: JSONObject()
                obj.keys().asSequence().filter { it in ks }.forEach { k ->
                    snapshot[k] = jsonToValue(obj.opt(k), snapshot[k])
                }
                if (mode == BackupMode.OVERWRITE) {
                    ks.forEach { k -> if (!obj.has(k)) snapshot.remove(k) }
                }
            }
            when (c) {
                BackupCategory.SHARES -> {
                    val incoming = section.optJSONArray("items")?.objects().orEmpty()
                    if (mode == BackupMode.OVERWRITE) sharesData().forEach { BendApi.deleteShare(it.id) }
                    incoming.forEach { o ->
                        val (addr, port) = ShareDraft.splitHostPort(o.optString("host"))
                        val draft = ShareDraft(
                            name = o.optString("name"), scheme = o.optString("scheme", "smb"),
                            host = o.optString("hostName").ifBlank { addr }, port = port,
                            share = o.optString("share"), path = o.optString("path"),
                            user = o.optString("user"), pass = "", domain = o.optString("domain"),
                        )
                        BendApi.addShare(draft, o.optString("id"))
                    }
                }
                BackupCategory.NETWORK -> {
                    val cfg = section.optJSONObject("config") ?: JSONObject()
                    cfg.keys().asSequence().forEach { k -> BendApi.setConfig(k, cfg.optString(k)) }
                }
                BackupCategory.HISTORY -> {
                    val incoming = section.optJSONArray("items")?.objects().orEmpty()
                    if (mode == BackupMode.OVERWRITE) BendApi.clearHistory()
                    incoming.forEach { o ->
                        BendApi.putHistory(o.optString("uri"), o.optString("title"),
                            o.optDouble("pos"), o.optDouble("dur"))
                    }
                }
                BackupCategory.PROGRESS -> {
                    val incoming = section.optJSONArray("items")?.objects().orEmpty()
                    val existing = historyData(1000).associateBy { it.uri }
                    incoming.forEach { o ->
                        val uri = o.optString("uri")
                        existing[uri]?.let {
                            BendApi.putHistory(uri, it.title, o.optDouble("pos"), o.optDouble("dur"))
                        }
                    }
                }
                BackupCategory.PLAYLIST -> {
                    val incoming = section.optJSONArray("items")?.objects().orEmpty()
                    if (mode == BackupMode.OVERWRITE) BendApi.playlistClear()
                    val existing = if (mode == BackupMode.MERGE) playlistData().map { it.uri }.toSet() else emptySet()
                    incoming.forEach { o ->
                        val uri = o.optString("uri")
                        if (uri.isNotBlank() && uri !in existing) {
                            BendApi.playlistAdd(MediaItem(uri, o.optString("title")))
                        }
                    }
                }
                BackupCategory.PROFILES -> {
                    val incoming = section.optJSONArray("items") ?: JSONArray()
                    val merged = if (mode == BackupMode.MERGE) {
                        val base = JSONArray(profiles.raw() ?: "[]")
                        val byId = LinkedHashMap<String, JSONObject>()
                        for (i in 0 until base.length()) {
                            base.optJSONObject(i)?.let { byId[it.optString("id")] = it }
                        }
                        for (i in 0 until incoming.length()) {
                            incoming.optJSONObject(i)?.let { byId[it.optString("id")] = it }
                        }
                        JSONArray(byId.values.toList())
                    } else incoming
                    profiles.restoreRaw(merged.toString())
                }
                BackupCategory.FAVOURITES -> {
                    val favs = runCatching {
                        JSONArray(section.optJSONObject("keys")?.optString("favourites").orEmpty())
                    }.getOrDefault(JSONArray())
                    if (mode == BackupMode.MERGE) {
                        val current = JSONArray(snapshot["favourites"]?.toString() ?: "[]")
                        val byUri = LinkedHashMap<String, JSONObject>()
                        for (i in 0 until current.length()) {
                            current.optJSONObject(i)?.let { byUri[it.optString("uri")] = it }
                        }
                        for (i in 0 until favs.length()) {
                            favs.optJSONObject(i)?.let { byUri[it.optString("uri")] = it }
                        }
                        snapshot["favourites"] = JSONArray(byUri.values.toList()).toString()
                    }
                }
                else -> Unit
            }
        }
        prefs.restore(snapshot)
    }

    private fun jsonToValue(v: Any?, current: Any?): Any? = when (current) {
        is Float -> (v as? Number)?.toFloat() ?: v
        is Int -> (v as? Number)?.toInt() ?: v
        is Long -> (v as? Number)?.toLong() ?: v
        is Boolean -> v as? Boolean ?: v
        is Set<*> -> (v as? JSONArray)?.let { arr ->
            (0 until arr.length()).map { arr.optString(it) }.toSet()
        } ?: v
        is String -> v.toString()
        else -> if (v is JSONObject || v is JSONArray) v.toString() else v
    }

    private fun JSONArray.objects(): List<JSONObject> =
        (0 until length()).mapNotNull { optJSONObject(it) }
}
