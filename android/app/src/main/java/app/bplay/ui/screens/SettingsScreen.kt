package app.bplay.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import android.view.SurfaceHolder
import android.view.SurfaceView
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.runtime.DisposableEffect
import androidx.activity.result.contract.ActivityResultContracts.CreateDocument
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import kotlinx.coroutines.launch
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.Audiotrack
import androidx.compose.material.icons.filled.Backup
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.FileDownload
import androidx.compose.material.icons.filled.Movie
import androidx.compose.material.icons.filled.Palette
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Subtitles
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material.icons.filled.VideoLibrary
import androidx.compose.material.icons.filled.Wifi
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Slider
import androidx.compose.material3.ScrollableTabRow
import androidx.compose.material3.Tab
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import kotlinx.coroutines.delay
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.util.Locale
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.bplay.AppViewModel
import app.bplay.BuildConfig
import app.bplay.data.BUILT_IN_SHADERS
import app.bplay.data.BackupCategory
import app.bplay.data.BackupMode
import app.bplay.data.BackupSummary
import app.bplay.data.BandwidthLimit
import app.bplay.data.DisplayNames
import app.bplay.data.CorePhase
import app.bplay.data.CoreUiState
import app.bplay.data.QualityPresets
import app.bplay.data.QualityProfile
import app.bplay.data.Settings
import app.bplay.player.HdrMapping
import app.bplay.ui.ScrollStateFastScrollbar
import app.bplay.ui.rememberMomentumFlingBehavior
import app.bplay.player.PreviewPlayer
import app.bplay.player.PreviewStats
import app.bplay.ui.theme.AccentAmber
import app.bplay.ui.theme.AccentViolet
import app.bplay.ui.theme.PrimaryTeal

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SettingsScreen(vm: AppViewModel) {
    BackHandler { vm.goBack() }
    val settings by vm.prefs.settings.collectAsStateWithLifecycle()
    val core by vm.coreState.collectAsStateWithLifecycle()
    var showLog by remember { mutableStateOf(false) }
    var logText by remember { mutableStateOf("") }
    var showDiag by remember { mutableStateOf(false) }
    var diagText by remember { mutableStateOf("") }
    var shaderUrl by remember { mutableStateOf("") }
    val initialTab by vm.settingsInitialTab.collectAsStateWithLifecycle()
    var tab by remember { mutableStateOf(initialTab.coerceIn(0, 8)) }
    LaunchedEffect(initialTab) {
        tab = initialTab.coerceIn(0, 8)
    }
    val previewExpanded = settings.previewExpanded && settings.previewEnabled
    val previewPinned = settings.previewPinned
    val setPreviewExpanded: (Boolean) -> Unit = { on ->
        vm.prefs.update { it.copy(previewExpanded = on, previewEnabled = on) }
    }
    val tabs = listOf("App", "General", "Video", "Audio", "Subtitles", "Network", "Export", "Library", "Backup")
    val shaderPicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) vm.addShaderFromUri(uri)
    }
    val context = LocalContext.current
    val overrides = QualityPresets.deviations(settings)
    val preview = remember { PreviewPlayer(context.applicationContext) }
    var previewPaused by remember { mutableStateOf(false) }
    var previewCurrent by remember { mutableStateOf(false) }
    val fromPlayer by vm.settingsFromPlayer.collectAsStateWithLifecycle()
    val playerState by vm.controller.state.collectAsStateWithLifecycle()
    val liveVideo = playerState.playing && vm.queue.value.current != null
    // When the optional global persistent bar is on, it owns the single live
    // surface on every non-player screen (Settings included). Otherwise keep
    // the Settings-only pop-out so leaving the player still previews there.
    val showMini = !settings.persistentMiniPlayer &&
        (playerState.mediaUrl.isNotBlank() || vm.queue.value.current != null)
    LaunchedEffect(fromPlayer) {
        if (fromPlayer) {
            tab = initialTab.coerceIn(0, 8)
            setPreviewExpanded(true)
            previewCurrent = true
            vm.prefs.update { it.copy(previewEnabled = true) }
            vm.consumeSettingsFromPlayer()
        }
    }
    val canUndo by vm.prefs.canUndo.collectAsStateWithLifecycle()
    val previewStats by preview.stats.collectAsStateWithLifecycle()
    LaunchedEffect(settings.previewEnabled, settings.previewExpanded) {
        preview.setEnabled(settings.previewEnabled && settings.previewExpanded)
    }
    LaunchedEffect(settings) { preview.apply(settings) }
    DisposableEffect(Unit) {
        onDispose {
            vm.controller.clearPreviewZoom()
            preview.release()
        }
    }

    Scaffold(
        containerColor = MaterialTheme.colorScheme.background,
        contentWindowInsets = WindowInsets(0, 0, 0, 0),
        topBar = {
            TopAppBar(
                windowInsets = WindowInsets(0, 0, 0, 0),
                title = { Text("Settings") },
                navigationIcon = {
                    IconButton(onClick = { if (!vm.goBack()) vm.backToHome() }) {
                        Icon(Icons.Filled.ArrowBack, contentDescription = "Navigate back")
                    }
                },
                actions = {
                    if (canUndo) {
                        TextButton(onClick = {
                            if (vm.prefs.undo() != null) {
                                vm.applyVideoSettings()
                                vm.message("Undid last change")
                            }
                        }) {
                            Text("Undo")
                        }
                    }
                    TextButton(onClick = {
                        vm.prefs.resetAdjustableToDefaults()
                        vm.applyVideoSettings()
                        vm.message("Settings reset to defaults")
                    }) {
                        Text("Reset")
                    }
                },
                colors = TopAppBarDefaults.topAppBarColors(
                    containerColor = MaterialTheme.colorScheme.background,
                ),
            )
        },
    ) { padding ->
        Column(modifier = Modifier.fillMaxSize().padding(padding)) {
            val tabIcons = listOf(
                Icons.Filled.Palette,
                Icons.Filled.Tune,
                Icons.Filled.Movie,
                Icons.Filled.Audiotrack,
                Icons.Filled.Subtitles,
                Icons.Filled.Wifi,
                Icons.Filled.FileDownload,
                Icons.Filled.VideoLibrary,
                Icons.Filled.Backup,
            )
            ScrollableTabRow(
                selectedTabIndex = tab,
                edgePadding = 8.dp,
                modifier = Modifier.testTag("settings_tabs"),
                containerColor = MaterialTheme.colorScheme.background,
                contentColor = MaterialTheme.colorScheme.primary,
            ) {
                tabs.forEachIndexed { i, name ->
                    Tab(
                        selected = tab == i,
                        onClick = { tab = i },
                        modifier = Modifier.testTag("settings_tab_$i"),
                        icon = { Icon(tabIcons[i], contentDescription = name, modifier = Modifier.size(18.dp)) },
                        text = { Text(name) },
                    )
                }
            }
            if (showMini || previewPinned) {
                Column(Modifier.padding(horizontal = 16.dp, vertical = 8.dp)) {
                    if (showMini) {
                        // Mounted at this fixed position for every tab: the
                        // SurfaceView keeps its identity, so switching tabs
                        // cannot trigger a VO teardown / playback gap.
                        LiveMiniPlayer(
                            vm = vm,
                            title = DisplayNames.humanize(playerState.title).ifBlank { "Now playing" },
                            playing = playerState.playing && !playerState.paused,
                            previewZoom = playerState.previewZoom,
                            onPreviewZoom = { vm.controller.setPreviewZoom(it) },
                            onResume = {
                                vm.controller.clearPreviewZoom()
                                vm.showPlayer()
                            },
                            onTogglePause = { vm.controller.togglePause() },
                        )
                    }
                    // The Video tab's own preview would duplicate the live
                    // surface; the mini-player above already shows it.
                    if (previewPinned && !(showMini && tab == 2)) {
                        Box(Modifier.fillMaxWidth()) {
                            TabPreview(
                                tab = tab, vm = vm, settings = settings, core = core,
                                previewStats = previewStats,
                                playerState = playerState,
                                coreStateProvider = { vm.coreState.value },
                                playerStateProvider = { vm.controller.state.value },
                                lyrics = vm.lyrics.collectAsStateWithLifecycle().value,
                                expanded = previewExpanded, onToggle = setPreviewExpanded,
                                pinned = true,
                                onTogglePin = { vm.prefs.update { it.copy(previewPinned = false) } },
                                preview = preview, paused = previewPaused,
                                onTogglePause = { previewPaused = !previewPaused; preview.setPaused(previewPaused) },
                                loopCurrent = previewCurrent,
                                onLoopCurrent = { on ->
                                    previewCurrent = on
                                    val src = vm.currentPreview()
                                    if (on && src != null) preview.load(src.url, src.start, src.end)
                                    else preview.loadBundled()
                                },
                                liveVideo = liveVideo,
                                onResumeVideo = { vm.showPlayer() },
                            )
                        }
                    }
                }
            }
            val settingsScrollState = rememberScrollState()
            val settingsFling = rememberMomentumFlingBehavior(settings.scrollMomentum)
            Box(Modifier.fillMaxSize()) {
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .verticalScroll(settingsScrollState, flingBehavior = settingsFling)
                    .imePadding()
                    .padding(start = 16.dp, end = 22.dp, top = 12.dp, bottom = 12.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                when (tab) {
                    0 -> AppTab(vm, settings, previewExpanded, setPreviewExpanded, !previewPinned)
                    1 -> GeneralTab(vm, settings, previewExpanded, setPreviewExpanded, !previewPinned)
                    2 -> VideoTab(vm, settings, overrides, previewExpanded, setPreviewExpanded,
                        !previewPinned && !showMini,
                        preview, previewStats, previewPaused,
                        { previewPaused = !previewPaused; preview.setPaused(previewPaused) },
                        previewCurrent,
                        { on ->
                            previewCurrent = on
                            val src = vm.currentPreview()
                            if (on && src != null) preview.load(src.url, src.start, src.end)
                            else preview.loadBundled()
                        },
                        liveVideo = liveVideo, onResumeVideo = { vm.showPlayer() },
                        shaderUrl, { shaderUrl = it },
                        { vm.addShaderFromUrl(shaderUrl); shaderUrl = "" },
                        { shaderPicker.launch(arrayOf("*/*")) },
                    )
                    3 -> AudioTab(vm, settings, overrides, previewExpanded, setPreviewExpanded, !previewPinned)
                    4 -> SubtitleTab(vm, settings, previewStats.subText, previewExpanded, setPreviewExpanded, !previewPinned)
                    5 -> NetworkTab(
                        vm, settings, core, previewExpanded, setPreviewExpanded,
                        { logText = "== mpv ==\n${vm.playerLogText()}\n\n== core ==\n${vm.coreLogText()}"; showLog = true },
                        { showDiag = true },
                        showInline = !previewPinned,
                    )
                    6 -> ExportTab(vm)
                    7 -> LibraryTab(vm, settings)
                    8 -> BackupTab(vm, { vm.message(it) })
                }
                Spacer(Modifier.height(30.dp))
            }
            ScrollStateFastScrollbar(state = settingsScrollState)
            }
        }
    }

    if (showLog) {
        AlertDialog(
            onDismissRequest = { showLog = false },
            title = { Text("Core log") },
            text = {
                Column(Modifier.heightIn(max = 420.dp).verticalScroll(rememberScrollState())) {
                    Text(
                        logText.takeLast(20_000),
                        fontFamily = FontFamily.Monospace,
                        style = MaterialTheme.typography.labelMedium,
                    )
                }
            },
            confirmButton = { TextButton(onClick = { showLog = false }) { Text("Close") } },
            dismissButton = {
                TextButton(onClick = {
                    logText = "== mpv ==\n${vm.playerLogText()}\n\n== core ==\n${vm.coreLogText()}"
                }) { Text("Refresh") }
            },
        )
    }

    LaunchedEffect(showDiag) {
        while (showDiag) {
            diagText = vm.diagnosticsText()
            delay(500)
        }
    }
    if (showDiag) {
        AlertDialog(
            onDismissRequest = { showDiag = false },
            title = { Text("Diagnostics (live)") },
            text = {
                Column(Modifier.heightIn(max = 420.dp).verticalScroll(rememberScrollState())) {
                    Text(
                        diagText,
                        fontFamily = FontFamily.Monospace,
                        style = MaterialTheme.typography.labelMedium,
                    )
                }
            },
            confirmButton = { TextButton(onClick = { showDiag = false }) { Text("Close") } },
            dismissButton = {
                TextButton(onClick = { diagText = vm.diagnosticsText() }) { Text("Refresh") }
            },
        )
    }
}

