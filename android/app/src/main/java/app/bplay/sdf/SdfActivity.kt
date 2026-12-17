package app.bplay.sdf

import android.app.AlertDialog
import android.app.PictureInPictureParams
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.text.InputType
import android.text.TextUtils
import android.util.Rational
import android.view.Gravity
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.ArrayAdapter
import android.widget.Button
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.Spinner
import android.widget.TextView
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.ContextCompat
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import app.bplay.MainActivity
import app.bplay.data.AppPrefs
import app.bplay.data.BendApi
import app.bplay.data.DiscoverHost
import app.bplay.data.DisplayNames
import app.bplay.data.Entry
import app.bplay.data.Favourite
import app.bplay.data.HistoryItem
import app.bplay.data.LibraryFolder
import app.bplay.data.LocalMedia
import app.bplay.data.MediaItem
import app.bplay.data.MediaLibrary
import app.bplay.data.NetworkProbe
import app.bplay.data.PlaylistEntry
import app.bplay.data.QualityProfile
import app.bplay.data.Share
import app.bplay.data.ShareDraft
import app.bplay.data.kindForName
import app.bplay.player.AspectRatio
import app.bplay.player.HdrMapping
import app.bplay.player.MpvController
import app.bplay.player.PlaybackService
import app.bplay.player.PlayerHolder
import app.bplay.player.PlayerUiState
import app.bplay.player.PreviewZoom
import app.bplay.player.Stereo3d
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.util.Locale
import java.util.UUID

/**
 * Native OpenGL ES 3.0 SDF front end for BPlay.
 *
 * Renders live libmpv video on a persistent underlying [SurfaceView] with
 * [BPlaySdfView] composited directly above it as a translucent MediaOverlay
 * (0 Hz GPU idle sleep when watching video with the OSC hidden). Shares
 * `bplay.wal`, `AppPrefs`, [PlayerHolder], and [PlaybackService] with the
 * Compose flavor.
 */
class SdfActivity : ComponentActivity() {

    companion object {
        private const val SHELL_NAME = "sdf"
        private const val HOME_LIB_SLOTS = 4
        private const val SHARES_ROW_SLOTS = 9
        private const val LIB_SLOTS = 8
        private const val BROWSE_SLOTS = 8
        private const val OSC_HIDE_MS = 4_000L
        private const val EXTRA_BROWSE_URI = "browse_uri"

        @Volatile
        var activityStarted: Boolean = false
            private set
    }

    private sealed class LibRow {
        data class Library(val lib: MediaLibrary) : LibRow()
        data class History(val item: HistoryItem) : LibRow()
        data class Playlist(val entry: PlaylistEntry, val index: Int) : LibRow()
        data class Fav(val fav: Favourite) : LibRow()
    }

    private sealed class ShareRow {
        data class Header(val title: String) : ShareRow()
        data class Saved(val share: Share) : ShareRow()
        data class Discovered(val host: DiscoverHost) : ShareRow()
    }

    private data class PathCrumb(
        val label: String,
        val uri: String?,
        val collapsed: List<PathCrumb> = emptyList(),
    )

    private lateinit var videoSurface: SurfaceView
    private lateinit var sdf: BPlaySdfView
    private val prefs by lazy { AppPrefs(applicationContext) }
    private val controller: MpvController
        get() = PlayerHolder.get(applicationContext, prefs)

    private var shares: List<Share> = emptyList()
    private var discoveredHosts: List<DiscoverHost> = emptyList()
    private var shareRows: List<ShareRow> = emptyList()
    private var shareFilter: String = "All"
    private val shareLatencyMs = HashMap<String, Long>()
    private val hostLatencyMs = HashMap<String, Long>()
    private var latencyJob: Job? = null
    private var history: List<HistoryItem> = emptyList()
    private var playlist: List<PlaylistEntry> = emptyList()
    private var libRows: List<LibRow> = emptyList()
    private var entries: List<Entry> = emptyList()
    private var sortedEntries: List<Entry> = emptyList()
    private var activeLibrary: MediaLibrary? = null

    private var homeLibOffset = 0
    private var sharesRowOffset = 0
    private var libOffset = 0
    private var browseOffset = 0

    private var browseUri: String = ""
    private var returnViewFromBrowser: String = "shares"
    private val browseStack = ArrayDeque<String>()
    private val browseCache = LinkedHashMap<String, List<Entry>>()
    private val browseScrollCache = HashMap<String, Int>()
    private var browseJob: Job? = null
    private var browseGeneration: Int = 0
    private var searchQuery: String = ""
    private var scanning = false
    private var returnViewFromPlayer: String = "home"
    private var returnViewFromSettings: String = "home"
    private var openedSettingsFromPlayer: Boolean = false
    private var displayedCrumbs: List<PathCrumb> = emptyList()

    // Playback queue owned by the SDF shell
    private var queue: List<MediaItem> = emptyList()
    private var queueIndex: Int = -1
    private var currentSourceUri: String = ""
    private var currentTitle: String = ""
    private var subsVisible: Boolean = true
    private var oscVisible: Boolean = true
    private var controlsLocked: Boolean = false
    private var draggingSeek: Boolean = false
    private var oscHideJob: Job? = null
    private var hintClearJob: Job? = null
    private var gestureSeekBasePos: Double = -1.0
    private var gestureSeekTargetPos: Double = -1.0
    private var gestureVol: Double = -1.0
    private var timeScaleStarted: Boolean = false
    private var savedSpeedBeforeShuttle: Double = 1.0
    private var savedPausedBeforeShuttle: Boolean = false
    private var lastSavedPos: Double = -1.0
    private var lastSavedUri: String = ""
    private var lastUiSecond: Long = -1L
    private var lastUiPlaying: Boolean? = null
    private var lastUiCodec: String = ""
    private var lastUiTracksSig: String = ""
    private var brightnessLevel: Float = 0.85f

    private lateinit var miniBar: LinearLayout
    private lateinit var miniTitle: TextView
    private lateinit var miniTime: TextView
    private lateinit var miniPlay: TextView
    private var miniHidden = false
    private var insetTopPx = 0
    private var insetBottomPx = 0
    private var insetLeftPx = 0
    private var insetRightPx = 0

    private var onLocalFolderPicked: ((LibraryFolder) -> Unit)? = null

    private val pickLocalFolder = registerForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri ->
        val cb = onLocalFolderPicked
        onLocalFolderPicked = null
        if (uri != null) {
            runCatching {
                contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val label = LocalMedia.treeDisplayLabel(applicationContext, uri)
            cb?.invoke(LibraryFolder(uri.toString(), label))
        }
    }

    private val pickFile = registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        uri?.let { openLocalDocument(it) }
    }

    private val pickMultipleFiles = registerForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris ->
        if (uris.isNotEmpty()) openLocalDocuments(uris)
    }

    private val transportReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            when (intent?.action) {
                PlaybackService.ACTION_UI_NEXT -> playNext()
                PlaybackService.ACTION_UI_PREV -> playPrev()
                PlaybackService.ACTION_UI_CLOSE -> stopPlayback()
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        WindowCompat.setDecorFitsSystemWindows(window, false)
        window.addFlags(WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS)
        window.statusBarColor = Color.parseColor("#0E1116")
        window.navigationBarColor = Color.parseColor("#0E1116")
        window.decorView.setBackgroundColor(Color.parseColor("#0E1116"))

        val root = FrameLayout(this).apply {
            setBackgroundColor(Color.BLACK)
        }

        videoSurface = SurfaceView(this).apply {
            isClickable = false
            isFocusable = false
            holder.addCallback(object : SurfaceHolder.Callback {
                override fun surfaceCreated(holder: SurfaceHolder) {
                    controller.onSurfaceCreated(holder.surface)
                }

                override fun surfaceChanged(
                    holder: SurfaceHolder,
                    format: Int,
                    width: Int,
                    height: Int,
                ) {
                    controller.onSurfaceChanged(width, height)
                }

                override fun surfaceDestroyed(holder: SurfaceHolder) {
                    controller.onSurfaceDestroyed(holder.surface)
                }
            })
        }

        sdf = BPlaySdfView(this)
        sdf.setListener(object : BPlaySdfView.Listener {
            override fun onAction(id: String, action: String): Boolean {
                if (!handles(id)) return false
                runOnUiThread { handleAction(id) }
                return true
            }

            override fun onNavigate(viewId: String) {
                runOnUiThread { onSdfNavigate(viewId) }
            }

            override fun onBind(bind: String, value: Any?) {
                runOnUiThread { onSdfBind(bind, value) }
            }

            override fun onSliderDrag(bind: String, value: Any?) {
                runOnUiThread { onSdfSliderDrag(bind, value) }
            }

            override fun onBlankTap(viewId: String) {
                runOnUiThread {
                    if (viewId == "player") toggleOsc()
                }
            }

            override fun onScroll(viewId: String, deltaRows: Int) {
                runOnUiThread { handleScroll(viewId, deltaRows) }
            }

            override fun onScrollTo(viewId: String, fraction: Float) {
                runOnUiThread { handleScrollTo(viewId, fraction) }
            }

            override fun onLongPress(id: String) {
                runOnUiThread { handleLongPress(id) }
            }

            override fun onPlayerGesture(kind: String, delta: Float, commit: Boolean) {
                runOnUiThread { handlePlayerGesture(kind, delta, commit) }
            }

            override fun onTimeScale(rate: Float, ended: Boolean) {
                runOnUiThread { handleTimeScale(rate, ended) }
            }

            override fun onUserInteraction() {
                runOnUiThread {
                    if (sdf.activeViewId == "player" && oscVisible) scheduleOscAutoHide()
                }
            }

            override fun onVideoWellChanged(
                fullScreen: Boolean,
                leftPx: Int,
                topPx: Int,
                widthPx: Int,
                heightPx: Int,
            ) {
                runOnUiThread {
                    val lp = if (fullScreen) {
                        FrameLayout.LayoutParams(
                            ViewGroup.LayoutParams.MATCH_PARENT,
                            ViewGroup.LayoutParams.MATCH_PARENT,
                        )
                    } else {
                        FrameLayout.LayoutParams(
                            widthPx.coerceAtLeast(2),
                            heightPx.coerceAtLeast(2),
                        ).apply {
                            leftMargin = leftPx
                            topMargin = topPx
                        }
                    }
                    videoSurface.layoutParams = lp
                }
            }
        })

        root.addView(
            videoSurface,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            ),
        )
        root.addView(
            sdf,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            ),
        )
        miniBar = buildMiniBar()
        root.addView(
            miniBar,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply { gravity = Gravity.BOTTOM },
        )
        setContentView(root)

        ViewCompat.setOnApplyWindowInsetsListener(root) { _, insets ->
            val safe = insets.getInsets(
                WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout(),
            )
            insetLeftPx = safe.left
            insetTopPx = safe.top
            insetRightPx = safe.right
            insetBottomPx = safe.bottom
            updateMiniBar()
            insets
        }
        ViewCompat.requestApplyInsets(root)

        wireControllerCallbacks()
        collectSettings()
        collectEngine()
        collectPlayerState()
        runHistoryAndVizLoop()
        handleIntent(intent)
    }

    override fun onStart() {
        super.onStart()
        activityStarted = true
        PlayerHolder.registerShell(SHELL_NAME, SdfActivity::class.java)
        PlayerHolder.onNext = { runOnUiThread { playNext() } }
        PlayerHolder.onPrev = { runOnUiThread { playPrev() } }
        PlayerHolder.onClose = { runOnUiThread { stopPlayback() } }
        PlayerHolder.onPip = { runOnUiThread { enterPipMode() } }
        val filter = IntentFilter().apply {
            addAction(PlaybackService.ACTION_UI_NEXT)
            addAction(PlaybackService.ACTION_UI_PREV)
            addAction(PlaybackService.ACTION_UI_CLOSE)
        }
        ContextCompat.registerReceiver(
            this, transportReceiver, filter, ContextCompat.RECEIVER_NOT_EXPORTED,
        )
    }

    override fun onResume() {
        super.onResume()
        if (!::sdf.isInitialized) return
        sdf.onResume()
        prefs.reload()
        pushSettings(prefs.settings.value)
        lifecycleScope.launch {
            if (BendApi.isReady()) {
                loadShares()
                loadHistoryAndPlaylist()
            }
        }
    }

    override fun onPause() {
        saveProgressNow()
        if (::sdf.isInitialized) sdf.onPause()
        super.onPause()
    }

    override fun onStop() {
        super.onStop()
        activityStarted = false
        saveProgressNow()
        val state = PlayerHolder.peek()?.state?.value
        val playing = state?.playing == true && !state.paused
        val s = prefs.settings.value
        if (playing && !isFinishing) {
            if (s.pauseOnBackground) {
                PlayerHolder.peek()?.setPaused(true)
            } else if (s.playInBackground) {
                PlaybackService.start(applicationContext)
            }
        }
    }

    override fun onDestroy() {
        runCatching { unregisterReceiver(transportReceiver) }
        oscHideJob?.cancel()
        hintClearJob?.cancel()
        latencyJob?.cancel()
        PlayerHolder.unregisterShell(SHELL_NAME)
        if (!PlayerHolder.hasActiveUi) {
            PlayerHolder.onNext = null
            PlayerHolder.onPrev = null
            PlayerHolder.onClose = null
            PlayerHolder.onPip = null
        }
        if (isFinishing && !PlaybackService.active && !PlayerHolder.hasOtherShell(SHELL_NAME)) {
            saveProgressNow()
            PlayerHolder.peek()?.stop()
            PlaybackService.stop(applicationContext)
            PlayerHolder.release()
        }
        super.onDestroy()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent)
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        if (!::sdf.isInitialized) return
        syncHomeLibraries()
        syncHomeRecent()
        syncShares()
        syncLibrary()
        syncBrowse()
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration,
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        if (!::sdf.isInitialized) return
        sdf.setPipMode(isInPictureInPictureMode)
        if (isInPictureInPictureMode) {
            oscHideJob?.cancel()
            oscVisible = false
            sdf.setOscVisible(false)
        } else if (sdf.activeViewId == "player") {
            showOsc(autoHide = true)
        }
    }

    private fun enterPipMode() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            toast("Picture-in-Picture requires Android 8.0+")
            return
        }
        val st = PlayerHolder.peek()?.state?.value
        if (st == null || st.mediaUrl.isBlank()) {
            toast("Nothing playing to pop out")
            return
        }
        if (sdf.activeViewId != "player") {
            returnViewFromPlayer = sdf.activeViewId.takeIf { it != "player" } ?: "home"
            sdf.showView("player")
        }
        val w = st.videoWidth.takeIf { it > 0 } ?: 16
        val h = st.videoHeight.takeIf { it > 0 } ?: 9
        // Android PiP requires aspect ratio between 1:2.39 and 2.39:1
        val clampedRatio = (w.toFloat() / h.toFloat()).coerceIn(0.45f, 2.35f)
        val num = (clampedRatio * 1000f).toInt().coerceAtLeast(100)
        val params = PictureInPictureParams.Builder()
            .setAspectRatio(Rational(num, 1000))
            .build()
        runCatching {
            sdf.setPipMode(true)
            enterPictureInPictureMode(params)
        }.onFailure {
            sdf.setPipMode(false)
            toast("Could not start Picture-in-Picture")
        }
    }

    private fun isLandscape(): Boolean =
        resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE

    private fun visibleHomeLibSlots(): Int = if (isLandscape()) 2 else HOME_LIB_SLOTS
    private fun visibleShareRowSlots(): Int = if (isLandscape()) 5 else SHARES_ROW_SLOTS
    private fun visibleLibSlots(): Int = if (isLandscape()) 5 else LIB_SLOTS
    private fun visibleBrowseSlots(): Int = if (isLandscape()) 5 else BROWSE_SLOTS

    private fun setImmersiveBars(immersive: Boolean) {
        val ic = WindowCompat.getInsetsController(window, window.decorView)
        ic.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        if (immersive) {
            ic.hide(WindowInsetsCompat.Type.systemBars())
        } else {
            ic.show(WindowInsetsCompat.Type.systemBars())
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        val active = sdf.activeViewId
        if (active == "player") {
            if (controlsLocked) {
                showOsc(autoHide = true)
                toast("Controls locked · tap Unlock")
                return
            }
            exitPlayerView()
            return
        }
        if (active == "settings") {
            closeSettingsView()
            return
        }
        if (active == "browser") {
            navigateBackFolder()
            return
        }
        if (sdf.handleBack()) return
        @Suppress("DEPRECATION")
        super.onBackPressed()
    }

    // ------------------------------------------------------------ intents & wiring

    private fun handleIntent(intent: Intent?) {
        intent ?: return
        val deepBrowse = intent.getStringExtra(EXTRA_BROWSE_URI)
        if (!deepBrowse.isNullOrBlank()) {
            browseStack.clear()
            openBrowseFolder(deepBrowse, pushCurrent = false, forceRefresh = true)
            sdf.showView("browser")
        }
        when (intent.action) {
            MainActivity.ACTION_SHOW_PLAYER -> {
                showOsc(autoHide = true)
                sdf.showView("player")
            }
            MainActivity.ACTION_ENTER_PIP -> {
                sdf.showView("player")
                window.decorView.postDelayed({ enterPipMode() }, 120L)
            }
            MainActivity.ACTION_PLAY_URI -> {
                val uri = intent.getStringExtra(MainActivity.EXTRA_URI)
                if (!uri.isNullOrBlank()) {
                    val title = intent.getStringExtra(MainActivity.EXTRA_TITLE).orEmpty()
                        .ifBlank { DisplayNames.humanize(uri) }
                    val kind = intent.getStringExtra(MainActivity.EXTRA_KIND) ?: kindForName(title)
                    playItems(listOf(MediaItem(uri, title, kind)), 0)
                }
            }
            Intent.ACTION_VIEW -> {
                intent.data?.let { openLocalDocument(it) }
            }
            Intent.ACTION_SEND -> {
                @Suppress("DEPRECATION")
                val uri: Uri? = intent.getParcelableExtra(Intent.EXTRA_STREAM)
                uri?.let { openLocalDocument(it) }
            }
        }
    }

    private fun wireControllerCallbacks() {
        val c = controller
        c.onEnded = {
            runOnUiThread { onPlaybackEnded() }
        }
        c.onPaused = {
            saveProgressNow()
        }
        c.onLoadError = { msg ->
            runOnUiThread {
                toast("Playback failed: $msg")
                sdf.setState("nowCodec", "Load error · $msg")
                showOsc(autoHide = false)
            }
        }
    }

    // ------------------------------------------------------------ reactive collectors

    private fun collectSettings() {
        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.STARTED) {
                prefs.settings.collect { s ->
                    pushSettings(s)
                    syncHomeLibraries()
                    syncLibrary()
                    updateMiniBar()
                }
            }
        }
        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.STARTED) {
                prefs.canUndo.collect { canUndo ->
                    sdf.setHidden("s_btn_undo", !canUndo)
                }
            }
        }
    }

    private fun collectEngine() {
        lifecycleScope.launch {
            sdf.setState("lanStatus", "Starting Bend engine…")
            val started = withContext(Dispatchers.IO) { BendApi.start(applicationContext) }
            if (!started) {
                sdf.setState("lanStatus", "Engine offline · check diagnostics")
                return@launch
            }
            loadShares()
            loadHistoryAndPlaylist()
            syncHomeLibraries()
            syncHomeRecent()
            sdf.setState(
                "lanStatus",
                if (shares.isEmpty()) "No shares yet · tap @scan LAN or + SHARE"
                else "Tap a share to browse · Long-press to edit or delete",
            )
        }
    }

    private fun collectPlayerState() {
        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.STARTED) {
                controller.state.collect { p ->
                    pushPlayer(p)
                }
            }
        }
    }

    private fun runHistoryAndVizLoop() {
        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.RESUMED) {
                var tick = 0
                while (true) {
                    delay(1_000)
                    tick++
                    updateMiniBar()
                    val p = PlayerHolder.peek()?.state?.value
                    if (p != null && p.playing && !p.paused) {
                        if (tick % 10 == 0) saveProgressNow()
                        if (sdf.activeViewId == "player" && (!p.hasVideo || p.audioOnly)) {
                            val lvl = BendApi.vizPulse(tick)
                            if (lvl != null) sdf.setVizLevel(lvl / 255f)
                        }
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------ data loading

    private suspend fun loadShares() {
        val fresh = runCatching { BendApi.shares() }.getOrDefault(emptyList())
        withContext(Dispatchers.Main) {
            shares = fresh
            syncShares()
            probeShareLatencies(fresh)
        }
    }

    private fun probeShareLatencies(list: List<Share>) {
        latencyJob?.cancel()
        if (list.isEmpty()) return
        latencyJob = lifecycleScope.launch {
            list.map { sh ->
                async(Dispatchers.IO) {
                    val ms = NetworkProbe.measureLatencyMs(sh.host, sh.scheme)
                    sh.id to (ms ?: -1L)
                }
            }.awaitAll().forEach { (id, ms) ->
                shareLatencyMs[id] = ms
            }
            syncShares()
        }
    }

    private suspend fun loadHistoryAndPlaylist() {
        val freshHist = runCatching { BendApi.history(120) }.getOrDefault(emptyList())
        val freshPl = runCatching { BendApi.playlist() }.getOrDefault(emptyList())
        withContext(Dispatchers.Main) {
            history = freshHist
            playlist = freshPl
            syncHomeRecent()
            syncLibrary()
            pushPlayer(PlayerHolder.peek()?.state?.value)
        }
    }

    private fun syncHomeLibraries() {
        val libs = prefs.settings.value.libraries
        val slots = visibleHomeLibSlots()
        homeLibOffset = homeLibOffset.coerceIn(0, (libs.size - slots).coerceAtLeast(0))
        val off = homeLibOffset
        val labels = Array(HOME_LIB_SLOTS) { i ->
            val lib = if (i < slots) libs.getOrNull(off + i) else null
            if (lib == null) null else {
                val icon = when (lib.kind) {
                    "video" -> "@video"
                    "audio" -> "@audio"
                    else -> "@library"
                }
                "$icon ${lib.name}  ·  ${lib.summaryText()}"
            }
        }
        val cardLbl = if (libs.isEmpty()) "LIBRARIES" else "LIBRARIES (${libs.size})"
        val infoLbl = if (libs.isEmpty()) "No libraries yet · tap + LIBRARY to create one"
        else "Tap a library to browse · Long-press to edit"
        val total = libs.size
        sdf.batch {
            for (i in 0 until HOME_LIB_SLOTS) {
                val id = "h_lib$i"
                val lbl = labels[i]
                sdf.setHidden(id, lbl == null)
                if (lbl != null) sdf.setLabel(id, lbl)
            }
            sdf.setLabel("h_lib_card", cardLbl)
            sdf.setLabel("h_lbl_lib", infoLbl)
            sdf.setScrollMetrics("home", off, slots, total, "${off + 1} / $total")
        }
    }

    private fun syncHomeRecent() {
        val recent = history.take(3)
        for (i in 0 until 3) {
            val id = "h_rec$i"
            val item = recent.getOrNull(i)
            sdf.setHidden(id, item == null)
            if (item != null) {
                val icon = if (isAudio(item.title)) "@audio" else "@video"
                val pct = (item.progress * 100).toInt()
                sdf.setLabel(id, "$icon ${DisplayNames.humanize(item.title)}  ·  $pct%")
            }
        }
        sdf.setLabel(
            "h_rec_card",
            if (recent.isEmpty()) "RECENTLY PLAYED" else "RECENTLY PLAYED (${recent.size})",
        )
        sdf.setLabel(
            "h_lbl_rec",
            if (recent.isEmpty()) "No recently played files yet"
            else "3 most recently played files · Tap to resume",
        )
    }

    private fun syncShares() {
        val filterId = when (shareFilter) {
            "SMB" -> "n_f_smb"
            "WebDAV" -> "n_f_dav"
            "FTP" -> "n_f_ftp"
            else -> "n_f_all"
        }
        sdf.setActiveSegment(filterId, "n_f_all", "n_f_smb", "n_f_dav", "n_f_ftp")

        val filteredShares = if (shareFilter == "All") shares
        else shares.filter { NetworkProbe.protocolGroup(it.scheme) == shareFilter }

        val rows = mutableListOf<ShareRow>()
        if (shareFilter == "All") {
            val grouped = filteredShares
                .groupBy { NetworkProbe.protocolGroup(it.scheme) }
                .entries
                .sortedBy { NetworkProbe.protocolOrder(it.key) }
            for ((group, list) in grouped) {
                rows += ShareRow.Header("── $group (${list.size}) ──")
                list.forEach { rows += ShareRow.Saved(it) }
            }
        } else {
            if (filteredShares.isNotEmpty()) {
                rows += ShareRow.Header("── $shareFilter (${filteredShares.size}) ──")
                filteredShares.forEach { rows += ShareRow.Saved(it) }
            }
        }

        val filteredHosts = if (shareFilter == "All") discoveredHosts
        else discoveredHosts.filter { NetworkProbe.protocolGroup(it.kind) == shareFilter }
        if (filteredHosts.isNotEmpty()) {
            val groupedHosts = filteredHosts
                .groupBy { NetworkProbe.protocolGroup(it.kind) }
                .entries
                .sortedBy { NetworkProbe.protocolOrder(it.key) }
            for ((group, list) in groupedHosts) {
                rows += ShareRow.Header("── LAN $group (${list.size}) ──")
                list.forEach { rows += ShareRow.Discovered(it) }
            }
        }

        val slots = visibleShareRowSlots()
        shareRows = rows
        sharesRowOffset = sharesRowOffset.coerceIn(0, (rows.size - slots).coerceAtLeast(0))
        val off = sharesRowOffset
        val rowData = Array(SHARES_ROW_SLOTS) { i ->
            val row = if (i < slots) rows.getOrNull(off + i) else null
            when (row) {
                null -> null
                is ShareRow.Header -> false to row.title
                is ShareRow.Saved -> {
                    val suffix = if (row.share.share.isNotBlank()) "/${row.share.share}" else ""
                    val lat = NetworkProbe.formatLatency(shareLatencyMs[row.share.id])
                    val latPart = if (lat.isNotEmpty()) "  ·  $lat" else ""
                    true to "@share ${row.share.name}  ·  ${row.share.displayHost}$suffix$latPart"
                }
                is ShareRow.Discovered -> {
                    val proto = NetworkProbe.protocolGroup(row.host.kind)
                    val key = "${row.host.addr}|${row.host.kind}"
                    val lat = NetworkProbe.formatLatency(hostLatencyMs[key])
                    val latPart = if (lat.isNotEmpty()) "  ·  $lat" else ""
                    false to "@scan ${row.host.name}  ·  ${row.host.addr} ($proto)$latPart"
                }
            }
        }

        val cardTitle = when {
            filteredShares.isEmpty() && filteredHosts.isEmpty() ->
                if (shareFilter == "All") "NETWORK SHARES · NONE YET" else "$shareFilter SHARES · NONE"
            shareFilter == "All" -> "NETWORK SHARES (${filteredShares.size}) · GROUPED BY TYPE"
            else -> "$shareFilter SHARES (${filteredShares.size})"
        }
        val lanText = if (!scanning) {
            when {
                shares.isEmpty() && discoveredHosts.isEmpty() -> "Tap @scan LAN to discover or + SHARE to add"
                discoveredHosts.isNotEmpty() -> "Tap a share to open · Tap a LAN host to add · Long-press to edit"
                else -> "Tap to browse · Long-press share to edit/delete"
            }
        } else null
        val total = rows.size
        sdf.batch {
            for (i in 0 until SHARES_ROW_SLOTS) {
                val id = "n_row$i"
                val d = rowData[i]
                sdf.setHidden(id, d == null)
                if (d != null) {
                    sdf.setButtonActive(id, d.first)
                    sdf.setLabel(id, d.second)
                }
            }
            sdf.setLabel("n_list", cardTitle)
            sdf.setScrollMetrics("shares", off, slots, total, "${off + 1} / $total")
            if (lanText != null) sdf.setState("lanStatus", lanText)
        }
    }

    private fun syncLibrary() {
        val s = prefs.settings.value
        val filter = when (s.libraryFilter) {
            "History", "Playlists", "Favourites", "Libraries" -> s.libraryFilter
            else -> "Libraries"
        }
        val rows: List<LibRow> = when (filter) {
            "History" -> history.map { LibRow.History(it) }
            "Playlists" -> playlist.mapIndexed { idx, entry -> LibRow.Playlist(entry, idx) }
            "Favourites" -> s.favourites.map { LibRow.Fav(it) }
            else -> s.libraries.map { LibRow.Library(it) }
        }
        val slots = visibleLibSlots()
        libRows = rows
        libOffset = libOffset.coerceIn(0, (rows.size - slots).coerceAtLeast(0))
        val off = libOffset
        val labels = Array(LIB_SLOTS) { i ->
            val row = if (i < slots) rows.getOrNull(off + i) else null
            when (row) {
                null -> null
                is LibRow.Library -> {
                    val icon = when (row.lib.kind) {
                        "video" -> "@video"
                        "audio" -> "@audio"
                        else -> "@library"
                    }
                    "$icon ${row.lib.name}  ·  ${row.lib.summaryText()}"
                }
                is LibRow.History -> {
                    val pct = (row.item.progress * 100).toInt()
                    val icon = if (isAudio(row.item.title)) "@audio" else "@video"
                    "$icon ${DisplayNames.humanize(row.item.title)}  ·  $pct%"
                }
                is LibRow.Playlist -> {
                    val icon = if (isAudio(row.entry.title)) "@audio" else "@video"
                    "$icon ${row.index + 1}. ${DisplayNames.humanize(row.entry.title)}"
                }
                is LibRow.Fav -> {
                    val icon = if (row.fav.kind == "dir" || row.fav.uri.endsWith("/")) "@favdir" else "@fav"
                    "$icon ${DisplayNames.humanize(row.fav.title)}"
                }
            }
        }

        val range = if (rows.isEmpty()) {
            "empty"
        } else if (rows.size > slots) {
            val end = (off + slots).coerceAtMost(rows.size)
            "${off + 1}–$end / ${rows.size}"
        } else {
            "${rows.size}"
        }
        val infoLbl = when (filter) {
            "Libraries" -> if (rows.isEmpty()) "Tap + to create a library from phone or network folders"
            else "Tap to open · Long-press to edit folders or delete"
            "Playlists" -> if (rows.isEmpty()) "Long-press a file in Shares to add to Playlist"
            else "Tap to play queue · Long-press to clear playlist"
            "Favourites" -> if (rows.isEmpty()) "Long-press a file or folder in Shares to Favourite"
            else "Tap to open/play · Long-press to remove favourite"
            else -> if (rows.isEmpty()) "No watch history yet"
            else "Swipe to scroll · Long-press to remove from history"
        }
        val total = rows.size
        sdf.batch {
            for (i in 0 until LIB_SLOTS) {
                val id = "l_item$i"
                val lbl = labels[i]
                sdf.setHidden(id, lbl == null)
                if (lbl != null) sdf.setLabel(id, lbl)
            }
            sdf.setLabel("l_card", "${filter.uppercase(Locale.US)} · $range")
            sdf.setScrollMetrics("library", off, slots, total, "${off + 1} / $total")
            sdf.setLabel("l_lbl_info", infoLbl)
        }
    }

    private fun syncBrowse() {
        val slots = visibleBrowseSlots()
        browseOffset = browseOffset.coerceIn(0, (sortedEntries.size - slots).coerceAtLeast(0))
        val off = browseOffset
        val favUris = prefs.settings.value.favourites.map { it.uri }.toSet()
        val labels = Array(BROWSE_SLOTS) { i ->
            val e = if (i < slots) sortedEntries.getOrNull(off + i) else null
            if (e == null) null else {
                val icon = when {
                    e.uri in favUris -> "@fav"
                    e.dir -> "@dir"
                    e.kind == "audio" -> "@audio"
                    e.kind == "video" -> "@video"
                    else -> "@file"
                }
                val name = if (e.dir) e.name else DisplayNames.humanize(e.name)
                val size = if (e.dir) "folder" else formatSize(e.size)
                "$icon $name  ($size)"
            }
        }
        val mode = prefs.settings.value.sortLabelSafe()
        val total = sortedEntries.size
        val countLabel = if (total > slots) {
            val end = (off + slots).coerceAtMost(total)
            "${off + 1}–$end / $total"
        } else {
            "$total"
        }
        val topItem = sortedEntries.getOrNull(off)
        val leadChar = topItem?.name?.trim()?.firstOrNull()?.uppercaseChar()?.toString().orEmpty()
        val hint = if (leadChar.isNotEmpty() && mode.equals("Name", ignoreCase = true)) {
            "$leadChar · ${off + 1}/$total"
        } else {
            "${off + 1} / $total"
        }
        val canGoUp = parentUriOf(browseUri) != null
        val pathStr = browseUri.ifBlank { "No folder selected" }
        val qStr = searchQuery
        sdf.batch {
            for (i in 0 until BROWSE_SLOTS) {
                val id = "b_f$i"
                val lbl = labels[i]
                sdf.setHidden(id, lbl == null)
                if (lbl != null) sdf.setLabel(id, lbl)
            }
            sdf.setLabel("b_list", "FILES ($countLabel) · SORTED BY ${mode.uppercase(Locale.US)}")
            sdf.setScrollMetrics("browser", off, slots, total, hint)
            sdf.setLabel("b_back", "@back")
            sdf.setButtonActive("b_up", canGoUp)
            sdf.setState("sharePath", pathStr)
            sdf.setState("sortBy", mode)
            sdf.setState("search", qStr)
        }
        syncBreadcrumbs()
    }

    private fun syncBreadcrumbs() {
        val uri = browseUri
        if (uri.isBlank()) {
            displayedCrumbs = emptyList()
            for (i in 0 until 4) sdf.setHidden("b_cr$i", true)
            return
        }
        val all: List<PathCrumb> = if (LocalMedia.isLocalUri(uri)) {
            LocalMedia.localBreadcrumbs(applicationContext, uri).map { (lbl, u) -> PathCrumb(lbl, u) }
        } else {
            val schemeIdx = uri.indexOf("://")
            if (schemeIdx < 0) {
                displayedCrumbs = emptyList()
                for (i in 0 until 4) sdf.setHidden("b_cr$i", true)
                return
            }
            val afterScheme = uri.substring(schemeIdx + 3)
            val slash = afterScheme.indexOf('/')
            val shareId = if (slash >= 0) afterScheme.substring(0, slash) else afterScheme
            val shareName = shares.firstOrNull { it.id == shareId }?.name?.ifBlank { shareId } ?: shareId
            val rootUri = uri.substring(0, schemeIdx + 3) + shareId + "/"
            val relPath = if (slash >= 0) afterScheme.substring(slash + 1).trim('/') else ""
            val rawSegs = if (relPath.isEmpty()) emptyList() else relPath.split('/').filter { it.isNotEmpty() }

            val list = mutableListOf(PathCrumb(shareName, rootUri))
            val acc = StringBuilder(rootUri)
            for (seg in rawSegs) {
                acc.append(seg).append('/')
                list += PathCrumb(Uri.decode(seg), acc.toString())
            }
            list
        }
        if (all.isEmpty()) {
            displayedCrumbs = emptyList()
            for (i in 0 until 4) sdf.setHidden("b_cr$i", true)
            return
        }

        val visible: List<PathCrumb> = if (all.size <= 4) {
            all
        } else {
            listOf(
                all.first(),
                PathCrumb("..", uri = null, collapsed = all.subList(1, all.size - 2)),
                all[all.size - 2],
                all.last(),
            )
        }
        displayedCrumbs = visible
        val activeId = "b_cr${(visible.size - 1).coerceAtLeast(0)}"
        for (i in 0 until 4) {
            val id = "b_cr$i"
            val crumb = visible.getOrNull(i)
            sdf.setHidden(id, crumb == null)
            if (crumb != null) {
                sdf.setLabel(id, crumb.label)
            }
        }
        if (visible.isNotEmpty()) {
            sdf.setActiveSegment(activeId, "b_cr0", "b_cr1", "b_cr2", "b_cr3")
        }
    }

    private fun parentUriOf(uri: String): String? {
        if (LocalMedia.isLocalUri(uri)) {
            return LocalMedia.localParentUri(uri)
        }
        val trimmed = uri.trimEnd('/')
        val schemeIdx = trimmed.indexOf("://")
        if (schemeIdx < 0) return null
        val rootSlash = trimmed.indexOf('/', schemeIdx + 3)
        if (rootSlash < 0) return null
        val lastSlash = trimmed.lastIndexOf('/')
        if (lastSlash <= rootSlash) return null
        return trimmed.substring(0, lastSlash + 1)
    }

    private fun pushSettings(s: app.bplay.data.Settings) {
        val acc = s.accent.replaceFirstChar { it.uppercaseChar() }
        sdf.setState("accentName", acc)
        sdf.setAccent(acc)
        // General
        sdf.setState("quality", qualityLabel(s.profile))
        sdf.setState("resumeMode", when (s.resumeMode) {
            "ask" -> "Ask"
            "never" -> "Never"
            else -> "Always"
        })
        sdf.setState("seekStep", "${s.seekStep}s")
        sdf.setState("scrollMomentum", s.scrollMomentum)
        sdf.setState("scrollCarousel", s.scrollCarousel)
        sdf.setState("scrollFeel", when (s.scrollFeel.lowercase(Locale.US)) {
            "snappy" -> "Snappy"
            "tight" -> "Tight"
            else -> "Plush"
        })
        sdf.setState("bgPlay", s.playInBackground)
        sdf.setState("persistentMini", s.persistentMiniPlayer)
        // Controls & Time-Scale Shuttle
        sdf.setState("gesturePlayer", s.gesturePlayerControls)
        sdf.setState("showPlayerChips", s.showPlayerChips)
        sdf.setState("playHoldTimeScale", s.playHoldTimeScale)
        sdf.setState("timeScaleReverse", s.timeScaleAllowReverse)
        sdf.setState("timeScaleSticky", s.timeScaleSticky)
        sdf.setState("timeScaleMax", when {
            s.timeScaleMaxSpeed <= 2.1f -> "2.0x"
            s.timeScaleMaxSpeed <= 3.1f -> "3.0x"
            s.timeScaleMaxSpeed <= 4.5f -> "4.0x"
            else -> "8.0x"
        })
        sdf.setState("timeScaleSens", ((s.timeScaleSensitivity - 0.5f) / 1.5f).coerceIn(0f, 1f))
        // Video
        sdf.setState("hwdec", s.hwdec != "off")
        sdf.setState("hdr", s.toneMapHdr)
        sdf.setState("shader", shaderLabel(s.upscaler))
        sdf.setState("toneMapping", when (s.toneMapping.lowercase(Locale.US)) {
            "clip" -> "Clip"
            "bt.2390" -> "BT.2390"
            "hable" -> "Hable"
            "reinhard" -> "Reinhard"
            "mobius" -> "Mobius"
            "spline" -> "Spline"
            else -> "Auto"
        })
        sdf.setState("deband", s.deband)
        sdf.setState("interp", s.interpolation)
        sdf.setState("videoDelay", ((s.videoDelay + 0.5f) / 1.0f).coerceIn(0f, 1f))
        // Audio
        sdf.setState("audioDelay", ((s.audioDelay + 0.5f) / 1.0f).coerceIn(0f, 1f))
        sdf.setState("volumeMax", ((s.volumeMax - 100f) / 100f).coerceIn(0f, 1f))
        sdf.setState("stereoMode", when (s.stereoMode) {
            "downmix51" -> "Downmix 5.1"
            "mono" -> "Mono"
            else -> "Stereo"
        })
        sdf.setState("audioComp", when (s.audioCompression) {
            "acompressor" -> "Compressor"
            "acontrast" -> "Contrast"
            "adrc" -> "DRC"
            else -> "Off"
        })
        sdf.setState("lipsync", s.audioLipsync)
        sdf.setState("eqEnabled", s.eqEnabled)
        sdf.setState("eqBass", ((s.eqBass + 12f) / 24f).coerceIn(0f, 1f))
        sdf.setState("eqMid", ((s.eqMid + 12f) / 24f).coerceIn(0f, 1f))
        sdf.setState("eqTreble", ((s.eqTreble + 12f) / 24f).coerceIn(0f, 1f))
        // Subtitles
        sdf.setState("subDelay", ((s.subDelay + 0.5f) / 1.0f).coerceIn(0f, 1f))
        sdf.setState("subFontSize", ((s.subFontSize - 20f) / 52f).coerceIn(0f, 1f))
        sdf.setState("subOutline", (s.subOutlineSize / 4.0f).coerceIn(0f, 1f))
        sdf.setState("subColor", when (s.subFontColor.uppercase(Locale.US)) {
            "#FFFFEB3B" -> "Yellow"
            "#FF35E0C8" -> "Cyan"
            "#FF80FF80" -> "Green"
            else -> "White"
        })
        sdf.setState("subBg", s.subBgEnabled)
        sdf.setState("subBold", s.subBold)
        sdf.setState("autoSubs", s.autoExternalSubs)
        // Network
        sdf.setState("smbPrefetch", ((s.networkReadaheadSecs - 0.5f) / 7.5f).coerceIn(0f, 1f))
        sdf.setState("netCacheMode", when (s.networkCacheMode) {
            "low-latency" -> "Low Latency"
            "normal" -> "Normal"
            "custom" -> "Custom"
            else -> "Large"
        })
        sdf.setState("cacheMb", "${s.cacheMb} MB")
        sdf.setState("allowSmb1", s.allowSmb1)
        sdf.setState("allowNtlmv1", s.allowNtlmv1)

        sdf.setState("sortBy", s.sortLabelSafe())
        sdf.setState("libFilter", s.libraryFilter)
        if (entries.isNotEmpty()) resortBrowse()
    }

    private fun pushPlayer(p: PlayerUiState?) {
        updateMiniBar()
        val hasMedia = p != null && p.mediaUrl.isNotBlank() && (p.playing || currentSourceUri.isNotBlank())
        val title = when {
            hasMedia && p!!.title.isNotBlank() -> DisplayNames.humanize(p.title)
            hasMedia && currentTitle.isNotBlank() -> DisplayNames.humanize(currentTitle)
            else -> "Nothing"
        }
        val dur = if (p != null && p.durationFix > 0.0) p.durationFix else (p?.duration ?: 0.0)
        val progress = if (hasMedia && dur > 0.0) {
            (p!!.position / dur).coerceIn(0.0, 1.0)
        } else {
            0.0
        }
        val timeLabel = when {
            hasMedia && dur > 0.0 -> "${formatTime(p!!.position)} / ${formatTime(dur)}"
            hasMedia && p!!.position > 0.0 -> formatTime(p.position)
            else -> ""
        }

        val isPlaying = hasMedia && p!!.playing && !p.paused
        val videoSelected = p == null || p.videoTracks.isEmpty() || p.videoTracks.any { it.selected }
        val realVideo = hasMedia && !p!!.audioOnly && videoSelected && (p.hasVideo || !p.playing)
        val frameReady = hasMedia && p!!.frameReady && videoSelected && p.hasVideo

        val statusPrefix = when {
            !hasMedia -> ""
            p!!.buffering -> "◌ Buffering"
            isPlaying -> "▶ Playing"
            else -> "❚❚ Paused"
        }
        val codec = when {
            p == null || !hasMedia -> "Nothing is playing right now"
            !p.frameReady && !p.audioOnly -> if (p.buffering) "◌ Buffering stream…" else "◌ Loading stream…"
            p.videoWidth > 0 -> {
                val t = if (timeLabel.isNotBlank()) " · $timeLabel" else ""
                "$statusPrefix$t · ${p.videoWidth}×${p.videoHeight} · ${p.hwdec.ifBlank { "sw" }}"
            }
            p.audioOnly -> {
                val t = if (timeLabel.isNotBlank()) " · $timeLabel" else ""
                "$statusPrefix$t · Audio"
            }
            else -> "$statusPrefix · ${p.hwdec.ifBlank { "libmpv" }}"
        }

        sdf.setVideoOverlay(realVideo, frameReady)
        videoSurface.keepScreenOn = (sdf.activeViewId == "player" || sdf.activeViewId == "settings") && isPlaying && realVideo

        // True 0 Hz GPU overlay sleep while watching live video with OSC hidden
        if (sdf.activeViewId == "player" && realVideo && frameReady && !oscVisible) {
            return
        }

        val s = prefs.settings.value
        val tracksSig = if (p == null) "" else buildString {
            append(p.videoTracks.size).append(':').append(p.videoTracks.indexOfFirst { it.selected })
            append('|').append(p.audioTracks.size).append(':').append(p.audioTracks.indexOfFirst { it.selected })
            append('|').append(p.subTracks.size).append(':').append(p.subTracks.indexOfFirst { it.selected })
            append('|').append(p.videoHdr).append(':').append(p.aspect).append(':').append(p.stereoIn)
            append('|').append(s.hwdec).append(':').append(s.toneMapHdr).append(':').append(s.inverseToneMap)
            append('|').append(s.stereoPlayAs2d).append(':').append(s.stereoOutput).append(':').append(s.showPlayerChips)
        }

        // Throttle chrome pushes to 1 Hz (or state transitions) to avoid waking
        // the GL overlay on every 60 Hz libmpv time-pos tick.
        val curSec = if (hasMedia) p!!.position.toLong() else -1L
        val stateChanged = isPlaying != lastUiPlaying || codec != lastUiCodec || tracksSig != lastUiTracksSig
        if (!draggingSeek && !stateChanged && curSec == lastUiSecond) {
            return
        }
        lastUiSecond = curSec
        lastUiPlaying = isPlaying
        lastUiCodec = codec
        lastUiTracksSig = tracksSig

        // Home Now Playing mini-player controls & live status header
        sdf.setLabel(
            "h_np_card",
            when {
                isPlaying -> "NOW PLAYING · ACTIVE"
                hasMedia -> "NOW PLAYING · PAUSED"
                else -> "NOW PLAYING"
            },
        )
        sdf.setHidden("h_np_hint", hasMedia)
        sdf.setHidden("h_np_meter", !hasMedia)
        sdf.setHidden("h_np_prev", !hasMedia)
        sdf.setHidden("h_np_play", !hasMedia)
        sdf.setHidden("h_np_next", !hasMedia)
        sdf.setHidden("h_np_queue", !hasMedia)
        sdf.setHidden("h_np_stop", !hasMedia)
        sdf.setHidden("h_btn_resume", !hasMedia)
        sdf.setLabel("h_btn_resume", "@fullscreen")
        sdf.setLabel("l_btn_cont", if (hasMedia) "@fullscreen" else "@play")
        sdf.setHidden("s_mini_play", !hasMedia)
        sdf.setLabel("s_to_pl", if (hasMedia) "@fullscreen" else "@player")

        sdf.setState("nowTitle", title)
        sdf.setState("nowCodec", codec)
        if (!draggingSeek) {
            sdf.setState("progress", progress.toFloat())
            sdf.setState("timeLabel", timeLabel)
        }
        sdf.setState("volume", ((p?.volume ?: 100.0) / 150.0).coerceIn(0.0, 1.0).toFloat())
        sdf.setState("brightness", brightnessLevel)
        sdf.setState("playing", isPlaying)
        sdf.setState("playLbl", if (isPlaying) "@pause" else "@play")
        sdf.setState("speed", formatSpeed(p?.speed ?: 1.0))
        sdf.setState("aspect", aspectLabel(p?.aspect ?: "fit"))
        sdf.setState("subs", subsVisible)
        syncTrackButtons(p)
        syncPlayerChips(p)
    }

    private fun syncPlayerChips(p: PlayerUiState?) {
        val s = prefs.settings.value
        val hasMedia = p != null && p.mediaUrl.isNotBlank() && (p.playing || currentSourceUri.isNotBlank())
        if (!s.showPlayerChips || !hasMedia || p == null) {
            listOf("p_chip_3d", "p_chip_3df", "p_chip_asp", "p_chip_hdr", "p_chip_hw").forEach {
                sdf.setHidden(it, true)
            }
            return
        }
        val screenHdr = HdrMapping.screenIsHdr(this)
        val stereo = Stereo3d.chrome(p, s)
        val aspectChip = AspectRatio.chip(p)
        val showVideoChips = !p.audioOnly && p.hasVideo

        // 3D conversion & format chips (shown when 3D is detected or forced)
        val show3d = showVideoChips && stereo.visible
        sdf.setHidden("p_chip_3d", !show3d)
        sdf.setHidden("p_chip_3df", !show3d)
        if (show3d) {
            sdf.setLabel("p_chip_3d", stereo.conversion)
            sdf.setButtonActive("p_chip_3d", stereo.conversionOn)
            sdf.setLabel("p_chip_3df", stereo.format)
            sdf.setButtonActive("p_chip_3df", stereo.formatOn)
        }

        // Aspect ratio chip (e.g. 16:9 or 16:9->21:9)
        sdf.setHidden("p_chip_asp", aspectChip == null)
        if (aspectChip != null) {
            sdf.setLabel("p_chip_asp", aspectChip.label)
            sdf.setButtonActive("p_chip_asp", aspectChip.override)
        }

        // SDR / HDR / HDR->SDR / SDR->HDR chip
        sdf.setHidden("p_chip_hdr", !showVideoChips)
        if (showVideoChips) {
            val hdrLbl = HdrMapping.label(p.videoHdr, screenHdr)
            val hdrActive = HdrMapping.conversionEnabled(s, p.videoHdr, screenHdr) || p.videoHdr
            sdf.setLabel("p_chip_hdr", hdrLbl)
            sdf.setButtonActive("p_chip_hdr", hdrActive)
        }

        // HW / SW decoder chip
        val hwOn = s.hwdec != "off"
        sdf.setHidden("p_chip_hw", false)
        sdf.setLabel("p_chip_hw", if (hwOn) "HW" else "SW")
        sdf.setButtonActive("p_chip_hw", hwOn)
    }

    private fun syncTrackButtons(p: PlayerUiState?) {
        val vList = p?.videoTracks.orEmpty()
        val aList = p?.audioTracks.orEmpty()
        val sList = p?.subTracks.orEmpty()
        val vIdx = vList.indexOfFirst { it.selected }
        val aIdx = aList.indexOfFirst { it.selected }
        val sIdx = sList.indexOfFirst { it.selected }

        sdf.setLabel("p_btn_vid", when {
            vList.isEmpty() -> "@video —"
            vIdx < 0 -> "@video Off"
            else -> "@video ${vIdx + 1}"
        })
        sdf.setButtonActive("p_btn_vid", vIdx >= 0)

        sdf.setLabel("p_btn_aud", when {
            aList.isEmpty() -> "@audio —"
            aIdx < 0 -> "@audio Off"
            else -> "@audio ${aIdx + 1}"
        })
        sdf.setButtonActive("p_btn_aud", aIdx >= 0)

        sdf.setLabel("p_btn_sub", when {
            sList.isEmpty() -> "@sub —"
            sIdx < 0 -> "@sub Off"
            else -> "@sub ${sIdx + 1}"
        })
        sdf.setButtonActive("p_btn_sub", sIdx >= 0)
    }

    // ------------------------------------------------------------ mini player

    private fun dp(v: Int): Int = (v * resources.displayMetrics.density).toInt()

    private fun miniButton(label: String, onClick: () -> Unit): TextView =
        TextView(this).apply {
            text = label
            textSize = 18f
            setTextColor(Color.parseColor("#E6F2FF"))
            gravity = Gravity.CENTER
            setPadding(dp(10), dp(6), dp(10), dp(6))
            isClickable = true
            setOnClickListener { onClick() }
        }

    private fun buildMiniBar(): LinearLayout {
        val bar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(10), dp(8), dp(6), dp(8))
            background = GradientDrawable().apply {
                cornerRadius = dp(14).toFloat()
                setColor(Color.parseColor("#EE171C24"))
                setStroke(dp(1), Color.parseColor("#333A46"))
            }
            elevation = dp(10).toFloat()
            visibility = View.GONE
        }
        val text = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        miniTitle = TextView(this).apply {
            setTextColor(Color.parseColor("#F5FAFF"))
            textSize = 14f
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        }
        miniTime = TextView(this).apply {
            setTextColor(Color.parseColor("#9BB4D6"))
            textSize = 11f
            maxLines = 1
        }
        text.addView(miniTitle, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        text.addView(miniTime, LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        bar.addView(text, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
        miniPlay = miniButton("❚❚") {
            togglePlayback()
            updateMiniBar()
        }
        bar.addView(miniPlay)
        bar.addView(miniButton("⌄") {
            miniHidden = true
            updateMiniBar()
        })
        bar.addView(miniButton("✕") {
            stopPlayback()
            miniHidden = false
            updateMiniBar()
        })
        bar.addView(miniButton("⤢") {
            miniBar.visibility = View.GONE
            sdf.showView("player")
            showOsc(autoHide = true)
            updateMiniBar()
        })
        return bar
    }

    private fun updateMiniBar() {
        if (!::miniBar.isInitialized) return
        val s = prefs.settings.value
        val p = PlayerHolder.peek()?.state?.value
        val hasMedia = p?.mediaUrl?.isNotBlank() == true || queue.isNotEmpty()
        val show = s.persistentMiniPlayer && sdf.activeViewId != "player" && hasMedia && !miniHidden
        val top = s.miniPlayerDock == "top"
        val reserve = if (show) dp(72) else 0
        sdf.setSystemInsets(
            insetLeftPx,
            insetTopPx + if (show && top) reserve else 0,
            insetRightPx,
            insetBottomPx + if (show && !top) reserve else 0,
        )
        if (!show) {
            miniBar.visibility = View.GONE
            return
        }
        miniBar.visibility = View.VISIBLE
        miniBar.bringToFront()
        miniTitle.text = DisplayNames.humanize(p?.title?.ifBlank { currentTitle }.orEmpty())
            .ifBlank { "Now playing" }
        val dur = maxOf(p?.duration ?: 0.0, p?.position ?: 0.0)
        miniTime.text = "${formatTime(p?.position ?: 0.0)} / ${formatTime(dur)}"
        miniPlay.text = if (p?.paused == false) "❚❚" else "▶"
        val lp = miniBar.layoutParams as FrameLayout.LayoutParams
        lp.gravity = if (top) Gravity.TOP else Gravity.BOTTOM
        lp.leftMargin = dp(8)
        lp.rightMargin = dp(8)
        lp.topMargin = if (top) insetTopPx + dp(8) else dp(8)
        lp.bottomMargin = if (top) dp(8) else insetBottomPx + dp(8)
        miniBar.layoutParams = lp
    }

    // ------------------------------------------------------------ navigation & OSC

    private fun onSdfNavigate(viewId: String) {
        setImmersiveBars(viewId == "player")
        if (viewId == "player") miniHidden = false
        updateMiniBar()
        if (::miniBar.isInitialized) miniBar.post { updateMiniBar() }
        if (viewId != "settings") {
            clearSettingsPreviewZoom()
        }
        if (viewId != "player" && controlsLocked) {
            controlsLocked = false
            sdf.setControlsLocked(false)
        }
        when (viewId) {
            "shares" -> {
                syncShares()
                if (shares.isNotEmpty() && shareLatencyMs.isEmpty()) probeShareLatencies(shares)
            }
            "browser" -> {
                if (browseUri.isBlank() && activeLibrary == null) {
                    sdf.showView("shares")
                } else {
                    syncBrowse()
                }
            }
            "library" -> {
                pushSettings(prefs.settings.value)
                syncLibrary()
            }
            "player" -> {
                showOsc(autoHide = true)
                pushPlayer(PlayerHolder.peek()?.state?.value)
            }
            "settings" -> {
                lastUiSecond = -1L
                val p = PlayerHolder.peek()?.state?.value
                pushPlayer(p)
                syncPreviewZoomButtons(p?.previewZoom ?: PreviewZoom.Scaled)
                sdf.setLabel("s_back", "@back")
            }
            "home" -> {
                openedSettingsFromPlayer = false
                oscHideJob?.cancel()
                videoSurface.keepScreenOn = false
                lastUiSecond = -1L
                syncHomeLibraries()
                syncHomeRecent()
                pushPlayer(PlayerHolder.peek()?.state?.value)
                lifecycleScope.launch {
                    if (BendApi.isReady()) loadHistoryAndPlaylist()
                }
            }
        }
    }

    private fun showOsc(autoHide: Boolean) {
        oscVisible = true
        lastUiSecond = -1L
        sdf.setOscVisible(true)
        pushPlayer(PlayerHolder.peek()?.state?.value)
        if (autoHide) scheduleOscAutoHide() else oscHideJob?.cancel()
    }

    private fun toggleOsc() {
        if (controlsLocked) {
            oscVisible = !oscVisible
            sdf.setOscVisible(oscVisible)
            if (oscVisible) scheduleOscAutoHide() else oscHideJob?.cancel()
            return
        }
        val p = PlayerHolder.peek()?.state?.value
        val canHide = p != null && p.mediaUrl.isNotBlank() && p.frameReady && p.hasVideo && !p.audioOnly
        if (!canHide) {
            showOsc(autoHide = false)
            return
        }
        oscVisible = !oscVisible
        sdf.setOscVisible(oscVisible)
        if (oscVisible) {
            lastUiSecond = -1L
            pushPlayer(p)
            scheduleOscAutoHide()
        } else {
            oscHideJob?.cancel()
        }
    }

    private fun scheduleOscAutoHide() {
        oscHideJob?.cancel()
        oscHideJob = lifecycleScope.launch {
            delay(if (controlsLocked) 2_500L else OSC_HIDE_MS)
            if (controlsLocked && sdf.activeViewId == "player") {
                oscVisible = false
                sdf.setOscVisible(false)
                return@launch
            }
            val p = PlayerHolder.peek()?.state?.value
            if (sdf.activeViewId == "player" && !draggingSeek &&
                p != null && p.playing && !p.paused && p.frameReady && p.hasVideo && !p.audioOnly
            ) {
                oscVisible = false
                sdf.setOscVisible(false)
            }
        }
    }

    private fun exitPlayerView() {
        oscHideJob?.cancel()
        saveProgressNow()
        videoSurface.keepScreenOn = false
        val target = returnViewFromPlayer.takeIf { it in setOf("home", "library", "browser") } ?: "home"
        sdf.navigateTo(target, "fade", 0.22f)
    }

    private fun goHomeFromPlayer() {
        oscHideJob?.cancel()
        saveProgressNow()
        videoSurface.keepScreenOn = false
        sdf.navigateTo("home", "fade", 0.22f)
    }

    private fun openCurrentMediaFolder() {
        oscHideJob?.cancel()
        saveProgressNow()
        videoSurface.keepScreenOn = false
        val uri = currentSourceUri.ifBlank { queue.getOrNull(queueIndex)?.uri.orEmpty() }
        if (uri.isNotBlank() && LocalMedia.isLocalUri(uri)) {
            val dirUri = LocalMedia.localParentUri(uri)
            if (dirUri != null) {
                val shouldPush = browseUri.isNotBlank() && browseUri != dirUri
                openBrowseFolder(dirUri, pushCurrent = shouldPush, forceRefresh = false)
                return
            }
        }
        val schemeIdx = uri.indexOf("://")
        if (uri.isNotBlank() && !uri.startsWith("bpfd://") && schemeIdx > 0) {
            val cut = uri.lastIndexOf('/')
            val dirUri = if (cut > schemeIdx + 2) uri.substring(0, cut + 1) else "$uri/"
            val shouldPush = browseUri.isNotBlank() && browseUri != dirUri
            openBrowseFolder(dirUri, pushCurrent = shouldPush, forceRefresh = false)
            return
        }
        if (browseUri.isNotBlank()) {
            sdf.navigateTo("browser", "fade", 0.22f)
        } else if (shares.isNotEmpty()) {
            openShare(0)
        } else {
            toast("No browsable folder for current media")
        }
    }

    // ------------------------------------------------------------ actions & scrolling

    private fun handles(id: String): Boolean {
        if (id.startsWith("h_lib") || id.startsWith("h_rec") || id.startsWith("n_row")
            || id.startsWith("l_item") || id.startsWith("b_f") || id.startsWith("b_cr")
        ) return true
        return id in setOf(
            "h_btn_resume", "h_btn_add_lib", "h_btn_set",
            "h_np_open", "h_np_url", "h_np_net",
            "h_np_prev", "h_np_play", "h_np_next", "h_np_queue", "h_np_stop",
            "n_btn_disc", "n_btn_add", "n_btn_set",
            "n_f_all", "n_f_smb", "n_f_dav", "n_f_ftp",
            "s_back", "s_mini_play", "s_btn_undo", "s_btn_reset",
            "s_zm_scl", "s_zm_1x", "s_zm_2x", "s_zm_4x",
            "s_tab_gen", "s_tab_ctrl", "s_tab_vid", "s_tab_aud", "s_tab_sub", "s_tab_net",
            "l_btn_add", "l_btn_set",
            "b_back", "b_up", "b_ref", "b_search", "b_btn_set",
            "p_back", "p_btn_home", "p_btn_dir", "p_btn_prev", "p_btn_rw", "p_btn_play", "p_btn_ff", "p_btn_next",
            "p_btn_queue", "p_btn_pip", "p_btn_lock", "p_btn_unlock", "p_btn_set",
            "p_btn_vid", "p_btn_aud", "p_btn_sub",
            "p_chip_3d", "p_chip_3df", "p_chip_asp", "p_chip_hdr", "p_chip_hw",
        )
    }

    private fun openSettingsContextual(fromView: String) {
        returnViewFromSettings = fromView
        openedSettingsFromPlayer = (fromView == "player")
        val p = PlayerHolder.peek()?.state?.value
        val isAudioNow = p != null && p.mediaUrl.isNotBlank() && (p.audioOnly || !p.hasVideo)
        val tab = when (fromView) {
            "browser", "shares" -> 5 // Network
            "player" -> if (isAudioNow) 3 else 2 // Audio vs Video
            else -> 0 // Home / Library -> General
        }
        sdf.setSettingsTab(tab)
        lastUiSecond = -1L
        val trans = if (fromView == "player") "fade" else "slide_left"
        sdf.navigateTo("settings", trans, if (fromView == "player") 0.22f else 0.26f)
    }

    private fun closeSettingsView() {
        val target = returnViewFromSettings.takeIf { it in setOf("home", "library", "shares", "browser", "player") } ?: "home"
        openedSettingsFromPlayer = false
        val trans = if (target == "player") "fade" else "slide_right"
        sdf.navigateTo(target, trans, if (target == "player") 0.22f else 0.26f)
    }

    private fun handleAction(id: String) {
        when {
            id == "n_btn_disc" -> discoverLan()
            id == "n_btn_add" -> showShareDialog(null)
            id == "n_btn_set" -> openSettingsContextual("shares")
            id == "n_f_all" -> { shareFilter = "All"; sharesRowOffset = 0; syncShares() }
            id == "n_f_smb" -> { shareFilter = "SMB"; sharesRowOffset = 0; syncShares() }
            id == "n_f_dav" -> { shareFilter = "WebDAV"; sharesRowOffset = 0; syncShares() }
            id == "n_f_ftp" -> { shareFilter = "FTP"; sharesRowOffset = 0; syncShares() }
            id.startsWith("n_row") -> {
                val slot = id.removePrefix("n_row").toIntOrNull() ?: return
                activateShareRow(sharesRowOffset + slot)
            }
            id == "h_btn_add_lib" || id == "l_btn_add" -> showLibraryDialog(null)
            id == "h_btn_set" -> openSettingsContextual("home")
            id == "l_btn_set" -> openSettingsContextual("library")
            id == "b_btn_set" -> openSettingsContextual("browser")
            id == "p_btn_set" -> openSettingsContextual("player")
            id == "h_btn_resume" -> openPlayerOrResume()
            id == "h_np_prev" -> playPrev()
            id == "h_np_open" -> pickMultipleFiles.launch(arrayOf("video/*", "audio/*", "application/octet-stream"))
            id == "h_np_url" -> showOpenUrlDialog()
            id == "h_np_net" -> openBrowseNetwork()
            id == "h_np_play" || id == "s_mini_play" -> togglePlayback()
            id == "h_np_next" -> playNext()
            id == "h_np_queue" || id == "p_btn_queue" -> showQueueEditorDialog()
            id == "h_np_stop" -> stopPlayback()
            id == "p_btn_pip" -> enterPipMode()
            id.startsWith("h_lib") -> {
                val slot = id.removePrefix("h_lib").toIntOrNull() ?: return
                val lib = prefs.settings.value.libraries.getOrNull(homeLibOffset + slot) ?: return
                openLibrary(lib, fromView = "home")
            }
            id.startsWith("h_rec") -> {
                val slot = id.removePrefix("h_rec").toIntOrNull() ?: return
                val item = history.getOrNull(slot) ?: return
                playItems(
                    listOf(MediaItem(item.uri, item.title, kindForName(item.title))),
                    0,
                    startAt = resumeTarget(item.pos, item.dur),
                )
            }
            id.startsWith("l_item") -> {
                val slot = id.removePrefix("l_item").toIntOrNull() ?: return
                activateLibraryRow(libOffset + slot)
            }
            id == "b_back" -> {
                if (browseStack.isNotEmpty()) navigateBackFolder()
                else if (activeLibrary != null && browseUri.isNotBlank()) showLibraryFoldersInBrowser(activeLibrary!!)
                else sdf.navigateTo(returnViewFromBrowser, "slide_right", 0.26f)
            }
            id == "b_up" -> navigateUpDirectory()
            id.startsWith("b_cr") -> {
                val slot = id.removePrefix("b_cr").toIntOrNull() ?: return
                onBreadcrumbTap(slot)
            }
            id == "b_ref" -> refreshCurrentFolder()
            id == "b_search" -> showSearchDialog()
            id.startsWith("b_f") -> {
                val slot = id.removePrefix("b_f").toIntOrNull() ?: return
                openBrowse(browseOffset + slot)
            }
            id == "p_back" -> exitPlayerView()
            id == "p_btn_home" -> goHomeFromPlayer()
            id == "p_btn_dir" -> openCurrentMediaFolder()
            id == "p_btn_prev" -> playPrev()
            id == "p_btn_rw" -> controller.seekBy(-prefs.settings.value.seekStep.toDouble())
            id == "p_btn_play" -> togglePlayback()
            id == "p_btn_ff" -> controller.seekBy(prefs.settings.value.seekStep.toDouble())
            id == "p_btn_next" -> playNext()
            id == "s_back" -> closeSettingsView()
            id == "s_btn_undo" -> undoLastSetting()
            id == "s_btn_reset" -> resetAllSettings()
            id == "s_zm_scl" -> setSettingsPreviewZoom(PreviewZoom.Scaled)
            id == "s_zm_1x" -> setSettingsPreviewZoom(PreviewZoom.X1)
            id == "s_zm_2x" -> setSettingsPreviewZoom(PreviewZoom.X2)
            id == "s_zm_4x" -> setSettingsPreviewZoom(PreviewZoom.X4)
            id == "s_tab_gen" -> sdf.setSettingsTab(0)
            id == "s_tab_ctrl" -> sdf.setSettingsTab(1)
            id == "s_tab_vid" -> sdf.setSettingsTab(2)
            id == "s_tab_aud" -> sdf.setSettingsTab(3)
            id == "s_tab_sub" -> sdf.setSettingsTab(4)
            id == "s_tab_net" -> sdf.setSettingsTab(5)
            id == "p_btn_lock" -> {
                controlsLocked = true
                sdf.setControlsLocked(true)
                showOsc(autoHide = true)
                toast("Controls locked")
            }
            id == "p_btn_unlock" -> {
                controlsLocked = false
                sdf.setControlsLocked(false)
                showOsc(autoHide = true)
                toast("Controls unlocked")
            }
            id == "p_btn_vid" -> {
                val res = controller.cycleVideoTrack()
                syncTrackButtons(controller.state.value)
                toast(res.describe("Video"))
            }
            id == "p_btn_aud" -> {
                val res = controller.cycleAudioTrack()
                syncTrackButtons(controller.state.value)
                toast(res.describe("Audio"))
            }
            id == "p_btn_sub" -> {
                val res = controller.cycleSubtitleTrack()
                subsVisible = res.track != null
                syncTrackButtons(controller.state.value)
                toast(res.describe("Subtitles"))
            }
            id == "p_chip_3d" -> {
                prefs.update { it.copy(stereoPlayAs2d = !it.stereoPlayAs2d) }
                applySettingsToController(prefs.settings.value)
                syncPlayerChips(controller.state.value)
                val on2d = prefs.settings.value.stereoPlayAs2d
                showPlayerHint(if (on2d) "3D → 2D Flattened" else "3D Native", autoClearMs = 1_000L)
            }
            id == "p_chip_3df" -> {
                val st = controller.state.value
                val s = prefs.settings.value
                val info = Stereo3d.detect(st, s)
                val curOut = Stereo3d.activeFormat(info, Stereo3d.outputOf(s, info))
                val nextFmt = Stereo3d.nextFormat(curOut)
                prefs.update { it.copy(stereoPlayAs2d = false, stereoOutput = nextFmt) }
                applySettingsToController(prefs.settings.value)
                syncPlayerChips(controller.state.value)
                showPlayerHint("3D Output · ${Stereo3d.short(nextFmt)}", autoClearMs = 1_000L)
            }
            id == "p_chip_asp" -> {
                val st = controller.state.value
                val next = AspectRatio.next(st.aspect, AspectRatio.sourceLabel(st))
                controller.setAspect(next)
                sdf.setState("aspect", aspectLabel(next))
                syncPlayerChips(controller.state.value)
                showPlayerHint("Aspect · ${aspectLabel(next)}", autoClearMs = 1_000L)
            }
            id == "p_chip_hdr" -> {
                val st = controller.state.value
                val screenHdr = HdrMapping.screenIsHdr(this)
                when {
                    st.videoHdr && !screenHdr -> {
                        prefs.update { it.copy(toneMapHdr = !it.toneMapHdr) }
                        applySettingsToController(prefs.settings.value)
                        showPlayerHint(
                            if (prefs.settings.value.toneMapHdr) "HDR → SDR Tone Mapping On" else "HDR → SDR Clip (Off)",
                            autoClearMs = 1_100L,
                        )
                    }
                    !st.videoHdr && screenHdr -> {
                        prefs.update { it.copy(inverseToneMap = !it.inverseToneMap) }
                        applySettingsToController(prefs.settings.value)
                        showPlayerHint(
                            if (prefs.settings.value.inverseToneMap) "SDR → HDR Expansion On" else "SDR → HDR Expansion Off",
                            autoClearMs = 1_100L,
                        )
                    }
                    else -> {
                        showPlayerHint(HdrMapping.label(st.videoHdr, screenHdr), autoClearMs = 900L)
                    }
                }
                syncPlayerChips(controller.state.value)
            }
            id == "p_chip_hw" -> {
                val nextHw = if (prefs.settings.value.hwdec != "off") "off" else "auto-safe"
                prefs.update { it.copy(hwdec = nextHw) }
                applySettingsToController(prefs.settings.value)
                syncPlayerChips(controller.state.value)
                showPlayerHint(if (nextHw != "off") "Hardware Decode (HW)" else "Software Decode (SW)", autoClearMs = 1_000L)
            }
        }
    }

    private fun handleScroll(viewId: String, deltaRows: Int) {
        when (viewId) {
            "home" -> {
                val libs = prefs.settings.value.libraries
                val maxOff = (libs.size - visibleHomeLibSlots()).coerceAtLeast(0)
                val next = (homeLibOffset + deltaRows).coerceIn(0, maxOff)
                if (next != homeLibOffset) {
                    homeLibOffset = next
                    syncHomeLibraries()
                }
            }
            "shares" -> {
                val maxOff = (shareRows.size - visibleShareRowSlots()).coerceAtLeast(0)
                val next = (sharesRowOffset + deltaRows).coerceIn(0, maxOff)
                if (next != sharesRowOffset) {
                    sharesRowOffset = next
                    syncShares()
                }
            }
            "library" -> {
                val maxOff = (libRows.size - visibleLibSlots()).coerceAtLeast(0)
                val next = (libOffset + deltaRows).coerceIn(0, maxOff)
                if (next != libOffset) {
                    libOffset = next
                    syncLibrary()
                }
            }
            "browser" -> {
                val maxOff = (sortedEntries.size - visibleBrowseSlots()).coerceAtLeast(0)
                val next = (browseOffset + deltaRows).coerceIn(0, maxOff)
                if (next != browseOffset) {
                    browseOffset = next
                    syncBrowse()
                }
            }
        }
    }

    private fun handleScrollTo(viewId: String, fraction: Float) {
        val f = fraction.coerceIn(0f, 1f)
        when (viewId) {
            "home" -> {
                val libs = prefs.settings.value.libraries
                val maxOff = (libs.size - visibleHomeLibSlots()).coerceAtLeast(0)
                val next = kotlin.math.round(f * maxOff).toInt().coerceIn(0, maxOff)
                if (next != homeLibOffset) {
                    homeLibOffset = next
                    syncHomeLibraries()
                }
            }
            "shares" -> {
                val maxOff = (shareRows.size - visibleShareRowSlots()).coerceAtLeast(0)
                val next = kotlin.math.round(f * maxOff).toInt().coerceIn(0, maxOff)
                if (next != sharesRowOffset) {
                    sharesRowOffset = next
                    syncShares()
                }
            }
            "library" -> {
                val maxOff = (libRows.size - visibleLibSlots()).coerceAtLeast(0)
                val next = kotlin.math.round(f * maxOff).toInt().coerceIn(0, maxOff)
                if (next != libOffset) {
                    libOffset = next
                    syncLibrary()
                }
            }
            "browser" -> {
                val maxOff = (sortedEntries.size - visibleBrowseSlots()).coerceAtLeast(0)
                val next = kotlin.math.round(f * maxOff).toInt().coerceIn(0, maxOff)
                if (next != browseOffset) {
                    browseOffset = next
                    syncBrowse()
                }
            }
        }
    }

    private fun undoLastSetting() {
        val restored = prefs.undo()
        if (restored == null) {
            toast("Nothing to undo")
            return
        }
        applySettingsToController(restored)
        toast("Undid last setting change")
    }

    private fun resetAllSettings() {
        val restored = prefs.resetAdjustableToDefaults()
        applySettingsToController(restored)
        toast("Settings reset to defaults · tap ↺ to undo")
    }

    private fun setSettingsPreviewZoom(mode: PreviewZoom) {
        PlayerHolder.peek()?.setPreviewZoom(mode)
        syncPreviewZoomButtons(mode)
    }

    private fun clearSettingsPreviewZoom() {
        PlayerHolder.peek()?.clearPreviewZoom()
        syncPreviewZoomButtons(PreviewZoom.Scaled)
    }

    private fun syncPreviewZoomButtons(mode: PreviewZoom) {
        val activeId = when (mode) {
            PreviewZoom.Scaled -> "s_zm_scl"
            PreviewZoom.X1 -> "s_zm_1x"
            PreviewZoom.X2 -> "s_zm_2x"
            PreviewZoom.X4 -> "s_zm_4x"
        }
        sdf.setActiveSegment(activeId, "s_zm_scl", "s_zm_1x", "s_zm_2x", "s_zm_4x")
    }

    private fun applySettingsToController(s: app.bplay.data.Settings) {
        val ctrl = PlayerHolder.peek() ?: return
        ctrl.applySettings(s)
        ctrl.setDelays(s.audioDelay, s.subDelay, s.videoDelay)
    }

    private fun handleLongPress(id: String) {
        val defaults = app.bplay.data.Settings()
        val ctrl = PlayerHolder.peek()
        when {
            id.startsWith("h_lib") -> {
                val slot = id.removePrefix("h_lib").toIntOrNull() ?: return
                val lib = prefs.settings.value.libraries.getOrNull(homeLibOffset + slot) ?: return
                showLibraryActionsDialog(lib)
            }
            id.startsWith("h_rec") -> {
                val slot = id.removePrefix("h_rec").toIntOrNull() ?: return
                val item = history.getOrNull(slot) ?: return
                showLibraryRowActions(LibRow.History(item))
            }
            id.startsWith("n_row") -> {
                val slot = id.removePrefix("n_row").toIntOrNull() ?: return
                val row = shareRows.getOrNull(sharesRowOffset + slot) ?: return
                when (row) {
                    is ShareRow.Saved -> showShareActionsDialog(row.share)
                    is ShareRow.Discovered -> {
                        val draft = ShareDraft(
                            name = row.host.name,
                            scheme = row.host.kind.ifBlank { "smb" }.lowercase(Locale.US),
                            host = row.host.addr,
                        )
                        showShareDialog(null, prefill = draft)
                    }
                    is ShareRow.Header -> Unit
                }
            }
            id.startsWith("b_f") -> {
                val slot = id.removePrefix("b_f").toIntOrNull() ?: return
                val entry = sortedEntries.getOrNull(browseOffset + slot) ?: return
                showBrowseEntryActions(entry)
            }
            id.startsWith("l_item") -> {
                val slot = id.removePrefix("l_item").toIntOrNull() ?: return
                val row = libRows.getOrNull(libOffset + slot) ?: return
                showLibraryRowActions(row)
            }
            // Individual setting long-press resets (each undoable via ↺)
            id == "s_dd_acc" -> {
                prefs.update { it.copy(accent = defaults.accent) }
                toast("Theme reset to default")
            }
            id == "s_dd_qual" -> {
                prefs.update { it.copy(profile = defaults.profile) }
                applySettingsToController(prefs.settings.value)
                toast("Quality profile reset to default")
            }
            id == "s_sl_smb" -> {
                prefs.update { it.copy(networkReadaheadSecs = defaults.networkReadaheadSecs) }
                applySettingsToController(prefs.settings.value)
                toast("SMB2 buffer reset to 2.0 s")
            }
            id == "s_sl_aud" -> {
                prefs.update { it.copy(audioDelay = 0f) }
                applySettingsToController(prefs.settings.value)
                toast("Audio sync reset to 0 ms")
            }
            id == "s_sw_hw" -> {
                prefs.update { it.copy(hwdec = defaults.hwdec) }
                applySettingsToController(prefs.settings.value)
                toast("Hardware decode reset to On")
            }
            id == "s_sw_hdr" -> {
                prefs.update { it.copy(toneMapHdr = defaults.toneMapHdr) }
                applySettingsToController(prefs.settings.value)
                toast("HDR tone mapping reset to On")
            }
            id == "s_sw_mom" -> {
                prefs.update { it.copy(scrollMomentum = defaults.scrollMomentum) }
                toast("Scroll momentum reset to On")
            }
            id == "s_sw_car" -> {
                prefs.update { it.copy(scrollCarousel = defaults.scrollCarousel) }
                toast("Carousel smooth scroll reset to On")
            }
            id == "s_dd_feel" -> {
                prefs.update { it.copy(scrollFeel = defaults.scrollFeel) }
                toast("Scroll rebound feel reset to Plush")
            }
            id == "s_sw_gest" -> { prefs.update { it.copy(gesturePlayerControls = defaults.gesturePlayerControls) }; toast("Gesture controls reset to On") }
            id == "s_sw_chips" -> { prefs.update { it.copy(showPlayerChips = defaults.showPlayerChips) }; toast("Player status chips reset to On") }
            id == "s_sw_ts" -> { prefs.update { it.copy(playHoldTimeScale = defaults.playHoldTimeScale) }; toast("Hold-Play time-scale reset to On") }
            id == "s_sw_tsrev" -> { prefs.update { it.copy(timeScaleAllowReverse = defaults.timeScaleAllowReverse) }; toast("Reverse playback reset to On") }
            id == "s_sw_tsstk" -> { prefs.update { it.copy(timeScaleSticky = defaults.timeScaleSticky) }; toast("Sticky speed reset to Off") }
            id == "s_dd_tsmax" -> { prefs.update { it.copy(timeScaleMaxSpeed = defaults.timeScaleMaxSpeed) }; toast("Max shuttle speed reset to 4.0x") }
            id == "s_sl_tssens" -> { prefs.update { it.copy(timeScaleSensitivity = defaults.timeScaleSensitivity) }; toast("Shuttle sensitivity reset to 1.0x") }
            id == "s_dd_shd" -> {
                prefs.update { it.copy(upscaler = defaults.upscaler) }
                applySettingsToController(prefs.settings.value)
                toast("Upscaler reset to default")
            }
            id == "s_dd_res" -> { prefs.update { it.copy(resumeMode = defaults.resumeMode) }; toast("Resume reset to Always") }
            id == "s_dd_seek" -> { prefs.update { it.copy(seekStep = defaults.seekStep) }; toast("Seek step reset to 10s") }
            id == "s_sw_bg" -> { prefs.update { it.copy(playInBackground = defaults.playInBackground) }; toast("Background play reset to On") }
            id == "s_dd_tm" -> { prefs.update { it.copy(toneMapping = defaults.toneMapping) }; applySettingsToController(prefs.settings.value); toast("Tone mapping reset to Auto") }
            id == "s_sw_deb" -> { prefs.update { it.copy(deband = defaults.deband) }; applySettingsToController(prefs.settings.value); toast("Deband reset to Off") }
            id == "s_sw_int" -> { prefs.update { it.copy(interpolation = defaults.interpolation) }; applySettingsToController(prefs.settings.value); toast("Interpolation reset to Off") }
            id == "s_sl_vdel" -> { prefs.update { it.copy(videoDelay = 0f) }; applySettingsToController(prefs.settings.value); toast("Video sync reset to 0 ms") }
            id == "s_sl_vmax" -> { prefs.update { it.copy(volumeMax = defaults.volumeMax) }; applySettingsToController(prefs.settings.value); toast("Max volume reset to 130%") }
            id == "s_dd_st" -> { prefs.update { it.copy(stereoMode = defaults.stereoMode) }; applySettingsToController(prefs.settings.value); toast("Stereo mode reset to Stereo") }
            id == "s_dd_cmp" -> { prefs.update { it.copy(audioCompression = defaults.audioCompression) }; applySettingsToController(prefs.settings.value); toast("Dynamics reset to Off") }
            id == "s_sw_lip" -> { prefs.update { it.copy(audioLipsync = defaults.audioLipsync) }; applySettingsToController(prefs.settings.value); toast("Pitch correction reset to On") }
            id == "s_sw_eq" -> { prefs.update { it.copy(eqEnabled = defaults.eqEnabled) }; applySettingsToController(prefs.settings.value); toast("Equalizer reset to Off") }
            id == "s_sl_eqb" -> { prefs.update { it.copy(eqBass = 0f) }; applySettingsToController(prefs.settings.value); toast("EQ Bass reset to 0 dB") }
            id == "s_sl_eqm" -> { prefs.update { it.copy(eqMid = 0f) }; applySettingsToController(prefs.settings.value); toast("EQ Mid reset to 0 dB") }
            id == "s_sl_eqt" -> { prefs.update { it.copy(eqTreble = 0f) }; applySettingsToController(prefs.settings.value); toast("EQ Treble reset to 0 dB") }
            id == "s_sl_sdel" -> { prefs.update { it.copy(subDelay = 0f) }; applySettingsToController(prefs.settings.value); toast("Subtitle sync reset to 0 ms") }
            id == "s_sl_sfs" -> { prefs.update { it.copy(subFontSize = defaults.subFontSize) }; applySettingsToController(prefs.settings.value); toast("Subtitle size reset to 38 pt") }
            id == "s_sl_sout" -> { prefs.update { it.copy(subOutlineSize = defaults.subOutlineSize) }; applySettingsToController(prefs.settings.value); toast("Subtitle outline reset to default") }
            id == "s_dd_scol" -> { prefs.update { it.copy(subFontColor = defaults.subFontColor) }; applySettingsToController(prefs.settings.value); toast("Subtitle color reset to White") }
            id == "s_sw_sbg" -> { prefs.update { it.copy(subBgEnabled = defaults.subBgEnabled) }; applySettingsToController(prefs.settings.value); toast("Subtitle background reset to Off") }
            id == "s_sw_sbold" -> { prefs.update { it.copy(subBold = defaults.subBold) }; applySettingsToController(prefs.settings.value); toast("Bold subtitles reset to Off") }
            id == "s_sw_sauto" -> { prefs.update { it.copy(autoExternalSubs = defaults.autoExternalSubs) }; toast("Auto external subs reset to On") }
            id == "s_dd_ncm" -> { prefs.update { it.copy(networkCacheMode = defaults.networkCacheMode) }; applySettingsToController(prefs.settings.value); toast("Cache mode reset to Large") }
            id == "s_dd_cm" -> { prefs.update { it.copy(cacheMb = defaults.cacheMb) }; applySettingsToController(prefs.settings.value); toast("Buffer memory reset to 256 MB") }
            id == "s_sw_smb1" -> { prefs.update { it.copy(allowSmb1 = defaults.allowSmb1) }; toast("SMB1 reset to Off") }
            id == "s_sw_ntlm" -> { prefs.update { it.copy(allowNtlmv1 = defaults.allowNtlmv1) }; toast("NTLMv1 reset to Off") }
            id.startsWith("s_zm_") -> {
                setSettingsPreviewZoom(PreviewZoom.Scaled)
                toast("Preview zoom reset to Scaled")
            }
            // Player control long-press resets
            id == "p_vol" -> {
                ctrl?.setVolume(100.0)
                sdf.setState("volume", 2f / 3f)
                toast("Volume reset to 100%")
            }
            id == "p_bri" -> {
                applyBrightness(0.70f)
                sdf.setState("brightness", 0.70f)
                toast("Brightness reset to default")
            }
            id == "p_dd_spd" -> {
                ctrl?.setSpeed(1.0)
                sdf.setState("speed", "1.0x")
                toast("Speed reset to 1.0x")
            }
            id == "p_dd_asp" -> {
                ctrl?.setAspect("fit")
                sdf.setState("aspect", "Fit")
                toast("Aspect reset to Fit")
            }
            id == "p_sw_sub" -> {
                subsVisible = true
                ctrl?.setSubtitleVisible(true)
                sdf.setState("subs", true)
                toast("Subtitles reset to On")
            }
            id == "p_btn_vid" || id == "p_btn_aud" || id == "p_btn_sub" -> showTracksDialog()
        }
    }

    private fun onSdfSliderDrag(bind: String, value: Any?) {
        val frac = (value as? Number)?.toFloat() ?: return
        when (bind) {
            "progress" -> {
                draggingSeek = true
                val p = PlayerHolder.peek()?.state?.value
                val dur = if (p != null && p.durationFix > 0.0) p.durationFix else (p?.duration ?: 0.0)
                if (dur > 0.0) {
                    sdf.setState("timeLabel", "${formatTime(frac * dur)} / ${formatTime(dur)}")
                }
            }
            "volume" -> PlayerHolder.peek()?.setVolume(frac * 150.0)
            "brightness" -> applyBrightness(frac)
            "audioDelay" -> {
                val raw = (frac - 0.5f).coerceIn(-0.5f, 0.5f)
                val secs = if (kotlin.math.abs(raw) < 0.005f) 0f else (kotlin.math.round(raw * 100f) / 100f)
                val s = prefs.settings.value
                PlayerHolder.peek()?.setDelays(secs, s.subDelay, s.videoDelay)
            }
            "videoDelay" -> {
                val raw = (frac - 0.5f).coerceIn(-0.5f, 0.5f)
                val secs = if (kotlin.math.abs(raw) < 0.005f) 0f else (kotlin.math.round(raw * 100f) / 100f)
                val s = prefs.settings.value
                PlayerHolder.peek()?.setDelays(s.audioDelay, s.subDelay, secs)
            }
            "subDelay" -> {
                val raw = (frac - 0.5f).coerceIn(-0.5f, 0.5f)
                val secs = if (kotlin.math.abs(raw) < 0.005f) 0f else (kotlin.math.round(raw * 100f) / 100f)
                val s = prefs.settings.value
                PlayerHolder.peek()?.setDelays(s.audioDelay, secs, s.videoDelay)
            }
        }
    }

    private fun onSdfBind(bind: String, value: Any?) {
        if (bind.isBlank() || value == null) return
        val ctrl = PlayerHolder.peek()
        when (bind) {
            "accentName" -> {
                val name = value.toString()
                sdf.setAccent(name)
                prefs.update { it.copy(accent = name.lowercase(Locale.US)) }
            }
            "quality" -> {
                val q = when (value.toString()) {
                    "Ultra" -> QualityProfile.VeryHigh
                    "Battery" -> QualityProfile.Low
                    else -> QualityProfile.Medium
                }
                prefs.update { it.copy(profile = q.name) }
                ctrl?.applySettings(prefs.settings.value)
            }
            "shader" -> {
                val up = when (value.toString()) {
                    "Anime4K", "FSRCNNX" -> "ewa_lanczossharp"
                    "SSimSuperRes" -> "spline36"
                    "Off" -> "bilinear"
                    else -> "ewa_lanczos"
                }
                prefs.update { it.copy(upscaler = up) }
                ctrl?.applySettings(prefs.settings.value)
            }
            "hwdec" -> {
                prefs.update { it.copy(hwdec = if (value == true) "auto-safe" else "off") }
                ctrl?.applySettings(prefs.settings.value)
            }
            "hdr" -> {
                prefs.update { it.copy(toneMapHdr = value == true) }
                ctrl?.applySettings(prefs.settings.value)
            }
            "scrollMomentum" -> {
                prefs.update { it.copy(scrollMomentum = value == true) }
            }
            "scrollCarousel" -> {
                prefs.update { it.copy(scrollCarousel = value == true) }
            }
            "scrollFeel" -> {
                val feel = when (value.toString().lowercase(Locale.US)) {
                    "snappy" -> "snappy"
                    "tight" -> "tight"
                    else -> "plush"
                }
                prefs.update { it.copy(scrollFeel = feel) }
            }
            "gesturePlayer" -> {
                prefs.update { it.copy(gesturePlayerControls = value == true) }
            }
            "showPlayerChips" -> {
                prefs.update { it.copy(showPlayerChips = value == true) }
                syncPlayerChips(PlayerHolder.peek()?.state?.value)
            }
            "playHoldTimeScale" -> {
                prefs.update { it.copy(playHoldTimeScale = value == true) }
            }
            "timeScaleReverse" -> {
                prefs.update { it.copy(timeScaleAllowReverse = value == true) }
            }
            "timeScaleSticky" -> {
                prefs.update { it.copy(timeScaleSticky = value == true) }
            }
            "timeScaleMax" -> {
                val spd = value.toString().removeSuffix("x").toFloatOrNull()?.coerceIn(2.0f, 8.0f) ?: 4.0f
                prefs.update { it.copy(timeScaleMaxSpeed = spd) }
            }
            "timeScaleSens" -> {
                val frac = (value as? Number)?.toFloat() ?: return
                val sens = (kotlin.math.round((0.5f + frac * 1.5f) * 10f) / 10f).coerceIn(0.5f, 2.0f)
                prefs.update { it.copy(timeScaleSensitivity = sens) }
            }
            "resumeMode" -> {
                val v = when (value.toString()) { "Ask" -> "ask"; "Never" -> "never"; else -> "always" }
                prefs.update { it.copy(resumeMode = v) }
            }
            "seekStep" -> {
                val step = value.toString().removeSuffix("s").toIntOrNull() ?: 10
                prefs.update { it.copy(seekStep = step) }
            }
            "bgPlay" -> {
                prefs.update { it.copy(playInBackground = value == true) }
            }
            "persistentMini" -> {
                prefs.update { it.copy(persistentMiniPlayer = value == true) }
                miniHidden = false
                updateMiniBar()
            }
            "toneMapping" -> {
                val tm = value.toString().lowercase(Locale.US)
                prefs.update { it.copy(toneMapping = tm) }
                ctrl?.applySettings(prefs.settings.value)
            }
            "deband" -> {
                prefs.update { it.copy(deband = value == true) }
                ctrl?.applySettings(prefs.settings.value)
            }
            "interp" -> {
                prefs.update { it.copy(interpolation = value == true) }
                ctrl?.applySettings(prefs.settings.value)
            }
            "videoDelay" -> {
                val frac = (value as? Number)?.toFloat() ?: return
                val raw = (frac - 0.5f).coerceIn(-0.5f, 0.5f)
                val secs = if (kotlin.math.abs(raw) < 0.005f) 0f else (kotlin.math.round(raw * 100f) / 100f)
                prefs.update { it.copy(videoDelay = secs) }
                val s = prefs.settings.value
                ctrl?.setDelays(s.audioDelay, s.subDelay, secs)
            }
            "volumeMax" -> {
                val frac = (value as? Number)?.toFloat() ?: return
                val vmax = (kotlin.math.round((100f + frac * 100f) / 5f) * 5f).coerceIn(100f, 200f)
                prefs.update { it.copy(volumeMax = vmax) }
                ctrl?.applySettings(prefs.settings.value)
            }
            "stereoMode" -> {
                val st = when (value.toString()) { "Downmix 5.1" -> "downmix51"; "Mono" -> "mono"; else -> "stereo" }
                prefs.update { it.copy(stereoMode = st) }
                ctrl?.applySettings(prefs.settings.value)
            }
            "audioComp" -> {
                val comp = when (value.toString()) { "Compressor" -> "acompressor"; "Contrast" -> "acontrast"; "DRC" -> "adrc"; else -> "off" }
                prefs.update { it.copy(audioCompression = comp) }
                ctrl?.applySettings(prefs.settings.value)
            }
            "lipsync" -> {
                prefs.update { it.copy(audioLipsync = value == true) }
                ctrl?.applySettings(prefs.settings.value)
            }
            "eqEnabled" -> {
                prefs.update { it.copy(eqEnabled = value == true) }
                ctrl?.applySettings(prefs.settings.value)
            }
            "eqBass" -> {
                val frac = (value as? Number)?.toFloat() ?: return
                val db = kotlin.math.round((frac - 0.5f) * 24f).coerceIn(-12f, 12f)
                prefs.update { it.copy(eqBass = db, eqEnabled = true) }
                ctrl?.applySettings(prefs.settings.value)
            }
            "eqMid" -> {
                val frac = (value as? Number)?.toFloat() ?: return
                val db = kotlin.math.round((frac - 0.5f) * 24f).coerceIn(-12f, 12f)
                prefs.update { it.copy(eqMid = db, eqEnabled = true) }
                ctrl?.applySettings(prefs.settings.value)
            }
            "eqTreble" -> {
                val frac = (value as? Number)?.toFloat() ?: return
                val db = kotlin.math.round((frac - 0.5f) * 24f).coerceIn(-12f, 12f)
                prefs.update { it.copy(eqTreble = db, eqEnabled = true) }
                ctrl?.applySettings(prefs.settings.value)
            }
            "subDelay" -> {
                val frac = (value as? Number)?.toFloat() ?: return
                val raw = (frac - 0.5f).coerceIn(-0.5f, 0.5f)
                val secs = if (kotlin.math.abs(raw) < 0.005f) 0f else (kotlin.math.round(raw * 100f) / 100f)
                prefs.update { it.copy(subDelay = secs) }
                val s = prefs.settings.value
                ctrl?.setDelays(s.audioDelay, secs, s.videoDelay)
            }
            "subFontSize" -> {
                val frac = (value as? Number)?.toFloat() ?: return
                val sz = (kotlin.math.round((20f + frac * 52f) / 2f) * 2f).coerceIn(20f, 72f)
                prefs.update { it.copy(subFontSize = sz) }
                ctrl?.applySettings(prefs.settings.value)
            }
            "subOutline" -> {
                val frac = (value as? Number)?.toFloat() ?: return
                val out = (kotlin.math.round(frac * 4.0f * 10f) / 10f).coerceIn(0f, 4.0f)
                prefs.update { it.copy(subOutlineSize = out) }
                ctrl?.applySettings(prefs.settings.value)
            }
            "subColor" -> {
                val hex = when (value.toString()) {
                    "Yellow" -> "#FFFFEB3B"
                    "Cyan" -> "#FF35E0C8"
                    "Green" -> "#FF80FF80"
                    else -> "#FFFFFFFF"
                }
                prefs.update { it.copy(subFontColor = hex) }
                ctrl?.applySettings(prefs.settings.value)
            }
            "subBg" -> {
                prefs.update { it.copy(subBgEnabled = value == true) }
                ctrl?.applySettings(prefs.settings.value)
            }
            "subBold" -> {
                prefs.update { it.copy(subBold = value == true) }
                ctrl?.applySettings(prefs.settings.value)
            }
            "autoSubs" -> {
                prefs.update { it.copy(autoExternalSubs = value == true) }
            }
            "netCacheMode" -> {
                val cm = when (value.toString()) {
                    "Low Latency" -> "low-latency"
                    "Normal" -> "normal"
                    "Custom" -> "custom"
                    else -> "large"
                }
                prefs.update { it.copy(networkCacheMode = cm) }
                ctrl?.applySettings(prefs.settings.value)
            }
            "cacheMb" -> {
                val mb = value.toString().removeSuffix(" MB").toIntOrNull() ?: 256
                prefs.update { it.copy(cacheMb = mb) }
                ctrl?.applySettings(prefs.settings.value)
            }
            "allowSmb1" -> {
                prefs.update { it.copy(allowSmb1 = value == true) }
            }
            "allowNtlmv1" -> {
                prefs.update { it.copy(allowNtlmv1 = value == true) }
            }
            "smbPrefetch" -> {
                val frac = (value as? Number)?.toFloat() ?: return
                val rawSecs = (0.5f + frac * 7.5f).coerceIn(0.5f, 8.0f)
                val secs = kotlin.math.round(rawSecs * 2f) / 2f
                prefs.update { it.copy(networkReadaheadSecs = secs) }
                ctrl?.applySettings(prefs.settings.value)
            }
            "audioDelay" -> {
                val frac = (value as? Number)?.toFloat() ?: return
                val raw = (frac - 0.5f).coerceIn(-0.5f, 0.5f)
                val secs = if (kotlin.math.abs(raw) < 0.005f) 0f else (kotlin.math.round(raw * 100f) / 100f)
                prefs.update { it.copy(audioDelay = secs) }
                val s = prefs.settings.value
                ctrl?.setDelays(secs, s.subDelay, s.videoDelay)
            }
            "sortBy" -> {
                val key = when (value.toString()) {
                    "Size" -> "size"
                    "Date" -> "date"
                    else -> "name"
                }
                prefs.update { it.copy(sort = key) }
                browseOffset = 0
                resortBrowse()
            }
            "libFilter" -> {
                prefs.update { it.copy(libraryFilter = value.toString()) }
                libOffset = 0
                lifecycleScope.launch {
                    if (BendApi.isReady()) loadHistoryAndPlaylist() else syncLibrary()
                }
            }
            "volume" -> {
                val frac = (value as? Number)?.toDouble() ?: return
                ctrl?.setVolume(frac * 150.0)
            }
            "brightness" -> {
                val frac = (value as? Number)?.toFloat() ?: return
                applyBrightness(frac)
            }
            "progress" -> {
                draggingSeek = false
                val frac = (value as? Number)?.toDouble() ?: return
                val p = ctrl?.state?.value
                val dur = if (p != null && p.durationFix > 0.0) p.durationFix else (p?.duration ?: 0.0)
                if (dur > 0.0) ctrl?.seekTo(frac * dur)
            }
            "speed" -> ctrl?.setSpeed(parseSpeed(value.toString()))
            "aspect" -> ctrl?.setAspect(aspectMode(value.toString()))
            "subs" -> {
                subsVisible = value == true
                ctrl?.setSubtitleVisible(subsVisible)
            }
        }
    }

    private fun applyBrightness(frac: Float) {
        brightnessLevel = frac.coerceIn(0.05f, 1f)
        val lp = window.attributes
        lp.screenBrightness = brightnessLevel
        window.attributes = lp
    }

    private fun showPlayerHint(text: String, autoClearMs: Long = 0L) {
        hintClearJob?.cancel()
        sdf.setPlayerHint(text)
        if (autoClearMs > 0L) {
            hintClearJob = lifecycleScope.launch {
                delay(autoClearMs)
                sdf.setPlayerHint("")
            }
        }
    }

    private fun handlePlayerGesture(kind: String, delta: Float, commit: Boolean) {
        val ctrl = PlayerHolder.peek() ?: return
        val st = ctrl.state.value
        when (kind) {
            "seek" -> {
                val dur = if (st.durationFix > 0.0) st.durationFix else st.duration
                if (gestureSeekBasePos < 0.0) {
                    gestureSeekBasePos = st.position
                }
                val span = if (dur > 0.0) (dur * 0.25).coerceIn(30.0, 180.0) else 90.0
                val offsetSec = delta * span
                val maxPos = if (dur > 0.0) dur else Double.MAX_VALUE
                gestureSeekTargetPos = (gestureSeekBasePos + offsetSec).coerceIn(0.0, maxPos)
                val sign = if (offsetSec >= 0.0) "+" else "-"
                showPlayerHint(
                    "${sign}${kotlin.math.abs(offsetSec).toInt()}s  ·  ${formatTime(gestureSeekTargetPos)}",
                    autoClearMs = if (commit) 850L else 0L,
                )
                if (commit) {
                    ctrl.seekTo(gestureSeekTargetPos)
                    gestureSeekBasePos = -1.0
                    gestureSeekTargetPos = -1.0
                }
            }
            "brightness" -> {
                if (!commit) {
                    applyBrightness(brightnessLevel + delta)
                    sdf.setState("brightness", brightnessLevel)
                    showPlayerHint("Brightness  ${(brightnessLevel * 100f).toInt()}%")
                } else {
                    showPlayerHint("Brightness  ${(brightnessLevel * 100f).toInt()}%", autoClearMs = 850L)
                }
            }
            "volume" -> {
                val maxVol = prefs.settings.value.volumeMax.toDouble().coerceAtLeast(100.0)
                if (!commit) {
                    if (gestureVol < 0.0) gestureVol = st.volume
                    gestureVol = (gestureVol + delta * maxVol).coerceIn(0.0, maxVol)
                    ctrl.setVolume(gestureVol)
                    sdf.setState("volume", (gestureVol / 150.0).coerceIn(0.0, 1.0).toFloat())
                    showPlayerHint("Volume  ${gestureVol.toInt()}%")
                } else {
                    val v = if (gestureVol >= 0.0) gestureVol else st.volume
                    gestureVol = -1.0
                    showPlayerHint("Volume  ${v.toInt()}%", autoClearMs = 850L)
                }
            }
            "dtap" -> {
                val step = prefs.settings.value.seekStep
                val signed = if (delta < 0f) -step else step
                ctrl.seekBy(signed.toDouble())
                showPlayerHint(if (signed < 0) "−${step}s" else "+${step}s", autoClearMs = 800L)
            }
        }
    }

    private fun handleTimeScale(rate: Float, ended: Boolean) {
        val ctrl = PlayerHolder.peek() ?: return
        if (!ended) {
            if (!timeScaleStarted) {
                timeScaleStarted = true
                val st = ctrl.state.value
                savedSpeedBeforeShuttle = st.speed.takeIf { it > 0.05 } ?: 1.0
                savedPausedBeforeShuttle = st.paused
                oscHideJob?.cancel()
            }
            ctrl.setTimeScale(rate.toDouble())
        } else {
            timeScaleStarted = false
            if (prefs.settings.value.timeScaleSticky) {
                val lbl = if (rate < 0f) {
                    "REV %.2gx".format(Locale.US, kotlin.math.abs(rate))
                } else {
                    "%.2gx".format(Locale.US, rate)
                }
                sdf.setState("speed", lbl)
                showPlayerHint("Speed  $lbl", autoClearMs = 1_100L)
            } else {
                ctrl.endTimeScale(savedSpeedBeforeShuttle, savedPausedBeforeShuttle)
                sdf.setState("speed", formatSpeed(savedSpeedBeforeShuttle))
            }
            if (oscVisible) scheduleOscAutoHide()
        }
    }

    // ------------------------------------------------------------ direct native playback

    private fun openPlayerOrResume() {
        val ctrl = PlayerHolder.peek()
        if (ctrl != null && ctrl.state.value.mediaUrl.isNotBlank()) {
            returnViewFromPlayer = sdf.activeViewId.takeIf { it != "player" } ?: "home"
            showOsc(autoHide = true)
            sdf.navigateTo("player", "fade", 0.22f)
            return
        }
        val first = history.firstOrNull()
        if (first != null) {
            returnViewFromPlayer = sdf.activeViewId.takeIf { it != "player" } ?: "home"
            playItems(
                listOf(MediaItem(first.uri, first.title, kindForName(first.title))),
                0,
                startAt = resumeTarget(first.pos, first.dur),
            )
        } else {
            toast("Nothing in history yet — open a share or local file")
        }
    }

    private fun togglePlayback() {
        val ctrl = PlayerHolder.peek()
        if (ctrl != null && ctrl.state.value.mediaUrl.isNotBlank()) {
            ctrl.togglePause()
            if (ctrl.state.value.paused) scheduleOscAutoHide()
            return
        }
        openPlayerOrResume()
    }

    private fun stopPlayback() {
        saveProgressNow()
        PlayerHolder.peek()?.stop()
        PlayerHolder.revokeTokens()
        PlaybackService.stop(applicationContext)
        currentSourceUri = ""
        currentTitle = ""
        PlayerHolder.currentSourceUri = ""
        queue = emptyList()
        queueIndex = -1
        miniHidden = false
        updateMiniBar()
        lastUiSecond = -1L
        lastUiPlaying = null
        lastUiCodec = ""
        lastUiTracksSig = ""
        pushPlayer(PlayerHolder.peek()?.state?.value)
        lifecycleScope.launch {
            if (BendApi.isReady()) loadHistoryAndPlaylist()
        }
    }

    private fun playNext() {
        val stayInPlayer = sdf.activeViewId == "player"
        if (queueIndex + 1 < queue.size) {
            saveProgressNow()
            queueIndex++
            loadQueueItem(startAt = 0.0, openPlayer = stayInPlayer)
        } else {
            toast("End of queue")
        }
    }

    private fun playPrev() {
        val stayInPlayer = sdf.activeViewId == "player"
        if (queueIndex > 0) {
            saveProgressNow()
            queueIndex--
            loadQueueItem(startAt = 0.0, openPlayer = stayInPlayer)
        } else {
            controller.seekTo(0.0)
        }
    }

    private fun onPlaybackEnded() {
        saveProgressNow()
        val atLast = queueIndex < 0 || queueIndex >= queue.lastIndex
        val mode = prefs.settings.value.endAction
        lifecycleScope.launch {
            val action = BendApi.queueEndAction(mode, atLast)
            when (action) {
                "next" -> playNext()
                "loop" -> {
                    controller.seekTo(0.0)
                    controller.setPaused(false)
                }
                "return" -> {
                    PlaybackService.stop(applicationContext)
                    exitPlayerView()
                }
                "idle" -> showOsc(autoHide = false)
                else -> {
                    PlaybackService.stop(applicationContext)
                    showOsc(autoHide = false)
                }
            }
        }
    }

    private fun playItems(items: List<MediaItem>, index: Int, startAt: Double = 0.0) {
        if (items.isEmpty()) return
        miniHidden = false
        saveProgressNow()
        val from = sdf.activeViewId
        if (from != "player") returnViewFromPlayer = from
        queue = items
        queueIndex = index.coerceIn(0, items.lastIndex)
        loadQueueItem(startAt)
    }

    private fun loadQueueItem(startAt: Double, openPlayer: Boolean = true) {
        val item = queue.getOrNull(queueIndex) ?: return
        val ctrl = controller
        currentSourceUri = item.uri
        currentTitle = item.title
        PlayerHolder.currentSourceUri = item.uri
        PlayerHolder.notificationTarget = SdfActivity::class.java

        ctrl.prepareSwitch(item.title)
        if (openPlayer) {
            showOsc(autoHide = true)
            sdf.showView("player")
        } else {
            lastUiSecond = -1L
            pushPlayer(ctrl.state.value)
        }

        lifecycleScope.launch {
            if (item.viaCore && !BendApi.isReady()) {
                val ok = withContext(Dispatchers.IO) { BendApi.start(applicationContext) }
                if (!ok) {
                    toast("Bend engine offline")
                    exitPlayerView()
                    return@launch
                }
            }

            // Prompt if saved SMB share has a username but missing password
            if (item.viaCore && item.uri.startsWith("smb://", ignoreCase = true)) {
                val shareId = item.uri.substringAfter("://", "").substringBefore('/')
                val share = shares.firstOrNull { it.id == shareId }
                if (share != null && share.scheme == "smb" && !share.user.isNullOrBlank() && !share.hasPass) {
                    ctrl.stop()
                    showShareDialog(share) { loadQueueItem(startAt) }
                    return@launch
                }
            }

            val resolvedUrl = if (!item.viaCore) {
                if (LocalMedia.isLocalUri(item.uri)) {
                    withContext(Dispatchers.IO) {
                        val pfd = LocalMedia.openFd(applicationContext, Uri.parse(item.uri))
                        pfd?.let { "bpfd://${it.detachFd()}" }
                    }
                } else {
                    item.uri
                }
            } else {
                PlayerHolder.resolveNativeStreamUrl(item.uri, replaceActive = true)
            }
            if (resolvedUrl == null) {
                android.util.Log.w("BPlaySDF", "resolveNativeStreamUrl returned null for title=${item.title}")
                toast("Could not open ${DisplayNames.humanize(item.title)}")
                showOsc(autoHide = false)
                return@launch
            }
            if (currentSourceUri != item.uri) return@launch

            val s = prefs.settings.value
            val effectiveStart = if (startAt > 0.5) {
                startAt
            } else if (s.resumeMode == "always") {
                history.firstOrNull { it.uri == item.uri }?.let { resumeTarget(it.pos, it.dur) } ?: 0.0
            } else {
                0.0
            }

            ctrl.applySettings(s)
            ctrl.setDelays(s.audioDelay, s.subDelay, s.videoDelay)
            ctrl.setSubtitleVisible(subsVisible)
            ctrl.setMedia(
                url = resolvedUrl,
                title = item.title,
                startAt = effectiveStart,
                // Always let libmpv probe streams by content, never disable video
                // based solely on a file's extension (e.g. a video misnamed .mp3).
                audioOnly = false,
            )
            PlaybackService.start(applicationContext)
            if (item.viaCore && s.autoExternalSubs) loadExternalSubtitles(item)
            if (item.viaCore && queue.size <= 1) populateSiblingQueue(item)
        }
    }

    private fun populateSiblingQueue(item: MediaItem) {
        val cut = item.uri.lastIndexOf('/')
        if (cut <= 0) return
        val dirUri = item.uri.substring(0, cut) + "/"
        lifecycleScope.launch {
            val raw = runCatching { BendApi.browse(dirUri).entries }.getOrDefault(emptyList())
            val ordered = BendApi.orderBrowse(raw.filter { !it.dir && it.kind != "sub" }, "name", "")
            if (ordered.size > 1 && currentSourceUri == item.uri && queue.size <= 1) {
                val idx = ordered.indexOfFirst { it.uri == item.uri }
                if (idx >= 0) {
                    queue = ordered.map { MediaItem(it.uri, it.name, it.kind) }
                    queueIndex = idx
                }
            }
        }
    }

    private fun loadExternalSubtitles(item: MediaItem) {
        lifecycleScope.launch {
            delay(3_000)
            if (currentSourceUri != item.uri) return@launch
            val subs = runCatching { BendApi.subtitles(item.uri) }.getOrDefault(emptyList())
            if (subs.isEmpty()) return@launch
            val best = BendApi.pickSubtitle(prefs.settings.value.subLang, subs.map { it.name })
            val match = best?.let { n -> subs.firstOrNull { it.name == n } } ?: return@launch
            val url = PlayerHolder.resolveNativeStreamUrl(match.uri, replaceActive = false) ?: return@launch
            controller.addSubtitle(url, select = true)
        }
    }

    private fun openLocalDocument(uri: Uri) {
        openLocalDocuments(listOf(uri))
    }

    private fun openLocalDocuments(uris: List<Uri>) {
        lifecycleScope.launch {
            val items = withContext(Dispatchers.IO) {
                uris.mapNotNull { uri ->
                    val name = LocalMedia.displayName(applicationContext, uri)
                        ?: uri.lastPathSegment
                        ?: "Local media"
                    val pfd = LocalMedia.openFd(applicationContext, uri) ?: return@mapNotNull null
                    val fd = pfd.detachFd()
                    MediaItem("bpfd://$fd", name, kindForName(name), viaCore = false)
                }
            }
            if (items.isEmpty()) {
                toast("Could not open selected file(s)")
                return@launch
            }
            playItems(items, 0)
        }
    }

    private fun openBrowseNetwork() {
        sdf.navigateTo("shares", "slide_left", 0.26f)
    }

    private fun activateShareRow(index: Int) {
        val row = shareRows.getOrNull(index) ?: return
        when (row) {
            is ShareRow.Header -> Unit
            is ShareRow.Saved -> {
                activeLibrary = null
                returnViewFromBrowser = "shares"
                val share = row.share
                val path = share.path.trim('/')
                val uri = "${share.scheme}://${share.id}/" + if (path.isEmpty()) "" else "$path/"
                browseStack.clear()
                openBrowseFolder(uri, label = share.name, pushCurrent = false)
            }
            is ShareRow.Discovered -> {
                val draft = ShareDraft(
                    name = row.host.name,
                    scheme = row.host.kind.ifBlank { "smb" }.lowercase(Locale.US),
                    host = row.host.addr,
                )
                showShareDialog(null, prefill = draft)
            }
        }
    }

    private fun openLibrary(lib: MediaLibrary, fromView: String) {
        if (lib.folders.isEmpty()) {
            toast("Add at least one folder to ${lib.name}")
            showLibraryDialog(lib)
            return
        }
        activeLibrary = lib
        returnViewFromBrowser = fromView
        browseStack.clear()
        // Pre-warm each unique network share over ONE single connection
        // (e.g. 3 folders inside the same share reuse 1 SMB/FTP connection).
        val netGroups = lib.networkConnectionGroups
        if (netGroups.isNotEmpty() && BendApi.isReady()) {
            lifecycleScope.launch {
                val uncachedGroups = netGroups.mapNotNull { g ->
                    val missing = g.folders.filter { !browseCache.containsKey(it.uri) }
                    if (missing.isEmpty()) null else g.copy(folders = missing)
                }
                if (uncachedGroups.isNotEmpty()) {
                    val batched = BendApi.browseGrouped(uncachedGroups)
                    batched.forEach { (u, list) ->
                        browseCache.remove(u)
                        browseCache[u] = list
                        while (browseCache.size > 60) {
                            val oldest = browseCache.keys.first()
                            browseCache.remove(oldest)
                        }
                    }
                }
            }
        }
        if (lib.folders.size == 1) {
            openBrowseFolder(lib.folders[0].uri, label = lib.name, pushCurrent = false)
        } else {
            showLibraryFoldersInBrowser(lib)
        }
    }

    private fun showLibraryFoldersInBrowser(lib: MediaLibrary) {
        activeLibrary = lib
        browseUri = ""
        searchQuery = ""
        browseOffset = 0
        entries = lib.folders.map { f -> Entry(name = f.label, uri = f.uri, dir = true, kind = "dir") }
        sortedEntries = entries
        sdf.setState("sharePath", "Library · ${lib.name}")
        sdf.setState("search", "")
        sdf.setLabel("b_back", "@back")
        sdf.setButtonActive("b_up", false)
        for (i in 0 until 4) sdf.setHidden("b_cr$i", true)
        syncBrowse()
        sdf.setLabel("b_list", "${lib.name.uppercase(Locale.US)} · ${lib.summaryText().uppercase(Locale.US)}")
        if (sdf.activeViewId != "browser") sdf.showView("browser")
    }

    private fun showOpenUrlDialog() {
        val input = EditText(this).apply {
            hint = "https://, http://, rtsp://, smb://..."
            isSingleLine = true
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI
        }
        val pad = (16 * resources.displayMetrics.density).toInt()
        val box = FrameLayout(this).apply {
            setPadding(pad, pad / 2, pad, 0)
            addView(input)
        }
        AlertDialog.Builder(this)
            .setTitle("Open URL")
            .setView(box)
            .setPositiveButton("Play") { _, _ ->
                val url = input.text.toString().trim()
                if (url.isBlank()) return@setPositiveButton
                val title = DisplayNames.humanize(url.substringAfterLast('/').ifBlank { url })
                val viaCore = url.startsWith("smb://", ignoreCase = true) ||
                    url.startsWith("ftp://", ignoreCase = true) ||
                    url.startsWith("ftps://", ignoreCase = true)
                playItems(listOf(MediaItem(url, title, kindForName(title), viaCore = viaCore)), 0)
            }
            .setNegativeButton("Cancel", null)
            .show()
    }

    private fun saveProgressNow() {
        if (!prefs.settings.value.historyEnabled || !BendApi.isReady()) return
        val p = PlayerHolder.peek()?.state?.value ?: return
        val uri = currentSourceUri
        if (uri.isBlank() || uri.startsWith("bpfd://")) return
        val pos = p.position
        val dur = if (p.durationFix > 0.0) p.durationFix else p.duration
        if (pos < 2.0 && dur <= 0.0) return
        if (uri == lastSavedUri && kotlin.math.abs(pos - lastSavedPos) < 2.0) return
        lastSavedUri = uri
        lastSavedPos = pos
        val title = currentTitle.ifBlank { p.title }
        lifecycleScope.launch(Dispatchers.IO) {
            runCatching { BendApi.putHistory(uri, title, pos, dur) }
        }
    }

    private fun resumeTarget(pos: Double, dur: Double): Double {
        if (pos <= 5.0) return 0.0
        if (dur > 0.0 && pos >= dur * 0.95) return 0.0
        val preroll = if (prefs.settings.value.resumePrerollEnabled) prefs.settings.value.resumePrerollSecs.toDouble() else 0.0
        return (pos - preroll).coerceAtLeast(0.0)
    }

    // ------------------------------------------------------------ browse & library

    private fun openShare(index: Int) {
        val share = shares.getOrNull(index) ?: return
        val path = share.path.trim('/')
        val uri = "${share.scheme}://${share.id}/" + if (path.isEmpty()) "" else "$path/"
        browseStack.clear()
        openBrowseFolder(uri, label = share.name, pushCurrent = false)
    }

    private fun openBrowseFolder(
        uri: String,
        label: String = "",
        pushCurrent: Boolean,
        forceRefresh: Boolean = false,
    ) {
        if (browseUri.isNotBlank()) {
            browseScrollCache[browseUri] = browseOffset
        }
        if (pushCurrent && browseUri.isNotBlank()) browseStack.addLast(browseUri)
        browseUri = uri
        searchQuery = ""
        sdf.setState("sharePath", uri)
        sdf.setState("search", "")
        sdf.setLabel("b_back", "@back")
        sdf.setButtonActive("b_up", parentUriOf(uri) != null)
        syncBreadcrumbs()
        if (sdf.activeViewId != "browser") sdf.showView("browser")

        browseJob?.cancel()
        browseGeneration++
        val gen = browseGeneration

        val cached = if (!forceRefresh) browseCache[uri] else null
        if (cached != null) {
            browseOffset = if (pushCurrent) 0 else (browseScrollCache[uri] ?: 0)
            entries = cached
            resortBrowse()
            if (label.isNotBlank()) {
                sdf.setState("lanStatus", "$label · ${entries.size} item(s) (cached)")
            }
            return
        }

        browseOffset = if (forceRefresh) browseOffset else 0
        if (!forceRefresh) {
            entries = emptyList()
            sortedEntries = emptyList()
            for (i in 0 until BROWSE_SLOTS) sdf.setHidden("b_f$i", true)
        }
        sdf.setLabel("b_list", if (forceRefresh) "FILES · refreshing…" else "FILES · loading…")

        browseJob = lifecycleScope.launch {
            val response = runCatching {
                if (LocalMedia.isLocalUri(uri)) LocalMedia.browseLocalUri(applicationContext, uri)
                else BendApi.browse(uri)
            }.getOrNull()
            if (gen != browseGeneration) return@launch
            if (response == null) {
                sdf.setLabel("b_list", "FILES · could not open folder")
                sdf.setState("lanStatus", if (LocalMedia.isLocalUri(uri)) "Could not read phone folder" else "Browse failed · check credentials")
                return@launch
            }
            browseCache.remove(uri)
            browseCache[uri] = response.entries
            while (browseCache.size > 60) {
                val oldest = browseCache.keys.first()
                browseCache.remove(oldest)
            }
            entries = response.entries
            browseOffset = browseOffset.coerceIn(0, (entries.size - visibleBrowseSlots()).coerceAtLeast(0))
            resortBrowse()
            if (forceRefresh) {
                toast("Refreshed · ${entries.size} item(s)")
            } else if (label.isNotBlank()) {
                sdf.setState("lanStatus", "$label · ${entries.size} item(s)")
            }
        }
    }

    private fun refreshCurrentFolder() {
        if (browseUri.isBlank()) {
            toast("Open a share first")
            return
        }
        openBrowseFolder(browseUri, pushCurrent = false, forceRefresh = true)
    }

    private fun navigateBackFolder() {
        val prev = if (browseStack.isNotEmpty()) browseStack.removeLast() else null
        if (prev != null) {
            openBrowseFolder(prev, pushCurrent = false, forceRefresh = false)
        } else if (activeLibrary != null && activeLibrary!!.folders.size > 1 && browseUri.isNotBlank()) {
            showLibraryFoldersInBrowser(activeLibrary!!)
        } else {
            sdf.navigateTo(returnViewFromBrowser, "slide_right", 0.26f)
        }
    }

    private fun navigateUpDirectory() {
        val parent = parentUriOf(browseUri)
        if (parent != null) {
            openBrowseFolder(parent, pushCurrent = true, forceRefresh = false)
        } else {
            toast("Already at share root")
        }
    }

    private fun onBreadcrumbTap(slot: Int) {
        val crumb = displayedCrumbs.getOrNull(slot) ?: return
        if (crumb.collapsed.isNotEmpty()) {
            val labels = crumb.collapsed.map { it.label }.toTypedArray()
            AlertDialog.Builder(this)
                .setTitle("Jump to Parent Folder")
                .setItems(labels) { _, which ->
                    val target = crumb.collapsed.getOrNull(which)?.uri ?: return@setItems
                    openBrowseFolder(target, pushCurrent = true, forceRefresh = false)
                }
                .setNegativeButton("Cancel", null)
                .show()
            return
        }
        val uri = crumb.uri ?: return
        if (uri != browseUri) {
            openBrowseFolder(uri, pushCurrent = true, forceRefresh = false)
        }
    }

    private fun resortBrowse() {
        if (entries.isEmpty()) {
            sortedEntries = emptyList()
            syncBrowse()
            return
        }
        val mode = prefs.settings.value.sortLabelSafe()
        val query = searchQuery
        // Show every file regardless of extension (extensionless or misnamed
        // media files are probed by content in libmpv when opened).
        val visible = entries
        lifecycleScope.launch {
            sortedEntries = BendApi.orderBrowse(visible, mode.lowercase(Locale.US), query)
            syncBrowse()
        }
    }

    private fun openBrowse(index: Int) {
        val e = sortedEntries.getOrNull(index) ?: return
        if (e.dir) {
            openBrowseFolder(e.uri, pushCurrent = true)
        } else {
            // Queue all playable siblings in this folder so Next/Prev work seamlessly
            val playables = sortedEntries.filter { !it.dir }
            val startIdx = playables.indexOfFirst { it.uri == e.uri }.coerceAtLeast(0)
            val items = playables.map { MediaItem(it.uri, it.name, it.kind, viaCore = !LocalMedia.isLocalUri(it.uri)) }
            playItems(items.ifEmpty { listOf(MediaItem(e.uri, e.name, e.kind, viaCore = !LocalMedia.isLocalUri(e.uri))) }, startIdx)
        }
    }

    private fun activateLibraryRow(index: Int) {
        val row = libRows.getOrNull(index) ?: return
        when (row) {
            is LibRow.Library -> openLibrary(row.lib, fromView = "library")
            is LibRow.History -> {
                playItems(
                    listOf(MediaItem(row.item.uri, row.item.title, kindForName(row.item.title), viaCore = !LocalMedia.isLocalUri(row.item.uri))),
                    0,
                    startAt = resumeTarget(row.item.pos, row.item.dur),
                )
            }
            is LibRow.Playlist -> {
                val items = playlist.map { MediaItem(it.uri, it.title, kindForName(it.title), viaCore = !LocalMedia.isLocalUri(it.uri)) }
                playItems(items, row.index)
            }
            is LibRow.Fav -> {
                if (row.fav.kind == "dir" || row.fav.uri.endsWith("/")) {
                    browseStack.clear()
                    openBrowseFolder(row.fav.uri, label = row.fav.title, pushCurrent = false)
                } else {
                    playItems(
                        listOf(MediaItem(row.fav.uri, row.fav.title, kindForName(row.fav.title), viaCore = !LocalMedia.isLocalUri(row.fav.uri))),
                        0,
                    )
                }
            }
        }
    }

    // ------------------------------------------------------------ dialogs: queue, search, tracks, actions, discovery & shares

    private fun showQueueEditorDialog() {
        if (queue.isEmpty() && currentSourceUri.isNotBlank()) {
            queue = listOf(MediaItem(currentSourceUri, currentTitle.ifBlank { DisplayNames.humanize(currentSourceUri) }, kindForName(currentTitle)))
            queueIndex = 0
        }
        if (queue.isEmpty()) {
            toast("Now Playing queue is empty")
            return
        }
        val dp = resources.displayMetrics.density
        val pad = (12 * dp).toInt()
        val listBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(pad, pad / 2, pad, pad / 2)
        }
        val scroll = ScrollView(this).apply { addView(listBox) }
        var dialogRef: AlertDialog? = null

        fun rebuild() {
            listBox.removeAllViews()
            if (queue.isEmpty()) {
                val emptyTv = TextView(this).apply {
                    text = "Queue is empty"
                    setPadding(pad, pad, pad, pad)
                }
                listBox.addView(emptyTv)
                dialogRef?.setTitle("Now Playing Queue (0)")
                return
            }
            dialogRef?.setTitle("Now Playing Queue (${queue.size})")
            queue.forEachIndexed { idx, item ->
                val isCur = (idx == queueIndex)
                val row = LinearLayout(this).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    setPadding(0, (4 * dp).toInt(), 0, (4 * dp).toInt())
                }
                val titleTv = TextView(this).apply {
                    val prefix = if (isCur) "▶ " else "${idx + 1}. "
                    text = prefix + DisplayNames.humanize(item.title)
                    textSize = 14f
                    setTextColor(if (isCur) Color.parseColor("#35E0C8") else Color.parseColor("#E8EDF2"))
                    maxLines = 1
                    ellipsize = android.text.TextUtils.TruncateAt.END
                    layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                        marginEnd = (6 * dp).toInt()
                    }
                    setOnClickListener {
                        if (idx != queueIndex) {
                            saveProgressNow()
                            queueIndex = idx
                            loadQueueItem(startAt = 0.0, openPlayer = sdf.activeViewId == "player")
                            rebuild()
                        }
                    }
                }
                fun smallBtn(label: String, enabled: Boolean, onClick: () -> Unit): Button = Button(this).apply {
                    text = label
                    isEnabled = enabled
                    alpha = if (enabled) 1f else 0.35f
                    textSize = 12f
                    minWidth = 0
                    minimumWidth = 0
                    minHeight = 0
                    minimumHeight = 0
                    setPadding((8 * dp).toInt(), (4 * dp).toInt(), (8 * dp).toInt(), (4 * dp).toInt())
                    layoutParams = LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.WRAP_CONTENT,
                        ViewGroup.LayoutParams.WRAP_CONTENT,
                    ).apply { marginStart = (3 * dp).toInt() }
                    setOnClickListener { onClick() }
                }
                val upBtn = smallBtn("↑", idx > 0) {
                    val m = queue.toMutableList()
                    val moved = m.removeAt(idx)
                    m.add(idx - 1, moved)
                    queue = m
                    queueIndex = when (queueIndex) {
                        idx -> idx - 1
                        idx - 1 -> idx
                        else -> queueIndex
                    }
                    rebuild()
                }
                val dnBtn = smallBtn("↓", idx < queue.lastIndex) {
                    val m = queue.toMutableList()
                    val moved = m.removeAt(idx)
                    m.add(idx + 1, moved)
                    queue = m
                    queueIndex = when (queueIndex) {
                        idx -> idx + 1
                        idx + 1 -> idx
                        else -> queueIndex
                    }
                    rebuild()
                }
                val rmBtn = smallBtn("×", true) {
                    val m = queue.toMutableList()
                    m.removeAt(idx)
                    queue = m
                    when {
                        queue.isEmpty() -> {
                            dialogRef?.dismiss()
                            stopPlayback()
                            toast("Queue cleared")
                            return@smallBtn
                        }
                        idx < queueIndex -> queueIndex--
                        idx == queueIndex -> {
                            queueIndex = queueIndex.coerceAtMost(queue.lastIndex)
                            loadQueueItem(startAt = 0.0, openPlayer = sdf.activeViewId == "player")
                        }
                    }
                    rebuild()
                }
                row.addView(titleTv)
                row.addView(upBtn)
                row.addView(dnBtn)
                row.addView(rmBtn)
                listBox.addView(row)
            }
        }

        val dialog = AlertDialog.Builder(this)
            .setTitle("Now Playing Queue (${queue.size})")
            .setView(scroll)
            .setPositiveButton("Close", null)
            .setNeutralButton("Shuffle", null)
            .setNegativeButton("Clear Queue") { _, _ ->
                stopPlayback()
                toast("Queue cleared")
            }
            .create()
        dialogRef = dialog
        rebuild()
        dialog.setOnShowListener {
            dialog.getButton(AlertDialog.BUTTON_NEUTRAL).setOnClickListener {
                if (queue.size > 1) {
                    val cur = queue.getOrNull(queueIndex)
                    val rest = queue.filterIndexed { i, _ -> i != queueIndex }.shuffled()
                    queue = if (cur != null) listOf(cur) + rest else queue.shuffled()
                    queueIndex = 0
                    rebuild()
                    toast("Queue shuffled")
                }
            }
        }
        dialog.show()
    }

    private fun showSearchDialog() {
        val input = EditText(this).apply {
            setText(searchQuery)
            setSelection(text.length)
            hint = "Filter this folder"
        }
        val pad = (16 * resources.displayMetrics.density).toInt()
        val box = FrameLayout(this).apply {
            setPadding(pad, pad / 2, pad, 0)
            addView(input)
        }
        AlertDialog.Builder(this)
            .setTitle("Filter ${browseUri.trimEnd('/').substringAfterLast('/').ifBlank { "folder" }}")
            .setView(box)
            .setPositiveButton("Apply") { _, _ ->
                searchQuery = input.text.toString()
                browseOffset = 0
                sdf.setState("search", searchQuery)
                resortBrowse()
            }
            .setNeutralButton("Clear") { _, _ ->
                searchQuery = ""
                browseOffset = 0
                sdf.setState("search", "")
                resortBrowse()
            }
            .setNegativeButton("Cancel", null)
            .show()
    }

    private fun showTracksDialog() {
        val st = PlayerHolder.peek()?.state?.value
        if (st == null || st.mediaUrl.isBlank()) {
            toast("Nothing playing")
            return
        }
        val labels = mutableListOf<String>()
        val actions = mutableListOf<() -> Unit>()

        if (st.videoTracks.isNotEmpty()) {
            labels += (if (st.videoTracks.none { it.selected }) "● " else "○ ") + "Video: Off"
            actions += { controller.setVideoTrack(null); syncTrackButtons(controller.state.value) }
            st.videoTracks.forEach { t ->
                val mark = if (t.selected) "● " else "○ "
                labels += "${mark}Video: ${t.label()}"
                actions += { controller.setVideoTrack(t.id); syncTrackButtons(controller.state.value) }
            }
        }
        if (st.audioTracks.isNotEmpty()) {
            labels += (if (st.audioTracks.none { it.selected }) "● " else "○ ") + "Audio: Off"
            actions += { controller.setAudioTrack(null); syncTrackButtons(controller.state.value) }
            st.audioTracks.forEach { t ->
                val mark = if (t.selected) "● " else "○ "
                labels += "${mark}Audio: ${t.label()}"
                actions += { controller.setAudioTrack(t.id); syncTrackButtons(controller.state.value) }
            }
        }
        labels += (if (st.subTracks.none { it.selected }) "● " else "○ ") + "Subtitles: Off"
        actions += { controller.setSubtitleTrack(null); syncTrackButtons(controller.state.value) }
        st.subTracks.forEach { t ->
            val mark = if (t.selected) "● " else "○ "
            labels += "${mark}Sub: ${t.label()}"
            actions += {
                subsVisible = true
                controller.setSubtitleVisible(true)
                controller.setSubtitleTrack(t.id)
                syncTrackButtons(controller.state.value)
            }
        }

        AlertDialog.Builder(this)
            .setTitle("Video, Audio & Subtitle Tracks")
            .setItems(labels.toTypedArray()) { _, which ->
                actions.getOrNull(which)?.invoke()
            }
            .setNegativeButton("Close", null)
            .show()
    }

    private fun showBrowseEntryActions(entry: Entry) {
        val isFav = prefs.settings.value.favourites.any { it.uri == entry.uri }
        val options = mutableListOf<String>()
        val actions = mutableListOf<() -> Unit>()

        options += if (isFav) "Remove from Favourites" else "Add to Favourites"
        actions += {
            prefs.update { s ->
                val next = if (isFav) s.favourites.filterNot { it.uri == entry.uri }
                else s.favourites + Favourite(
                    uri = entry.uri,
                    title = entry.name,
                    kind = if (entry.dir) "dir" else entry.kind,
                    addedAt = System.currentTimeMillis(),
                )
                s.copy(favourites = next)
            }
            syncBrowse()
            syncLibrary()
            toast(if (isFav) "Removed favourite" else "Added to Favourites")
        }

        if (!entry.dir) {
            options += "Add to Playlist"
            actions += {
                lifecycleScope.launch {
                    runCatching { BendApi.playlistAdd(MediaItem(entry.uri, entry.name, entry.kind)) }
                    loadHistoryAndPlaylist()
                    toast("Added to Playlist")
                }
            }
            options += "Play from here"
            actions += {
                val playables = sortedEntries.filter { !it.dir }
                val idx = playables.indexOfFirst { it.uri == entry.uri }.coerceAtLeast(0)
                playItems(playables.drop(idx).map { MediaItem(it.uri, it.name, it.kind) }, 0)
            }
        } else {
            options += "Play all in folder"
            actions += {
                lifecycleScope.launch {
                    val list = runCatching { BendApi.browse(entry.uri).entries }.getOrDefault(emptyList())
                    val ordered = BendApi.orderBrowse(list.filter { !it.dir && it.kind != "sub" }, "name", "")
                    if (ordered.isEmpty()) toast("No playable files in folder")
                    else playItems(ordered.map { MediaItem(it.uri, it.name, it.kind) }, 0)
                }
            }
        }

        AlertDialog.Builder(this)
            .setTitle(DisplayNames.humanize(entry.name))
            .setItems(options.toTypedArray()) { _, which -> actions[which]() }
            .setNegativeButton("Cancel", null)
            .show()
    }

    private fun showLibraryRowActions(row: LibRow) {
        when (row) {
            is LibRow.Library -> showLibraryActionsDialog(row.lib)
            is LibRow.History -> {
                AlertDialog.Builder(this)
                    .setTitle(DisplayNames.humanize(row.item.title))
                    .setItems(arrayOf("Remove from history", "Clear all history")) { _, which ->
                        lifecycleScope.launch {
                            if (which == 0) runCatching { BendApi.deleteHistory(row.item.uri, row.item.title) }
                            else runCatching { BendApi.clearHistory() }
                            loadHistoryAndPlaylist()
                        }
                    }
                    .setNegativeButton("Cancel", null)
                    .show()
            }
            is LibRow.Playlist -> {
                AlertDialog.Builder(this)
                    .setTitle(DisplayNames.humanize(row.entry.title))
                    .setItems(arrayOf("Play queue from here", "Clear playlist")) { _, which ->
                        if (which == 0) {
                            val items = playlist.map { MediaItem(it.uri, it.title, kindForName(it.title)) }
                            playItems(items, row.index)
                        } else {
                            lifecycleScope.launch {
                                runCatching { BendApi.playlistClear() }
                                loadHistoryAndPlaylist()
                                toast("Playlist cleared")
                            }
                        }
                    }
                    .setNegativeButton("Cancel", null)
                    .show()
            }
            is LibRow.Fav -> {
                AlertDialog.Builder(this)
                    .setTitle(DisplayNames.humanize(row.fav.title))
                    .setItems(arrayOf("Remove from Favourites")) { _, _ ->
                        prefs.update { s -> s.copy(favourites = s.favourites.filterNot { it.uri == row.fav.uri }) }
                        syncLibrary()
                        syncBrowse()
                    }
                    .setNegativeButton("Cancel", null)
                    .show()
            }
        }
    }

    private fun showLibraryActionsDialog(lib: MediaLibrary) {
        AlertDialog.Builder(this)
            .setTitle(lib.name)
            .setItems(arrayOf("Open library", "Edit library & folders", "Delete library")) { _, which ->
                when (which) {
                    0 -> openLibrary(lib, fromView = sdf.activeViewId)
                    1 -> showLibraryDialog(lib)
                    2 -> {
                        prefs.update { s -> s.copy(libraries = s.libraries.filterNot { it.id == lib.id }) }
                        syncHomeLibraries()
                        syncLibrary()
                        toast("Deleted ${lib.name}")
                    }
                }
            }
            .setNegativeButton("Cancel", null)
            .show()
    }

    private fun showLibraryDialog(existing: MediaLibrary?) {
        val dp = resources.displayMetrics.density
        val pad = (14 * dp).toInt()
        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(pad, pad / 2, pad, pad / 2)
        }
        val nameEt = EditText(this).apply {
            hint = "Library name (e.g. Movies, Anime, Music)"
            setText(existing?.name.orEmpty())
            isSingleLine = true
        }
        val kinds = arrayOf("mixed", "video", "audio")
        val kindLabels = arrayOf("Mixed (Video & Audio)", "Video Library", "Audio Library")
        val kindSpinner = Spinner(this).apply {
            adapter = ArrayAdapter(this@SdfActivity, android.R.layout.simple_spinner_dropdown_item, kindLabels)
            setSelection(kinds.indexOf(existing?.kind ?: "mixed").coerceAtLeast(0))
        }
        val folders = (existing?.folders ?: emptyList()).toMutableList()
        val summaryTv = TextView(this).apply {
            textSize = 12f
            setTextColor(Color.parseColor("#35E0C8"))
            setPadding(0, (8 * dp).toInt(), 0, (2 * dp).toInt())
        }
        val foldersBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(0, (2 * dp).toInt(), 0, (4 * dp).toInt())
        }

        fun rebuildFolders() {
            val preview = MediaLibrary(id = "tmp", name = "tmp", folders = folders)
            val netConns = preview.networkConnectionCount
            val locCount = preview.localFolderCount
            summaryTv.text = when {
                folders.isEmpty() -> "Paths (0)"
                netConns > 0 && locCount > 0 ->
                    "Paths (${folders.size}) · $netConns network ${if (netConns == 1) "connection" else "connections"} + $locCount on phone"
                netConns > 0 ->
                    "Paths (${folders.size}) · $netConns network ${if (netConns == 1) "connection" else "connections"}"
                else -> "Paths (${folders.size}) · on phone"
            }
            foldersBox.removeAllViews()
            if (folders.isEmpty()) {
                foldersBox.addView(TextView(this).apply {
                    text = "No folders added yet — add paths on this phone or on the network below."
                    setPadding(0, (4 * dp).toInt(), 0, (4 * dp).toInt())
                })
                return
            }
            folders.forEachIndexed { idx, f ->
                val row = LinearLayout(this).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    setPadding(0, (3 * dp).toInt(), 0, (3 * dp).toInt())
                }
                val prefix = if (f.isLocal) "📱" else "🌐"
                val tv = TextView(this).apply {
                    text = "$prefix ${f.label}"
                    layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
                }
                val rm = Button(this).apply {
                    text = "×"
                    minWidth = 0; minimumWidth = 0; minHeight = 0; minimumHeight = 0
                    setPadding((8 * dp).toInt(), (4 * dp).toInt(), (8 * dp).toInt(), (4 * dp).toInt())
                    setOnClickListener {
                        folders.removeAt(idx)
                        rebuildFolders()
                    }
                }
                row.addView(tv)
                row.addView(rm)
                foldersBox.addView(row)
            }
        }
        rebuildFolders()

        val btnRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(0, (6 * dp).toInt(), 0, 0)
        }
        val addPhoneBtn = Button(this).apply {
            text = "+ Phone"
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
            setOnClickListener {
                onLocalFolderPicked = { picked ->
                    if (folders.none { it.uri == picked.uri }) {
                        folders += picked
                        rebuildFolders()
                    }
                }
                pickLocalFolder.launch(null)
            }
        }
        val addNetBtn = Button(this).apply {
            text = "+ Network"
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
            setOnClickListener {
                showNetworkPathPickerDialog(folders) { rebuildFolders() }
            }
        }
        btnRow.addView(addPhoneBtn)
        btnRow.addView(addNetBtn)

        container.addView(nameEt)
        container.addView(kindSpinner)
        container.addView(summaryTv)
        container.addView(foldersBox)
        container.addView(btnRow)

        AlertDialog.Builder(this)
            .setTitle(if (existing == null) "Create Library" else "Edit ${existing.name}")
            .setView(ScrollView(this).apply { addView(container) })
            .setPositiveButton("Save") { _, _ ->
                val name = nameEt.text.toString().trim().ifBlank { "My Library" }
                val kind = kinds[kindSpinner.selectedItemPosition]
                val updated = MediaLibrary(
                    id = existing?.id ?: ("lib-" + UUID.randomUUID().toString().take(8)),
                    name = name,
                    kind = kind,
                    folders = folders.toList(),
                )
                prefs.update { s ->
                    val next = if (existing == null) s.libraries + updated
                    else s.libraries.map { if (it.id == existing.id) updated else it }
                    s.copy(libraries = next)
                }
                syncHomeLibraries()
                syncLibrary()
                toast("Saved $name")
            }
            .setNegativeButton("Cancel", null)
            .show()
    }

    /**
     * Unified network path picker: lets the user pick any share root OR drill
     * into subfolders and toggle multiple paths on the same share in one pass.
     */
    private fun showNetworkPathPickerDialog(
        selected: MutableList<LibraryFolder>,
        onChanged: () -> Unit,
    ) {
        val dp = resources.displayMetrics.density
        val pad = (12 * dp).toInt()
        val rootBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(pad, pad / 2, pad, pad / 2)
        }
        val navRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, 0, 0, (6 * dp).toInt())
        }
        val upBtn = Button(this).apply {
            text = "↑ Up"
            minWidth = 0; minimumWidth = 0; minHeight = 0; minimumHeight = 0
            setPadding((10 * dp).toInt(), (5 * dp).toInt(), (10 * dp).toInt(), (5 * dp).toInt())
        }
        val pathTv = TextView(this).apply {
            textSize = 13f
            setPadding((8 * dp).toInt(), 0, (8 * dp).toInt(), 0)
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        val addCurrBtn = Button(this).apply {
            minWidth = 0; minimumWidth = 0; minHeight = 0; minimumHeight = 0
            setPadding((10 * dp).toInt(), (5 * dp).toInt(), (10 * dp).toInt(), (5 * dp).toInt())
        }
        navRow.addView(upBtn)
        navRow.addView(pathTv)
        navRow.addView(addCurrBtn)

        val listBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
        }
        val scroll = ScrollView(this).apply {
            addView(listBox)
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                (300 * dp).toInt(),
            )
        }
        rootBox.addView(navRow)
        rootBox.addView(scroll)

        var currentUri: String? = null
        var currentLabel = "Network Shares"
        var currentShareRootUri: String? = null
        var currentShareName = ""
        var cachedDirs: List<Entry> = emptyList()
        var loading = false

        fun toggleFolder(uri: String, label: String) {
            val idx = selected.indexOfFirst { it.uri == uri }
            if (idx >= 0) selected.removeAt(idx) else selected += LibraryFolder(uri, label)
            onChanged()
        }

        lateinit var render: () -> Unit

        fun openDir(uri: String, label: String, shareRootUri: String, shareName: String) {
            currentUri = uri
            currentLabel = label
            currentShareRootUri = shareRootUri
            currentShareName = shareName
            loading = true
            cachedDirs = emptyList()
            render()
            lifecycleScope.launch {
                val list = runCatching { BendApi.browse(uri).entries }.getOrDefault(emptyList())
                if (currentUri != uri) return@launch
                cachedDirs = list.filter { it.dir }.sortedBy { it.name.lowercase(Locale.US) }
                loading = false
                render()
            }
        }

        render = {
            listBox.removeAllViews()
            val cur = currentUri
            if (cur == null) {
                upBtn.visibility = View.GONE
                addCurrBtn.visibility = View.GONE
                pathTv.text = "Tap a share to browse, or + to add it"
                if (shares.isEmpty()) {
                    listBox.addView(TextView(this).apply {
                        text = "No network shares saved yet."
                        setPadding(0, (8 * dp).toInt(), 0, (8 * dp).toInt())
                    })
                } else {
                    shares.forEach { sh ->
                        val p = sh.path.trim('/')
                        val uri = "${sh.scheme}://${sh.id}/" + if (p.isEmpty()) "" else "$p/"
                        val added = selected.any { it.uri == uri }
                        val row = LinearLayout(this).apply {
                            orientation = LinearLayout.HORIZONTAL
                            gravity = Gravity.CENTER_VERTICAL
                            setPadding(0, (4 * dp).toInt(), 0, (4 * dp).toInt())
                        }
                        val tv = TextView(this).apply {
                            text = "🌐 ${sh.name}  (${NetworkProbe.protocolGroup(sh.scheme)})"
                            textSize = 15f
                            setPadding(0, (8 * dp).toInt(), (8 * dp).toInt(), (8 * dp).toInt())
                            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
                            setOnClickListener { openDir(uri, sh.name, uri, sh.name) }
                        }
                        val btn = Button(this).apply {
                            text = if (added) "✓" else "+"
                            minWidth = 0; minimumWidth = 0; minHeight = 0; minimumHeight = 0
                            setPadding((12 * dp).toInt(), (6 * dp).toInt(), (12 * dp).toInt(), (6 * dp).toInt())
                            setOnClickListener {
                                toggleFolder(uri, sh.name)
                                render()
                            }
                        }
                        row.addView(tv)
                        row.addView(btn)
                        listBox.addView(row)
                    }
                }
                val newShareBtn = Button(this).apply {
                    text = "+ Add New Network Share…"
                    setOnClickListener {
                        showShareDialog(null) { render() }
                    }
                }
                listBox.addView(newShareBtn)
            } else {
                upBtn.visibility = View.VISIBLE
                addCurrBtn.visibility = View.VISIBLE
                pathTv.text = currentLabel
                val curAdded = selected.any { it.uri == cur }
                addCurrBtn.text = if (curAdded) "✓ Added" else "+ Add Here"
                addCurrBtn.setOnClickListener {
                    toggleFolder(cur, currentLabel)
                    render()
                }
                upBtn.setOnClickListener {
                    val up = if (cur == currentShareRootUri) null else parentUriOf(cur)
                    if (up == null) {
                        currentUri = null
                        currentLabel = "Network Shares"
                        render()
                    } else {
                        val rootUri = currentShareRootUri.orEmpty()
                        val rel = up.removePrefix(rootUri).trim('/')
                        val nextLbl = if (rel.isEmpty()) currentShareName
                        else "$currentShareName/${Uri.decode(rel)}"
                        openDir(up, nextLbl, rootUri, currentShareName)
                    }
                }
                if (loading) {
                    listBox.addView(TextView(this).apply {
                        text = "Loading folders…"
                        setPadding(0, (12 * dp).toInt(), 0, (12 * dp).toInt())
                    })
                } else if (cachedDirs.isEmpty()) {
                    listBox.addView(TextView(this).apply {
                        text = "No subfolders here — tap \"+ Add Here\" above to include this folder."
                        setPadding(0, (10 * dp).toInt(), 0, (10 * dp).toInt())
                    })
                } else {
                    cachedDirs.forEach { dir ->
                        val dirLabel = "$currentLabel/${dir.name}"
                        val added = selected.any { it.uri == dir.uri }
                        val row = LinearLayout(this).apply {
                            orientation = LinearLayout.HORIZONTAL
                            gravity = Gravity.CENTER_VERTICAL
                            setPadding(0, (4 * dp).toInt(), 0, (4 * dp).toInt())
                        }
                        val tv = TextView(this).apply {
                            text = "📁 ${dir.name}"
                            textSize = 15f
                            setPadding(0, (8 * dp).toInt(), (8 * dp).toInt(), (8 * dp).toInt())
                            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
                            setOnClickListener {
                                openDir(dir.uri, dirLabel, currentShareRootUri ?: cur, currentShareName)
                            }
                        }
                        val btn = Button(this).apply {
                            text = if (added) "✓" else "+"
                            minWidth = 0; minimumWidth = 0; minHeight = 0; minimumHeight = 0
                            setPadding((12 * dp).toInt(), (6 * dp).toInt(), (12 * dp).toInt(), (6 * dp).toInt())
                            setOnClickListener {
                                toggleFolder(dir.uri, dirLabel)
                                render()
                            }
                        }
                        row.addView(tv)
                        row.addView(btn)
                        listBox.addView(row)
                    }
                }
            }
        }
        render()

        AlertDialog.Builder(this)
            .setTitle("Add Network Paths")
            .setView(rootBox)
            .setPositiveButton("Done", null)
            .show()
    }

    private fun showShareActionsDialog(share: Share) {
        AlertDialog.Builder(this)
            .setTitle(share.name)
            .setItems(arrayOf("Open share", "Edit share", "Measure response time", "Delete share")) { _, which ->
                when (which) {
                    0 -> {
                        activeLibrary = null
                        returnViewFromBrowser = "shares"
                        val path = share.path.trim('/')
                        val uri = "${share.scheme}://${share.id}/" + if (path.isEmpty()) "" else "$path/"
                        browseStack.clear()
                        openBrowseFolder(uri, label = share.name, pushCurrent = false)
                    }
                    1 -> showShareDialog(share)
                    2 -> {
                        lifecycleScope.launch {
                            val ms = NetworkProbe.measureLatencyMs(share.host, share.scheme)
                            shareLatencyMs[share.id] = ms ?: -1L
                            syncShares()
                            toast(if (ms != null) "${share.name}: ${ms}ms" else "${share.name}: offline")
                        }
                    }
                    3 -> {
                        lifecycleScope.launch {
                            runCatching { BendApi.deleteShare(share.id) }
                            loadShares()
                            toast("Deleted ${share.name}")
                        }
                    }
                }
            }
            .setNegativeButton("Cancel", null)
            .show()
    }

    private fun discoverLan() {
        if (scanning) return
        scanning = true
        sdf.setState("lanStatus", "Scanning LAN…")
        lifecycleScope.launch {
            val hosts = runCatching { BendApi.discoverHosts() }.getOrDefault(emptyList())
            scanning = false
            discoveredHosts = hosts
            syncShares()
            if (hosts.isEmpty()) {
                sdf.setState("lanStatus", "No LAN hosts found · tap + SHARE to add manually")
                toast("No LAN hosts found")
                return@launch
            }
            sdf.setState("lanStatus", "Found ${hosts.size} host(s) · measuring response time…")
            // Measure real TCP connect response time AFTER discovery completes
            hosts.map { h ->
                async(Dispatchers.IO) {
                    val ms = NetworkProbe.measureLatencyMs(h.addr, h.kind)
                    "${h.addr}|${h.kind}" to (ms ?: -1L)
                }
            }.awaitAll().forEach { (k, ms) ->
                hostLatencyMs[k] = ms
            }
            syncShares()
            sdf.setState("lanStatus", "Found ${hosts.size} host(s) · tap any host to add")
        }
    }

    private fun showShareDialog(
        existing: Share?,
        prefill: ShareDraft? = null,
        onSaved: (() -> Unit)? = null,
    ) {
        val initial = existing?.let { ShareDraft.fromShare(it) } ?: prefill ?: ShareDraft()
        val pad = (16 * resources.displayMetrics.density).toInt()
        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(pad, pad / 2, pad, pad / 2)
        }

        val schemes = arrayOf("smb", "http", "https", "ftp", "ftps")
        val schemeLabels = arrayOf("SMB (Samba)", "WebDAV (HTTP)", "WebDAV (HTTPS)", "FTP", "FTPS")
        val schemeSpinner = Spinner(this).apply {
            adapter = ArrayAdapter(this@SdfActivity, android.R.layout.simple_spinner_dropdown_item, schemeLabels)
            setSelection(schemes.indexOf(initial.scheme.lowercase(Locale.US)).coerceAtLeast(0))
        }
        fun field(hint: String, value: String, password: Boolean = false): EditText = EditText(this).apply {
            this.hint = hint
            setText(value)
            isSingleLine = true
            if (password) inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
        }

        val nameEt = field("Display name (e.g. NAS Movies)", initial.name)
        val hostEt = field("Host or IP (e.g. nas.local)", initial.host)
        val portEt = field("Port (optional)", initial.port)
        val shareEt = field("SMB share name (e.g. Media)", initial.share)
        val pathEt = field("Subfolder path (optional)", initial.path)
        val userEt = field("Username (blank for guest)", initial.user)
        val passEt = field(
            if (existing?.hasPass == true) "Password (leave blank to keep)" else "Password",
            "",
            password = true,
        )
        val domainEt = field("Domain / Workgroup (optional)", initial.domain)
        val statusTv = TextView(this).apply {
            text = ""
            setPadding(0, pad / 3, 0, 0)
        }

        container.addView(schemeSpinner)
        listOf(nameEt, hostEt, portEt, shareEt, pathEt, userEt, passEt, domainEt, statusTv).forEach {
            container.addView(it)
        }

        fun buildDraft(): ShareDraft {
            val host = hostEt.text.toString().trim()
            return ShareDraft(
                name = nameEt.text.toString().trim().ifBlank { host },
                scheme = schemes[schemeSpinner.selectedItemPosition],
                host = host,
                port = portEt.text.toString().trim(),
                share = shareEt.text.toString().trim(),
                path = pathEt.text.toString().trim(),
                user = userEt.text.toString().trim(),
                pass = passEt.text.toString(),
                domain = domainEt.text.toString().trim(),
            )
        }

        val dialog = AlertDialog.Builder(this)
            .setTitle(if (existing == null) "Add Network Share" else "Edit ${existing.name}")
            .setView(ScrollView(this).apply { addView(container) })
            .setPositiveButton("Save", null)
            .setNeutralButton("Test", null)
            .setNegativeButton("Cancel", null)
            .create()

        dialog.setOnShowListener {
            dialog.getButton(AlertDialog.BUTTON_NEUTRAL).setOnClickListener {
                val draft = buildDraft()
                if (draft.host.isBlank()) {
                    statusTv.text = "Enter a host or IP first"
                    return@setOnClickListener
                }
                statusTv.text = "Testing connection…"
                lifecycleScope.launch {
                    val res = BendApi.testShare(draft)
                    statusTv.text = if (res.ok) "OK: ${res.message}" else "Failed: ${res.message}"
                }
            }
            dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener {
                val draft = buildDraft()
                if (draft.host.isBlank()) {
                    statusTv.text = "Host is required"
                    return@setOnClickListener
                }
                statusTv.text = "Saving…"
                lifecycleScope.launch {
                    val ok = runCatching { BendApi.addShare(draft, existing?.id) }.isSuccess
                    if (ok) {
                        loadShares()
                        dialog.dismiss()
                        toast("Saved ${draft.name}")
                        onSaved?.invoke()
                    } else {
                        statusTv.text = "Could not save share"
                    }
                }
            }
        }
        dialog.show()
    }

    // ------------------------------------------------------------ helpers

    private fun toast(msg: String) {
        Toast.makeText(this, msg, Toast.LENGTH_SHORT).show()
    }

    private fun isAudio(name: String): Boolean {
        val ext = name.substringAfterLast('.', "").lowercase(Locale.US)
        return ext in setOf("mp3", "flac", "aac", "m4a", "ogg", "opus", "wav", "wma", "alac", "ape", "dsf")
    }

    private fun isVideo(name: String): Boolean = !isAudio(name)

    private fun formatSize(bytes: Long): String {
        if (bytes <= 0) return "0 B"
        val units = arrayOf("B", "KB", "MB", "GB", "TB")
        var value = bytes.toDouble()
        var unit = 0
        while (value >= 1024.0 && unit < units.lastIndex) {
            value /= 1024.0
            unit++
        }
        return if (unit == 0) "${value.toInt()} ${units[unit]}"
        else "%.1f %s".format(Locale.US, value, units[unit])
    }

    private fun formatTime(secs: Double): String {
        val total = secs.toLong().coerceAtLeast(0L)
        val h = total / 3600
        val m = (total % 3600) / 60
        val s = total % 60
        return if (h > 0) "%d:%02d:%02d".format(Locale.US, h, m, s)
        else "%02d:%02d".format(Locale.US, m, s)
    }

    private fun parseSpeed(raw: String): Double =
        raw.removeSuffix("x").toDoubleOrNull()?.coerceIn(0.25, 4.0) ?: 1.0

    private fun formatSpeed(speed: Double): String = when {
        kotlin.math.abs(speed - 0.5) < 0.05 -> "0.5x"
        kotlin.math.abs(speed - 1.0) < 0.05 -> "1.0x"
        kotlin.math.abs(speed - 1.25) < 0.05 -> "1.25x"
        kotlin.math.abs(speed - 1.5) < 0.05 -> "1.5x"
        kotlin.math.abs(speed - 2.0) < 0.05 -> "2.0x"
        else -> "%.2gx".format(Locale.US, speed)
    }

    private fun aspectMode(raw: String): String = when (raw) {
        "Fill" -> "fill"
        "16:9" -> "16:9"
        "21:9" -> "21:9"
        else -> "fit"
    }

    private fun aspectLabel(mode: String): String = when (mode.lowercase(Locale.US)) {
        "fill" -> "Fill"
        "16:9" -> "16:9"
        "21:9" -> "21:9"
        else -> "Fit"
    }

    private fun qualityLabel(profile: String): String = when (profile) {
        QualityProfile.VeryLow.name, QualityProfile.Low.name -> "Battery"
        QualityProfile.VeryHigh.name -> "Ultra"
        else -> "Balanced"
    }

    private fun shaderLabel(upscaler: String): String = when (upscaler) {
        "ewa_lanczossharp" -> "Anime4K"
        "spline36" -> "SSimSuperRes"
        "bilinear" -> "Off"
        else -> "FSR"
    }

    private fun app.bplay.data.Settings.sortLabelSafe(): String = when (sort) {
        "size" -> "Size"
        "date" -> "Date"
        else -> "Name"
    }
}
