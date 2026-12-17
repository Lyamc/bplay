package app.bplay.data

import android.content.Context
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale

/** Stream cap. Off sends 0 (unlimited) so the slider never has to sit on zero. */
object BandwidthLimit {
    const val MIN = 500
    const val MAX = 20_000
    const val DEFAULT = 8_000

    fun snap(kbps: Int): Int {
        val clamped = kbps.coerceIn(MIN, MAX)
        return ((clamped + 50) / 100) * 100
    }

    fun applied(enabled: Boolean, kbps: Int): Int = if (enabled) snap(kbps) else 0
}

data class Settings(
    val hwdec: String = "auto-safe",
    /**
     * How player chips (HW, HDR, 3D, aspect) remember a change.
     * file: that video. session: until the player is closed. permanent: new default.
     */
    val chipPersist: String = "session",
    /** Aspect treated as the default. "fit" keeps each video's own shape. */
    val chipAspect: String = "fit",
    /** JSON array of per-file chip overrides. */
    val chipFiles: String = "[]",
    val cacheMb: Int = 256,
    val subLang: String = "eng",
    val seekStep: Int = 10,
    val accent: String = "teal",
    val sort: String = "name",
    /** Library tab filter: Libraries, History, Playlists, or Favourites. */
    val libraryFilter: String = "Libraries",
    /** Network/local browse layout: auto (intelligent), list, or cards. */
    val browseView: String = "auto",
    /**
     * Long names in the browser.
     * scroll: slide through the name. wrap: show all of it on extra lines.
     * middle: keep the start and the end. cycle: swap the ends with the middle.
     */
    val browseNameMode: String = "scroll",
    /** How the core refills the network cache: bursty, or smooth cruise. */
    val cacheRefreshMode: String = "bursty",
    /** Test bitrate in kB/s. Used only while [cachePaceFixed] is on. */
    val cachePaceKbps: Int = 500,
    /** Smooth mode holds the read-ahead buffer unless this pins a test bitrate. */
    val cachePaceFixed: Boolean = false,
    /** JSON map: media URI -> {"audio": id, "sub": id} track preferences. */
    val trackPrefs: String = "{}",
    val skipIntro: Boolean = false,
    val autoExternalSubs: Boolean = true,
    val upscaler: String = "ewa_lanczos",
    val chromaUpscaler: String = "spline36",
    val downscaler: String = "spline36",
    val dither: String = "fruit",
    val deband: Boolean = false,
    val interpolation: Boolean = false,
    val tscale: String = "mitchell",
    val videoSync: String = "audio",
    // HDR / colour
    val toneMapping: String = "auto",
    val toneMappingExposure: Float = 0f,
    val hdrPeakDetect: String = "auto",
    val gamutMapping: String = "auto",
    val videoOutputLevels: String = "auto",
    /** Compress HDR into an SDR screen. Off clips highlights instead. */
    val toneMapHdr: Boolean = true,
    /** Expand SDR onto an HDR screen. Off leaves SDR video in SDR. */
    val inverseToneMap: Boolean = false,
    /** Show one eye of a 3D video. Off keeps the source layout or the chosen conversion. */
    val stereoPlayAs2d: Boolean = true,
    /** auto, or a forced layout: sbs, tab, afr, a3d. */
    val stereoLayout: String = "auto",
    /** Target layout when stereoPlayAs2d is off: sbs, tab, afr, a3d. */
    val stereoOutput: String = "sbs",
    /** left or right (top or bottom) eye for the 2D view. */
    val stereoMonoEye: String = "left",
    /** auto, half, or full side-by-side packing. */
    val stereoSbsWidth: String = "auto",
    val stereoSbsSwap: Boolean = false,
    /** auto, half, or full top-and-bottom packing. */
    val stereoTabHeight: String = "auto",
    val stereoTabSwap: Boolean = false,
    val stereoAfrSwap: Boolean = false,
    /** red-cyan, green-magenta, red-blue, or red-green. */
    val stereoAnaglyph: String = "red-cyan",
    val shaders: List<Shader> = emptyList(),
    val profile: String = QualityProfile.High.name,
    val lowPower: Boolean = false,
    val skipLoopFilter: String = "default",
    val frameDrop: String = "vo",
    val lavcFast: Boolean = false,
    val skipFrame: String = "default",
    val vdThreads: Int = 0,
    // App behaviour
    val appTextScale: Float = 1.0f,
    val scrollMomentum: Boolean = true,
    val scrollCarousel: Boolean = true,
    /** Carousel rebound/settle feel: "plush", "snappy", or "tight". */
    val scrollFeel: String = "plush",
    val gesturePlayerControls: Boolean = true,
    val showPlayerChips: Boolean = true,
    val playHoldTimeScale: Boolean = true,
    val timeScaleAllowReverse: Boolean = true,
    val timeScaleSticky: Boolean = false,
    val timeScaleMaxSpeed: Float = 4.0f,
    val timeScaleSensitivity: Float = 1.0f,
    val playInBackground: Boolean = true,
    val pauseOnBackground: Boolean = false,
    val pipOnBackground: Boolean = false,
    val autoPip: Boolean = false,
    /** Keep a now-playing bar on non-player screens instead of losing it. */
    val persistentMiniPlayer: Boolean = false,
    /** Where the persistent bar docks: "bottom" or "top". */
    val miniPlayerDock: String = "bottom",
    /** What to do with a saved playback position: "always", "ask" or "never". */
    val resumeMode: String = "always",
    /** Start this many seconds earlier than the saved position. */
    val resumePrerollEnabled: Boolean = true,
    val resumePrerollSecs: Float = 1.0f,
    /** Loop conditions applied when "End action" is auto. Any combination of
     *  "filetype", "short", "file" and "playlist"; empty means no looping. */
    val loopModes: Set<String> = setOf("filetype", "short"),
    /** Extensions eligible for the "filetype" loop condition (comma separated). */
    val loopFileTypes: String = "gif",
    /** Upper bound in seconds for the "short" loop condition. */
    val loopShortSecs: Int = 10,
    /** URI -> corrected duration in seconds. Some rips have a container
     *  Duration element that is wrong (often 2x); mpv reports that value. */
    val durationFixes: String = "{}",
    // A/V delays in seconds (applies to all playback by default)
    val audioDelay: Float = 0f,
    val subDelay: Float = 0f,
    val videoDelay: Float = 0f,
    val previewEnabled: Boolean = true,
    val previewExpanded: Boolean = false,
    val previewPinned: Boolean = true,
    val seekMode: String = "keyframe",
    val nextSkipChapters: Boolean = false,
    // Audio
    val volumeMax: Float = 130f,
    val audioTrackPolicy: String = "container",
    val audioLang: String = "eng",
    val audioCompression: String = "off",
    val stereoMode: String = "stereo",
    val eqEnabled: Boolean = false,
    val eqBass: Float = 0f,
    val eqMid: Float = 0f,
    val eqTreble: Float = 0f,
    val binaural: Boolean = false,
    val stereoWiden: Float = 0f,
    val audioLipsync: Boolean = true,
    val startMuted: Boolean = false,
    // Music display
    val musicShowCover: Boolean = true,
    val musicShowLyrics: Boolean = true,
    val musicVisualizer: String = "none",
    val musicShaderId: String = "",
    val visualizerShaders: List<Shader> = emptyList(),
    // Subtitle styling and selection
    val subTrackPolicy: String = "container",
    val subFontColor: String = "#FFFFFFFF",
    val subBgEnabled: Boolean = false,
    val subBgColor: String = "#FF808080",
    val subBgOpacity: Float = 1.0f,
    val subShadowEnabled: Boolean = false,
    val subShadowColor: String = "#FF000000",
    val subShadowOpacity: Float = 1.0f,
    val subShadowOffset: Float = 2f,
    val subOutlineSize: Float = 1.65f,
    val subFontSize: Float = 38f,
    val subBold: Boolean = false,
    val subItalic: Boolean = false,
    val subFixTiming: Boolean = false,
    val subContentReplace: String = "",
    val subContentWith: String = "",
    // Lyrics appearance
    val lyricFontSize: Float = 28f,
    val lyricColor: String = "#FFFFFFFF",
    val lyricOpacity: Float = 1.0f,
    val lyricBgEnabled: Boolean = false,
    val lyricBgColor: String = "#FF000000",
    val lyricBgOpacity: Float = 0.5f,
    val lyricShadowEnabled: Boolean = false,
    val lyricShadowColor: String = "#FF000000",
    val lyricShadowOpacity: Float = 1.0f,
    val lyricShadowRadius: Float = 4f,
    val lyricActiveColor: String = "#FF4DB6AC",
    val lyricInactiveColor: String = "#FFFFFFFF",
    val lyricBold: Boolean = false,
    val lyricItalic: Boolean = false,
    val lyricPosition: String = "bottom",
    val lyricAlign: String = "center",
    val lyricGpuEnabled: Boolean = false,
    val startupScreen: String = "home",
    val defaultSpeed: Float = 1.0f,
    val defaultPitchSemitones: Int = 0,
    val historyEnabled: Boolean = true,
    val historyRetentionHours: Int = 0,
    val networkCacheMode: String = "large",
    /** When false, the core stream is unlimited and the limit slider stays hidden. */
    val bandwidthLimitEnabled: Boolean = false,
    /** Used only while bandwidthLimitEnabled is true. Never the unlimited sentinel. */
    val bandwidthLimitKbps: Int = 8000,
    val networkReadaheadSecs: Float = 2f,
    // Now-playing display
    val nowPlayingMode: String = "thumbnail",
    val thumbnailRefreshMinutes: Int = 10,
    // Library / metadata
    val libraryInternetMetadata: Boolean = false,
    val libraryMetadataServer: String = "",
    val libraryMetadataApiKey: String = "",
    // Casting (DLNA / UPnP)
    val castEnabled: Boolean = false,
    val castDeviceUdn: String = "",
    // What happens when a video finishes
    val endAction: String = "auto",
    val endReturnDelaySecs: Float = 1.5f,
    val favourites: List<Favourite> = emptyList(),
    val libraries: List<MediaLibrary> = emptyList(),
    val allowSmb1: Boolean = false,
    val allowNtlmv1: Boolean = false,
)

class AppPrefs(context: Context) {
    private val legacy = context.getSharedPreferences("bplay_prefs", Context.MODE_PRIVATE)
    private val sp = BendPrefs(context, "settings").also { it.migrateFrom(legacy) }

    private val _settings = MutableStateFlow(read())
    val settings: StateFlow<Settings> = _settings

    private val undoLock = Any()
    private val undoStack = ArrayDeque<Settings>()
    private var lastEditKey: String = ""
    private var lastEditMs: Long = 0L
    private val _canUndo = MutableStateFlow(false)
    val canUndo: StateFlow<Boolean> = _canUndo

    /** Preference reads tolerate a value restored from JSON as a different
     *  numeric type (org.json turns "0.0" into an Integer). */
    private fun spFloat(key: String, default: Float): Float = when (val v = sp.all[key]) {
        is Number -> v.toFloat()
        is String -> v.toFloatOrNull() ?: default
        else -> default
    }

    private fun spInt(key: String, default: Int): Int = when (val v = sp.all[key]) {
        is Number -> v.toInt()
        is String -> v.toIntOrNull() ?: default
        else -> default
    }

    private fun read(): Settings {
        // Older installs persisted software decode (the Medium profile). Turn
        // hardware decode on once; later changes from the player or Settings stay.
        if (!sp.contains("hwdec_default_on")) {
            val current = sp.getString("hwdec", null)
            val editor = sp.edit().putBoolean("hwdec_default_on", true)
            if (current == null || current == "off") editor.putString("hwdec", "auto-safe")
            editor.apply()
        }
        // The old "Resume on open" switch meant "ask" when on, "never" when
        // off. Migrate it once so existing installs keep their behaviour.
        // The old "Loop by default" switch only looped the current file.
        if (!sp.contains("loop_modes_migrated")) {
            if (sp.getBoolean("loopByDefault", false)) {
                sp.edit().putString("loopModes", """["file"]""").apply()
            }
            sp.edit().putBoolean("loop_modes_migrated", true).apply()
        }
        if (!sp.contains("resume_mode_migrated")) {
            val legacy = sp.getBoolean("resumeOnOpen", true)
            sp.edit()
                .putString("resumeMode", if (legacy) "always" else "never")
                .putBoolean("resume_mode_migrated", true)
                .apply()
        }
        // Resuming straight away is now the default. Move installs that were
        // still on the old "ask" default once; an explicit later choice sticks.
        if (!sp.contains("resume_always_migrated")) {
            if (sp.getString("resumeMode", null) == "ask") {
                sp.edit().putString("resumeMode", "always").apply()
            }
            sp.edit().putBoolean("resume_always_migrated", true).apply()
        }
        return Settings(
        hwdec = sp.getString("hwdec", "auto-safe") ?: "auto-safe",
        chipPersist = sp.getString("chipPersist", "session") ?: "session",
        chipAspect = sp.getString("chipAspect", "fit") ?: "fit",
        chipFiles = sp.getString("chipFiles", "[]") ?: "[]",
        cacheMb = spInt("cacheMb", 256),
        subLang = sp.getString("subLang", "eng") ?: "eng",
        seekStep = spInt("seekStep", 10),
        accent = sp.getString("accent", "teal") ?: "teal",
        sort = sp.getString("sort", "name") ?: "name",
        libraryFilter = sp.getString("libraryFilter", "Libraries") ?: "Libraries",
        browseView = sp.getString("browseView", "auto") ?: "auto",
        browseNameMode = sp.getString("browseNameMode", "scroll") ?: "scroll",
        cacheRefreshMode = sp.getString("cacheRefreshMode", "bursty") ?: "bursty",
        cachePaceKbps = spInt("cachePaceKbps", 500),
        cachePaceFixed = sp.getBoolean("cachePaceFixed", false),
        trackPrefs = sp.getString("trackPrefs", "{}") ?: "{}",
        skipIntro = sp.getBoolean("skipIntro", false),
        autoExternalSubs = sp.getBoolean("autoExternalSubs", true),
        upscaler = sp.getString("upscaler", "ewa_lanczos") ?: "ewa_lanczos",
        chromaUpscaler = sp.getString("chromaUpscaler", "spline36") ?: "spline36",
        downscaler = sp.getString("downscaler", "spline36") ?: "spline36",
        dither = when (val d = sp.getString("dither", "fruit") ?: "fruit") { "yes", "random" -> "fruit"; else -> d },
        deband = sp.getBoolean("deband", false),
        interpolation = sp.getBoolean("interpolation", false),
        tscale = sp.getString("tscale", "mitchell") ?: "mitchell",
        videoSync = sp.getString("videoSync", "audio") ?: "audio",
        toneMapping = sp.getString("toneMapping", "auto") ?: "auto",
        toneMappingExposure = spFloat("toneMappingExposure", 0f),
        hdrPeakDetect = sp.getString("hdrPeakDetect", "auto") ?: "auto",
        gamutMapping = sp.getString("gamutMapping", "auto") ?: "auto",
        videoOutputLevels = sp.getString("videoOutputLevels", "auto") ?: "auto",
        toneMapHdr = sp.getBoolean("toneMapHdr", true),
        inverseToneMap = sp.getBoolean("inverseToneMap", false),
        stereoPlayAs2d = sp.getBoolean("stereoPlayAs2d", true),
        stereoLayout = sp.getString("stereoLayout", "auto") ?: "auto",
        stereoOutput = sp.getString("stereoOutput", "sbs") ?: "sbs",
        stereoMonoEye = sp.getString("stereoMonoEye", "left") ?: "left",
        stereoSbsWidth = sp.getString("stereoSbsWidth", "auto") ?: "auto",
        stereoSbsSwap = sp.getBoolean("stereoSbsSwap", false),
        stereoTabHeight = sp.getString("stereoTabHeight", "auto") ?: "auto",
        stereoTabSwap = sp.getBoolean("stereoTabSwap", false),
        stereoAfrSwap = sp.getBoolean("stereoAfrSwap", false),
        stereoAnaglyph = sp.getString("stereoAnaglyph", "red-cyan") ?: "red-cyan",
        shaders = parseShaders(sp.getString("shaders", null)),
        profile = sp.getString("profile", QualityProfile.High.name) ?: QualityProfile.High.name,
        lowPower = sp.getBoolean("lowPower", false),
        skipLoopFilter = sp.getString("skipLoopFilter", "default") ?: "default",
        frameDrop = sp.getString("frameDrop", "vo") ?: "vo",
        lavcFast = sp.getBoolean("lavcFast", false),
        skipFrame = sp.getString("skipFrame", "default") ?: "default",
        vdThreads = spInt("vdThreads", 0),
        appTextScale = spFloat("appTextScale", 1.0f),
        playInBackground = sp.getBoolean("playInBackground", true),
        pauseOnBackground = sp.getBoolean("pauseOnBackground", false),
        pipOnBackground = sp.getBoolean("pipOnBackground", false),
        autoPip = sp.getBoolean("autoPip", false),
        persistentMiniPlayer = sp.getBoolean("persistentMiniPlayer", false),
        miniPlayerDock = sp.getString("miniPlayerDock", "bottom") ?: "bottom",
        resumeMode = sp.getString("resumeMode", "always") ?: "always",
        resumePrerollEnabled = sp.getBoolean("resumePrerollEnabled", true),
        resumePrerollSecs = spFloat("resumePrerollSecs", 1.0f),
        loopModes = sp.getString("loopModes", null)?.let { parseStringSet(it) }
            ?: setOf("filetype", "short"),
        loopFileTypes = sp.getString("loopFileTypes", "gif") ?: "gif",
        loopShortSecs = spInt("loopShortSecs", 10),
        durationFixes = sp.getString("durationFixes", "{}") ?: "{}",
        audioDelay = spFloat("audioDelay", 0f),
        subDelay = spFloat("subDelay", 0f),
        videoDelay = spFloat("videoDelay", 0f),
        previewEnabled = sp.getBoolean("previewEnabled", true),
        previewExpanded = sp.getBoolean("previewExpanded", false),
        previewPinned = sp.getBoolean("previewPinned", true),
        scrollMomentum = sp.getBoolean("scrollMomentum", true),
        scrollCarousel = sp.getBoolean("scrollCarousel", true),
        scrollFeel = sp.getString("scrollFeel", "plush") ?: "plush",
        gesturePlayerControls = sp.getBoolean("gesturePlayerControlsV2", true),
        showPlayerChips = sp.getBoolean("showPlayerChips", true),
        playHoldTimeScale = sp.getBoolean("playHoldTimeScale", true),
        timeScaleAllowReverse = sp.getBoolean("timeScaleAllowReverse", true),
        timeScaleSticky = sp.getBoolean("timeScaleSticky", false),
        timeScaleMaxSpeed = spFloat("timeScaleMaxSpeed", 4.0f),
        timeScaleSensitivity = spFloat("timeScaleSensitivity", 1.0f),
        seekMode = sp.getString("seekMode", "keyframe") ?: "keyframe",
        nextSkipChapters = sp.getBoolean("nextSkipChapters", false),
        volumeMax = spFloat("volumeMax", 130f),
        audioTrackPolicy = sp.getString("audioTrackPolicy", "container") ?: "container",
        audioLang = sp.getString("audioLang", "eng") ?: "eng",
        audioCompression = sp.getString("audioCompression", "off") ?: "off",
        stereoMode = sp.getString("stereoMode", "stereo") ?: "stereo",
        eqEnabled = sp.getBoolean("eqEnabled", false),
        eqBass = spFloat("eqBass", 0f),
        eqMid = spFloat("eqMid", 0f),
        eqTreble = spFloat("eqTreble", 0f),
        binaural = sp.getBoolean("binaural", false),
        stereoWiden = spFloat("stereoWiden", 0f),
        audioLipsync = sp.getBoolean("audioLipsync", true),
        startMuted = sp.getBoolean("startMuted", false),
        musicShowCover = sp.getBoolean("musicShowCover", true),
        musicShowLyrics = sp.getBoolean("musicShowLyrics", true),
        musicVisualizer = sp.getString("musicVisualizer", "none") ?: "none",
        musicShaderId = sp.getString("musicShaderId", "") ?: "",
        visualizerShaders = parseShaders(sp.getString("visualizerShaders", null)),
        subTrackPolicy = sp.getString("subTrackPolicy", "container") ?: "container",
        subFontColor = sp.getString("subFontColor", "#FFFFFFFF") ?: "#FFFFFFFF",
        subBgEnabled = sp.getBoolean("subBgEnabled", false),
        subBgColor = sp.getString("subBgColor", "#FF808080") ?: "#FF808080",
        subBgOpacity = spFloat("subBgOpacity", 1.0f),
        subShadowEnabled = sp.getBoolean("subShadowEnabled", false),
        subShadowColor = sp.getString("subShadowColor", "#FF000000") ?: "#FF000000",
        subShadowOpacity = spFloat("subShadowOpacity", 1.0f),
        subShadowOffset = spFloat("subShadowOffset", 2f),
        subOutlineSize = spFloat("subOutlineSize", 1.65f),
        subFontSize = spFloat("subFontSize", 38f),
        subBold = sp.getBoolean("subBold", false),
        subItalic = sp.getBoolean("subItalic", false),
        subFixTiming = sp.getBoolean("subFixTiming", false),
        subContentReplace = sp.getString("subContentReplace", "") ?: "",
        subContentWith = sp.getString("subContentWith", "") ?: "",
        lyricFontSize = spFloat("lyricFontSize", 28f),
        lyricColor = sp.getString("lyricColor", "#FFFFFFFF") ?: "#FFFFFFFF",
        lyricOpacity = spFloat("lyricOpacity", 1.0f),
        lyricBgEnabled = sp.getBoolean("lyricBgEnabled", false),
        lyricBgColor = sp.getString("lyricBgColor", "#FF000000") ?: "#FF000000",
        lyricBgOpacity = spFloat("lyricBgOpacity", 0.5f),
        lyricShadowEnabled = sp.getBoolean("lyricShadowEnabled", false),
        lyricShadowColor = sp.getString("lyricShadowColor", "#FF000000") ?: "#FF000000",
        lyricShadowOpacity = spFloat("lyricShadowOpacity", 1.0f),
        lyricShadowRadius = spFloat("lyricShadowRadius", 4f),
        lyricActiveColor = sp.getString("lyricActiveColor", "#FF4DB6AC") ?: "#FF4DB6AC",
        lyricInactiveColor = sp.getString("lyricInactiveColor", "#FFFFFFFF") ?: "#FFFFFFFF",
        lyricBold = sp.getBoolean("lyricBold", false),
        lyricItalic = sp.getBoolean("lyricItalic", false),
        lyricPosition = sp.getString("lyricPosition", "bottom") ?: "bottom",
        lyricAlign = sp.getString("lyricAlign", "center") ?: "center",
        lyricGpuEnabled = sp.getBoolean("lyricGpuEnabled", false),
        startupScreen = sp.getString("startupScreen", "home") ?: "home",
        defaultSpeed = spFloat("defaultSpeed", 1.0f),
        defaultPitchSemitones = spInt("defaultPitchSemitones", 0),
        historyEnabled = sp.getBoolean("historyEnabled", true),
        historyRetentionHours = spInt("historyRetentionHours", 0),
        networkCacheMode = sp.getString("networkCacheMode", "large") ?: "large",
        bandwidthLimitEnabled = if (sp.contains("bandwidthLimitEnabled")) {
            sp.getBoolean("bandwidthLimitEnabled", false)
        } else {
            // Older builds stored 0 as "unlimited" and any other value as a cap.
            spInt("bandwidthLimitKbps", 0) > 0
        },
        bandwidthLimitKbps = spInt("bandwidthLimitKbps", 0).let { stored ->
            if (stored >= BandwidthLimit.MIN) stored else BandwidthLimit.DEFAULT
        },
        networkReadaheadSecs = spFloat("networkReadaheadSecs", 2f),
        nowPlayingMode = sp.getString("nowPlayingMode", "thumbnail") ?: "thumbnail",
        thumbnailRefreshMinutes = spInt("thumbnailRefreshMinutes", 10),
        libraryInternetMetadata = sp.getBoolean("libraryInternetMetadata", false),
        libraryMetadataServer = sp.getString("libraryMetadataServer", "") ?: "",
        libraryMetadataApiKey = sp.getString("libraryMetadataApiKey", "") ?: "",
        castEnabled = sp.getBoolean("castEnabled", false),
        castDeviceUdn = sp.getString("castDeviceUdn", "") ?: "",
        endAction = sp.getString("endAction", "auto") ?: "auto",
        endReturnDelaySecs = spFloat("endReturnDelaySecs", 1.5f),
        favourites = parseFavourites(sp.getString("favourites", null)),
        libraries = parseLibraries(sp.getString("libraries", null)),
        allowSmb1 = sp.getBoolean("allowSmb1", false),
        allowNtlmv1 = sp.getBoolean("allowNtlmv1", false),
        )
    }

    /** Raw preference values, used by settings backup/export. */
    fun snapshot(): Map<String, Any?> = sp.all.toMap()

    /** Restore raw values. [clear] drops everything not present in [values]. */
    fun restore(values: Map<String, Any?>, clear: Boolean = false) {
        val editor = sp.edit()
        if (clear) editor.clear()
        values.forEach { (key, value) ->
            when (value) {
                is String -> editor.putString(key, value)
                is Int -> editor.putInt(key, value)
                is Boolean -> editor.putBoolean(key, value)
                is Float -> editor.putFloat(key, value)
                is Long -> editor.putLong(key, value)
                is Set<*> -> editor.putStringSet(key, value.filterIsInstance<String>().toSet())
            }
        }
        editor.apply()
        _settings.value = read()
    }

    /** Re-read the store (another activity may have written settings). */
    fun reload() {
        sp.reload()
        _settings.value = read()
    }

    /**
     * Undo the most recent settings change (up to 40 steps). Returns the
     * restored [Settings] snapshot, or null if there is nothing to undo.
     */
    fun undo(): Settings? {
        val prev = synchronized(undoLock) {
            if (undoStack.isEmpty()) return null
            val item = undoStack.removeLast()
            lastEditKey = ""
            lastEditMs = 0L
            _canUndo.value = undoStack.isNotEmpty()
            item
        }
        persist(prev)
        return prev
    }

    /**
     * Reset all adjustable settings back to factory defaults while keeping
     * user data (favourites, custom shaders, per-file track/duration memory).
     * Pushes the previous state onto the undo stack so the reset itself can
     * be undone in one tap.
     */
    fun resetAdjustableToDefaults(): Settings {
        update(coalesceKey = "reset_all") { cur ->
            Settings(
                favourites = cur.favourites,
                libraries = cur.libraries,
                shaders = cur.shaders,
                visualizerShaders = cur.visualizerShaders,
                trackPrefs = cur.trackPrefs,
                durationFixes = cur.durationFixes,
                chipFiles = cur.chipFiles,
                libraryMetadataApiKey = cur.libraryMetadataApiKey,
            )
        }
        return _settings.value
    }

    fun update(transform: (Settings) -> Settings) = update(coalesceKey = "", transform = transform)

    fun update(coalesceKey: String, transform: (Settings) -> Settings) {
        val prev = _settings.value
        val next = transform(prev)
        if (next == prev) return
        val now = android.os.SystemClock.elapsedRealtime()
        synchronized(undoLock) {
            val coalesce = coalesceKey.isNotEmpty() &&
                coalesceKey == lastEditKey &&
                (now - lastEditMs) < 1_200L &&
                undoStack.isNotEmpty()
            if (!coalesce) {
                undoStack.addLast(prev)
                while (undoStack.size > 40) undoStack.removeFirst()
            }
            lastEditKey = coalesceKey
            lastEditMs = now
            _canUndo.value = undoStack.isNotEmpty()
        }
        persist(next)
    }

    private fun persist(next: Settings) {
        sp.edit()
            .putString("hwdec", next.hwdec)
            .putString("chipPersist", next.chipPersist)
            .putString("chipAspect", next.chipAspect)
            .putString("chipFiles", next.chipFiles)
            .putInt("cacheMb", next.cacheMb)
            .putString("subLang", next.subLang)
            .putInt("seekStep", next.seekStep)
            .putString("accent", next.accent)
            .putString("sort", next.sort)
            .putString("libraryFilter", next.libraryFilter)
            .putString("browseView", next.browseView)
            .putString("browseNameMode", next.browseNameMode)
            .putString("cacheRefreshMode", next.cacheRefreshMode)
            .putInt("cachePaceKbps", next.cachePaceKbps)
            .putBoolean("cachePaceFixed", next.cachePaceFixed)
            .putString("trackPrefs", next.trackPrefs)
            .putBoolean("skipIntro", next.skipIntro)
            .putBoolean("autoExternalSubs", next.autoExternalSubs)
            .putString("upscaler", next.upscaler)
            .putString("chromaUpscaler", next.chromaUpscaler)
            .putString("downscaler", next.downscaler)
            .putString("dither", next.dither)
            .putBoolean("deband", next.deband)
            .putBoolean("interpolation", next.interpolation)
            .putString("tscale", next.tscale)
            .putString("videoSync", next.videoSync)
            .putString("toneMapping", next.toneMapping)
            .putFloat("toneMappingExposure", next.toneMappingExposure)
            .putString("hdrPeakDetect", next.hdrPeakDetect)
            .putString("gamutMapping", next.gamutMapping)
            .putString("videoOutputLevels", next.videoOutputLevels)
            .putBoolean("toneMapHdr", next.toneMapHdr)
            .putBoolean("inverseToneMap", next.inverseToneMap)
            .putBoolean("stereoPlayAs2d", next.stereoPlayAs2d)
            .putString("stereoLayout", next.stereoLayout)
            .putString("stereoOutput", next.stereoOutput)
            .putString("stereoMonoEye", next.stereoMonoEye)
            .putString("stereoSbsWidth", next.stereoSbsWidth)
            .putBoolean("stereoSbsSwap", next.stereoSbsSwap)
            .putString("stereoTabHeight", next.stereoTabHeight)
            .putBoolean("stereoTabSwap", next.stereoTabSwap)
            .putBoolean("stereoAfrSwap", next.stereoAfrSwap)
            .putString("stereoAnaglyph", next.stereoAnaglyph)
            .putString("shaders", shadersJson(next.shaders))
            .putString("profile", next.profile)
            .putBoolean("lowPower", next.lowPower)
            .putString("skipLoopFilter", next.skipLoopFilter)
            .putString("frameDrop", next.frameDrop)
            .putBoolean("lavcFast", next.lavcFast)
            .putString("skipFrame", next.skipFrame)
            .putInt("vdThreads", next.vdThreads)
            .putFloat("appTextScale", next.appTextScale)
            .putBoolean("playInBackground", next.playInBackground)
            .putBoolean("pauseOnBackground", next.pauseOnBackground)
            .putBoolean("pipOnBackground", next.pipOnBackground)
            .putBoolean("autoPip", next.autoPip)
            .putBoolean("persistentMiniPlayer", next.persistentMiniPlayer)
            .putString("miniPlayerDock", next.miniPlayerDock)
            .putString("resumeMode", next.resumeMode)
            .putBoolean("resumePrerollEnabled", next.resumePrerollEnabled)
            .putFloat("resumePrerollSecs", next.resumePrerollSecs)
            .putString("loopModes", stringSetJson(next.loopModes))
            .putString("loopFileTypes", next.loopFileTypes)
            .putInt("loopShortSecs", next.loopShortSecs)
            .putString("durationFixes", next.durationFixes)
            .putFloat("audioDelay", next.audioDelay)
            .putFloat("subDelay", next.subDelay)
            .putFloat("videoDelay", next.videoDelay)
            .putBoolean("previewEnabled", next.previewEnabled)
            .putBoolean("previewExpanded", next.previewExpanded)
            .putBoolean("previewPinned", next.previewPinned)
            .putBoolean("scrollMomentum", next.scrollMomentum)
            .putBoolean("scrollCarousel", next.scrollCarousel)
            .putString("scrollFeel", next.scrollFeel)
            .putBoolean("gesturePlayerControlsV2", next.gesturePlayerControls)
            .putBoolean("showPlayerChips", next.showPlayerChips)
            .putBoolean("playHoldTimeScale", next.playHoldTimeScale)
            .putBoolean("timeScaleAllowReverse", next.timeScaleAllowReverse)
            .putBoolean("timeScaleSticky", next.timeScaleSticky)
            .putFloat("timeScaleMaxSpeed", next.timeScaleMaxSpeed)
            .putFloat("timeScaleSensitivity", next.timeScaleSensitivity)
            .putString("seekMode", next.seekMode)
            .putBoolean("nextSkipChapters", next.nextSkipChapters)
            .putFloat("volumeMax", next.volumeMax)
            .putString("audioTrackPolicy", next.audioTrackPolicy)
            .putString("audioLang", next.audioLang)
            .putString("audioCompression", next.audioCompression)
            .putString("stereoMode", next.stereoMode)
            .putBoolean("eqEnabled", next.eqEnabled)
            .putFloat("eqBass", next.eqBass)
            .putFloat("eqMid", next.eqMid)
            .putFloat("eqTreble", next.eqTreble)
            .putBoolean("binaural", next.binaural)
            .putFloat("stereoWiden", next.stereoWiden)
            .putBoolean("audioLipsync", next.audioLipsync)
            .putBoolean("startMuted", next.startMuted)
            .putBoolean("musicShowCover", next.musicShowCover)
            .putBoolean("musicShowLyrics", next.musicShowLyrics)
            .putString("musicVisualizer", next.musicVisualizer)
            .putString("musicShaderId", next.musicShaderId)
            .putString("visualizerShaders", shadersJson(next.visualizerShaders))
            .putString("subTrackPolicy", next.subTrackPolicy)
            .putString("subFontColor", next.subFontColor)
            .putBoolean("subBgEnabled", next.subBgEnabled)
            .putString("subBgColor", next.subBgColor)
            .putFloat("subBgOpacity", next.subBgOpacity)
            .putBoolean("subShadowEnabled", next.subShadowEnabled)
            .putString("subShadowColor", next.subShadowColor)
            .putFloat("subShadowOpacity", next.subShadowOpacity)
            .putFloat("subShadowOffset", next.subShadowOffset)
            .putFloat("subOutlineSize", next.subOutlineSize)
            .putFloat("subFontSize", next.subFontSize)
            .putBoolean("subBold", next.subBold)
            .putBoolean("subItalic", next.subItalic)
            .putBoolean("subFixTiming", next.subFixTiming)
            .putString("subContentReplace", next.subContentReplace)
            .putString("subContentWith", next.subContentWith)
            .putFloat("lyricFontSize", next.lyricFontSize)
            .putString("lyricColor", next.lyricColor)
            .putFloat("lyricOpacity", next.lyricOpacity)
            .putBoolean("lyricBgEnabled", next.lyricBgEnabled)
            .putString("lyricBgColor", next.lyricBgColor)
            .putFloat("lyricBgOpacity", next.lyricBgOpacity)
            .putBoolean("lyricShadowEnabled", next.lyricShadowEnabled)
            .putString("lyricShadowColor", next.lyricShadowColor)
            .putFloat("lyricShadowOpacity", next.lyricShadowOpacity)
            .putFloat("lyricShadowRadius", next.lyricShadowRadius)
            .putString("lyricActiveColor", next.lyricActiveColor)
            .putString("lyricInactiveColor", next.lyricInactiveColor)
            .putBoolean("lyricBold", next.lyricBold)
            .putBoolean("lyricItalic", next.lyricItalic)
            .putString("lyricPosition", next.lyricPosition)
            .putString("lyricAlign", next.lyricAlign)
            .putBoolean("lyricGpuEnabled", next.lyricGpuEnabled)
            .putString("startupScreen", next.startupScreen)
            .putFloat("defaultSpeed", next.defaultSpeed)
            .putInt("defaultPitchSemitones", next.defaultPitchSemitones)
            .putBoolean("historyEnabled", next.historyEnabled)
            .putInt("historyRetentionHours", next.historyRetentionHours)
            .putString("networkCacheMode", next.networkCacheMode)
            .putBoolean("bandwidthLimitEnabled", next.bandwidthLimitEnabled)
            .putInt("bandwidthLimitKbps", next.bandwidthLimitKbps)
            .putFloat("networkReadaheadSecs", next.networkReadaheadSecs)
            .putString("nowPlayingMode", next.nowPlayingMode)
            .putInt("thumbnailRefreshMinutes", next.thumbnailRefreshMinutes)
            .putBoolean("libraryInternetMetadata", next.libraryInternetMetadata)
            .putString("libraryMetadataServer", next.libraryMetadataServer)
            .putString("libraryMetadataApiKey", next.libraryMetadataApiKey)
            .putBoolean("castEnabled", next.castEnabled)
            .putString("castDeviceUdn", next.castDeviceUdn)
            .putString("endAction", next.endAction)
            .putFloat("endReturnDelaySecs", next.endReturnDelaySecs)
            .putString("favourites", favouritesJson(next.favourites))
            .putString("libraries", librariesJson(next.libraries))
            .putBoolean("allowSmb1", next.allowSmb1)
            .putBoolean("allowNtlmv1", next.allowNtlmv1)
            .apply()
        _settings.value = next
    }

    private fun parseStringSet(raw: String?): Set<String> {
        if (raw.isNullOrBlank()) return emptySet()
        return try {
            val arr = JSONArray(raw)
            (0 until arr.length()).mapNotNull { arr.optString(it).takeIf { s -> s.isNotBlank() } }.toSet()
        } catch (_: Exception) {
            emptySet()
        }
    }

    private fun stringSetJson(xs: Set<String>): String {
        val arr = JSONArray()
        xs.sorted().forEach { arr.put(it) }
        return arr.toString()
    }

    private fun parseShaders(raw: String?): List<Shader> {
        if (raw.isNullOrBlank()) return emptyList()
        return try {
            val arr = JSONArray(raw)
            (0 until arr.length()).mapNotNull { i ->
                val o = arr.optJSONObject(i) ?: return@mapNotNull null
                Shader(
                    id = o.optString("id"),
                    name = o.optString("name"),
                    source = o.optString("source"),
                    path = o.optString("path"),
                    enabled = o.optBoolean("enabled", true),
                    builtIn = o.optBoolean("builtIn", false),
                ).takeIf { it.id.isNotBlank() && it.path.isNotBlank() }
            }
        } catch (_: Exception) {
            emptyList()
        }
    }

    private fun shadersJson(xs: List<Shader>): String {
        val arr = JSONArray()
        xs.forEach { s ->
            arr.put(JSONObject().apply {
                put("id", s.id)
                put("name", s.name)
                put("source", s.source)
                put("path", s.path)
                put("enabled", s.enabled)
                put("builtIn", s.builtIn)
            })
        }
        return arr.toString()
    }

    private fun parseFavourites(raw: String?): List<Favourite> {
        if (raw.isNullOrBlank()) return emptyList()
        return try {
            val arr = JSONArray(raw)
            (0 until arr.length()).mapNotNull { i ->
                val o = arr.optJSONObject(i) ?: return@mapNotNull null
                Favourite(
                    uri = o.optString("uri"),
                    title = o.optString("title"),
                    kind = o.optString("kind", "other"),
                    addedAt = o.optLong("addedAt", 0L),
                ).takeIf { it.uri.isNotBlank() }
            }
        } catch (_: Exception) {
            emptyList()
        }
    }

    private fun favouritesJson(xs: List<Favourite>): String {
        val arr = JSONArray()
        xs.forEach { f ->
            arr.put(JSONObject().apply {
                put("uri", f.uri)
                put("title", f.title)
                put("kind", f.kind)
                put("addedAt", f.addedAt)
            })
        }
        return arr.toString()
    }

    private fun parseLibraries(raw: String?): List<MediaLibrary> {
        if (raw.isNullOrBlank()) return emptyList()
        return try {
            val arr = JSONArray(raw)
            (0 until arr.length()).mapNotNull { i ->
                val o = arr.optJSONObject(i) ?: return@mapNotNull null
                val id = o.optString("id").ifBlank { return@mapNotNull null }
                val name = o.optString("name").ifBlank { return@mapNotNull null }
                val kind = o.optString("kind", "mixed").ifBlank { "mixed" }
                val fArr = o.optJSONArray("folders")
                val folders = mutableListOf<LibraryFolder>()
                if (fArr != null) {
                    for (j in 0 until fArr.length()) {
                        val fo = fArr.optJSONObject(j) ?: continue
                        val uri = fo.optString("uri").ifBlank { continue }
                        val label = fo.optString("label").ifBlank { uri }
                        folders += LibraryFolder(uri, label)
                    }
                }
                MediaLibrary(id = id, name = name, kind = kind, folders = folders)
            }
        } catch (_: Exception) {
            emptyList()
        }
    }

    private fun librariesJson(xs: List<MediaLibrary>): String {
        val arr = JSONArray()
        xs.forEach { lib ->
            val fArr = JSONArray()
            lib.folders.forEach { f ->
                fArr.put(JSONObject().apply {
                    put("uri", f.uri)
                    put("label", f.label)
                })
            }
            arr.put(JSONObject().apply {
                put("id", lib.id)
                put("name", lib.name)
                put("kind", lib.kind)
                put("folders", fArr)
            })
        }
        return arr.toString()
    }

    var localTreeUri: String?
        get() = sp.getString("localTree", null)
        set(value) {
            sp.edit().putString("localTree", value).apply()
        }
}

private val VIDEO_EXT = setOf(
    "mp4", "mkv", "webm", "avi", "mov", "m4v", "ts", "m2ts", "mpg", "mpeg",
    "wmv", "flv", "ogv", "3gp", "mts", "vob", "rmvb", "divx", "m2v",
)
private val AUDIO_EXT = setOf(
    "mp3", "flac", "aac", "m4a", "ogg", "opus", "wav", "wma", "ape", "alac", "dsf", "dff",
)
private val IMAGE_EXT = setOf("jpg", "jpeg", "png", "gif", "webp", "bmp", "avif")
private val SUB_EXT = setOf("srt", "ass", "ssa", "vtt", "sub", "idx", "sup")

fun kindForName(name: String): String {
    val ext = name.substringAfterLast('.', "").lowercase(Locale.US)
    return when (ext) {
        in VIDEO_EXT -> "video"
        in AUDIO_EXT -> "audio"
        in IMAGE_EXT -> "image"
        in SUB_EXT -> "sub"
        else -> "other"
    }
}
