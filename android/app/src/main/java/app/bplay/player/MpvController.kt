package app.bplay.player

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.view.Surface
import app.bplay.data.AppPrefs
import app.bplay.data.DisplayNames
import app.bplay.data.Settings
import app.bplay.player.MpvNative.MpvEvent
import app.bplay.player.MpvNative.MpvFormat
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.withContext
import java.io.File
import java.util.Locale

data class MpvTrack(
    val id: Int,
    val type: String,
    val lang: String?,
    val title: String?,
    val codec: String?,
    val selected: Boolean,
) {
    fun label(): String {
        val bits = mutableListOf<String>()
        if (!title.isNullOrBlank()) bits.add(title)
        if (!lang.isNullOrBlank()) bits.add("[${lang}]")
        if (bits.isEmpty()) bits.add("Track $id")
        if (!codec.isNullOrBlank()) bits.add(codec)
        return bits.joinToString(" ")
    }
}

data class TrackCycleResult(
    val track: MpvTrack?,
    val index: Int,
    val total: Int,
) {
    fun describe(kind: String): String = when {
        total == 0 -> "No ${kind.lowercase(Locale.US)} tracks"
        track == null -> "$kind: Off"
        else -> "$kind $index/$total: ${track.label()}"
    }
}

data class ChapterMark(val time: Double, val title: String)

enum class PreviewZoom(val label: String) {
    Scaled("Scaled"),
    X1("1x"),
    X2("2x"),
    X4("4x"),
}

data class PlayerUiState(
    val available: Boolean = true,
    val error: String? = null,
    val title: String = "",
    val mediaUrl: String = "",
    val playing: Boolean = false,
    val frameReady: Boolean = false,
    val paused: Boolean = true,
    val buffering: Boolean = false,
    val position: Double = 0.0,
    val duration: Double = 0.0,
    /** Corrected total time for files whose container Duration is wrong. */
    val durationFix: Double = 0.0,
    val buffered: Double = 0.0,
    val volume: Double = 100.0,
    val speed: Double = 1.0,
    val playBackward: Boolean = false,
    val videoWidth: Int = 0,
    val videoHeight: Int = 0,
    val videoTracks: List<MpvTrack> = emptyList(),
    val audioTracks: List<MpvTrack> = emptyList(),
    val subTracks: List<MpvTrack> = emptyList(),
    val chapters: List<ChapterMark> = emptyList(),
    val audioOnly: Boolean = false,
    val loopFile: Boolean = false,
    val loopPlaylist: Boolean = false,
    val audioDelay: Float = 0f,
    val subDelay: Float = 0f,
    val videoDelay: Float = 0f,
    val deinterlace: Boolean = false,
    val ended: Boolean = false,
    val aspect: String = "fit",
    val zoom: Double = 0.0,
    val previewZoom: PreviewZoom = PreviewZoom.Scaled,
    val hwdec: String = "",
    /** Source transfer is PQ or HLG. */
    val videoHdr: Boolean = false,
    /** mpv video-params/stereo-in, for example sbs2l or ab2r. */
    val stereoIn: String = "",
    val abA: Double? = null,
    val abB: Double? = null,
    val cacheSpeed: Double = 0.0,
    val cacheDuration: Double = 0.0,
    val bufferingState: Double = 0.0,
    /** Container bitrates in bits per second. 0 until mpv has a sample. */
    val videoBitrate: Double = 0.0,
    val audioBitrate: Double = 0.0,
) {
    val hasVideo: Boolean get() = videoWidth > 0 && videoHeight > 0
}

/**
 * Thin, lifecycle-aware wrapper around the libmpv JNI bindings.
 * All UI state is exposed through a single StateFlow.
 */
class MpvController(context: Context, private val prefs: AppPrefs) :
    MpvNative.EventObserver, MpvNative.LogObserver {

    private val appContext = context.applicationContext
    private val main = Handler(Looper.getMainLooper())
    private val mpv: MpvNative?

    private val audioManager =
        appContext.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
    private val powerManager =
        appContext.getSystemService(Context.POWER_SERVICE) as? PowerManager
    private var hasAudioFocus = false
    private val focusRequest: AudioFocusRequest? =
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
            AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE)
                        .build(),
                )
                .setWillPauseWhenDucked(true)
                .setOnAudioFocusChangeListener { change ->
                    when (change) {
                        AudioManager.AUDIOFOCUS_LOSS,
                        AudioManager.AUDIOFOCUS_LOSS_TRANSIENT,
                        AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK
                        -> setPaused(true)
                        AudioManager.AUDIOFOCUS_GAIN -> Unit
                    }
                }
                .build()
        } else {
            null
        }
    private val wakeLock: PowerManager.WakeLock? = powerManager
        ?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "bplay:playback")
        ?.apply { setReferenceCounted(false) }

    private val _state = MutableStateFlow(PlayerUiState())
    val state: StateFlow<PlayerUiState> = _state

    /** Bumped on every setMedia/stop. Observer callbacks are posted to the
     *  main thread, so an event from the previous file can land after the
     *  state was reset for the new one. Callbacks capture this generation
     *  before posting and drop themselves when it no longer matches. */
    @Volatile
    private var loadGeneration = 0

    private val logLines = ArrayDeque<String>()
    private val logLock = Any()

    @Volatile
    private var pendingSeek: Double = 0.0

    /** Initial position passed to mpv as --start so the seek happens while
     *  the file opens instead of after the first frame has decoded. */
    private var startOption: Double = 0.0

    var onFileLoaded: (() -> Unit)? = null

    /** Fired when mpv transitions into the paused state (user pause, audio
     * focus loss, etc.). Used to capture an up-to-date "now playing" frame. */
    @Volatile
    var onPaused: (() -> Unit)? = null

    @Volatile
    var onEnded: (() -> Unit)? = null

    /** Called when mpv fails to open a file (auth, timeout, bad path, ...). */
    var onLoadError: ((String) -> Unit)? = null

    @Volatile
    private var released: Boolean = false

    /** Loaded only once a Surface exists; mpv can't init its VO with wid=0. */
    @Volatile
    private var pendingUrl: String? = null

    @Volatile
    private var surfaceAttached: Boolean = false

    // A handoff (Player screen <-> Settings mini-player <-> Home card) destroys
    // the old SurfaceView just before the new one is created. Tearing down the
    // VO immediately causes a visible black gap, so defer the detach briefly
    // and cancel it when a replacement surface arrives.
    @Volatile
    private var attachedSurface: Surface? = null
    private val surfaceHandler = Handler(Looper.getMainLooper())
    private var pendingDetach: Runnable? = null
    private var surfaceW = 0
    private var surfaceH = 0
    private var pendingRedraw: Runnable? = null

    /** True after the VO and filter chain have been applied for this session.
     *  A replacement surface only rebinds the buffer; it must not rebuild `af`. */
    private var voReady = false
    /** Bumped on every surfaceCreated so a same-size rebind still republishes size. */
    private var surfaceEpoch = 0
    private var appliedEpoch = -1

    init {
        val lib = try {
            MpvNative.create(appContext)
        } catch (t: Throwable) {
            null
        }
        mpv = lib
        if (lib == null) {
            _state.value = PlayerUiState(available = false, error = "libmpv could not be loaded")
        } else {
            try {
                configure(lib)
            } catch (t: Throwable) {
                _state.value = PlayerUiState(
                    available = false,
                    error = "mpv init failed: ${t.message}",
                )
            }
        }
    }

    private fun configure(lib: MpvNative) {
        val s = prefs.settings.value
        lib.setOptionString("profile", "fast")
        lib.setOptionString("vo", "gpu")
        lib.setOptionString("gpu-context", "android")
        lib.setOptionString("opengl-es", "yes")
        lib.setOptionString("ao", "audiotrack,opensles")
        // Give mpv's AudioTrack a known session id so the real-time visualizer
        // tap can attach to this app's own playback stream (never the mic).
        val tapSession = AudioTap.sessionId(appContext)
        lib.setOptionString("audiotrack-session-id", tapSession.toString())
        lib.setOptionString("hwdec", hwdecName(s.hwdec))
        // MPEG-4 Part 2 (Xvid/DivX) hardware decoders (notably Adreno) can
        // produce a broken playback clock, so keep that codec in software.
        lib.setOptionString("hwdec-codecs", "h264,hevc,mpeg2video,vp8,vp9,av1")
        lib.setOptionString("demuxer-max-bytes", "${s.cacheMb}MiB")
        lib.setOptionString("demuxer-max-back-bytes", "${s.cacheMb}MiB")
        lib.setOptionString("demuxer-readahead-secs", s.networkReadaheadSecs.toString())
        lib.setOptionString("slang", s.subLang)
        lib.setOptionString("sub-auto", "no")
        lib.setOptionString("audio-file-auto", "no")
        // Hold the final frame when playback ends so "idle"/"ask" modes can
        // show it; end-of-file is still reported via eof-reached.
        lib.setOptionString("keep-open", "yes")
        lib.setOptionString("idle", "yes")
        lib.setOptionString("osc", "no")
        lib.setOptionString("osd-level", "0")
        lib.setOptionString("input-default-bindings", "no")
        lib.setOptionString("input-vo-keyboard", "no")
        lib.setOptionString("screenshot-format", "jpg")
        lib.setOptionString("screenshot-jpeg-quality", "85")
        lib.setOptionString("screenshot-high-bit-depth", "no")
        lib.setOptionString("screenshot-sw", "yes")
        lib.setOptionString("user-agent", "bplay/0.1")
        // libavformat's default probe reads tens of MB from a slow network
        // stream before it identifies the container. MKV/MP4 headers are a
        // few KB; a small probe keeps first-frame latency low.
        lib.setOptionString("demuxer-lavf-probesize", "1048576")
        lib.setOptionString("demuxer-lavf-analyzeduration", "0")
        // mpv's stream layer fills this buffer directly (stream_read_unbuffered
        // writes into the caller's buffer). 256 KiB lets the native SMB bridge
        // hand it straight to smb2_read() - one 256 KiB READ, zero memcpy in
        // the bridge. Must be a power of two: mpv rounds up internally.
        lib.setOptionString("stream-buffer-size", "262144")
        // A stalled proxy used to sit until this fired (mpv's default is
        // 60s) and only then reconnect. Keep the recovery short.
        lib.setOptionString("network-timeout", "8")
        lib.setOptionString("cache", "yes")
        // Start on the first frames. A 1s cache-pause wait is a visible
        // buffer at open and after every seek. A real stall still pauses,
        // then resumes as soon as the next packet arrives.
        lib.setOptionString("cache-pause", "yes")
        lib.setOptionString("cache-pause-initial", "no")
        lib.setOptionString("cache-pause-wait", "0")
        // demuxer-cache-wait makes every seek block until the cache is full,
        // which is very expensive on a slow network stream. The audio buffer
        // below is enough to ride out short gaps instead.
        lib.setOptionString("demuxer-cache-wait", "no")
        lib.setOptionString("audio-buffer", "1.0")
        // Wait for the SurfaceView before creating the video output.
        lib.setOptionString("force-window", "no")

        // Fast decoding defaults for all profiles; per-profile overrides are
        // applied in applyVideoSettings (after init).
        lib.setOptionString("vd-lavc-skiploopfilter", "default")
        lib.setOptionString("framedrop", "vo")
        lib.setOptionString("vd-lavc-fast", "no")
        lib.setOptionString("vd-lavc-skipframe", "default")
        lib.setOptionString("vd-lavc-threads", "0")
        lib.setOptionString("speed", s.defaultSpeed.toString())
        lib.setOptionString("pitch", (Math.pow(2.0, s.defaultPitchSemitones / 12.0)).toString())

        // nativeInit() registers bpsmb/bpftp/bpdav/bpfd directly on this
        // mpv_handle* through mpv_host.c. No reflection, no MPVLib object.
        lib.init()
        // profile=fast is applied during init, so override it afterwards.
        applyVideoSettings(lib, s)
        lib.addObserver(this)
        lib.addLogObserver(this)

        observe(lib)
        _state.update { it.copy(available = true) }
    }

    /** Upscale/downscale filters. Applied after `profile=fast` so they win. */
    private fun applyVideoSettings(lib: MpvNative, s: Settings) {
        runCatching {
            lib.setOptionString("scale", s.upscaler)
            lib.setOptionString("cscale", s.chromaUpscaler)
            lib.setOptionString("dscale", s.downscaler)
            lib.setOptionString("dither", mpvDither(s.dither))
            lib.setOptionString("deband", if (s.deband) "yes" else "no")
            lib.setOptionString("vd-lavc-skiploopfilter", s.skipLoopFilter)
            lib.setOptionString("framedrop", s.frameDrop)
            lib.setOptionString("vd-lavc-fast", if (s.lavcFast) "yes" else "no")
            lib.setOptionString("vd-lavc-skipframe", s.skipFrame)
            lib.setOptionString("vd-lavc-threads", s.vdThreads.toString())
            // HDR / colour: applied as options so they take effect on load.
            HdrMapping.apply(lib, appContext, s, _state.value.videoHdr)
            lib.setOptionString("tone-mapping-param", s.toneMappingExposure.toString())
            lib.setOptionString("hdr-compute-peak", s.hdrPeakDetect)
            lib.setOptionString("gamut-mapping-mode", s.gamutMapping)
            lib.setOptionString("video-output-levels", s.videoOutputLevels)
            applyHwdec(lib, s.hwdec)
        }
        applyNetworkCache(lib, s)
        // These are runtime properties, so changes take effect without a restart.
        runCatching { lib.setPropertyString("interpolation", if (s.interpolation) "yes" else "no") }
        runCatching { lib.setPropertyString("tscale", s.tscale) }
        runCatching { lib.setPropertyString("video-sync", s.videoSync) }
        HdrMapping.apply(lib, appContext, s, _state.value.videoHdr)
        runCatching { lib.setPropertyDouble("tone-mapping-param", s.toneMappingExposure.toDouble()) }
        runCatching { lib.setPropertyString("hdr-compute-peak", s.hdrPeakDetect) }
        runCatching { lib.setPropertyString("gamut-mapping-mode", s.gamutMapping) }
        runCatching { lib.setPropertyString("video-output-levels", s.videoOutputLevels) }
        setDelays(s.audioDelay, s.subDelay, s.videoDelay)
        applyShaders(lib, s)
        applyAudioSettings(lib, s)
        applySubtitleSettings(lib, s)
    }

    /**
     * Cache mode, read-ahead, and cache size. Options are set for the next
     * file; properties update the running player. Each mode is different:
     * low-latency turns buffering off, normal and large use their own
     * cache-secs, and custom follows the read-ahead slider and cache size.
     * cache-pause-wait stays at the value set during init.
     */
    private fun applyNetworkCache(lib: MpvNative, s: Settings) {
        val readahead = s.networkReadaheadSecs.coerceIn(0f, 120f)
        val cacheMb = s.cacheMb.coerceIn(16, 2048)
        val (cacheOn, cacheSecs, bytesMb) = when (s.networkCacheMode) {
            "low-latency" -> Triple(false, 0f, minOf(cacheMb, 32))
            "normal" -> Triple(true, 8f, cacheMb)
            "custom" -> Triple(true, readahead, cacheMb)
            else -> Triple(true, 15f, maxOf(cacheMb, 256)) // large
        }
        putCache(lib, "cache", if (cacheOn) "yes" else "no")
        putCache(lib, "cache-secs", String.format(Locale.US, "%.1f", cacheSecs))
        putCache(lib, "demuxer-readahead-secs", String.format(Locale.US, "%.1f", readahead))
        val size = "${bytesMb}MiB"
        putCache(lib, "demuxer-max-bytes", size)
        putCache(lib, "demuxer-max-back-bytes", size)
    }

    private fun putCache(lib: MpvNative, name: String, value: String) {
        runCatching { lib.setOptionString(name, value) }
        runCatching { lib.setPropertyString(name, value) }
    }

    /** Build and apply the audio filter chain from the settings. */
    private fun applyAudioSettings(lib: MpvNative, s: Settings) {
        runCatching { lib.setPropertyDouble("volume-max", s.volumeMax.toDouble()) }
        runCatching { lib.setPropertyBoolean("mute", s.startMuted) }
        runCatching { lib.setPropertyBoolean("audio-pitch-correction", s.audioLipsync) }

        // Track selection policy.
        when (s.audioTrackPolicy) {
            "none" -> runCatching { lib.setPropertyString("aid", "no") }
            "best-any" -> runCatching {
                lib.setPropertyString("aid", "auto")
                lib.setPropertyString("alang", "")
            }
            "best-lang" -> runCatching {
                lib.setPropertyString("alang", s.audioLang)
                lib.setPropertyString("aid", "auto")
            }
            else -> runCatching { lib.setPropertyString("aid", "auto") }
        }

        // Channel layout / downmix.
        val channels = when (s.stereoMode) {
            "mono" -> "mono"
            "stereo", "downmix51" -> "stereo"
            else -> "auto-safe"
        }
        runCatching { lib.setPropertyString("audio-channels", channels) }

        // The bundled libmpv has libavfilter filters disabled, so equalizer,
        // dynamics, binaural and widening are implemented as Android audio
        // effects attached to mpv's AudioTrack session instead.
        AudioEffects.apply(appContext, s)
    }

    private fun applySubtitleSettings(lib: MpvNative, s: Settings) {
        fun withAlpha(color: String, opacity: Float): String {
            val hex = color.removePrefix("#")
            val a = (opacity.coerceIn(0f, 1f) * 255).toInt().toString(16).padStart(2, '0')
            return if (hex.length == 8) "#$a${hex.substring(2)}" else "#$a$hex"
        }
        runCatching { lib.setPropertyString("sub-color", s.subFontColor) }
        // libass uses sub-back-color for both the background box and shadow;
        // choose background-box style when a background is requested, otherwise
        // keep the outline-and-shadow style and feed the shadow colour.
        runCatching {
            lib.setPropertyString("sub-border-style",
                if (s.subBgEnabled) "background-box" else "outline-and-shadow")
        }
        val backColor = when {
            s.subBgEnabled -> withAlpha(s.subBgColor, s.subBgOpacity)
            s.subShadowEnabled -> withAlpha(s.subShadowColor, s.subShadowOpacity)
            else -> "#00000000"
        }
        runCatching { lib.setPropertyString("sub-back-color", backColor) }
        runCatching { lib.setPropertyString("sub-outline-color", "#FF000000") }
        runCatching { lib.setPropertyDouble("sub-outline-size", s.subOutlineSize.toDouble()) }
        runCatching { lib.setPropertyDouble("sub-shadow-offset",
            if (s.subShadowEnabled) s.subShadowOffset.toDouble() else 0.0) }
        runCatching { lib.setPropertyString("sub-font-size", s.subFontSize.toString()) }
        runCatching { lib.setPropertyBoolean("sub-bold", s.subBold) }
        runCatching { lib.setPropertyBoolean("sub-italic", s.subItalic) }
        runCatching { lib.setPropertyBoolean("sub-fix-timing", s.subFixTiming) }
        when (s.subTrackPolicy) {
            "none" -> runCatching { lib.setPropertyString("sid", "no") }
            "best-lang" -> runCatching {
                lib.setPropertyString("slang", s.subLang)
                lib.setPropertyString("sid", "auto")
            }
            else -> runCatching { lib.setPropertyString("sid", "auto") }
        }
    }

    fun setSubtitleCorrection(delaySeconds: Double) {
        runCatching { mpv?.setPropertyDouble("sub-delay", delaySeconds) }
    }

    /** Shader text last given to mpv, so a size update can skip a reload. */
    private var stereoKey: String? = null

    private fun applyShaders(lib: MpvNative, s: Settings) {
        val stereo = Stereo3d.installHook(appContext, s, _state.value)
        val paths = buildList {
            if (stereo != null) add(stereo)
            s.shaders
                .filter { it.enabled && File(it.path).isFile }
                .mapTo(this) { it.path }
        }
        // A comma-joined property string is treated as one filename by this
        // libmpv build, so build the list with change-list instead.
        // The stereo hook stays first so later upscalers see the packed frame.
        runCatching { lib.command(arrayOf("change-list", "glsl-shaders", "clr", "")) }
        paths.forEach { path ->
            runCatching { lib.command(arrayOf("change-list", "glsl-shaders", "append", path)) }
        }
        stereoKey = Stereo3d.hookKey(s, _state.value)
    }

    private fun syncStereoShaders(lib: MpvNative, s: Settings) {
        val key = Stereo3d.hookKey(s, _state.value)
        if (key == stereoKey) return
        applyShaders(lib, s)
    }

    /** Last settings handed to the player, including chip overrides. */
    private var playbackSettings: Settings? = null

    private fun videoSettings(): Settings = playbackSettings ?: prefs.settings.value

    /** Re-apply video settings after the user changes them in Settings. */
    fun applySettings(s: Settings) {
        playbackSettings = s
        val lib = mpv ?: return
        applyVideoSettings(lib, s)
    }

    /** mpv name last applied, so unrelated setting updates do not seek. */
    private var appliedHwdec: String? = null

    private fun hwdecName(mode: String): String = when (mode) {
        "off" -> "no"
        "mediacodec" -> "mediacodec,mediacodec-copy"
        "auto" -> "auto"
        else -> "auto-safe"
    }

    /**
     * Apply hardware decoding now. mpv only picks the new decoder up when the
     * video chain is rebuilt, so a mode change during playback seeks to the
     * current keyframe.
     */
    private fun applyHwdec(lib: MpvNative, mode: String) {
        val name = hwdecName(mode)
        val changed = appliedHwdec != null && appliedHwdec != name
        appliedHwdec = name
        runCatching { lib.setOptionString("hwdec", name) }
        runCatching { lib.setPropertyString("hwdec", name) }
        if (changed && _state.value.playing) {
            runCatching { lib.command(arrayOf("seek", "0", "relative", "keyframes")) }
        }
    }

    private data class Observed(val name: String, val format: Int)

    private fun observe(lib: MpvNative) {
        val props = listOf(
            Observed("playback-time", MpvFormat.MPV_FORMAT_DOUBLE),
            Observed("duration", MpvFormat.MPV_FORMAT_DOUBLE),
            Observed("pause", MpvFormat.MPV_FORMAT_FLAG),
            Observed("paused-for-cache", MpvFormat.MPV_FORMAT_FLAG),
            Observed("demuxer-cache-time", MpvFormat.MPV_FORMAT_DOUBLE),
            Observed("volume", MpvFormat.MPV_FORMAT_DOUBLE),
            Observed("speed", MpvFormat.MPV_FORMAT_DOUBLE),
            Observed("media-title", MpvFormat.MPV_FORMAT_STRING),
            Observed("video-params/w", MpvFormat.MPV_FORMAT_INT64),
            Observed("video-params/h", MpvFormat.MPV_FORMAT_INT64),
            Observed("track-list", MpvFormat.MPV_FORMAT_NONE),
            Observed("chapter-list", MpvFormat.MPV_FORMAT_NONE),
            Observed("loop-file", MpvFormat.MPV_FORMAT_STRING),
            Observed("loop-playlist", MpvFormat.MPV_FORMAT_STRING),
            Observed("vid", MpvFormat.MPV_FORMAT_NONE),
            Observed("aid", MpvFormat.MPV_FORMAT_NONE),
            Observed("sid", MpvFormat.MPV_FORMAT_NONE),
            Observed("video-zoom", MpvFormat.MPV_FORMAT_DOUBLE),
            Observed("idle-active", MpvFormat.MPV_FORMAT_FLAG),
            Observed("eof-reached", MpvFormat.MPV_FORMAT_FLAG),
            Observed("hwdec-current", MpvFormat.MPV_FORMAT_STRING),
            Observed("video-params/gamma", MpvFormat.MPV_FORMAT_STRING),
            Observed("video-params/stereo-in", MpvFormat.MPV_FORMAT_STRING),
            Observed("audio-delay", MpvFormat.MPV_FORMAT_DOUBLE),
            Observed("sub-delay", MpvFormat.MPV_FORMAT_DOUBLE),
            Observed("cache-speed", MpvFormat.MPV_FORMAT_DOUBLE),
            Observed("demuxer-cache-duration", MpvFormat.MPV_FORMAT_DOUBLE),
            Observed("cache-buffering-state", MpvFormat.MPV_FORMAT_DOUBLE),
            Observed("video-bitrate", MpvFormat.MPV_FORMAT_DOUBLE),
            Observed("audio-bitrate", MpvFormat.MPV_FORMAT_DOUBLE),
        )
        props.forEach { lib.observeProperty(it.name, it.format) }
    }

    // ---------------------------------------------------------------- surfaces

    /**
     * Bind [surface] as mpv's window. The first surface builds the VO and the
     * filter chain. Later surfaces (a handoff that did have to recreate the
     * buffer) only call attachSurface — setting `vo` again and reapplying
     * video settings clears `af` and is the audible gap when leaving the player.
     */
    fun onSurfaceCreated(surface: Surface) {
        if (released) return
        val lib = mpv ?: return
        pendingDetach?.let { surfaceHandler.removeCallbacks(it); pendingDetach = null }
        attachedSurface = surface
        surfaceAttached = true
        surfaceEpoch += 1
        if (runCatching { lib.attachSurface(surface) }.isFailure) return
        if (voReady) {
            pendingUrl?.let { url ->
                pendingUrl = null
                loadNow(url)
            }
            return
        }
        runCatching {
            lib.setOptionString("force-window", "yes")
            lib.setPropertyString("vo", "gpu")
        }
        voReady = true
        applyVideoSettings(lib, videoSettings())
        pendingUrl?.let { url ->
            pendingUrl = null
            loadNow(url)
        }
    }

    fun onSurfaceChanged(width: Int, height: Int) {
        if (released || !surfaceAttached || width <= 0 || height <= 0) return
        val lib = mpv ?: return
        val newSurface = appliedEpoch != surfaceEpoch
        if (!newSurface && surfaceW == width && surfaceH == height) return
        // A size change drops the last presented buffer. While playback is
        // moving, the next frame fills it. While paused or buffering, nothing
        // else draws, so the new buffer stays torn until resume. The resize
        // finishes after this callback, so the repaint has to wait for it.
        val resized = surfaceW > 0 && surfaceH > 0 &&
            (newSurface || surfaceW != width || surfaceH != height)
        surfaceW = width
        surfaceH = height
        appliedEpoch = surfaceEpoch
        runCatching { lib.setPropertyString("android-surface-size", "${width}x${height}") }
        if (resized) scheduleFrozenRedraw(lib)
    }

    private fun scheduleFrozenRedraw(lib: MpvNative) {
        pendingRedraw?.let { surfaceHandler.removeCallbacks(it) }
        val task = Runnable {
            pendingRedraw = null
            if (released || !surfaceAttached) return@Runnable
            if (!frameIsFrozen(lib)) return@Runnable
            presentFrozenFrame(lib)
        }
        pendingRedraw = task
        surfaceHandler.postDelayed(task, 180L)
    }

    private fun frameIsFrozen(lib: MpvNative): Boolean {
        if (_state.value.videoWidth <= 0) return false
        if (runCatching { lib.getPropertyBoolean("idle-active") }.getOrNull() == true) return false
        val pause = runCatching { lib.getPropertyBoolean("pause") }.getOrNull() == true
        val caching = runCatching { lib.getPropertyBoolean("paused-for-cache") }.getOrNull() == true
        val eof = runCatching { lib.getPropertyBoolean("eof-reached") }.getOrNull() == true
        return pause || caching || eof
    }

    /** Re-present the current paused frame into the resized/rotated surface. */
    private fun presentFrozenFrame(lib: MpvNative) {
        // On Android (especially Adreno GPUs with SurfaceFlinger pre-rotation),
        // rotating a SurfaceView while paused leaves vo_gpu's existing EGLSurface
        // bound to the previous orientation's buffer geometry/transform, causing
        // a torn or squished frame even after `android-surface-size` + `seek 0`.
        // Reinitializing the VO (`null` -> `gpu`) recreates the EGLSurface on
        // the newly rotated ANativeWindow so the paused frame renders cleanly.
        val surf = attachedSurface
        val eof = runCatching { lib.getPropertyBoolean("eof-reached") }.getOrNull() == true
        runCatching {
            lib.setPropertyString("vo", "null")
            if (surf != null && surf.isValid) {
                lib.attachSurface(surf)
            }
            lib.setPropertyString("android-surface-size", "${surfaceW}x${surfaceH}")
            lib.setPropertyString("vo", "gpu")
        }
        markSeeking()
        val delta = if (eof) "-0.05" else "0"
        runCatching { lib.command(arrayOf("seek", delta, "relative+exact")) }
    }

    /**
     * A surface host is going away. If [surface] is supplied and it is not the
     * surface we are currently rendering to, a replacement already took over
     * and there is nothing to do. Otherwise schedule a short deferred detach
     * so a simultaneous handoff can cancel it and keep the VO alive.
     */
    fun onSurfaceDestroyed(surface: Surface? = null) {
        if (released) return
        if (surface != null && attachedSurface != null && surface !== attachedSurface) return
        val detach = object : Runnable {
            override fun run() {
                if (released) return
                // A newer surface arrived in the meantime - keep rendering to it.
                if (surface != null && attachedSurface !== surface) return
                pendingDetach = null
                forceDetach()
            }
        }
        pendingDetach = detach
        surfaceHandler.postDelayed(detach, 120L)
    }

    private fun forceDetach() {
        voReady = false
        surfaceAttached = false
        attachedSurface = null
        // Keep surfaceW/H so a same-size rebind still counts as a resize for a
        // paused frame. Resetting them would skip the frozen repaint.
        val lib = mpv ?: return
        runCatching {
            lib.setPropertyString("vo", "null")
            lib.setOptionString("force-window", "no")
            lib.detachSurface()
        }
    }

    // Immediate detach, e.g. MainActivity.onDestroy().
    fun detach() {
        pendingDetach?.let { surfaceHandler.removeCallbacks(it); pendingDetach = null }
        pendingRedraw?.let { surfaceHandler.removeCallbacks(it); pendingRedraw = null }
        forceDetach()
    }

    private fun loadNow(url: String) {
        val lib = mpv ?: return
        runCatching {
            lib.setOptionString("start", if (startOption > 0.5) fmt(startOption) else "0")
            startOption = 0.0
            lib.setPropertyBoolean("pause", false)
            lib.setPropertyString("aid", "auto")
            lib.setPropertyString("sid", "auto")
            lib.setPropertyString("vid", if (_state.value.audioOnly) "no" else "auto")
            lib.setPropertyDouble("volume", _state.value.volume)
            lib.setPropertyDouble("speed", _state.value.speed)
            lib.setPropertyDouble("pitch", Math.pow(2.0, prefs.settings.value.defaultPitchSemitones / 12.0))
            lib.setPropertyBoolean("audio-pitch-correction", prefs.settings.value.audioLipsync)
            lib.command(arrayOf("loadfile", url, "replace"))
        }
    }

    // ---------------------------------------------------------------- playback

    /**
     * Immediately clear the previous item before navigating to the player or
     * resolving a new stream URL, so the persistent SurfaceView never displays
     * the previous show's last decoded frame while the next show loads.
     */
    fun prepareSwitch(title: String = "") {
        val lib = mpv ?: return
        loadGeneration++
        lastPos = 0.0
        pendingUrl = null
        startOption = 0.0
        pendingSeek = 0.0
        runCatching { lib.command(arrayOf("stop")) }
        val previous = _state.value
        _state.value = PlayerUiState(
            available = previous.available,
            title = if (title.isNotBlank()) DisplayNames.humanize(title) else "",
            volume = previous.volume,
            speed = prefs.settings.value.defaultSpeed.toDouble(),
            playing = false,
            frameReady = false,
            paused = false,
            aspect = previous.aspect,
        )
    }

    fun setMedia(url: String, title: String, startAt: Double = 0.0, audioOnly: Boolean = false) {
        if (mpv == null) return
        loadGeneration++
        lastPos = 0.0
        startOption = startAt
        pendingSeek = 0.0
        val previous = _state.value
        _state.value = PlayerUiState(
            available = previous.available,
            title = DisplayNames.humanize(title),
            mediaUrl = url,
            volume = previous.volume,
            speed = prefs.settings.value.defaultSpeed.toDouble(),
            playing = false,
            frameReady = false,
            paused = false,
            aspect = previous.aspect,
            audioOnly = audioOnly,
        )
        mpv?.let { syncStereoShaders(it, videoSettings()) }
        if (surfaceAttached) {
            loadNow(url)
        } else {
            // The SurfaceView hasn't fired surfaceCreated yet. Loading now would
            // give mpv a null window and produce audio-only playback.
            pendingUrl = url
        }
        requestAudioFocus()
    }

    fun stop() {
        val lib = mpv ?: return
        loadGeneration++
        lastPos = 0.0
        pendingUrl = null
        runCatching { lib.command(arrayOf("stop")) }
        _state.update {
            it.copy(
                mediaUrl = "",
                title = "",
                playing = false,
                frameReady = false,
                paused = true,
                ended = false,
                buffering = false,
                position = 0.0,
                duration = 0.0,
                durationFix = 0.0,
                audioOnly = false,
                playBackward = false,
                videoWidth = 0,
                videoHeight = 0,
                videoTracks = emptyList(),
                audioTracks = emptyList(),
                subTracks = emptyList(),
            )
        }
        updateWakeLock(false)
        abandonAudioFocus()
    }

    fun togglePause() {
        val lib = mpv ?: return
        runCatching { lib.command(arrayOf("cycle", "pause")) }
    }

    fun setPaused(paused: Boolean) {
        runCatching { mpv?.setPropertyBoolean("pause", paused) }
    }

    // A seek can briefly report eof-reached=true (especially near the end or
    // with keep-open=yes). Suppress end handling for a short window after any
    // seek so a scrub is not mistaken for "video finished" and advanced.
    @Volatile
    private var seekGuardUntil: Long = 0L

    /** Last non-zero playback clock; some demuxers briefly report 0 after seeks. */
    @Volatile
    private var lastPos: Double = 0.0

    private fun markSeeking() {
        // Network seeks can take seconds. A 600ms guard let a late
        // eof-reached report from a near-end seek trigger the end handler,
        // which showed up as pause/play thrashing.
        seekGuardUntil = SystemClock.elapsedRealtime() + 3_000L
    }

    /** Fast seek: land on the nearest keyframe. On a network stream an exact
     *  seek needs an extra range request and extra decoding, which makes
     *  seeking and resume feel slow. */
    fun seekTo(seconds: Double, exact: Boolean = false) {
        val lib = mpv ?: return
        val target = seconds.coerceAtLeast(0.0)
        markSeeking()
        val flags = if (exact) "absolute+exact" else "absolute"
        runCatching { lib.command(arrayOf("seek", fmt(target), flags)) }
    }

    fun seekBy(delta: Double) {
        markSeeking()
        runCatching { mpv?.command(arrayOf("seek", fmt(delta), "relative")) }
    }

    /** Seek with the configured mode: keyframe (fast), exact (precise). */
    fun seekRelative(delta: Double, mode: String) {
        val lib = mpv ?: return
        markSeeking()
        val flags = when (mode) {
            "exact" -> "relative+exact"
            "chapter" -> "relative+exact" // handled by caller for chapter jumps
            else -> "relative" // keyframe seek
        }
        runCatching { lib.command(arrayOf("seek", fmt(delta), flags)) }
    }

    /** Seek to the next/previous chapter. Returns false when there is none. */
    fun seekChapter(direction: Int): Boolean {
        val lib = mpv ?: return false
        val chapters = _state.value.chapters
        if (chapters.isEmpty()) return false
        val pos = _state.value.position
        val target = if (direction > 0) chapters.firstOrNull { it.time > pos + 0.5 }
        else chapters.lastOrNull { it.time < pos - 0.5 }
        if (target == null) return false
        markSeeking()
        runCatching { lib.command(arrayOf("seek", fmt(target.time), "absolute+exact")) }
        return true
    }

    /** Resumes at [seconds] once the file is loaded (or immediately if it is). */
    fun resumeAt(seconds: Double) {
        if (_state.value.playing) seekTo(seconds) else pendingSeek = seconds
    }

    /** Override a container duration that is wrong (e.g. reported at 2x). */
    fun setDurationFix(seconds: Double) {
        if (!seconds.isFinite() || seconds <= 0.0) return
        _state.update { it.copy(duration = seconds, durationFix = seconds) }
    }

    fun setSpeed(speed: Double) {
        val v = speed.coerceIn(0.01, 100.0)
        runCatching {
            mpv?.setPropertyString("play-direction", "forward")
            mpv?.setPropertyDouble("speed", v)
        }
        _state.update { it.copy(speed = v, playBackward = false) }
    }

    /**
     * Signed playback time-scale shuttle: negative values play in reverse via
     * mpv's `play-direction=backward`, positive values play forward at `rate`.
     */
    fun setTimeScale(rate: Double) {
        val lib = mpv ?: return
        val backward = rate < 0.0
        val mag = kotlin.math.abs(rate).coerceIn(0.15, 8.0)
        runCatching {
            lib.setPropertyString("play-direction", if (backward) "backward" else "forward")
            lib.setPropertyDouble("speed", mag)
            lib.setPropertyBoolean("pause", false)
        }
        _state.update { it.copy(speed = mag, playBackward = backward, paused = false) }
    }

    /** Restore forward playback after a play-hold time-scale shuttle ends. */
    fun endTimeScale(restoreSpeed: Double? = null, restorePaused: Boolean = false) {
        val lib = mpv ?: return
        runCatching {
            if (restoreSpeed != null) {
                lib.setPropertyString("play-direction", "forward")
                lib.setPropertyDouble("speed", restoreSpeed.coerceIn(0.25, 8.0))
                if (restorePaused) lib.setPropertyBoolean("pause", true)
            }
        }
        if (restoreSpeed != null) {
            _state.update {
                it.copy(
                    speed = restoreSpeed.coerceIn(0.25, 8.0),
                    playBackward = false,
                    paused = if (restorePaused) true else it.paused,
                )
            }
        }
    }

    fun setPitch(pitch: Double) {
        runCatching { mpv?.setPropertyDouble("pitch", pitch.coerceIn(0.01, 100.0)) }
    }

    fun setPitchCorrection(enabled: Boolean) {
        runCatching { mpv?.setPropertyBoolean("audio-pitch-correction", enabled) }
    }

    fun setPitchSemitones(semitones: Int) = setPitch(Math.pow(2.0, semitones / 12.0))

    fun setVolume(volume: Double) {
        val v = volume.coerceIn(0.0, 150.0)
        runCatching { mpv?.setPropertyDouble("volume", v) }
        _state.update { it.copy(volume = v) }
    }

    /** Swap a track without touching playback state. Track changes only
     *  reconfigure the decoder; they must never stop or reload the file. */
    private fun switchTrack(property: String, id: Int?) {
        val lib = mpv ?: return
        val wasPlaying = _state.value.playing && !_state.value.paused
        runCatching {
            lib.command(arrayOf("set", property, if (id == null) "no" else id.toString()))
        }
        // Some mpv builds briefly pause while the new decoder starts. Keep
        // the clock running so the video isn't interrupted.
        if (wasPlaying) runCatching { lib.setPropertyBoolean("pause", false) }
        // let the decoder settle before re-reading track-list
        main.postDelayed({ refreshTracks() }, 120L)
    }

    fun setVideoTrack(id: Int?) {
        _state.update { s ->
            s.copy(videoTracks = s.videoTracks.map { it.copy(selected = it.id == id) })
        }
        switchTrack("vid", id)
    }

    fun setAudioTrack(id: Int?) {
        _state.update { s ->
            s.copy(audioTracks = s.audioTracks.map { it.copy(selected = it.id == id) })
        }
        switchTrack("aid", id)
    }

    fun setSubtitleTrack(id: Int?) {
        _state.update { s ->
            s.copy(subTracks = s.subTracks.map { it.copy(selected = it.id == id) })
        }
        if (id != null) setSubtitleVisible(true)
        switchTrack("sid", id)
    }

    /** mpv-style track cycle: 1 -> 2 -> ... -> N -> Off (<none>) -> 1. */
    private fun nextTrackInCycle(tracks: List<MpvTrack>): TrackCycleResult {
        if (tracks.isEmpty()) return TrackCycleResult(null, 0, 0)
        val cur = tracks.indexOfFirst { it.selected }
        return when {
            cur < 0 -> TrackCycleResult(tracks[0], 1, tracks.size)
            cur + 1 < tracks.size -> TrackCycleResult(tracks[cur + 1], cur + 2, tracks.size)
            else -> TrackCycleResult(null, 0, tracks.size)
        }
    }

    fun cycleVideoTrack(): TrackCycleResult {
        val next = nextTrackInCycle(_state.value.videoTracks)
        if (next.total > 0) setVideoTrack(next.track?.id)
        return next
    }

    fun cycleAudioTrack(): TrackCycleResult {
        val next = nextTrackInCycle(_state.value.audioTracks)
        if (next.total > 0) setAudioTrack(next.track?.id)
        return next
    }

    fun cycleSubtitleTrack(): TrackCycleResult {
        val next = nextTrackInCycle(_state.value.subTracks)
        if (next.total > 0) setSubtitleTrack(next.track?.id)
        return next
    }

    /** Show/hide subtitles without losing the selected track. */
    fun setSubtitleVisible(visible: Boolean) {
        runCatching { mpv?.setPropertyString("sub-visibility", if (visible) "yes" else "no") }
    }

    fun addSubtitle(url: String, select: Boolean = true) {
        runCatching {
            mpv?.command(
                arrayOf("sub-add", url, if (select) "select" else "auto", "bplay"),
            )
        }
        main.postDelayed({ refreshTracks() }, 500)
    }

    fun setAudioOnly(enabled: Boolean) {
        runCatching { mpv?.setPropertyString("vid", if (enabled) "no" else "auto") }
        _state.update { it.copy(audioOnly = enabled) }
    }

    fun setLoopFile(enabled: Boolean) {
        runCatching { mpv?.setPropertyString("loop-file", if (enabled) "inf" else "no") }
        _state.update { it.copy(loopFile = enabled) }
    }

    fun setLoopPlaylist(enabled: Boolean) {
        runCatching { mpv?.setPropertyString("loop-playlist", if (enabled) "inf" else "no") }
        _state.update { it.copy(loopPlaylist = enabled) }
    }

    /** Apply A/V/subtitle delays. mpv has no video-delay, so video shift is
     * implemented as the inverse audio delay plus a timing offset. */
    fun setDelays(audio: Float, sub: Float, video: Float) {
        val lib = mpv ?: return
        // Positive videoDelay means video should appear later; that is the
        // same as delaying audio by a negative amount relative to video.
        runCatching { lib.setPropertyDouble("audio-delay", (audio - video).toDouble()) }
        runCatching { lib.setPropertyDouble("sub-delay", (sub - video).toDouble()) }
        // Fine-grained timing nudge for video sync (0..1 fraction of frame).
        runCatching { lib.setPropertyDouble("video-timing-offset", 0.05 + video.coerceIn(-1f, 1f) * 0.04) }
        _state.update { it.copy(audioDelay = audio, subDelay = sub, videoDelay = video) }
    }

    fun setDeinterlace(enabled: Boolean) {
        runCatching {
            mpv?.setPropertyString("deinterlace", if (enabled) "yes" else "no")
        }
        _state.update { it.copy(deinterlace = enabled) }
    }

    private var savedZoomBeforePreview: Double? = null

    fun setVideoZoom(zoom: Double) {
        val z = zoom.coerceIn(-1.0, 3.0)
        runCatching { mpv?.setPropertyDouble("video-zoom", z) }
        _state.update { it.copy(zoom = z) }
    }

    /**
     * Temporarily override video scaling while inspecting settings in the live
     * preview well (`Scaled` = fit to well, `1x` = native 1:1 source pixels,
     * `2x` = 200%, `4x` = 400%). Call [clearPreviewZoom] when leaving Settings
     * so fullscreen playback restores the previous zoom cleanly.
     */
    fun setPreviewZoom(mode: PreviewZoom) {
        val lib = mpv
        val prevMode = _state.value.previewZoom
        if (prevMode == PreviewZoom.Scaled && mode != PreviewZoom.Scaled && savedZoomBeforePreview == null) {
            savedZoomBeforePreview = _state.value.zoom
        }
        when (mode) {
            PreviewZoom.Scaled -> {
                val restore = savedZoomBeforePreview ?: 0.0
                savedZoomBeforePreview = null
                runCatching {
                    lib?.setPropertyString("video-unscaled", "no")
                    lib?.setPropertyDouble("video-zoom", restore)
                }
                _state.update { it.copy(previewZoom = mode, zoom = restore) }
            }
            PreviewZoom.X1 -> {
                runCatching {
                    lib?.setPropertyString("video-unscaled", "yes")
                    lib?.setPropertyDouble("video-zoom", 0.0)
                }
                _state.update { it.copy(previewZoom = mode) }
            }
            PreviewZoom.X2 -> {
                runCatching {
                    lib?.setPropertyString("video-unscaled", "yes")
                    lib?.setPropertyDouble("video-zoom", 1.0)
                }
                _state.update { it.copy(previewZoom = mode) }
            }
            PreviewZoom.X4 -> {
                runCatching {
                    lib?.setPropertyString("video-unscaled", "yes")
                    lib?.setPropertyDouble("video-zoom", 2.0)
                }
                _state.update { it.copy(previewZoom = mode) }
            }
        }
    }

    fun clearPreviewZoom() {
        if (_state.value.previewZoom != PreviewZoom.Scaled || savedZoomBeforePreview != null) {
            setPreviewZoom(PreviewZoom.Scaled)
        }
    }

    fun cycleAbLoop() {
        val s = _state.value
        when {
            s.abA == null -> setAbLoop(s.position, null)
            s.abB == null -> {
                if (s.position > s.abA) setAbLoop(s.abA, s.position)
                else setAbLoop(s.position, s.abA)
            }
            else -> {
                runCatching {
                    mpv?.setPropertyString("ab-loop-a", "no")
                    mpv?.setPropertyString("ab-loop-b", "no")
                }
                _state.update { it.copy(abA = null, abB = null) }
            }
        }
    }

    private fun setAbLoop(a: Double?, b: Double?) {
        runCatching {
            if (a == null) mpv?.setPropertyString("ab-loop-a", "no")
            else mpv?.setPropertyDouble("ab-loop-a", a)
            if (b == null) mpv?.setPropertyString("ab-loop-b", "no")
            else mpv?.setPropertyDouble("ab-loop-b", b)
        }
        _state.update { it.copy(abA = a, abB = b) }
    }

    fun setAspect(mode: String) {
        val lib = mpv ?: return
        runCatching {
            when {
                mode == "fill" -> {
                    lib.setPropertyString("video-aspect-override", "no")
                    lib.setPropertyString("keepaspect", "yes")
                    lib.setPropertyDouble("panscan", 1.0)
                }
                mode == "stretch" -> {
                    lib.setPropertyString("video-aspect-override", "no")
                    lib.setPropertyString("keepaspect", "no")
                    lib.setPropertyDouble("panscan", 0.0)
                }
                mode.contains(":") -> {
                    lib.setPropertyString("keepaspect", "yes")
                    lib.setPropertyDouble("panscan", 0.0)
                    lib.setPropertyString("video-aspect-override", mode)
                }
                else -> {
                    lib.setPropertyString("video-aspect-override", "no")
                    lib.setPropertyString("keepaspect", "yes")
                    lib.setPropertyDouble("panscan", 0.0)
                }
            }
        }
        _state.update { it.copy(aspect = mode, zoom = 0.0) }
        runCatching { lib.setPropertyDouble("video-zoom", 0.0) }
    }

    /**
     * Capture a frame at the current playback position. We ask mpv for
     * `time-pos` and grab that timestamp via MediaMetadataRetriever. mpv's own
     * `screenshot-to-file` is unreliable in some libmpv builds (the image
     * encoder can be missing), so the retriever is the dependable path here.
     * Returns a temporary JPEG file the caller should delete, or null.
     */
    suspend fun captureCurrentFrame(): File? = withContext(Dispatchers.IO) {
        val lib = mpv ?: return@withContext null
        if (!_state.value.hasVideo) return@withContext null
        val url = runCatching { lib.getPropertyString("path") }.getOrNull() ?: return@withContext null
        val pos = runCatching {
            lib.getPropertyDouble("playback-time") ?: lib.getPropertyDouble("time-pos")
        }.getOrNull() ?: 0.0
        val retriever = android.media.MediaMetadataRetriever()
        try {
            retriever.setDataSource(url, emptyMap<String, String>())
            val candidates = listOf(
                (pos * 1_000_000L).toLong(),
                ((pos - 1.0).coerceAtLeast(0.0) * 1_000_000L).toLong(),
                2_000_000L, 0L,
            )
            val frame = candidates.firstNotNullOfOrNull { t ->
                runCatching {
                    retriever.getFrameAtTime(t, android.media.MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                }.getOrNull()
            } ?: runCatching { retriever.frameAtTime }.getOrNull()
                ?: return@withContext null
            val dir = File(appContext.cacheDir, "shots").apply { mkdirs() }
            val file = File(dir, "bplay-frame-${System.currentTimeMillis()}.jpg")
            java.io.FileOutputStream(file).use { out ->
                frame.compress(android.graphics.Bitmap.CompressFormat.JPEG, 85, out)
            }
            file.takeIf { it.length() > 0 }
        } catch (_: Exception) {
            null
        } finally {
            runCatching { retriever.release() }
        }
    }

    /** Whether the end-of-video mode wants the playback session to stay alive
     * (e.g. holding on the last frame or awaiting the user's choice). */
    fun keepSessionOnEnd(): Boolean = when (prefs.settings.value.endAction) {
        "idle", "ask" -> true
        else -> false
    }

    suspend fun screenshot(): File? = withContext(Dispatchers.IO) {
        val lib = mpv ?: return@withContext null
        val url = runCatching { lib.getPropertyString("path") }.getOrNull() ?: return@withContext null
        val retriever = android.media.MediaMetadataRetriever()
        try {
            retriever.setDataSource(url, emptyMap<String, String>())
            val frame = listOf(2_000_000L, 0L, 5_000_000L).firstNotNullOfOrNull { t ->
                runCatching {
                    retriever.getFrameAtTime(t, android.media.MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                }.getOrNull()
            } ?: runCatching { retriever.frameAtTime }.getOrNull()
                ?: return@withContext null
            val dir = File(appContext.cacheDir, "shots").apply { mkdirs() }
            val file = File(dir, "bplay-${System.currentTimeMillis()}.jpg")
            java.io.FileOutputStream(file).use { out ->
                frame.compress(android.graphics.Bitmap.CompressFormat.JPEG, 85, out)
            }
            file.takeIf { it.length() > 0 }
        } catch (_: Exception) {
            null
        } finally {
            runCatching { retriever.release() }
        }
    }

    // ---------------------------------------------------------------- refresh

    private fun refreshTracks() {
        val lib = mpv ?: return
        main.post {
            val video = mutableListOf<MpvTrack>()
            val audio = mutableListOf<MpvTrack>()
            val subs = mutableListOf<MpvTrack>()
            val count = runCatching { lib.getPropertyInt("track-list/count") ?: 0 }.getOrDefault(0)
            for (i in 0 until count.coerceIn(0, 128)) {
                val type = lib.getPropertyString("track-list/$i/type") ?: continue
                val id = lib.getPropertyInt("track-list/$i/id") ?: continue
                val track = MpvTrack(
                    id = id,
                    type = type,
                    lang = lib.getPropertyString("track-list/$i/lang"),
                    title = lib.getPropertyString("track-list/$i/title"),
                    codec = lib.getPropertyString("track-list/$i/codec"),
                    selected = lib.getPropertyBoolean("track-list/$i/selected") ?: false,
                )
                when (type) {
                    "video" -> video.add(track)
                    "audio" -> audio.add(track)
                    "sub" -> subs.add(track)
                }
            }
            _state.update { it.copy(videoTracks = video, audioTracks = audio, subTracks = subs) }
        }
    }

    private fun refreshChapters() {
        val lib = mpv ?: return
        main.post {
            val chapters = mutableListOf<ChapterMark>()
            val count = runCatching { lib.getPropertyInt("chapter-list/count") ?: 0 }.getOrDefault(0)
            for (i in 0 until count.coerceIn(0, 512)) {
                val time = lib.getPropertyDouble("chapter-list/$i/time") ?: continue
                val title = lib.getPropertyString("chapter-list/$i/title").orEmpty()
                chapters.add(ChapterMark(time, title))
            }
            _state.update { it.copy(chapters = chapters) }
        }
    }

    private fun refreshLoops() {
        val lib = mpv ?: return
        main.post {
            _state.update {
                it.copy(
                    loopFile = lib.getPropertyString("loop-file") == "inf",
                    loopPlaylist = lib.getPropertyString("loop-playlist") == "inf",
                )
            }
        }
    }

    private fun onFileLoaded() {
        val lib = mpv ?: return
        val gen = loadGeneration
        main.post {
            if (gen != loadGeneration) return@post
            val rawDuration = runCatching { lib.getPropertyDouble("duration") ?: 0.0 }.getOrDefault(0.0)
            // A remembered fix is only plausible if it is roughly half the
            // container duration (the doubled-Duration case it exists for).
            // A tiny value means an earlier premature EOF or a network stall
            // was mistaken for the real end; ignore it and trust the container.
            val fix = _state.value.durationFix
            val useFix = fix > 0.0 && (rawDuration <= 0.0 || fix >= rawDuration * 0.4)
            val duration = if (useFix) fix else rawDuration
            val paused = runCatching { lib.getPropertyBoolean("pause") ?: false }.getOrDefault(false)
            // Re-sync the playhead now that the new file is current. A stale
            // time-pos event from the previous file may have landed in the
            // state after setMedia's reset (observer callbacks are posted).
            val rawPos = runCatching {
                lib.getPropertyDouble("playback-time")
                    ?: lib.getPropertyDouble("time-pos") ?: 0.0
            }.getOrDefault(0.0)
            if (rawPos > 0.0) lastPos = rawPos
            _state.update {
                it.copy(
                    playing = true,
                    paused = paused,
                    duration = duration,
                    durationFix = if (useFix) fix else 0.0,
                    position = rawPos.coerceAtLeast(0.0),
                    ended = false,
                    error = null,
                )
            }
            updateWakeLock(!paused)
            refreshTracks()
            refreshChapters()
            refreshLoops()
            val gamma = lib.getPropertyString("video-params/gamma")
            val stereoIn = lib.getPropertyString("video-params/stereo-in").orEmpty()
            _state.update {
                it.copy(
                    hwdec = lib.getPropertyString("hwdec-current").orEmpty(),
                    videoHdr = HdrMapping.isHdrTransfer(gamma),
                    stereoIn = stereoIn,
                    videoWidth = runCatching { lib.getPropertyInt("video-params/w") }.getOrNull() ?: it.videoWidth,
                    videoHeight = runCatching { lib.getPropertyInt("video-params/h") }.getOrNull() ?: it.videoHeight,
                )
            }
            HdrMapping.apply(lib, appContext, videoSettings(), HdrMapping.isHdrTransfer(gamma))
            syncStereoShaders(lib, videoSettings())
            // Re-apply after the AudioTrack exists so the session effect chain
            // is attached to the new track.
            AudioEffects.apply(appContext, videoSettings())
            onFileLoaded?.invoke()

            val seek = pendingSeek
            pendingSeek = 0.0
            if (seek > 0.5) this@MpvController.seekTo(seek)

            if (prefs.settings.value.skipIntro) {
                val introChapter = _state.value.chapters.firstOrNull {
                    val t = it.title.lowercase(Locale.US)
                    (t.contains("intro") || t.contains("opening")) && it.time < 10.0
                }
                val next = introChapter?.let { c ->
                    _state.value.chapters.firstOrNull { it.time > c.time }?.time
                }
                if (next != null) this@MpvController.seekTo(next)
            }
        }
    }

    // ---------------------------------------------------------------- events

    override fun event(eventId: Int) {
        when (eventId) {
            MpvEvent.MPV_EVENT_FILE_LOADED -> onFileLoaded()
            MpvEvent.MPV_EVENT_PLAYBACK_RESTART -> {
                val gen = loadGeneration
                main.post {
                    if (gen != loadGeneration) return@post
                    if (_state.value.playing) {
                        _state.update { it.copy(frameReady = true) }
                    }
                }
            }
            MpvEvent.MPV_EVENT_END_FILE -> {
                // mpv exposes the load failure reason as the `error` property.
                // Normal end-of-file reports "success"/"eof" and is handled by
                // eof-reached, so only notify for real failures.
                val err = runCatching { mpv?.getPropertyString("error") }.getOrNull()
                if (!err.isNullOrBlank() && err != "success" && err != "eof") {
                    val gen = loadGeneration
                    main.post {
                        if (gen != loadGeneration) return@post
                        _state.update {
                            it.copy(playing = false, ended = false, error = err)
                        }
                        onLoadError?.invoke(err)
                    }
                }
            }
            MpvEvent.MPV_EVENT_VIDEO_RECONFIG -> {
                val lib = mpv ?: return
                val hdr = HdrMapping.isHdrTransfer(
                    runCatching { lib.getPropertyString("video-params/gamma") }.getOrNull(),
                )
                val stereoIn = runCatching { lib.getPropertyString("video-params/stereo-in") }.getOrNull().orEmpty()
                val width = runCatching { lib.getPropertyInt("video-params/w") }.getOrNull() ?: 0
                val height = runCatching { lib.getPropertyInt("video-params/h") }.getOrNull() ?: 0
                val gen = loadGeneration
                main.post {
                    if (gen != loadGeneration) return@post
                    val changed = _state.value.videoHdr != hdr
                    _state.update {
                        it.copy(
                            videoWidth = width,
                            videoHeight = height,
                            videoHdr = hdr,
                            stereoIn = stereoIn,
                        )
                    }
                    if (changed) HdrMapping.apply(lib, appContext, videoSettings(), hdr)
                    syncStereoShaders(lib, videoSettings())
                }
            }
        }
    }

    override fun eventProperty(property: String) {
        when (property) {
            "track-list", "vid", "aid", "sid" -> refreshTracks()
            "chapter-list" -> refreshChapters()
        }
    }

    override fun eventProperty(property: String, value: Long) {
        val gen = loadGeneration
        when (property) {
            "video-params/w" -> main.post {
                if (gen != loadGeneration) return@post
                _state.update { it.copy(videoWidth = value.toInt()) }
                mpv?.let { syncStereoShaders(it, videoSettings()) }
            }
            "video-params/h" -> main.post {
                if (gen != loadGeneration) return@post
                _state.update { it.copy(videoHeight = value.toInt()) }
                mpv?.let { syncStereoShaders(it, videoSettings()) }
            }
        }
    }

    override fun eventProperty(property: String, value: Double) {
        val gen = loadGeneration
        main.post {
            if (gen != loadGeneration) return@post
            when (property) {
                "playback-time" -> {
                    if (value.isFinite() && value > 0.0) lastPos = value
                    _state.update {
                        val spurious = value <= 0.0 && it.position > 1.0 &&
                            SystemClock.elapsedRealtime() >= seekGuardUntil
                        val ready = it.frameReady || (it.playing && it.hasVideo)
                        it.copy(
                            position = if (value.isFinite() && !spurious) value else it.position,
                            frameReady = ready,
                        )
                    }
                }
                "duration" -> _state.update {
                    if (it.durationFix > 0.0) it
                    else it.copy(duration = if (value > 0) value else it.duration)
                }
                "demuxer-cache-time" -> _state.update {
                    it.copy(buffered = if (value.isFinite()) value else it.buffered)
                }
                "volume" -> _state.update { it.copy(volume = value) }
                "speed" -> _state.update { it.copy(speed = value) }
                "video-zoom" -> _state.update { it.copy(zoom = value) }
                "audio-delay" -> _state.update { it.copy(audioDelay = (value + _state.value.videoDelay).toFloat()) }
                "sub-delay" -> _state.update { it.copy(subDelay = (value + _state.value.videoDelay).toFloat()) }
                "cache-speed" -> _state.update { it.copy(cacheSpeed = value) }
                "demuxer-cache-duration" -> _state.update { it.copy(cacheDuration = value) }
                "cache-buffering-state" -> _state.update { it.copy(bufferingState = value) }
                "video-bitrate" -> _state.update { it.copy(videoBitrate = if (value.isFinite()) value else 0.0) }
                "audio-bitrate" -> _state.update { it.copy(audioBitrate = if (value.isFinite()) value else 0.0) }
            }
        }
    }

    override fun eventProperty(property: String, value: Boolean) {
        val gen = loadGeneration
        main.post {
            if (gen != loadGeneration) return@post
            when (property) {
                "pause" -> {
                    val wasPaused = _state.value.paused
                    _state.update { it.copy(paused = value) }
                    updateWakeLock(!value)
                    if (value && !wasPaused && _state.value.hasVideo) {
                        onPaused?.invoke()
                    }
                }
                "paused-for-cache" -> _state.update { it.copy(buffering = value) }
                "idle-active" -> if (value) _state.update { it.copy(playing = false) }
                "eof-reached" -> if (value) {
                    // Ignore EOF reports that arrive during/after a seek. Only
                    // treat it as a genuine end when we're not seeking.
                    if (SystemClock.elapsedRealtime() < seekGuardUntil) return@post
                    val stillSeeking = runCatching {
                        mpv?.getPropertyBoolean("seeking") ?: false
                    }.getOrDefault(false)
                    if (stillSeeking) return@post
                    val s = _state.value
                    // Some demuxers (AVI in particular) briefly report EOF after
                    // a seek/index read while the playhead is still mid-file.
                    // Only accept EOF when the clock is actually at the end.
                    val pos = maxOf(s.position, lastPos)
                    if (s.duration > 0.0 && pos > 0.0 &&
                        pos < s.duration - 5.0
                    ) {
                        return@post
                    }
                    _state.update { it.copy(playing = false, paused = true, ended = true) }
                    updateWakeLock(false)
                    if (!s.loopFile) runCatching { onEnded?.invoke() }
                }
            }
        }
    }

    override fun eventProperty(property: String, value: String) {
        val gen = loadGeneration
        main.post {
            if (gen != loadGeneration) return@post
            when (property) {
                "media-title" -> {
                    val incoming = DisplayNames.humanize(value)
                    val curUrl = _state.value.mediaUrl
                    val tokenPart = if (curUrl.startsWith("bp")) curUrl.substringAfter("://", "") else ""
                    val isOpaqueToken = tokenPart.isNotEmpty() &&
                        (value == tokenPart || incoming == tokenPart || value == curUrl)
                    // mpv falls back to "stream" or the opaque bpsmb/bpftp/bpdav/bpfd
                    // token when a file has no embedded title tag. Keep our real title.
                    if (incoming.isNotBlank() && !isOpaqueToken && !incoming.equals("stream", ignoreCase = true)) {
                        _state.update { it.copy(title = incoming) }
                    }
                    mpv?.let { syncStereoShaders(it, videoSettings()) }
                }
                "video-params/stereo-in" -> {
                    _state.update { it.copy(stereoIn = value) }
                    mpv?.let { syncStereoShaders(it, videoSettings()) }
                }
                "loop-file" -> _state.update { it.copy(loopFile = value == "inf") }
                "loop-playlist" -> _state.update { it.copy(loopPlaylist = value == "inf") }
                "hwdec-current" -> _state.update { it.copy(hwdec = value) }
                "video-params/gamma" -> {
                    val hdr = HdrMapping.isHdrTransfer(value)
                    val changed = _state.value.videoHdr != hdr
                    _state.update { it.copy(videoHdr = hdr) }
                    if (changed) {
                        mpv?.let { lib ->
                            HdrMapping.apply(lib, appContext, videoSettings(), hdr)
                        }
                    }
                }
            }
        }
    }

    override fun logMessage(prefix: String, level: Int, text: String) {
        if (app.bplay.BuildConfig.DEBUG && level <= 2) {
            android.util.Log.w("BPlayMpv", "$prefix: $text")
        }
        synchronized(logLock) {
            logLines.addLast("$prefix $text")
            while (logLines.size > 200) logLines.removeFirst()
        }
    }

    val logText: String
        get() = synchronized(logLock) { logLines.joinToString("\n") }

    // ------------------------------------------------------ focus / wake lock

    private fun requestAudioFocus() {
        val am = audioManager ?: return
        val request = focusRequest ?: return
        if (hasAudioFocus) return
        runCatching {
            hasAudioFocus =
                am.requestAudioFocus(request) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        }
    }

    private fun abandonAudioFocus() {
        val am = audioManager ?: return
        val request = focusRequest ?: return
        if (!hasAudioFocus) return
        runCatching { am.abandonAudioFocusRequest(request) }
        hasAudioFocus = false
    }

    private fun updateWakeLock(playing: Boolean) {
        val lock = wakeLock ?: return
        try {
            if (playing) {
                if (!lock.isHeld) lock.acquire(6 * 60 * 60 * 1000L)
            } else if (lock.isHeld) {
                lock.release()
            }
        } catch (_: Exception) {
            // SecurityException or dead object; playback continues regardless
        }
    }

    // ---------------------------------------------------------------- release

    fun release() {
        if (released) return
        detach()
        released = true
        updateWakeLock(false)
        abandonAudioFocus()
        runCatching { mpv?.removeObserver(this) }
        runCatching { mpv?.removeLogObserver(this) }
        runCatching { mpv?.destroy() }
        AudioEffects.release()
    }

    private fun mpvDither(v: String): String = when (v) {
        "no", "fruit", "ordered", "error-diffusion" -> v
        else -> "fruit"
    }

    private fun fmt(d: Double): String = String.format(Locale.US, "%.3f", d)
}
