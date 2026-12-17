package app.bplay

import android.app.Application
import android.content.Intent
import android.net.Uri
import android.os.SystemClock
import android.provider.OpenableColumns
import androidx.documentfile.provider.DocumentFile
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.viewModelScope
import app.bplay.data.AppPrefs
import app.bplay.data.BackupManager
import app.bplay.data.BandwidthLimit
import app.bplay.data.BrowseResponse
import app.bplay.data.BrowseUiState
import app.bplay.data.BendApi
import app.bplay.data.BuiltInShader
import app.bplay.data.CorePhase
import app.bplay.data.CoreUiState
import app.bplay.data.Crumb
import app.bplay.data.Delays
import app.bplay.data.DelayScope
import app.bplay.data.DisplayNames
import app.bplay.data.DiscoverHost
import app.bplay.data.Entry
import app.bplay.data.HistoryItem
import app.bplay.data.Favourite
import app.bplay.data.HistoryThumbnails
import app.bplay.data.LibraryFolder
import app.bplay.data.LibraryMetadata
import app.bplay.data.MediaLibrary
import app.bplay.data.NetworkProbe
import app.bplay.data.NetworkSafety
import app.bplay.data.MediaMetadata
import app.bplay.player.CastController
import app.bplay.player.ChipOverride
import app.bplay.player.PlayerChips
import app.bplay.data.LocalMedia
import app.bplay.data.MediaItem
import app.bplay.data.PendingShareAuth
import app.bplay.data.PlaylistEntry
import java.net.InetAddress
import app.bplay.data.QueueState
import app.bplay.data.Settings
import app.bplay.data.QualityPreset
import app.bplay.data.QualityValues
import app.bplay.data.QualityPresets
import app.bplay.data.ProfileStore
import app.bplay.data.QualityProfile
import app.bplay.data.ResumePrompt
import app.bplay.data.Screen
import app.bplay.data.Shader
import app.bplay.data.Share
import app.bplay.data.ShareDraft
import app.bplay.data.StreamProbe
import app.bplay.data.SubtitleRef
import app.bplay.data.TestResult
import app.bplay.data.kindForName
import app.bplay.player.ExportWorker
import app.bplay.player.ExportOptions
import app.bplay.player.CropRegion
import app.bplay.player.MpvController
import app.bplay.player.NativeSmbStream
import app.bplay.ui.components.ThumbnailCache
import kotlin.math.roundToInt
import app.bplay.player.PlaybackService
import app.bplay.player.PlayerHolder
import app.bplay.player.PreviewSource
import app.bplay.player.Stereo3d
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import org.json.JSONObject
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.Locale
import java.util.UUID

class AppViewModel(app: Application, private val savedState: SavedStateHandle) : AndroidViewModel(app) {

    private val context = app.applicationContext

    private suspend fun browseData(uri: String): app.bplay.data.BrowseResponse =
        BendApi.browse(uri)

    private suspend fun sharesData(): List<Share> = BendApi.shares()

    private suspend fun historyData(limit: Int = 50): List<HistoryItem> =
        BendApi.history(limit)

    private suspend fun playlistData(): List<PlaylistEntry> = BendApi.playlist()

    private suspend fun addShareData(draft: ShareDraft, id: String? = null): String =
        BendApi.addShare(draft, id)

    private suspend fun deleteShareData(id: String) = BendApi.deleteShare(id)

    private suspend fun putHistoryData(uri: String, title: String, pos: Double, dur: Double) =
        BendApi.putHistory(uri, title, pos, dur)

    private suspend fun deleteHistoryData(uri: String, title: String) =
        BendApi.deleteHistory(uri, title)

    private suspend fun clearHistoryData() = BendApi.clearHistory()

    private suspend fun playlistAddData(item: MediaItem) = BendApi.playlistAdd(item)

    private suspend fun playlistClearData() = BendApi.playlistClear()

    private val historyThumbs = HistoryThumbnails(context)
    val libraryMetadata = LibraryMetadata()
    val castController = CastController()
    val prefs = AppPrefs(context)
    val profileStore = ProfileStore(context)
    val backup: BackupManager by lazy { BackupManager(prefs, profileStore) }

    // A/B compare: when true, preview/player uses canonical profile defaults.
    private val _abCompare = MutableStateFlow(false)
    val abCompare: StateFlow<Boolean> = _abCompare.asStateFlow()
    fun toggleAbCompare() {
        _abCompare.value = !_abCompare.value
        applyProfileValues(prefs.settings.value.profile)
    }

    /** Effective values for the active profile (canonical when A/B is on). */
    fun activeValues(id: String = prefs.settings.value.profile): QualityValues {
        val preset = profileStore.find(id)
        return if (_abCompare.value && preset != null) QualityPresets.values(id) else preset?.values
            ?: QualityPresets.values(id)
    }

    // Export / transcode
    private var exportWorker: ExportWorker? = null

    private fun revokeSmbToken() {
        PlayerHolder.revokeTokens()
    }
    private val _exportProgress = MutableStateFlow<String?>(null)
    val exportProgress: StateFlow<String?> = _exportProgress.asStateFlow()

    suspend fun runExport(opts: ExportOptions): Result<Unit> {
        exportWorker?.release()
        exportWorker = ExportWorker(context)
        _exportProgress.value = "Exporting…"
        val result = exportWorker!!.export(opts)
        _exportProgress.value = null
        result.onSuccess { message("Export saved") }
            .onFailure { message("Export failed: ${it.message}") }
        return result
    }

    fun cancelExport() {
        exportWorker?.release()
        exportWorker = null
        _exportProgress.value = null
    }

    /** Queue this item and every later item in its folder (alphabetical). */
    fun startPlaylistHere(uri: String, title: String) {
        val cut = uri.lastIndexOf('/')
        if (cut <= 0) return
        val dirUri = uri.substring(0, cut) + "/"
        viewModelScope.launch {
            val entries = try {
                BendApi.orderBrowse(browseData(dirUri).entries.filter { !it.dir }, "name", "")
            } catch (e: Exception) {
                message("Could not list folder: ${e.message}")
                return@launch
            }
            val start = entries.indexOfFirst { it.uri == uri }
            val ordered = if (start >= 0) entries.drop(start) else listOf(
                app.bplay.data.Entry(uri, title, false)
            )
            if (ordered.isEmpty()) return@launch
            startPlayback(ordered.map { MediaItem(it.uri, it.name, it.kind) }, 0)
            message("Queued ${ordered.size} item(s) from here")
        }
    }

    /** Queue every playable item in a folder, starting with the first. */
    fun startFolderPlaylist(uri: String) {
        viewModelScope.launch {
            val entries = try {
                BendApi.orderBrowse(browseData(uri).entries.filter { !it.dir }, "name", "")
            } catch (e: Exception) {
                message("Could not list folder: ${e.message}")
                return@launch
            }
            if (entries.isEmpty()) return@launch
            startPlayback(entries.map { MediaItem(it.uri, it.name, it.kind) }, 0)
            message("Queued ${entries.size} item(s) from folder")
        }
    }

    // Music lyrics for the current track
    private val _lyrics = MutableStateFlow<List<app.bplay.data.LyricLine>>(emptyList())
    val lyrics: StateFlow<List<app.bplay.data.LyricLine>> = _lyrics.asStateFlow()

    fun loadLyricsFor(uri: String) {
        viewModelScope.launch {
            val sibling = uri.substringBeforeLast('.') + ".lrc"
            val text = withContext(Dispatchers.IO) {
                try {
                    when {
                        sibling.startsWith("file://") -> File(Uri.parse(sibling).path.orEmpty())
                            .takeIf { it.isFile }?.readText()
                        sibling.startsWith("/") -> File(sibling).takeIf { it.isFile }?.readText()
                        sibling.startsWith("smb://", true) ||
                            sibling.startsWith("ftp://", true) ||
                            sibling.startsWith("http://", true) -> BendApi.readText(sibling)
                        else -> null
                    }
                } catch (_: Exception) {
                    null
                }
            }
            val s = prefs.settings.value
            val parsed = if (text.isNullOrBlank()) emptyList()
            else BendApi.parseLrc(text)
            _lyrics.value = if (s.subContentReplace.isBlank()) parsed
            else parsed.map { l ->
                l.copy(text = l.text.replace(s.subContentReplace, s.subContentWith, ignoreCase = true))
            }
        }
    }

    /** Save a user-imported visualizer shader. */
    fun addVisualizerShader(name: String, source: String) {
        val shader = Shader(
            id = "viz-" + UUID.randomUUID().toString().take(8),
            name = name, source = source, path = source,
            enabled = true, builtIn = false,
        )
        prefs.update { it.copy(visualizerShaders = it.visualizerShaders + shader,
            musicShaderId = shader.id, musicVisualizer = "shader") }
        message("Added visualizer shader: $name")
    }

    fun removeVisualizerShader(shader: Shader) {
        prefs.update { it.copy(visualizerShaders = it.visualizerShaders.filterNot { s -> s.id == shader.id }) }
    }

    fun profiles(): List<QualityPreset> = profileStore.all()

    fun applyProfile(id: String) {
        val v = activeValues(id)
        prefs.update { QualityPresets.applyValues(it, id, v) }
        applyVideoSettings()
        message("Applied ${profileStore.find(id)?.name ?: id}")
    }

    private fun applyProfileValues(id: String) {
        val v = activeValues(id)
        prefs.update { QualityPresets.applyValues(it, it.profile, v) }
        applyVideoSettings()
    }

    /** Save current quality values under a new name and make it the default. */
    fun saveProfileAs(name: String) {
        if (name.isBlank()) return
        val id = "user-" + UUID.randomUUID().toString().take(8)
        val preset = QualityPreset(id, name.trim(), true, QualityPresets.capture(prefs.settings.value))
        profileStore.save(preset)
        prefs.update { it.copy(profile = id) }
        _abCompare.value = false
        applyVideoSettings()
        message("Saved profile '$name'")
    }

    /** Save current values into the active user profile (no-op for built-ins). */
    fun saveProfile() {
        val id = prefs.settings.value.profile
        val preset = profileStore.find(id)
        if (preset == null || !preset.isUser) {
            message("Use Save As for built-in profiles")
            return
        }
        profileStore.save(preset.copy(values = QualityPresets.capture(prefs.settings.value)))
        message("Saved '${preset.name}'")
    }

    val controller: MpvController
        get() = PlayerHolder.get(context, prefs).also {
            it.onEnded = endHandler
            it.onFileLoaded = { onPlaybackStarted() }
            it.onPaused = { onPlaybackPaused() }
            it.onLoadError = { reason -> handleLoadError(reason) }
        }

    private val endHandler: () -> Unit = {
        revokeSmbToken()
        learnTrueDuration()
        viewModelScope.launch {
            val q = _queue.value
            val mode = prefs.settings.value.endAction
            when (BendApi.queueEndAction(mode, atLast = !q.hasNext)) {
                "return" -> {
                    delay((prefs.settings.value.endReturnDelaySecs * 1000f).toLong().coerceAtLeast(0))
                    backFromPlayer()
                }
                "ask", "idle", "stop" -> stopPlaybackService()
                "repeat" -> replayCurrent()
                "next" -> {
                    if (q.items.isNotEmpty()) {
                        val nextIdx = if (q.hasNext) q.index + 1 else 0
                        _queue.value = q.copy(index = nextIdx)
                        playCurrent()
                    } else {
                        stopPlaybackService()
                    }
                }
            }
        }
    }

    // Delay overrides by scope. Folder key = URI up to the file name.
    private val fileDelays = mutableMapOf<String, Delays>()
    private val folderDelays = mutableMapOf<String, Delays>()
    private var sessionDelays: Delays? = null

    /** Resolves effective delays for a URI: file > folder > session > default. */
    private fun delaysFor(uri: String): Delays {
        fileDelays[uri]?.let { return it }
        val folder = uri.substringBeforeLast('/')
        folderDelays[folder]?.let { return it }
        sessionDelays?.let { return it }
        val s = prefs.settings.value
        return Delays(s.audioDelay, s.subDelay, s.videoDelay)
    }

    fun currentDelays(): Delays = _queue.value.current?.let { delaysFor(it.uri) }
        ?: run {
            val s = prefs.settings.value
            Delays(s.audioDelay, s.subDelay, s.videoDelay)
        }

    /** Set delays for the current item, its folder, the session, or as default. */
    fun setDelays(scope: DelayScope, delays: Delays) {
        val item = _queue.value.current ?: return
        when (scope) {
            DelayScope.File -> fileDelays[item.uri] = delays
            DelayScope.Folder -> folderDelays[item.uri.substringBeforeLast('/')] = delays
            DelayScope.Session -> sessionDelays = delays
            DelayScope.Default -> prefs.update {
                it.copy(audioDelay = delays.audio, subDelay = delays.sub, videoDelay = delays.video)
            }
        }
        controller.setDelays(delays.audio, delays.sub, delays.video)
        message("Delays set for ${scope.label.lowercase()}")
    }

    fun clearDelayScope() {
        val item = _queue.value.current ?: return
        fileDelays.remove(item.uri)
        folderDelays.remove(item.uri.substringBeforeLast('/'))
        sessionDelays = null
        val s = prefs.settings.value
        controller.setDelays(s.audioDelay, s.subDelay, s.videoDelay)
        message("Delay overrides cleared")
    }

    /** Apply effective delays whenever a new file is loaded. */
    private fun applyCurrentDelays() {
        val item = _queue.value.current ?: return
        val d = delaysFor(item.uri)
        controller.setDelays(d.audio, d.sub, d.video)
    }

    private val _coreState = MutableStateFlow(CoreUiState())
    val coreState: StateFlow<CoreUiState> = _coreState.asStateFlow()

    private val _shares = MutableStateFlow<List<Share>>(emptyList())
    val shares: StateFlow<List<Share>> = _shares.asStateFlow()

    /** Live DNS resolution of each share host, keyed by share id. */
    private val _resolvedIps = MutableStateFlow<Map<String, String>>(emptyMap())
    val resolvedIps: StateFlow<Map<String, String>> = _resolvedIps.asStateFlow()

    /** Resolve the host actually used for each share right now. */
    fun resolveShareHosts() {
        viewModelScope.launch {
            val list = _shares.value
            val resolved = withContext(Dispatchers.IO) {
                list.associate { share ->
                    val host = ShareDraft.splitHostPort(share.host).first
                    val ip = runCatching { InetAddress.getByName(host).hostAddress }.getOrNull()
                    share.id to ip
                }
            }
            _resolvedIps.value = resolved.filterValues { it != null }.mapValues { it.value!! }
        }
    }

    fun resolvedIpForUri(uri: String): String? {
        val id = uri.substringAfter("://", "").substringBefore('/')
        return _resolvedIps.value[id]
    }

    private val _history = MutableStateFlow<List<HistoryItem>>(emptyList())
    val history: StateFlow<List<HistoryItem>> = _history.asStateFlow()

    // Favourites are app-local (SharedPreferences), so they work offline and
    // for content:// items as well as network shares.
    private val _favourites = MutableStateFlow<List<Favourite>>(emptyList())
    val favourites: StateFlow<List<Favourite>> = _favourites.asStateFlow()

    private fun encodeScreen(s: Screen): String = when (s) {
        Screen.Home -> "home"
        Screen.Library -> "library"
        Screen.Shares -> "shares"
        Screen.Settings -> "settings"
        Screen.Player -> "player"
        is Screen.Browser -> "browser:" + JSONObject()
            .put("t", s.title).put("l", s.local).toString()
    }

    private fun decodeScreen(raw: String?): Screen? = try {
        when {
            raw == "home" -> Screen.Home
            raw == "library" -> Screen.Library
            raw == "shares" -> Screen.Shares
            raw == "settings" -> Screen.Settings
            raw == "player" -> Screen.Player
            raw?.startsWith("browser:") == true -> {
                val o = JSONObject(raw.removePrefix("browser:"))
                Screen.Browser(o.optString("t"), o.optBoolean("l"))
            }
            else -> null
        }
    } catch (_: Exception) {
        null
    }

    private fun encodeMedia(item: MediaItem): String = JSONObject()
        .put("u", item.uri).put("t", item.title).put("k", item.kind).put("c", item.viaCore).toString()

    private fun decodeMedia(raw: String?): MediaItem? = try {
        if (raw.isNullOrBlank()) null
        else {
            val o = JSONObject(raw)
            MediaItem(
                o.optString("u"), o.optString("t"),
                o.optString("k", "video"), o.optBoolean("c", true),
            )
        }
    } catch (_: Exception) {
        null
    }

    private val savedScreen = decodeScreen(savedState.get<String>("screen"))

    private val _screen = MutableStateFlow(savedScreen ?: initialScreen())
    val screen: StateFlow<Screen> = _screen.asStateFlow()

    private val navStack = java.util.ArrayDeque<Screen>()

    private fun saveNav() {
        val arr = org.json.JSONArray()
        navStack.forEach { arr.put(encodeScreen(it)) }
        savedState["nav"] = arr.toString()
    }

    /** Navigate forward, remembering where we came from. */
    private fun navigateTo(next: Screen) {
        val current = _screen.value
        if (current == next) return
        navStack.addLast(current)
        saveNav()
        _screen.value = next
    }

    /** System back: return to the previous in-app screen. Never exits to the
     *  launcher from Home. */
    fun goBack(): Boolean {
        val prev = navStack.pollLast() ?: return false
        saveNav()
        _screen.value = prev
        return true
    }

    fun clearNavStack() {
        navStack.clear()
        saveNav()
        browseHistory.clear()
    }

    /** Folder navigation history for network browse: (uri, title). Back must
     *  reload the parent listing, not merely restore an old title. */
    private val browseHistory = ArrayDeque<Pair<String, String>>()

    /** True when a back press was handled by going up one browse folder. */
    fun browserBack(): Boolean {
        val (uri, title) = browseHistory.removeLastOrNull() ?: return false
        _screen.value = Screen.Browser(title, local = false)
        loadCoreBrowse(uri)
        return true
    }

    private fun initialScreen(): Screen = when (prefs.settings.value.startupScreen) {
        "now-playing" -> if (PlayerHolder.peek()?.state?.value?.playing == true) Screen.Player else Screen.Home
        "library" -> Screen.Browser("Library", local = false)
        else -> Screen.Home
    }

    private val _browse = MutableStateFlow(BrowseUiState())
    val browse: StateFlow<BrowseUiState> = _browse.asStateFlow()

    // Library: the core's saved playlist plus the media we've played (history).
    private val _playlist = MutableStateFlow<List<app.bplay.data.PlaylistEntry>>(emptyList())
    val playlist: StateFlow<List<app.bplay.data.PlaylistEntry>> = _playlist.asStateFlow()

    /** Lazily-fetched metadata for library titles, keyed by "kind|title". */
    private val _libraryMeta = MutableStateFlow<Map<String, MediaMetadata>>(emptyMap())
    val libraryMeta: StateFlow<Map<String, MediaMetadata>> = _libraryMeta.asStateFlow()

    private val _queue = MutableStateFlow(QueueState())
    val queue: StateFlow<QueueState> = _queue.asStateFlow()

    private val _subtitles = MutableStateFlow<List<SubtitleRef>>(emptyList())
    val subtitles: StateFlow<List<SubtitleRef>> = _subtitles.asStateFlow()

    private val _resumePrompt = MutableStateFlow<ResumePrompt?>(null)
    val resumePrompt: StateFlow<ResumePrompt?> = _resumePrompt.asStateFlow()

    private val _hosts = MutableStateFlow<List<DiscoverHost>>(emptyList())
    val hosts: StateFlow<List<DiscoverHost>> = _hosts.asStateFlow()

    private val _discovering = MutableStateFlow(false)
    val discovering: StateFlow<Boolean> = _discovering.asStateFlow()

    /** Set when a guest SMB browse fails with an authentication error. */
    private val _authRequest = MutableStateFlow<PendingShareAuth?>(null)
    val authRequest: StateFlow<PendingShareAuth?> = _authRequest.asStateFlow()

    /** Friendly explanation when mpv cannot open the current item. */
    data class LoadError(
        val title: String,
        val message: String,
        val shareId: String? = null,
        val draft: ShareDraft? = null,
    )
    private val _loadError = MutableStateFlow<LoadError?>(null)
    val loadError: StateFlow<LoadError?> = _loadError.asStateFlow()

    /** Item whose load raised the credential dialog; retried after sign-in. */
    private var pendingAuthPlayback: MediaItem? = null

    /** Force the retried item to actually start once its file loads. */
    private var forcePlayOnLoad: Boolean = false

    fun dismissLoadError() { _loadError.value = null }

    /** Build an error that can offer to open the offending share's settings. */
    private fun loadError(title: String, message: String, uri: String): LoadError {
        val id = uri.substringAfter("://", "").substringBefore('/')
        val share = _shares.value.firstOrNull { it.id == id }
        return LoadError(
            title = title,
            message = message,
            shareId = id.takeIf { it.isNotBlank() },
            draft = share?.let { ShareDraft.fromShare(it) },
        )
    }

    /** Open the connection dialog so the user can fix the host/credentials. */
    fun checkShareSettings(err: LoadError) {
        val id = err.shareId ?: return
        _loadError.value = null
        pendingAuthPlayback = _queue.value.current
        _authRequest.value = PendingShareAuth(id, err.draft ?: ShareDraft())
    }

    fun goBackFromLoadError() {
        _loadError.value = null
        if (!goBack()) backFromPlayer()
    }

    /** A saved URI points at a share that no longer exists. */
    data class ShareFix(val oldId: String, val item: MediaItem?)
    private val _shareFix = MutableStateFlow<ShareFix?>(null)
    val shareFix: StateFlow<ShareFix?> = _shareFix.asStateFlow()

    fun dismissShareFix() { _shareFix.value = null }

    /** Open the connection dialog to re-create the missing share with its
     *  original id, which keeps RECENT/favourite URIs valid. */
    fun beginShareFixAdd(oldId: String) {
        _shareFix.value = null
        _authRequest.value = PendingShareAuth(oldId, ShareDraft(name = "Missing share"))
    }

    /** Point every saved URI at a different share and retry the current item. */
    fun remapShare(oldId: String, newId: String) {
        if (oldId == newId) { _shareFix.value = null; return }
        viewModelScope.launch {
            val prefix = "smb://$oldId/"
            val replacement = "smb://$newId/"
            fun mapUri(uri: String) =
                if (uri.startsWith(prefix)) replacement + uri.removePrefix(prefix) else uri

            // RECENT entries live in the core.
            for (h in _history.value) {
                val next = mapUri(h.uri)
                if (next == h.uri) continue
                runCatching { deleteHistoryData(h.uri, h.title) }
                runCatching { putHistoryData(next, h.title, h.pos, h.dur) }
            }
            prefs.update { s ->
                s.copy(favourites = s.favourites.map { it.copy(uri = mapUri(it.uri)) })
            }
            val q = _queue.value
            _queue.value = q.copy(items = q.items.map { it.copy(uri = mapUri(it.uri)) })
            _shareFix.value = null
            refreshHistory()
            refreshShares()
            message("Moved saved items to ${_shares.value.firstOrNull { it.id == newId }?.name ?: "the new share"}")
            if (_queue.value.current != null) {
                _screen.value = Screen.Player
                forcePlayOnLoad = true
                suppressResumePrompt = true
                playCurrent()
                controller.setPaused(false)
            }
        }
    }

    private val _messages = MutableSharedFlow<String>(extraBufferCapacity = 16)
    val messages: SharedFlow<String> = _messages.asSharedFlow()

    private val localStack = mutableListOf<DocumentFile>()

    init {
        val restoreMedia = decodeMedia(savedState.get<String>("media"))
        val restorePlayer = savedScreen == Screen.Player &&
            savedState.get<Boolean>("restore") == true && restoreMedia != null
        if (restorePlayer) savedState["restore"] = false
        runCatching {
            val a = org.json.JSONArray(savedState.get<String>("nav") ?: "[]")
            for (i in 0 until a.length()) decodeScreen(a.optString(i))?.let { navStack.addLast(it) }
        }

        PlayerHolder.sessionActive = true
        PlayerHolder.registerShell("compose", MainActivity::class.java)
        PlayerHolder.onNext = { next() }
        PlayerHolder.onPrev = { prev() }
        PlayerHolder.onClose = { leavePlayer() }
        startCore()
        viewModelScope.launch {
            prefs.settings.collect { s ->
                libraryMetadata.configure(
                    s.libraryInternetMetadata, s.libraryMetadataServer, s.libraryMetadataApiKey,
                )
                _favourites.value = s.favourites
            }
        }
        viewModelScope.launch {
            delay(1_000)
            if (BendApi.isReady()) runCatching {
                val s = prefs.settings.value
                BendApi.setConfig(
                    "bandwidth_kbps",
                    BandwidthLimit.applied(s.bandwidthLimitEnabled, s.bandwidthLimitKbps).toString(),
                )
                BendApi.setConfig("cache_refresh", if (s.cacheRefreshMode == "smooth") "1" else "0")
                BendApi.setConfig("cache_pace", paceConfigValue(s))
            }
        }
        startCacheCruise()
        // Bad container Duration: mpv holds on the last real frame instead of
        // reporting EOF. Detect a healthy-but-stuck playhead and correct once.
        viewModelScope.launch {
            var lastPos = 0.0
            var stableSince = System.currentTimeMillis()
            while (true) {
                delay(2_000)
                val s = controller.state.value
                val item = _queue.value.current
                val stuck = item != null && !s.paused && !s.ended &&
                    !s.buffering && s.duration > 0.0 && s.durationFix <= 0.0 &&
                    s.position > 120.0 && s.position < s.duration * 0.7 &&
                    kotlin.math.abs(s.position - lastPos) < 0.5
                if (!stuck) {
                    lastPos = s.position
                    stableSince = System.currentTimeMillis()
                } else if (System.currentTimeMillis() - stableSince >= 25_000L) {
                    rememberDurationFix(item!!.uri, s.position)
                    controller.setDurationFix(s.position)
                    message("Total time corrected")
                    lastPos = s.position
                    stableSince = System.currentTimeMillis()
                }
            }
        }
        viewModelScope.launch {
            _screen.collect { s ->
                savedState["screen"] = encodeScreen(s)
                if (s == Screen.Player && _queue.value.current != null) {
                    savedState["restore"] = true
                }
            }
        }
        viewModelScope.launch {
            _queue.collect { q ->
                q.current?.let { savedState["media"] = encodeMedia(it) }
            }
        }
        if (restorePlayer) {
            val target = restoreMedia!!
            viewModelScope.launch {
                delay(400)
                val h = _history.value.firstOrNull { it.uri == target.uri }
                pendingStart = h?.let { resumeTarget(it.pos, it.dur) } ?: 0.0
                suppressResumePrompt = true
                _queue.value = QueueState(listOf(target), 0)
                _screen.value = Screen.Player
                playCurrent()
            }
        } else if (savedScreen == null && prefs.settings.value.startupScreen == "library") {
            navigateTo(Screen.Library)
        }
    }

    // ------------------------------------------------------------------ core

    fun startCore() {
        viewModelScope.launch {
            _coreState.value = CoreUiState(CorePhase.Starting)
            val ok = withContext(Dispatchers.IO) { BendApi.start(context) }
            if (!ok) {
                _coreState.value = CoreUiState(
                    CorePhase.Offline,
                    error = "in-process Bend engine failed to start",
                )
                return@launch
            }
            val info = runCatching { BendApi.ping() }.getOrNull()
            _coreState.value = CoreUiState(CorePhase.Online, info = info)
            refreshShares()
            refreshHistory()
        }
    }

    // Ids removed in this session; a stale core response must not resurrect them.
    private val deletedIds = mutableSetOf<String>()

    /** Keep locally known shares that a stale core response failed to report. */
    private fun mergeShares(fresh: List<Share>): List<Share> {
        val freshIds = fresh.map { it.id }.toSet()
        val merged = fresh + _shares.value.filter { it.id !in freshIds && it.id !in deletedIds }
        // The core appends edited shares at the end; keep the UI order stable.
        return merged.sortedBy { it.name.lowercase(Locale.US) }
    }

    private val _shareLatencies = MutableStateFlow<Map<String, Long>>(emptyMap())
    val shareLatencies: StateFlow<Map<String, Long>> = _shareLatencies.asStateFlow()

    private val _hostLatencies = MutableStateFlow<Map<String, Long>>(emptyMap())
    val hostLatencies: StateFlow<Map<String, Long>> = _hostLatencies.asStateFlow()

    fun refreshShares() {
        if (!BendApi.isReady()) return
        viewModelScope.launch {
            runCatching { sharesData() }
                .onSuccess {
                    val merged = mergeShares(it)
                    _shares.value = merged
                    resolveShareHosts()
                    probeShareLatencies(merged)
                }
                .onFailure { message("shares: ${it.message}") }
        }
    }

    fun probeShareLatencies(list: List<Share> = _shares.value) {
        if (list.isEmpty()) return
        viewModelScope.launch {
            val measured = list.map { sh ->
                async(Dispatchers.IO) {
                    val ms = NetworkProbe.measureLatencyMs(sh.host, sh.scheme)
                    sh.id to (ms ?: -1L)
                }
            }.awaitAll().toMap()
            _shareLatencies.value = _shareLatencies.value + measured
        }
    }

    fun openShares() {
        navigateTo(Screen.Shares)
        refreshShares()
    }

    /** Off is unlimited. On reveals the slider and applies [kbps], never zero. */
    fun setBandwidthLimit(enabled: Boolean, kbps: Int = prefs.settings.value.bandwidthLimitKbps) {
        val stored = BandwidthLimit.snap(
            if (kbps >= BandwidthLimit.MIN) kbps else BandwidthLimit.DEFAULT,
        )
        prefs.update { it.copy(bandwidthLimitEnabled = enabled, bandwidthLimitKbps = stored) }
        pushBandwidth(BandwidthLimit.applied(enabled, stored))
    }

    private fun pushBandwidth(kbps: Int) {
        if (BendApi.isReady()) viewModelScope.launch {
            runCatching { BendApi.setConfig("bandwidth_kbps", kbps.toString()) }
        }
    }

    fun setCacheRefresh(mode: String, paceKbps: Int, fixed: Boolean = prefs.settings.value.cachePaceFixed) {
        prefs.update {
            it.copy(cacheRefreshMode = mode, cachePaceKbps = paceKbps, cachePaceFixed = fixed)
        }
        if (BendApi.isReady()) viewModelScope.launch {
            runCatching {
                BendApi.setConfig("cache_refresh", if (mode == "smooth") "1" else "0")
                BendApi.setConfig("cache_pace", paceConfigValue(prefs.settings.value))
            }
        }
    }

    /** kB/s written to the core. Cruise starts at full speed; a test pin uses the slider. */
    private fun paceConfigValue(s: Settings): String {
        val cruise = s.cacheRefreshMode == "smooth" && !s.cachePaceFixed
        return if (cruise) BendApi.CRUISE_FULL.toString() else s.cachePaceKbps.toString()
    }

    /**
     * While smooth cruise is playing a network file, compute the target read
     * rate through pure Bend (`core/cruise.bend`) and push `cache_pace`.
     */
    private fun startCacheCruise() {
        viewModelScope.launch {
            var integral = 0
            var lastSent = -1
            while (true) {
                delay(250)
                val s = prefs.settings.value
                val p = controller.state.value
                val network = p.mediaUrl.startsWith("bpsmb://") ||
                    p.mediaUrl.startsWith("bpftp://") ||
                    p.mediaUrl.startsWith("bpdav://")
                val active = s.cacheRefreshMode == "smooth" && !s.cachePaceFixed &&
                    network && p.playing && !p.paused && !p.ended
                if (!active) {
                    if (!network || s.cacheRefreshMode != "smooth" || s.cachePaceFixed) {
                        integral = 0
                        lastSent = -1
                    }
                    continue
                }
                if (!BendApi.isReady()) continue
                val consume = ((p.videoBitrate + p.audioBitrate) / 8.0 / 1000.0 *
                    p.speed.coerceAtLeast(0.1)).toInt()
                val step = BendApi.cruiseStep(
                    bufferMs = (p.cacheDuration.coerceAtLeast(0.0) * 1000.0).toInt(),
                    targetMs = (s.networkReadaheadSecs * 1000f).toInt(),
                    consumeKbps = consume,
                    integral = integral,
                )
                integral = step.integral
                val pace = step.pace
                if (lastSent >= 0 && kotlin.math.abs(pace - lastSent) < 48) continue
                runCatching { BendApi.setConfig("cache_pace", pace.toString()) }
                lastSent = pace
            }
        }
    }

    fun setHistoryEnabled(enabled: Boolean) {
        prefs.update { it.copy(historyEnabled = enabled) }
        if (!enabled) {
            _history.value = emptyList()
            if (BendApi.isReady()) viewModelScope.launch { runCatching { clearHistoryData() } }
        } else refreshHistory()
    }

    fun clearHistory() {
        _history.value = emptyList()
        if (BendApi.isReady()) viewModelScope.launch {
            runCatching { clearHistoryData() }
            message("History cleared")
        }
    }

    fun refreshHistory() {
        if (!BendApi.isReady()) return
        val s = prefs.settings.value
        if (!s.historyEnabled) {
            _history.value = emptyList()
            return
        }
        viewModelScope.launch {
            runCatching { historyData(50) }
                .onSuccess { items ->
                    var kept = dedupeHistory(items)
                    if (s.historyRetentionHours > 0) {
                        val cutoff = System.currentTimeMillis() -
                            s.historyRetentionHours * 3600L * 1000L
                        val expired = kept.filter { it.at > 0 && it.at < cutoff }
                        kept = kept.filterNot { it.at > 0 && it.at < cutoff }
                        expired.forEach { runCatching { deleteHistoryData(it.uri, it.title) } }
                    }
                    _history.value = kept
                }
        }
    }

    /**
     * RECENT lists media, not sessions. The core already collapses repeated
     * saves for one URI, but a share edit (add + delete) gives the same file a
     * new share id, and therefore a new URI. Key on the path inside the share
     * plus the title so those still collapse, newest first.
     */
    private fun dedupeHistory(items: List<HistoryItem>): List<HistoryItem> {
        val seen = HashSet<String>()
        return items.filter { seen.add(historyKey(it)) }
    }

    private fun historyKey(item: HistoryItem): String {
        val sep = item.uri.indexOf("://")
        val inside = if (sep >= 0) item.uri.substring(sep + 3) else item.uri
        val path = inside.substringAfter('/', "")
        return "$path|${item.title}"
    }

    /**
     * The core is file-backed and can briefly report a stale share list right
     * after a write. Keep re-reading until the expected record is visible.
     */
    private suspend fun refreshSharesAfterWrite(expectedId: String? = null, removedId: String? = null) {
        repeat(6) { attempt ->
            val list = runCatching { sharesData() }.getOrNull()
            if (list != null
                && (expectedId == null || list.any { it.id == expectedId })
                && (removedId == null || list.none { it.id == removedId })
            ) {
                _shares.value = mergeShares(list)
                return
            }
            if (attempt < 5) delay(250)
        }
        // Leave the current list alone if the core never reported a clean
        // state; a later refresh will pick it up without a visual flicker.
    }

    /**
     * The core can answer a stale share list right after a write. Verifying
     * through that list made saves fail (and the dialog stay open) even when
     * the write succeeded, so just write and trust the response.
     */
    private suspend fun storeShare(draft: ShareDraft): String = addShareData(draft)

    private fun shareFrom(id: String, d: ShareDraft) = Share(
        id = id, name = d.name, scheme = d.scheme,
        host = if (d.port.isBlank()) d.host else "${d.host}:${d.port}",
        hostName = d.host, share = d.share,
        path = d.path, user = d.user.ifBlank { null }, domain = d.domain.ifBlank { null },
        hasPass = d.pass.isNotEmpty(),
    )

    fun addShare(draft: ShareDraft, onDone: (Boolean, String) -> Unit) {
        viewModelScope.launch {
            try {
                val id = storeShare(draft)
                _shares.value = _shares.value + shareFrom(id, draft)
                onDone(true, "Share saved")
                delay(600)
                refreshSharesAfterWrite(expectedId = id)
            } catch (e: Exception) {
                onDone(false, e.message ?: "save failed")
                refreshShares()
            }
        }
    }

    /** Edit is add + verify + delete on the core (it has no update endpoint). */
    fun replaceShare(oldId: String, draft: ShareDraft, onDone: (Boolean, String) -> Unit) {
        viewModelScope.launch {
            try {
                // Add the replacement first so a failed write can't destroy the
                // only copy of the share the user was editing.
                val newId = storeShare(draft)
                val replacement = shareFrom(newId, draft)
                _shares.value = _shares.value.map { if (it.id == oldId) replacement else it }
                onDone(true, "Share updated")
                // Retire the old record in the background so the dialog closes at once.
                delay(600)
                runCatching { deleteShareData(oldId) }
                deletedIds += oldId
                refreshSharesAfterWrite(expectedId = newId, removedId = oldId)
            } catch (e: Exception) {
                onDone(false, e.message ?: "update failed")
                refreshShares()
            }
        }
    }

    fun deleteShare(share: Share) {
        viewModelScope.launch {
            try {
                deleteShareData(share.id)
                deletedIds += share.id
                _shares.value = _shares.value.filterNot { it.id == share.id }
                message("Deleted ${share.name}")
                refreshSharesAfterWrite(removedId = share.id)
            } catch (e: Exception) {
                message("Delete failed: ${e.message}")
            }
        }
    }

    fun testShare(draft: ShareDraft, onResult: (TestResult) -> Unit) {
        viewModelScope.launch {
            onResult(BendApi.testShare(draft))
        }
    }

    fun discover() {
        viewModelScope.launch {
            _discovering.value = true
            try {
                val found = BendApi.discoverHosts()
                _hosts.value = found
                if (found.isEmpty()) {
                    message("No LAN hosts found — add a share manually if you know its address")
                } else {
                    // Measure real TCP connect response time AFTER discovery completes
                    viewModelScope.launch {
                        val measured = found.map { h ->
                            async(Dispatchers.IO) {
                                val ms = NetworkProbe.measureLatencyMs(h.addr, h.kind)
                                "${h.addr}|${h.kind}" to (ms ?: -1L)
                            }
                        }.awaitAll().toMap()
                        _hostLatencies.value = _hostLatencies.value + measured
                    }
                }
            } catch (e: Exception) {
                message("Discovery failed: ${e.message}")
            } finally {
                _discovering.value = false
            }
        }
    }

    /**
     * Open a discovered SMB host the VLC way: try a guest session first. If the
     * server requires credentials, [loadCoreBrowse] raises [authRequest] and the
     * user gets a user/pass dialog instead of a dead end.
     */
    fun openDiscoveredHost(host: DiscoverHost) = openNetworkHost(host, "")

    fun openNetworkHost(host: DiscoverHost, shareName: String) {
        viewModelScope.launch {
            val draft = ShareDraft(
                name = host.name.ifBlank { host.addr },
                scheme = "smb",
                host = host.addr,
                share = shareName,
            )
            val id = try {
                addShareData(draft)
            } catch (e: Exception) {
                message("Could not open host: ${e.message}")
                return@launch
            }
            if (id.isBlank()) {
                message("Could not open host")
                return@launch
            }
            refreshShares()
            _authRequest.value = PendingShareAuth(id, draft)
            openBrowser("smb://$id/", draft.name)
        }
    }

    /** Retry the failed share with the credentials the user just entered. */
    fun submitShareCredentials(draft: ShareDraft, onDone: (Boolean, String) -> Unit) {
        val pending = _authRequest.value ?: return
        val retryItem = pendingAuthPlayback
        pendingAuthPlayback = null
        viewModelScope.launch {
            try {
                // Don't verify through /api/shares here: the core can return a
                // stale list right after a write and falsely report failure.
                // Reuse the original id so RECENT/favourite URIs stay valid.
                val newId = addShareData(draft, pending.oldId)
                _shares.value = _shares.value.filterNot { it.id == pending.oldId } +
                    shareFrom(newId, draft)
                _authRequest.value = null
                onDone(true, "Signed in")
                if (retryItem != null && retryItem.uri.startsWith("smb://", ignoreCase = true)) {
                    // Re-point the failed item at the new share id and retry it
                    // straight from the player instead of dropping the user in
                    // the browser.
                    val tail = retryItem.uri.substringAfter("://").substringAfter('/', "")
                    val newUri = "smb://$newId/$tail"
                    val q = _queue.value
                    _queue.value = q.copy(items = q.items.map {
                        if (it.uri == retryItem.uri) it.copy(uri = newUri) else it
                    })
                    _screen.value = Screen.Player
                    forcePlayOnLoad = true
                    // The file is already selected; don't put up the resume
                    // prompt a second time after the sign-in detour.
                    suppressResumePrompt = true
                    playCurrent()
                    controller.setPaused(false)
                } else {
                    openBrowser("smb://$newId/", draft.name)
                }
                refreshShares()
            } catch (e: Exception) {
                onDone(false, e.message ?: "Sign-in failed")
            }
        }
    }

    fun dismissAuthRequest() {
        _authRequest.value = null
        pendingAuthPlayback = null
    }

    private fun isAuthFailure(message: String): Boolean =
        message.contains("auth", ignoreCase = true) ||
            message.contains("credentials", ignoreCase = true) ||
            message.contains("session setup", ignoreCase = true) ||
            message.contains("smb1 server closed", ignoreCase = true)

    // --------------------------------------------------------------- browsing

    /** Restart the current item from the beginning (used by end-action buttons).
     * Reloading the file resets mpv's eof state so the ended overlay goes away. */
    fun replayCurrent() {
        val item = _queue.value.current ?: return
        viewModelScope.launch {
            val url = resolvePlaybackUrl(item) ?: return@launch
            _resumePrompt.value = null
            controller.setMedia(url, item.title, 0.0)
        }
    }

    // ------------------------------------------------------------------ casting

    /** Discover DLNA/UPnP renderers. Only called from an explicit user action. */
    fun scanCastDevices() {
        viewModelScope.launch { castController.discover() }
    }

    /** Cast the item currently in the queue to the selected renderer. */
    fun castCurrent() {
        val item = _queue.value.current ?: run {
            message("Nothing is playing")
            return
        }
        viewModelScope.launch {
            val uri = if (!item.viaCore) {
                item.uri
            } else {
                runCatching {
                    val info = BendApi.smbInfo(item.uri)
                    if ((info.scheme == "http" || info.scheme == "https") &&
                        info.user.isBlank() && info.pass.isBlank()
                    ) {
                        "${info.scheme}://${info.host}${PlayerHolder.nativePath(info)}"
                    } else null
                }.getOrNull()
            }
            if (uri == null) {
                message("Casting requires a direct HTTP URL")
                return@launch
            }
            // Avoid two copies of the same video playing at once.
            if (controller.state.value.playing) controller.setPaused(true)
            castController.play(uri, item.title)
        }
    }

    fun castPause() {
        viewModelScope.launch { castController.pause() }
    }

    fun castStop() {
        viewModelScope.launch { castController.stop() }
    }

    fun castSeek(seconds: Double) {
        viewModelScope.launch { castController.seek(seconds) }
    }

    // --------------------------------------------------------------- favourites

    private fun favouriteKey(uri: String, title: String): String {
        val sep = uri.indexOf("://")
        val inside = if (sep >= 0) uri.substring(sep + 3) else uri
        val path = inside.substringAfter('/', "")
        return "$path|$title"
    }

    fun isFavourite(uri: String, title: String): Boolean {
        val key = favouriteKey(uri, title)
        return _favourites.value.any { favouriteKey(it.uri, it.title) == key }
    }

    /** Add or remove a media file or folder from favourites. */
    fun toggleFavourite(uri: String, title: String, dir: Boolean = false, kind: String = "other") {
        val key = favouriteKey(uri, title)
        val current = _favourites.value
        if (current.any { favouriteKey(it.uri, it.title) == key }) {
            prefs.update { s ->
                s.copy(favourites = s.favourites.filterNot { favouriteKey(it.uri, it.title) == key })
            }
            message("Removed from favourites")
        } else {
            prefs.update { s ->
                s.copy(
                    favourites = s.favourites + Favourite(
                        uri = uri, title = title, kind = if (dir) "dir" else kind,
                        addedAt = System.currentTimeMillis(),
                    )
                )
            }
            message("Added to favourites")
        }
    }

    fun removeFavourite(fav: Favourite) {
        prefs.update { s -> s.copy(favourites = s.favourites.filterNot { it.uri == fav.uri && it.title == fav.title }) }
        message("Removed from favourites")
    }

    /** Open a favourited folder or play a favourited file. */
    fun openFavourite(fav: Favourite) {
        if (fav.kind == "dir" || fav.uri.endsWith("/")) {
            if (fav.uri.startsWith("content://")) {
                openLocalTree(android.net.Uri.parse(fav.uri))
            } else {
                openBrowser(fav.uri, fav.title)
            }
        } else {
            playHistory(HistoryItem(fav.uri, fav.title, 0.0, 0.0, 0L))
        }
    }

    fun openLibrary() {
        navigateTo(Screen.Library)
        refreshLibrary()
    }

    fun saveLibrary(lib: MediaLibrary) {
        prefs.update { s ->
            val exists = s.libraries.any { it.id == lib.id }
            val next = if (exists) s.libraries.map { if (it.id == lib.id) lib else it }
            else s.libraries + lib
            s.copy(libraries = next)
        }
        message("Saved library '${lib.name}'")
    }

    fun deleteLibrary(id: String) {
        prefs.update { s -> s.copy(libraries = s.libraries.filterNot { it.id == id }) }
        message("Library deleted")
    }

    suspend fun listSubfolders(uri: String): List<Entry> = runCatching {
        browseData(uri).entries.filter { it.dir }.sortedBy { it.name.lowercase(Locale.US) }
    }.getOrDefault(emptyList())

    fun openMediaLibrary(lib: MediaLibrary) {
        if (lib.folders.isEmpty()) {
            message("Add at least one folder to '${lib.name}'")
            return
        }
        if (lib.folders.size == 1) {
            openBrowser(lib.folders[0].uri, lib.name)
        } else {
            _browse.value = BrowseUiState(
                loading = false,
                uri = "library://${lib.id}/",
                entries = lib.folders.map { Entry(name = it.label, uri = it.uri, dir = true, kind = "dir") },
                crumbs = listOf(Crumb(lib.name, "library://${lib.id}/")),
            )
            navigateTo(Screen.Browser(lib.name, local = false))
        }
    }

    /** Refresh the playlist and library data from the core. */
    fun refreshLibrary() {
        viewModelScope.launch {
            runCatching { playlistData() }
                .onSuccess { _playlist.value = it }
                .onFailure { message("playlist: ${it.message}") }
        }
    }

    /** Add an item to the core's saved playlist. */
    fun addToPlaylist(item: MediaItem) {
        viewModelScope.launch {
            runCatching { playlistAddData(item) }
                .onSuccess {
                    message("Added to playlist")
                    refreshLibrary()
                }
                .onFailure { message("playlist: ${it.message}") }
        }
    }

    fun clearPlaylist() {
        viewModelScope.launch {
            runCatching { playlistClearData() }
                .onSuccess {
                    _playlist.value = emptyList()
                    message("Playlist cleared")
                }
                .onFailure { message("playlist: ${it.message}") }
        }
    }

    /** Fetch metadata for one library title if metadata is enabled. */
    fun lookupMetadata(title: String, kind: String) {
        val key = "$kind|$title"
        if (_libraryMeta.value.containsKey(key)) return
        viewModelScope.launch {
            val m = libraryMetadata.lookup(title, kind) ?: return@launch
            _libraryMeta.value = _libraryMeta.value + (key to m)
        }
    }

    suspend fun metadataArtwork(url: String) = libraryMetadata.artwork(url)

    fun openBrowser(uri: String, title: String) {
        val current = _screen.value
        if (current is Screen.Browser && !current.local) {
            // Going deeper inside the same share: remember where we came from
            // so back can reload the parent folder instead of just its title.
            val curUri = _browse.value.uri
            if (curUri.isNotBlank()) browseHistory.addLast(curUri to current.title)
            _screen.value = Screen.Browser(title, local = false)
        } else {
            // Entering browse from another screen: this is a real nav step.
            browseHistory.clear()
            navigateTo(Screen.Browser(title, local = false))
        }
        loadCoreBrowse(uri)
        if (!uri.startsWith("file", ignoreCase = true) && !uri.startsWith("content://", true)) {
            resolveShareHosts()
        }
    }

    private var browseJob: Job? = null
    private var browseGeneration: Int = 0

    /** Recently listed folders, used to show the old listing instantly while
     *  a fresh one loads (stale-while-revalidate). */
    private val browseCache = LinkedHashMap<String, BrowseResponse>()
    private val browseCacheAt = mutableMapOf<String, Long>()
    private val browseScroll = mutableMapOf<String, Int>()

    fun saveBrowseScroll(uri: String, index: Int) {
        browseScroll[uri] = index
    }

    fun savedBrowseScroll(uri: String): Int = browseScroll[uri] ?: 0

    /** Mark a network item as fully watched, like Jellyfin's played check. */
    fun markPlayed(entry: Entry) {
        viewModelScope.launch {
            val existing = _history.value.firstOrNull { it.uri == entry.uri }
            val duration = if ((existing?.dur ?: 0.0) > 0.0) existing!!.dur else 1.0
            runCatching { putHistoryData(entry.uri, entry.name, duration, duration) }
            refreshHistory()
            message("Marked as played")
        }
    }

    /** Corrected total time for a file whose container Duration is wrong. */
    private fun storedDurationFix(uri: String): Double {
        val fix = runCatching {
            JSONObject(prefs.settings.value.durationFixes).optDouble(uri, 0.0)
        }.getOrDefault(0.0)
        if (fix <= 0.0) return 0.0
        // Reject fixes learned from a premature EOF: the real length is in
        // history, and a fix far below it is a stalled playhead, not a
        // doubled container Duration (which is about half the real length).
        val known = _history.value.firstOrNull { it.uri == uri }?.dur ?: 0.0
        return if (known > 0.0 && fix < known * 0.4) 0.0 else fix
    }

    private fun rememberDurationFix(uri: String, seconds: Double) {
        if (uri.isBlank() || !seconds.isFinite() || seconds <= 0.0) return
        runCatching {
            val root = JSONObject(prefs.settings.value.durationFixes)
            root.put(uri, seconds)
            prefs.update { it.copy(durationFixes = root.toString()) }
        }
    }

    /** Some rips declare a doubled Duration in the container. mpv trusts it,
     *  but EOF arrives at the real end. Learn that end time once per file. */
    private fun learnTrueDuration() {
        val item = _queue.value.current ?: return
        // A network stream can end early because the server dropped the
        // session; that is not evidence of a wrong container duration.
        if (item.viaCore) return
        val s = controller.state.value
        val reported = if (s.durationFix > 0.0) s.durationFix else s.duration
        val actual = s.position
        // Only the clear doubled-Duration case: the container claims at
        // least 1.5x the time actually played. A few seconds short is normal
        // (trailers, rounding, an interrupted local play).
        if (actual > 120.0 && reported >= actual * 1.5) {
            rememberDurationFix(item.uri, actual)
        }
    }

    /** Remember / recall a chosen audio or subtitle track per media file. */
    fun rememberTrack(uri: String, kind: String, id: Int?) {
        if (uri.isBlank()) return
        val root = JSONObject(prefs.settings.value.trackPrefs)
        val entry = root.optJSONObject(uri) ?: JSONObject()
        if (id == null) entry.remove(kind) else entry.put(kind, id)
        root.put(uri, entry)
        prefs.update { it.copy(trackPrefs = root.toString()) }
    }

    fun storedTrack(uri: String, kind: String): Int? = runCatching {
        JSONObject(prefs.settings.value.trackPrefs)
            .optJSONObject(uri)?.opt(kind)?.let { value ->
                if (value is Number) value.toInt() else value.toString().toIntOrNull()
            }
    }.getOrNull()

    private fun loadCoreBrowse(uri: String, force: Boolean = false) {
        // A fresh listing costs a full SMB/FTP/WebDAV login plus a directory
        // query. Navigating back or re-entering a previously browsed folder
        // serves directly from cache; the Refresh button passes force = true
        // to re-list from the server on demand.
        val cached = browseCache[uri]
        if (!force && cached != null) {
            browseJob?.cancel()
            browseGeneration += 1
            // Touch LRU order
            browseCache.remove(uri)
            browseCache[uri] = cached
            _browse.value = BrowseUiState(
                uri = cached.uri,
                entries = cached.entries,
                crumbs = coreCrumbs(cached.uri),
            )
            return
        }
        // Rapid in/back/in/back navigation can leave several requests in
        // flight. Cancel older ones and ignore any result that is no longer
        // the newest, otherwise a late response bounces the listing back to
        // a folder the user already left.
        browseJob?.cancel()
        browseGeneration += 1
        val generation = browseGeneration
        // Show a recently cached listing immediately, then replace it with a
        // fresh one. This makes back/navigation feel instant.
        if (cached != null) {
            _browse.value = BrowseUiState(
                uri = cached.uri,
                entries = cached.entries,
                crumbs = coreCrumbs(cached.uri),
            )
        }
        browseJob = viewModelScope.launch {
            if (browseCache[uri] == null) {
                _browse.value = BrowseUiState(loading = true, uri = uri, crumbs = coreCrumbs(uri))
            }
            var last: Exception? = null
            // The core can briefly answer "unknown share" right after a write
            // (file-read race). Retry those transient failures before surfacing.
            repeat(3) { attempt ->
                try {
                    val r = browseData(uri)
                    if (generation != browseGeneration) return@launch
                    browseCache.remove(uri)
                    browseCache[uri] = r
                    browseCacheAt[uri] = SystemClock.elapsedRealtime()
                    if (browseCache.size > 60) {
                        val oldest = browseCache.keys.first()
                        browseCache.remove(oldest)
                        browseCacheAt.remove(oldest)
                    }
                    _browse.value = BrowseUiState(
                        uri = r.uri,
                        entries = r.entries,
                        crumbs = coreCrumbs(r.uri),
                    )
                    last = null
                    return@repeat
                } catch (e: Exception) {
                    last = e
                    val msg = e.message.orEmpty()
                    if (msg.contains("unknown share", ignoreCase = true) && attempt < 2) {
                        delay(250)
                    } else {
                        return@repeat
                    }
                }
            }
            if (generation != browseGeneration) return@launch
            if (last != null) {
                val msg = last?.message ?: "browse failed"
                raiseAuthPromptIfNeeded(uri, msg)
                _browse.value = BrowseUiState(
                    uri = uri,
                    crumbs = coreCrumbs(uri),
                    error = msg,
                )
            }
        }
    }

    /** Surface a credential dialog for an SMB share that refused guest access. */
    private fun raiseAuthPromptIfNeeded(uri: String, error: String) {
        if (!uri.startsWith("smb://", ignoreCase = true) || !isAuthFailure(error)) return
        val id = uri.substringAfter("://", "").substringBefore('/')
        if (id.isBlank()) return
        val pending = _authRequest.value
        if (pending != null && pending.oldId == id) return // dialog already showing
        val share = _shares.value.firstOrNull { it.id == id }
        if (share == null) {
            // On a cold start a resumed item can fail before the share list
            // has loaded. Refresh it, then raise the dialog rather than
            // swallowing the auth failure.
            viewModelScope.launch {
                refreshShares()
                val fresh = _shares.value.firstOrNull { it.id == id } ?: return@launch
                if (fresh.scheme == "smb" && _authRequest.value?.oldId != id) {
                    _authRequest.value = PendingShareAuth(id, ShareDraft.fromShare(fresh))
                }
            }
            return
        }
        if (share.scheme != "smb") return
        _authRequest.value = PendingShareAuth(id, ShareDraft.fromShare(share))
    }

    /** Show the right dialog for a failed stream check. Guarded so a parallel
     *  probe and mpv's own error event can't stack two dialogs. */
    private fun handleProbeFailure(item: MediaItem, probe: StreamProbe) {
        if (_loadError.value != null || _authRequest.value != null || _shareFix.value != null) return
        if (probe.message.contains("unknown share", ignoreCase = true)) {
            val oldId = item.uri.substringAfter("://", "").substringBefore('/')
            _shareFix.value = ShareFix(oldId, item)
        } else if (probe.isAuth && isAuthFailure(probe.message)) {
            pendingAuthPlayback = item
            raiseAuthPromptIfNeeded(item.uri, probe.message)
        } else {
            val (title, message) = when {
                probe.isTimeout -> "Connection timed out" to
                    "The server did not respond in time. Check that it is online and reachable, then try again."
                probe.code == 0 -> "Server unavailable" to
                    "Could not reach the server (${probe.message}). Check the connection and try again."
                else -> "Could not load this file" to probe.message
            }
            _loadError.value = loadError(title, message, item.uri)
        }
        revokeSmbToken()
        controller.stop()
    }

    /**
     * mpv only tells us "loading failed". Probe the stream once to find out
     * whether this is a credentials problem (open the connection dialog), a
     * timeout/offline server, or something else (friendly error dialog).
     */
    private fun handleLoadError(reason: String) {
        val item = _queue.value.current ?: return
        viewModelScope.launch {
            if (item.viaCore && !BendApi.isReady() && !retriedDeadCore) {
                retriedDeadCore = true
                if (withContext(Dispatchers.IO) { BendApi.start(context) }) {
                    playCurrent()
                    return@launch
                }
            }
            retriedDeadCore = false
            val probe = if (item.viaCore) {
                BendApi.probeStream(item.uri)
            } else null

            if (probe != null && probe.isAuth && isAuthFailure(probe.message)) {
                pendingAuthPlayback = item
                raiseAuthPromptIfNeeded(item.uri, probe.message)
                return@launch
            }

            val (title, message) = when {
                probe?.isTimeout == true -> "Connection timed out" to
                    "The server did not respond in time. Check that it is online and reachable, then try again."
                probe?.code == 0 -> "Server unavailable" to
                    "Could not reach the server (${probe.message}). Check the connection and try again."
                else -> "Could not play this file" to
                    (probe?.message?.takeIf { it.isNotBlank() && it != "HTTP 206" } ?: reason)
            }
            _loadError.value = loadError(title, message, item.uri)
        }
    }

    private fun shareName(uri: String): String {
        val id = uri.substringAfter("://", "").substringBefore('/')
        return _shares.value.firstOrNull { it.id == id }?.name ?: id
    }

    private fun coreCrumbs(uri: String): List<Crumb> {
        val schemeEnd = uri.indexOf("://")
        if (schemeEnd < 0) return listOf(Crumb(uri, uri))
        val rest = uri.substring(schemeEnd + 3)
        val slash = rest.indexOf('/')
        val id = if (slash < 0) rest else rest.substring(0, slash)
        val path = if (slash < 0) "" else rest.substring(slash + 1)
        val base = uri.substring(0, schemeEnd + 3) + id
        val crumbs = mutableListOf(Crumb(shareName(uri).ifBlank { id }, base))
        var acc = base
        path.split('/').filter { it.isNotEmpty() }.forEach { segment ->
            acc = "$acc/$segment"
            crumbs.add(Crumb(DisplayNames.humanize(segment), acc))
        }
        return crumbs
    }

    fun navigateCrumb(crumb: Crumb) {
        if (crumb.target.startsWith("local:")) {
            val index = crumb.target.removePrefix("local:").toIntOrNull() ?: return
            while (localStack.size > index + 1) localStack.removeAt(localStack.size - 1)
            loadLocal()
        } else {
            loadCoreBrowse(crumb.target)
        }
    }

    /** Navigate strictly to the parent directory (independent of history Back). */
    fun browseUpDirectory(): Boolean {
        val crumbs = _browse.value.crumbs
        if (crumbs.size < 2) return false
        navigateCrumb(crumbs[crumbs.size - 2])
        return true
    }

    fun openLocalTree(uri: Uri) {
        viewModelScope.launch {
            runCatching {
                context.contentResolver.takePersistableUriPermission(
                    uri, Intent.FLAG_GRANT_READ_URI_PERMISSION,
                )
            }
            prefs.localTreeUri = uri.toString()
            val root = DocumentFile.fromTreeUri(context, uri)
            if (root == null || !root.isDirectory) {
                message("Could not open folder")
                return@launch
            }
            localStack.clear()
            localStack.add(root)
            navigateTo(Screen.Browser(root.name ?: "Local files", local = true))
            loadLocal()
        }
    }

    fun reopenLocalTree(): Boolean {
        val raw = prefs.localTreeUri ?: return false
        openLocalTree(Uri.parse(raw))
        return true
    }

    private fun loadLocal() {
        val dir = localStack.lastOrNull() ?: return
        viewModelScope.launch {
            _browse.value = BrowseUiState(
                loading = true,
                crumbs = localStack.mapIndexed { i, d -> Crumb(d.name ?: "Folder", "local:$i") },
            )
            val entries = withContext(Dispatchers.IO) {
                runCatching {
                    dir.listFiles().map { f ->
                        val name = f.name ?: "?"
                        Entry(
                            name = name,
                            uri = f.uri.toString(),
                            dir = f.isDirectory,
                            size = f.length(),
                            kind = if (f.isDirectory) "dir" else kindForName(name),
                            mtime = f.lastModified() / 1000L,
                        )
                    }.sortedWith(
                        compareBy<Entry>({ !it.dir }, { it.name.lowercase(Locale.US) }),
                    )
                }
            }
            _browse.value = BrowseUiState(
                entries = entries.getOrDefault(emptyList()),
                crumbs = localStack.mapIndexed { i, d -> Crumb(d.name ?: "Folder", "local:$i") },
                error = entries.exceptionOrNull()?.message,
            )
        }
    }

    fun localParent(): Boolean {
        if (localStack.size <= 1) return false
        localStack.removeAt(localStack.size - 1)
        loadLocal()
        return true
    }

    fun reloadBrowse() {
        val browser = _screen.value as? Screen.Browser ?: return
        if (browser.local) {
            loadLocal()
        } else {
            val uri = _browse.value.uri
            if (uri.isNotBlank()) loadCoreBrowse(uri, force = true)
        }
    }

    fun localOpen(entry: Entry) {
        if (entry.dir) {
            viewModelScope.launch {
                val child = withContext(Dispatchers.IO) {
                    localStack.lastOrNull()?.findFile(entry.name)
                }
                if (child != null && child.isDirectory) {
                    localStack.add(child)
                    loadLocal()
                } else {
                    message("Cannot open folder")
                }
            }
        } else {
            playEntry(entry)
        }
    }

    // --------------------------------------------------------------- playback

    fun playEntry(entry: Entry) {
        if (entry.dir) return
        if (entry.uri.startsWith("content://")) {
            viewModelScope.launch {
                message("Opening local file…")
                val name = LocalMedia.displayName(context, Uri.parse(entry.uri)) ?: entry.name
                val pfd = withContext(Dispatchers.IO) {
                    LocalMedia.openFd(context, Uri.parse(entry.uri))
                }
                if (pfd == null) {
                    message("Could not read local file")
                    return@launch
                }
                val fd = pfd.detachFd()
                startPlayback(
                    listOf(MediaItem("bpfd://$fd", name, entry.kind, viaCore = false)),
                    0,
                )
            }
            return
        }

        val pool = if (entry.isPlayable) {
            _browse.value.entries.filter { it.isPlayable }
        } else {
            _browse.value.entries.filter { !it.dir && it.kind != "sub" }
        }
        val items = pool.map { MediaItem(it.uri, it.name, it.kind) }
        val idx = items.indexOfFirst { it.uri == entry.uri }
        if (idx >= 0) {
            startPlayback(items, idx)
        } else {
            startPlayback(listOf(MediaItem(entry.uri, entry.name, entry.kind)), 0)
        }
    }

    /** Cached frame captured during playback, if one exists. */
    fun historyThumbnail(item: HistoryItem): java.io.File? =
        historyThumbs.get(item.uri, item.title)

    /** Local frame for a browsed entry, so watched files never need a
     *  network probe just to draw their thumbnail while scrolling. */
    fun entryThumbnail(entry: app.bplay.data.Entry): java.io.File? =
        historyThumbs.get(entry.uri, entry.name)

    fun playHistory(item: HistoryItem) {
        val mode = prefs.settings.value.resumeMode
        // "Always" resumes straight away; "Ask" defers to the prompt in
        // playCurrent(); "Never" deliberately starts at zero.
        pendingStart = if (mode == "always") (resumeTarget(item.pos, item.dur) ?: 0.0) else 0.0
        suppressResumePrompt = mode != "ask"
        startPlayback(listOf(MediaItem(item.uri, item.title, kindForName(item.title))), 0)
    }

    /** Replay a RECENT item from the beginning, without the resume prompt. */
    fun playHistoryFromStart(item: HistoryItem) {
        pendingStart = 0.0
        suppressResumePrompt = true
        startPlayback(listOf(MediaItem(item.uri, item.title, kindForName(item.title))), 0)
    }

    /** Browse the folder that contains a RECENT item. */
    fun openHistoryDirectory(item: HistoryItem) {
        val cut = item.uri.lastIndexOf('/')
        if (cut <= 0) return
        val parent = item.uri.substring(0, cut)
        val uri = if (parent.endsWith("/")) parent else "$parent/"
        val id = item.uri.substringAfter("://", "").substringBefore('/')
        // The URI path is percent-encoded ("Season%201"); decode it before
        // using it as a human-readable folder title.
        val dir = DisplayNames.humanize(parent.substringAfterLast('/', ""))
        val share = _shares.value.firstOrNull { it.id == id }
        val title = when {
            dir.isNotBlank() && dir != id -> dir
            share != null -> share.name
            else -> "Files"
        }
        openBrowser(uri, title)
    }

    /** Open the folder containing the currently playing media. */
    fun openCurrentMediaDirectory() {
        val uri = _queue.value.current?.uri ?: run { backToHome(); return }
        if (uri.startsWith("content://") || uri.startsWith("file")) {
            backToHome()
            return
        }
        val cut = uri.lastIndexOf('/')
        if (cut <= 0) { backToHome(); return }
        val parent = uri.substring(0, cut)
        val dirUri = if (parent.endsWith("/")) parent else "$parent/"
        val id = uri.substringAfter("://", "").substringBefore('/')
        val dir = DisplayNames.humanize(parent.substringAfterLast('/', ""))
        val share = _shares.value.firstOrNull { it.id == id }
        val title = when {
            dir.isNotBlank() && dir != id -> dir
            share != null -> share.name
            else -> "Files"
        }
        endChipSession()
        openBrowser(dirUri, title)
    }

    fun removeHistory(item: HistoryItem) {
        viewModelScope.launch {
            try {
                deleteHistoryData(item.uri, item.title)
                val key = historyKey(item)
                _history.value = _history.value.filterNot { historyKey(it) == key }
            } catch (e: Exception) {
                message("Could not remove from history: ${e.message}")
            }
        }
    }

    /**
     * Where to resume from, or null to start over. Saves are written every few
     * seconds, so rewind by [resumeOverlap] to give the user a little context.
     */
    private fun resumeOverlap(): Double {
        val s = prefs.settings.value
        if (!s.resumePrerollEnabled) return 0.0
        return s.resumePrerollSecs.toDouble().coerceIn(0.0, 600.0)
    }

    private fun resumeTarget(pos: Double, dur: Double): Double? {
        if (pos <= 30.0) return null
        if (dur > 0.0 && dur - pos <= 15.0) return null
        return (pos - resumeOverlap()).coerceAtLeast(0.0)
    }

    /** Extension of the playing file, used by the "loop by file type" rule. */
    private fun mediaExtension(item: MediaItem): String {
        val name = item.title.takeIf { it.contains('.') }
            ?: item.uri.substringAfterLast('/', "")
        return name.substringAfterLast('.', "").trim().lowercase(Locale.getDefault())
    }

    /** Conditional loop rules are decided once mpv reports the real duration.
     *  Unconditional "single file" / "playlist" rules win over these. */
    private fun applyConditionalLoop() {
        val s = prefs.settings.value
        if (s.endAction != "auto") return
        val modes = s.loopModes
        if (modes.isEmpty() || modes.contains("file") || modes.contains("playlist")) return
        val item = _queue.value.current ?: return
        val byType = modes.contains("filetype") && mediaExtension(item).let { ext ->
            ext.isNotBlank() && s.loopFileTypes.split(',')
                .map { it.trim().removePrefix(".").lowercase(Locale.getDefault()) }
                .any { it.isNotBlank() && it == ext }
        }
        val dur = controller.state.value.duration
        val byLength = modes.contains("short") && dur > 0.0 && dur < s.loopShortSecs
        if (byType || byLength) controller.setLoopFile(true)
    }

    /** One-shot start position for the next [playCurrent]. */
    private var pendingStart: Double = 0.0

    /** Successful stream probes are reused briefly; each probe costs a full
     *  SMB connect/auth/open round-trip before playback can even start. */
    private val probeOkAt = mutableMapOf<String, Long>()

    /** Set when the caller already decided the start position (RECENT rows). */
    private var suppressResumePrompt: Boolean = false

    fun startPlayback(items: List<MediaItem>, index: Int) {
        if (items.isEmpty()) return
        val idx = index.coerceIn(0, items.size - 1)
        controller.prepareSwitch(items[idx].title)
        _queue.value = QueueState(items, idx)
        navigateTo(Screen.Player)
        playCurrent()
        startPlaybackService()
    }

    /** Appends items to the in-app queue, starting playback if it is idle. */
    fun enqueue(items: List<MediaItem>) {
        if (items.isEmpty()) return
        val q = _queue.value
        if (q.current == null) {
            startPlayback(items, 0)
            return
        }
        _queue.value = q.copy(items = q.items + items)
        message("Added ${items.size} item(s) to queue")
    }

    fun entryThumbUrl(entry: Entry): String? {
        if (entry.dir || entry.kind != "video") return null
        val uri = entry.uri
        return if (uri.startsWith("content://") || uri.startsWith("file")) uri else null
    }

    fun deleteLocalEntry(entry: Entry) {
        viewModelScope.launch {
            val ok = withContext(Dispatchers.IO) {
                runCatching {
                    DocumentFile.fromSingleUri(context, Uri.parse(entry.uri))?.delete() ?: false
                }.getOrDefault(false)
            }
            if (ok) {
                message("Deleted ${DisplayNames.humanize(entry.name)}")
                loadLocal()
            } else {
                message("Could not delete ${DisplayNames.humanize(entry.name)}")
            }
        }
    }

    /** One restart after the core dies mid-load, so the player does not sit
     *  on a refused connection. */
    private var retriedDeadCore = false

    private fun playCurrent() {
        val item = _queue.value.current ?: return
        controller.prepareSwitch(item.title)
        val startAt = pendingStart
        val skipPrompt = suppressResumePrompt
        pendingStart = 0.0
        suppressResumePrompt = false
        viewModelScope.launch {
            if (item.viaCore && !BendApi.isReady()) {
                if (!withContext(Dispatchers.IO) { BendApi.start(context) }) {
                    message("engine offline — network shares unavailable")
                    _screen.value = Screen.Home
                    return@launch
                }
            }
            val url = resolvePlaybackUrl(item)
            if (url == null) {
                message("core offline — network shares unavailable")
                _screen.value = Screen.Home
                return@launch
            }
            // A saved share with a user but no password cannot authenticate.
            // Ask before loading so a resume does not silently sit on a black
            // player with no explanation.
            if (item.viaCore && item.uri.startsWith("smb://", ignoreCase = true)) {
                val id = item.uri.substringAfter("://", "").substringBefore('/')
                val share = _shares.value.firstOrNull { it.id == id }
                if (share != null && share.scheme == "smb" &&
                    !share.user.isNullOrBlank() && !share.hasPass
                ) {
                    pendingAuthPlayback = item
                    _authRequest.value = PendingShareAuth(id, ShareDraft.fromShare(share))
                    controller.stop()
                    return@launch
                }
            }
            // Cruise must not inherit a saved test pace. Full speed until the
            // buffer loop has a bitrate sample, or the open rebuffers.
            if (item.viaCore) {
                val s = prefs.settings.value
                if (s.cacheRefreshMode == "smooth" && !s.cachePaceFixed) {
                    runCatching { BendApi.setConfig("cache_pace", BendApi.CRUISE_FULL.toString()) }
                }
            }
            _resumePrompt.value = null
            _loadError.value = null
            _subtitles.value = emptyList()

            // No preflight probe: it opens a second SMB connection that
            // competes with mpv's own stream and delays first frame. Failures
            // are diagnosed by handleLoadError() after mpv reports them.

            val action = prefs.settings.value.endAction
            if (!skipPrompt) {
                val modes = prefs.settings.value.loopModes
                controller.setLoopFile(
                    action == "loop" || (action == "auto" && modes.contains("file"))
                )
                controller.setLoopPlaylist(
                    action == "loop-playlist" || (action == "auto" && modes.contains("playlist"))
                )
            }
            controller.applySettings(effectiveSettings(item.uri))
            controller.setMedia(url, item.title, startAt)
            storedDurationFix(item.uri).takeIf { it > 0.0 }?.let { controller.setDurationFix(it) }
            applyRememberedAspect(item.uri)
            if (item.viaCore) {
                storedTrack(item.uri, "audio")?.let { controller.setAudioTrack(it) }
                storedTrack(item.uri, "sub")?.let { controller.setSubtitleTrack(it) }
                loadLyricsFor(item.uri)
            }
            applyCurrentDelays()
            val resumeMode = prefs.settings.value.resumeMode
            if (!skipPrompt && resumeMode != "never" && startAt <= 0.0) {
                val target = _history.value.firstOrNull { it.uri == item.uri }
                    ?.let { resumeTarget(it.pos, it.dur) }
                if (target != null) {
                    if (resumeMode == "always") controller.resumeAt(target)
                    else _resumePrompt.value = ResumePrompt(item, target)
                }
            }
            if (item.viaCore) loadSubtitles(item)
        }
    }

    private fun resolveUrl(item: MediaItem): String? {
        if (!item.viaCore) return item.uri
        return controller.state.value.mediaUrl.takeIf { it.isNotBlank() }
    }

    private suspend fun resolveNativeStreamUrl(uri: String, replaceActive: Boolean): String? =
        PlayerHolder.resolveNativeStreamUrl(uri, replaceActive)

    /**
     * Playback URL for a media item. Network files (SMB, FTP, WebDAV) are
     * handed directly to libmpv as seekable native streams (`bpsmb://`,
     * `bpftp://`, `bpdav://`) with zero loopback HTTP proxy.
     */
    private suspend fun resolvePlaybackUrl(item: MediaItem): String? {
        PlayerHolder.currentSourceUri = item.uri
        if (!item.viaCore) return item.uri
        return resolveNativeStreamUrl(item.uri, replaceActive = true)
    }

    private fun loadSubtitles(item: MediaItem) {
        viewModelScope.launch {
            // Don't compete with the video stream for the server's attention
            // during startup; subtitles can arrive a moment later.
            delay(5_000)
            try {
                val subs = BendApi.subtitles(item.uri)
                _subtitles.value = subs
                val s = prefs.settings.value
                if (s.autoExternalSubs && subs.isNotEmpty()) {
                    val bestName = BendApi.pickSubtitle(s.subLang, subs.map { it.name })
                    val match = bestName?.let { n -> subs.firstOrNull { it.name == n } }
                    if (match != null) {
                        resolveNativeStreamUrl(match.uri, replaceActive = false)?.let { url ->
                            controller.addSubtitle(url, select = true)
                        }
                    }
                }
            } catch (_: Exception) {
                // no subtitles is not an error
            }
        }
    }

    fun addExternalSubtitle(sub: SubtitleRef) {
        if (!BendApi.isReady()) {
            message("engine offline — subtitles unavailable")
            return
        }
        viewModelScope.launch {
            val url = resolveNativeStreamUrl(sub.uri, replaceActive = false)
            if (url == null) {
                message("Could not open subtitle")
            } else {
                controller.addSubtitle(url, select = true)
            }
        }
    }

    fun next() {
        if (prefs.settings.value.nextSkipChapters && controller.seekChapter(1)) {
            message("Next chapter")
            return
        }
        val q = _queue.value
        if (q.hasNext) {
            saveProgress()
            _queue.value = q.copy(index = q.index + 1)
            playCurrent()
        } else {
            message("End of queue")
        }
    }

    fun prev() {
        if (prefs.settings.value.nextSkipChapters && controller.state.value.position > 5.0) {
            if (controller.seekChapter(-1)) {
                message("Previous chapter")
                return
            }
        }
        val q = _queue.value
        if (controller.state.value.position > 5.0) {
            controller.seekTo(0.0)
        } else if (q.hasPrev) {
            saveProgress()
            _queue.value = q.copy(index = q.index - 1)
            playCurrent()
        } else {
            controller.seekTo(0.0)
        }
    }

    fun saveProgress() {
        val item = _queue.value.current ?: return
        val s = controller.state.value
        if (s.position < 3.0) return
        if (!BendApi.isReady()) return
        if (!item.viaCore) return
        if (!prefs.settings.value.historyEnabled) return
        viewModelScope.launch {
            runCatching { putHistoryData(item.uri, item.title, s.position, s.duration) }
        }
    }

    /** Capture a frame once playback actually starts, then refresh it
     * periodically (interval is user-configurable). Different items are
     * captured independently. */
    private fun onPlaybackStarted() {
        retriedDeadCore = false
        // A sign-in retry must not stay paused behind the resume prompt or
        // mpv's cache-pause state.
        if (forcePlayOnLoad) {
            forcePlayOnLoad = false
            controller.setPaused(false)
        }
        val item = _queue.value.current ?: return
        applyConditionalLoop()
        if (!item.viaCore) return
        val now = System.currentTimeMillis()
        val last = thumbnailCapturedAt[item.uri] ?: 0L
        val intervalMs = prefs.settings.value.thumbnailRefreshMinutes.coerceAtLeast(1) * 60L * 1000L
        val hasThumb = historyThumbs.get(item.uri, item.title) != null
        if (hasThumb && now - last < intervalMs) return
        viewModelScope.launch {
            delay(1_500)
            if (captureHistoryThumbnail(item)) thumbnailCapturedAt[item.uri] = System.currentTimeMillis()
        }
    }

    /** When the user pauses, grab the exact frame on screen and store it as
     * this item's thumbnail so now-playing, RECENT and other surfaces all use
     * a meaningful, up-to-date image. */
    private fun onPlaybackPaused() {
        val item = _queue.value.current ?: return
        if (!item.viaCore) return
        val now = System.currentTimeMillis()
        // Avoid a redundant capture immediately after the playback-start one.
        if (now - (thumbnailCapturedAt[item.uri] ?: 0L) < 2_000L) return
        viewModelScope.launch {
            if (captureHistoryThumbnail(item)) thumbnailCapturedAt[item.uri] = System.currentTimeMillis()
        }
    }

    /** Stored thumbnail for the item currently in the queue, used by the
     * home-screen now-playing card and any other surface that wants it. */
    fun nowPlayingThumbnail(): java.io.File? {
        val item = _queue.value.current ?: return null
        return historyThumbs.get(item.uri, item.title)
    }

    private val thumbnailCapturedAt = mutableMapOf<String, Long>()

    private suspend fun captureHistoryThumbnail(item: MediaItem): Boolean {
        // Prefer mpv's real current frame; fall back to the retriever-based
        // grab if the video output is unavailable (e.g. audio-only or no VO).
        val file = controller.captureCurrentFrame() ?: controller.screenshot() ?: return false
        val ok = withContext(Dispatchers.IO) {
            try {
                val bitmap = android.graphics.BitmapFactory.decodeFile(file.absolutePath)
                    ?: return@withContext false
                val w = bitmap.width.coerceAtMost(480).coerceAtLeast(1)
                val h = (bitmap.height.toDouble() * w / bitmap.width.coerceAtLeast(1))
                    .roundToInt().coerceAtLeast(1)
                val scaled = if (w != bitmap.width) {
                    android.graphics.Bitmap.createScaledBitmap(bitmap, w, h, true)
                } else bitmap
                val bytes = java.io.ByteArrayOutputStream().use { out ->
                    scaled.compress(android.graphics.Bitmap.CompressFormat.JPEG, 80, out)
                    out.toByteArray()
                }
                historyThumbs.put(item.uri, item.title, bytes)
                true
            } catch (_: Exception) {
                false
            } finally {
                runCatching { file.delete() }
            }
        }
        if (ok) ThumbnailCache.invalidate(item.uri)
        return ok
    }

    fun applyResume() {
        val prompt = _resumePrompt.value ?: return
        controller.resumeAt(prompt.position)
        _resumePrompt.value = null
    }

    fun dismissResume() {
        _resumePrompt.value = null
    }

    fun leavePlayer() {
        savedState["restore"] = false
        saveProgress()
        endChipSession()
        revokeSmbToken()
        controller.stop()
        _queue.value = QueueState()
        clearNavStack()
        _screen.value = Screen.Home
        stopPlaybackService()
        refreshHistory()
    }

    fun moveQueueItem(from: Int, to: Int) {
        val q = _queue.value
        if (from !in q.items.indices || to !in q.items.indices || from == to) return
        val mutable = q.items.toMutableList()
        val moved = mutable.removeAt(from)
        mutable.add(to, moved)
        val nextIdx = when (q.index) {
            from -> to
            in (minOf(from, to)..maxOf(from, to)) -> if (from < to) q.index - 1 else q.index + 1
            else -> q.index
        }
        _queue.value = QueueState(mutable, nextIdx)
    }

    fun removeQueueItem(index: Int) {
        val q = _queue.value
        if (index !in q.items.indices) return
        val mutable = q.items.toMutableList()
        mutable.removeAt(index)
        if (mutable.isEmpty()) {
            leavePlayer()
            message("Queue cleared")
            return
        }
        val nextIdx = when {
            index < q.index -> q.index - 1
            index == q.index -> q.index.coerceAtMost(mutable.lastIndex)
            else -> q.index
        }
        _queue.value = QueueState(mutable, nextIdx)
        if (index == q.index) playCurrent()
    }

    fun jumpToQueueIndex(index: Int) {
        val q = _queue.value
        if (index !in q.items.indices || index == q.index) return
        saveProgress()
        _queue.value = q.copy(index = index)
        playCurrent()
    }

    fun shuffleQueue() {
        val q = _queue.value
        if (q.items.size <= 1) return
        val cur = q.current
        val rest = q.items.filterIndexed { i, _ -> i != q.index }.shuffled()
        _queue.value = if (cur != null) QueueState(listOf(cur) + rest, 0) else QueueState(rest, 0)
        message("Queue shuffled")
    }

    fun clearQueue() {
        leavePlayer()
        message("Queue cleared")
    }

    /** Back from the player: return to the previous screen, keeping playback
     *  alive via the background service. */
    fun backFromPlayer() {
        savedState["restore"] = false
        saveProgress()
        endChipSession()
        if (!goBack()) {
            clearNavStack()
            _screen.value = Screen.Home
        }
        startPlaybackService()
        refreshHistory()
    }

    /** Fully stop playback when the app is being closed/dismissed. */
    fun closePlayback() {
        savedState["restore"] = false
        saveProgress()
        revokeSmbToken()
        PlayerHolder.peek()?.stop()
        _queue.value = QueueState()
        stopPlaybackService()
        PlayerHolder.release()
    }

    /** Go directly to Home from the player while keeping playback alive. */
    fun goHomeFromPlayer() {
        savedState["restore"] = false
        saveProgress()
        endChipSession()
        clearNavStack()
        _screen.value = Screen.Home
        startPlaybackService()
        refreshHistory()
    }

    fun backToHome() {
        savedState["restore"] = false
        clearNavStack()
        _screen.value = Screen.Home
        refreshHistory()
    }

    private val _settingsInitialTab = MutableStateFlow(1)
    val settingsInitialTab: StateFlow<Int> = _settingsInitialTab.asStateFlow()

    fun openSettings(tab: Int = 1) {
        _settingsInitialTab.value = tab
        navigateTo(Screen.Settings)
    }

    /** Open Settings from the player without stopping playback. */
    private val _settingsFromPlayer = MutableStateFlow(false)
    val settingsFromPlayer: StateFlow<Boolean> = _settingsFromPlayer.asStateFlow()
    fun openSettingsFromPlayer() {
        val st = PlayerHolder.peek()?.state?.value
        val isAudioNow = st != null && (st.audioOnly || !st.hasVideo)
        _settingsInitialTab.value = if (isAudioNow) 3 else 2
        _settingsFromPlayer.value = true
        navigateTo(Screen.Settings)
    }
    fun consumeSettingsFromPlayer() {
        _settingsFromPlayer.value = false
    }

    fun applyVideoSettings() {
        controller.applySettings(effectiveSettings())
    }

    private val _sessionChips = MutableStateFlow(ChipOverride())
    val sessionChips: StateFlow<ChipOverride> = _sessionChips.asStateFlow()

    /** Saved defaults, plus a file or session override when one is active. */
    fun effectiveSettings(uri: String? = _queue.value.current?.uri): Settings {
        val defaults = prefs.settings.value
        return PlayerChips.merge(defaults, PlayerChips.overlay(defaults, _sessionChips.value, uri))
    }

    fun setChipPersist(mode: String) {
        prefs.update { it.copy(chipPersist = mode) }
        _sessionChips.value = ChipOverride()
        applyVideoSettings()
        applyRememberedAspect()
    }

    /** Drop session chip changes when the player is closed. */
    private fun endChipSession() {
        if (PlayerChips.mode(prefs.settings.value) != PlayerChips.SESSION) return
        if (_sessionChips.value.isEmpty()) return
        _sessionChips.value = ChipOverride()
        applyVideoSettings()
        applyRememberedAspect()
    }

    private fun applyRememberedAspect(uri: String? = _queue.value.current?.uri) {
        val mode = PlayerChips.aspect(prefs.settings.value, _sessionChips.value, uri)
        if (controller.state.value.aspect != mode) controller.setAspect(mode)
    }

    private fun persistChip(transform: (ChipOverride) -> ChipOverride) {
        val defaults = prefs.settings.value
        val uri = _queue.value.current?.uri
        val base = PlayerChips.overlay(defaults, _sessionChips.value, uri)
        val next = PlayerChips.normalize(transform(base), defaults)
        when (PlayerChips.mode(defaults)) {
            PlayerChips.FILE -> {
                if (uri.isNullOrBlank()) return
                val map = PlayerChips.parse(defaults.chipFiles)
                if (next.isEmpty()) map.remove(uri) else {
                    map.remove(uri)
                    map[uri] = next
                }
                prefs.update { it.copy(chipFiles = PlayerChips.encode(PlayerChips.trim(map))) }
            }
            PlayerChips.PERMANENT -> Unit
            else -> _sessionChips.value = next
        }
    }

    /** Player toggle. On uses the safe hardware path; off is software decode. */
    fun setHardwareDecoding(enabled: Boolean) {
        val chosen = if (enabled) "auto-safe" else "off"
        if (PlayerChips.mode(prefs.settings.value) == PlayerChips.PERMANENT) {
            prefs.update { it.copy(hwdec = chosen) }
        } else {
            persistChip { it.copy(hwdec = chosen) }
        }
        applyVideoSettings()
        message(if (enabled) "Hardware decoding on" else "Software decoding")
    }

    /** Compress HDR video onto an SDR screen. Off clips highlights instead. */
    fun setToneMappingEnabled(enabled: Boolean) {
        if (PlayerChips.mode(prefs.settings.value) == PlayerChips.PERMANENT) {
            prefs.update { it.copy(toneMapHdr = enabled) }
        } else {
            persistChip { it.copy(toneMapHdr = enabled) }
        }
        applyVideoSettings()
        message(if (enabled) "Tone mapping on" else "Tone mapping off")
    }

    /** Expand SDR video onto an HDR screen. Off leaves it in SDR. */
    fun setInverseToneMappingEnabled(enabled: Boolean) {
        if (PlayerChips.mode(prefs.settings.value) == PlayerChips.PERMANENT) {
            prefs.update { it.copy(inverseToneMap = enabled) }
        } else {
            persistChip { it.copy(inverseToneMap = enabled) }
        }
        applyVideoSettings()
        message(if (enabled) "Inverse tone mapping on" else "Inverse tone mapping off")
    }

    /** Flatten a 3D video to one eye, or show the source layout unchanged. */
    fun toggleStereoFlatten() {
        val live = effectiveSettings()
        val info = Stereo3d.detect(controller.state.value, live)
        if (!info.is3d) return
        val flatten = live.stereoPlayAs2d
        if (PlayerChips.mode(prefs.settings.value) == PlayerChips.PERMANENT) {
            if (flatten) prefs.update { it.copy(stereoPlayAs2d = false, stereoOutput = info.layout) }
            else prefs.update { it.copy(stereoPlayAs2d = true) }
        } else if (flatten) {
            persistChip { it.copy(stereoPlayAs2d = false, stereoOutput = info.layout) }
        } else {
            persistChip { it.copy(stereoPlayAs2d = true) }
        }
        applyVideoSettings()
        message(if (flatten) "3D" else "3D->2D")
    }

    /** Advance SBS, TAB, AFR, A3D and pack the frame into that layout. */
    fun cycleStereoFormat() {
        val live = effectiveSettings()
        val info = Stereo3d.detect(controller.state.value, live)
        if (!info.is3d) return
        val output = Stereo3d.outputOf(live, info)
        val shown = Stereo3d.activeFormat(info, output)
        val next = Stereo3d.nextFormat(shown)
        if (PlayerChips.mode(prefs.settings.value) == PlayerChips.PERMANENT) {
            prefs.update { it.copy(stereoPlayAs2d = false, stereoOutput = next) }
        } else {
            persistChip { it.copy(stereoPlayAs2d = false, stereoOutput = next) }
        }
        applyVideoSettings()
        message(Stereo3d.conversionLabel(info, next))
    }

    /** Aspect chip and the aspect menu. Follows the player-toggle persistence. */
    fun setPlayerAspect(mode: String) {
        if (PlayerChips.mode(prefs.settings.value) == PlayerChips.PERMANENT) {
            prefs.update { it.copy(chipAspect = mode) }
        } else {
            persistChip { it.copy(aspect = mode) }
        }
        controller.setAspect(mode)
    }

    /** Apply a quality preset, keeping personal fields (language, seek, accent, sort). */
    fun applyQualityProfile(profile: QualityProfile) {
        prefs.update { QualityPresets.apply(it, profile) }
        applyVideoSettings()
        message("Applied ${profile.label}")
    }

    /** The current media, windowed to three seconds around its position. */
    fun currentPreview(): PreviewSource? {
        val item = _queue.value.current ?: return null
        val url = resolveUrl(item) ?: return null
        val pos = controller.state.value.position
        return PreviewSource(url, (pos - 1.5).coerceAtLeast(0.0), pos + 1.5)
    }

    // ---------------------------------------------------------------- shaders

    private val shaderDir: File
        get() = File(context.filesDir, "shaders").apply { mkdirs() }

    /** Copy a bundled shader in and add it to the chain. */
    fun addBuiltInShader(preset: BuiltInShader) {
        val existing = prefs.settings.value.shaders.firstOrNull { it.id == preset.id }
        if (existing != null) {
            if (!existing.enabled) setShaderEnabled(existing, true)
            return
        }
        viewModelScope.launch {
            try {
                val file = withContext(Dispatchers.IO) {
                    val out = File(shaderDir, preset.asset.substringAfterLast('/'))
                    context.assets.open(preset.asset).use { input ->
                        out.outputStream().use { output -> input.copyTo(output) }
                    }
                    out
                }
                val shader = Shader(
                    id = preset.id,
                    name = preset.name,
                    source = "asset://${preset.asset}",
                    path = file.absolutePath,
                    enabled = true,
                    builtIn = true,
                )
                prefs.update { it.copy(shaders = it.shaders + shader) }
                applyVideoSettings()
                message("Added ${preset.name}")
            } catch (e: Exception) {
                message("Could not add ${preset.name}: ${e.message}")
            }
        }
    }

    fun addShaderFromUrl(rawUrl: String) {
        val url = rawUrl.trim()
        if (!url.startsWith("http://") && !url.startsWith("https://")) {
            message("Enter an http(s) shader URL")
            return
        }
        // Reject SSRF targets (loopback, private/LAN, link-local) before any
        // connection is made. A shader URL comes from the user, not a remote
        // response, so public http(s) is allowed.
        when (val check = NetworkSafety.openSafe(url, allowLoopback = false, allowLan = false)) {
            is NetworkSafety.Check.Ok -> check.connection.disconnect()
            is NetworkSafety.Check.Rejected -> {
                message("Shader URL not allowed: ${check.reason}")
                return
            }
        }
        viewModelScope.launch {
            try {
                val (name, file) = withContext(Dispatchers.IO) { downloadShader(url) }
                addShaderEntry(name, url, file)
            } catch (e: Exception) {
                message("Shader download failed: ${e.message}")
            }
        }
    }

    fun addShaderFromUri(uri: Uri) {
        viewModelScope.launch {
            try {
                val (name, file) = withContext(Dispatchers.IO) { copyShader(uri) }
                addShaderEntry(name, uri.toString(), file)
            } catch (e: Exception) {
                message("Could not add shader: ${e.message}")
            }
        }
    }

    private fun addShaderEntry(name: String, source: String, file: File) {
        val shader = Shader(
            id = UUID.randomUUID().toString().take(8),
            name = name,
            source = source,
            path = file.absolutePath,
            enabled = true,
        )
        prefs.update { it.copy(shaders = it.shaders + shader) }
        applyVideoSettings()
        message("Added shader $name")
    }

    fun setShaderEnabled(shader: Shader, enabled: Boolean) {
        prefs.update { s ->
            s.copy(shaders = s.shaders.map { if (it.id == shader.id) it.copy(enabled = enabled) else it })
        }
        applyVideoSettings()
    }

    fun removeShader(shader: Shader) {
        prefs.update { s -> s.copy(shaders = s.shaders.filterNot { it.id == shader.id }) }
        if (!shader.builtIn) {
            // Only delete files inside our shader directory with a plain name.
            runCatching {
                val f = File(shader.path)
                val canonical = f.canonicalPath
                val root = shaderDir.canonicalPath
                if (canonical.startsWith(root + File.separator) &&
                    f.name.matches(Regex("[A-Za-z0-9._-]+"))
                ) f.delete()
            }
        }
        applyVideoSettings()
    }

    private fun downloadShader(url: String): Pair<String, File> {
        val conn = when (val check = NetworkSafety.openSafe(
            url, allowLoopback = false, allowLan = false,
            connectTimeout = 15_000, readTimeout = 30_000,
        )) {
            is NetworkSafety.Check.Ok -> check.connection
            is NetworkSafety.Check.Rejected -> throw IOException(check.reason)
        }
        try {
            val code = conn.responseCode
            if (code !in 200..299) throw IOException("HTTP $code")
            val base = url.substringBefore('?').substringAfterLast('/')
                .ifBlank { "shader.glsl" }
                .replace(Regex("[^A-Za-z0-9._-]"), "_")
                .let { if (it.endsWith(".glsl") || it.endsWith(".hook")) it else "$it.glsl" }
            val file = File(shaderDir, "${UUID.randomUUID().toString().take(8)}-$base")
            try {
                val maxBytes = 2 * 1024 * 1024
                conn.inputStream.use { input ->
                    file.outputStream().use { output ->
                        val buf = ByteArray(8192)
                        var total = 0
                        while (true) {
                            val n = input.read(buf)
                            if (n < 0) break
                            total += n
                            if (total > maxBytes) throw IOException("shader too large")
                            output.write(buf, 0, n)
                        }
                    }
                }
                if (file.length() == 0L) throw IOException("empty shader")
                return base to file
            } catch (e: Exception) {
                runCatching { file.delete() }
                throw e
            }
        } finally {
            conn.disconnect()
        }
    }

    private fun copyShader(uri: Uri): Pair<String, File> {
        val display = queryDisplayName(uri)?.takeIf { it.isNotBlank() } ?: "shader.glsl"
        val clean = display.replace(Regex("[^A-Za-z0-9._-]"), "_")
        val file = File(shaderDir, "${UUID.randomUUID().toString().take(8)}-$clean")
        context.contentResolver.openInputStream(uri)?.use { input ->
            file.outputStream().use { output -> input.copyTo(output) }
        } ?: throw IOException("could not open shader file")
        if (file.length() == 0L) {
            file.delete()
            throw IOException("empty shader")
        }
        return display to file
    }

    private fun queryDisplayName(uri: Uri): String? = runCatching {
        context.contentResolver
            .query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { c -> if (c.moveToFirst()) c.getString(0) else null }
    }.getOrNull()

    fun openIncoming(uri: Uri) {
        when (uri.scheme?.lowercase(Locale.US)) {
            "content" -> viewModelScope.launch {
                message("Opening shared file…")
                val name = LocalMedia.displayName(context, uri)
                    ?: "Shared media"
                val pfd = withContext(Dispatchers.IO) { LocalMedia.openFd(context, uri) }
                if (pfd == null) {
                    message("Could not read file")
                    return@launch
                }
                val fd = pfd.detachFd()
                startPlayback(
                    listOf(MediaItem("bpfd://$fd", name, kindForName(name), viaCore = false)),
                    0,
                )
            }
            "file" -> {
                val path = uri.path ?: return
                val name = File(path).name
                startPlayback(
                    listOf(MediaItem(path, name, kindForName(name), viaCore = false)),
                    0,
                )
            }
            "http", "https" -> openExternalUrl(uri.toString())
            "smb" -> {
                // smb://host[:port]/share[/path] — try guest, prompt on auth failure.
                val addr = uri.authority?.substringAfter('@') ?: return
                val share = uri.pathSegments.firstOrNull { it.isNotEmpty() }.orEmpty()
                openNetworkHost(DiscoverHost(name = addr, addr = addr), share)
            }
            else -> message("Unsupported intent: ${uri.scheme}")
        }
    }

    fun openExternalUrl(url: String) {
        if (url.isBlank()) return
        val name = DisplayNames.humanize(url).ifBlank { url }
        startPlayback(
            listOf(MediaItem(url, name, kindForName(name), viaCore = false)),
            0,
        )
    }

    /** Play a resolved bplay URI, used by the parallel SDF shell. */
    fun playUri(uri: String, title: String, kind: String) {
        if (uri.isBlank()) return
        val name = title.ifBlank { DisplayNames.humanize(uri) }
        startPlayback(listOf(MediaItem(uri, name, kind.ifBlank { "video" })), 0)
    }

    fun showPlayer() {
        if (_queue.value.current != null) {
            _screen.value = Screen.Player
        } else if (controller.state.value.mediaUrl.isNotBlank()) {
            _screen.value = Screen.Player
        }
    }

    // ---------------------------------------------------------------- service

    fun startPlaybackService() {
        PlaybackService.start(context)
    }

    fun stopPlaybackService() {
        PlaybackService.stop(context)
    }

    fun message(text: String) {
        _messages.tryEmit(text)
    }

    fun coreLogText(): String = BendApi.logText

    fun playerLogText(): String = runCatching { controller.logText }.getOrDefault("")

    /** Phase 6.2 live diagnostics snapshot for the Settings HUD. */
    fun diagnosticsText(): String {
        val s = controller.state.value
        val engine = app.bplay.engine.BPlayEngine.lastSnapshot
        return buildString {
            append("== engine ==\n")
            append(engine ?: "(engine not running)")
            append("\n\n== stream ==\n")
            append("cache-speed=").append("%.0f B/s".format(s.cacheSpeed)).append('\n')
            append("cache-duration=").append("%.1f s".format(s.cacheDuration)).append('\n')
            append("buffering=").append("%.0f%%".format(s.bufferingState)).append('\n')
            append("video-bitrate=").append("%.0f kb/s".format(s.videoBitrate / 1000.0)).append('\n')
            append("audio-bitrate=").append("%.0f kb/s".format(s.audioBitrate / 1000.0)).append('\n')
            append("hwdec=").append(s.hwdec.ifBlank { "-" }).append('\n')
            append("pos=").append("%.1f/%.1f".format(s.position, s.duration)).append('\n')
            append("playing=").append(s.playing).append(" paused=").append(s.paused)
                .append(" buffering=").append(s.buffering).append('\n')
            append("\n== core ==\n")
            append("phase=").append(_coreState.value.phase.name).append('\n')
            append(_coreState.value.info?.let { "info=${it.name} ${it.version} proto=${it.proto}\n" } ?: "")
            append("engine-start=").append(BendApi.isAvailable())
        }
    }

    override fun onCleared() {
        super.onCleared()
        PlayerHolder.unregisterShell("compose")
        PlayerHolder.sessionActive = false
        if (!PlayerHolder.hasActiveUi) {
            PlayerHolder.onNext = null
            PlayerHolder.onPrev = null
            PlayerHolder.onClose = null
            PlayerHolder.onPip = null
            PlayerHolder.peek()?.onEnded = null
        }
        if (!PlaybackService.active && !PlayerHolder.hasActiveUi) {
            PlayerHolder.release()
            BendApi.shutdown()
        }
    }
}
