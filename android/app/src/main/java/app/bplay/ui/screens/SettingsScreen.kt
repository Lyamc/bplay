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
                containerColor = MaterialTheme.colorScheme.background,
                contentColor = MaterialTheme.colorScheme.primary,
            ) {
                tabs.forEachIndexed { i, name ->
                    Tab(
                        selected = tab == i,
                        onClick = { tab = i },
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

// ---------------------------------------------------------------- shared rows

@Composable
private fun SwitchRow(
    label: String, description: String, checked: Boolean, onChange: (Boolean) -> Unit,
    overridden: Boolean = false,
) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(label, style = MaterialTheme.typography.bodyLarge)
                if (overridden) {
                    Spacer(Modifier.width(6.dp))
                    TagChip("Modified")
                }
            }
            Text(description, style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Switch(checked = checked, onCheckedChange = onChange)
    }
}

@Composable
fun SectionLabel(text: String) {
    Text(text, style = MaterialTheme.typography.labelMedium,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = Modifier.padding(top = 6.dp))
}

// ---------------------------------------------------------------- App tab

@Composable
private fun AppTab(vm: AppViewModel, s: Settings, expanded: Boolean, onExpand: (Boolean) -> Unit, showInline: Boolean = true) {
    if (showInline) {
    ExpandablePreview(
        title = "App sample",
        description = "See text size and accent colour as you change them.",
        expanded = expanded,
        onToggle = onExpand,
    ) { AppSample(s) }
    }

    SectionLabel("APPEARANCE")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            Row {
                Text("Text size", style = MaterialTheme.typography.bodyLarge, modifier = Modifier.weight(1f))
                Text("${(s.appTextScale * 100).toInt()}%", color = MaterialTheme.colorScheme.primary)
            }
            Slider(
                value = s.appTextScale,
                onValueChange = { v -> vm.prefs.update { x -> x.copy(appTextScale = v) } },
                valueRange = 0.8f..1.6f,
                steps = 8,
            )
            Text("Scales text throughout the app.", style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
            Spacer(Modifier.height(8.dp))
            Text("Accent colour", style = MaterialTheme.typography.bodyLarge)
            Spacer(Modifier.height(6.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                listOf("teal" to PrimaryTeal, "amber" to AccentAmber, "violet" to AccentViolet)
                    .forEach { (name, color) ->
                        Box(
                            modifier = Modifier.size(40.dp).clip(CircleShape).background(color)
                                .border(
                                    width = if (s.accent == name) 3.dp else 1.dp,
                                    color = if (s.accent == name) Color.White
                                    else MaterialTheme.colorScheme.outline,
                                    shape = CircleShape,
                                )
                                .clickable { vm.prefs.update { x -> x.copy(accent = name) } },
                        )
                    }
            }
        }
    }

    SectionLabel("BROWSING")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            SettingDropdown("Folder view", s.browseView, BROWSE_VIEWS, { v ->
                vm.prefs.update { x -> x.copy(browseView = v) }
            })
            Text(
                "Auto uses cards for folders full of videos or music, and the compact list for everything else.",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Spacer(Modifier.height(10.dp))
            SettingDropdown("Long file names", s.browseNameMode, BROWSE_NAME_MODES, { v ->
                vm.prefs.update { x -> x.copy(browseNameMode = v) }
            })
            Text(
                "How a name that does not fit is shown in the browser.",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Spacer(Modifier.height(10.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text("Scroll momentum & multi-fling", style = MaterialTheme.typography.bodyLarge)
                    Text(
                        "Keep coasting after a flick; flick repeatedly in the same direction to boost speed.",
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                Switch(
                    checked = s.scrollMomentum,
                    onCheckedChange = { on -> vm.prefs.update { x -> x.copy(scrollMomentum = on) } },
                )
            }
        }
    }

    SectionLabel("NOW PLAYING")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            SettingDropdown("Home card style", s.nowPlayingMode, NOW_PLAYING_MODES, { v ->
                vm.prefs.update { x -> x.copy(nowPlayingMode = v) }
            })
            Text(
                "Choose what the Now Playing card on the home screen shows.",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Spacer(Modifier.height(10.dp))
            Row {
                Text("Thumbnail refresh", modifier = Modifier.weight(1f),
                    style = MaterialTheme.typography.bodyMedium)
                Text("${s.thumbnailRefreshMinutes} min", color = MaterialTheme.colorScheme.primary)
            }
            Slider(
                value = s.thumbnailRefreshMinutes.toFloat(),
                onValueChange = { v -> vm.prefs.update { x -> x.copy(thumbnailRefreshMinutes = v.toInt()) } },
                valueRange = 5f..15f,
                steps = 10,
            )
            Text(
                "How often the thumbnail refreshes during playback. A frame is always captured when you pause.",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }

    SectionLabel("PLAYBACK BEHAVIOUR")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            SwitchRow("Play in background",
                "Keep audio playing when you leave the app.",
                s.playInBackground,
                { v -> vm.prefs.update { x -> x.copy(playInBackground = v) } })
            Spacer(Modifier.height(6.dp))
            SwitchRow("Pause when backgrounded",
                "Pause playback instead of continuing in the background.",
                s.pauseOnBackground,
                { v -> vm.prefs.update { x -> x.copy(pauseOnBackground = v) } })
            Spacer(Modifier.height(6.dp))
            SwitchRow("Picture-in-picture when backgrounded",
                "Show a floating video window when you leave the app.",
                s.pipOnBackground,
                { v -> vm.prefs.update { x -> x.copy(pipOnBackground = v) } })
            Spacer(Modifier.height(6.dp))
            SwitchRow("Auto picture-in-picture",
                "Also enter PiP automatically during playback.",
                s.autoPip,
                { v -> vm.prefs.update { x -> x.copy(autoPip = v) } })
            Spacer(Modifier.height(6.dp))
            SwitchRow("Persistent mini player",
                "Keep a now-playing bar when you leave the player. Close stops and clears it; hide keeps it running.",
                s.persistentMiniPlayer,
                { v -> vm.prefs.update { x -> x.copy(persistentMiniPlayer = v) } })
            if (s.persistentMiniPlayer) {
                Spacer(Modifier.height(6.dp))
                SettingDropdown("Mini player position", s.miniPlayerDock, MINI_DOCK_MODES, { v ->
                    vm.prefs.update { x -> x.copy(miniPlayerDock = v) }
                })
            }
            Spacer(Modifier.height(6.dp))
            SettingDropdown("Resume on open", s.resumeMode, RESUME_MODES, { v ->
                vm.prefs.update { x -> x.copy(resumeMode = v) }
            })
            Spacer(Modifier.height(6.dp))
            SwitchRow("Resume preroll",
                "Start a little before the saved position for context.",
                s.resumePrerollEnabled,
                { v -> vm.prefs.update { x -> x.copy(resumePrerollEnabled = v) } })
            if (s.resumePrerollEnabled) {
                Row {
                    Text("Preroll time", modifier = Modifier.weight(1f))
                    Text(String.format(Locale.US, "%.1fs", s.resumePrerollSecs))
                }
                Slider(value = s.resumePrerollSecs,
                    onValueChange = { v -> vm.prefs.update { x -> x.copy(resumePrerollSecs = v) } },
                    valueRange = 0f..10f, steps = 19)
            }
            Spacer(Modifier.height(6.dp))
            LoopModesRow(s, vm)
            Spacer(Modifier.height(8.dp))
            SettingDropdown("On app start", s.startupScreen, STARTUP_SCREENS, { v ->
                vm.prefs.update { x -> x.copy(startupScreen = v) }
            })
            Spacer(Modifier.height(8.dp))
            SwitchRow("Keep history (recently played)",
                "Show recently played items on Home and remember playback positions.",
                s.historyEnabled,
                { v -> vm.setHistoryEnabled(v) })
            if (s.historyEnabled) {
                Spacer(Modifier.height(6.dp))
                Row {
                    Text("Auto-clear after", modifier = Modifier.weight(1f))
                    Text(if (s.historyRetentionHours == 0) "Never" else "${s.historyRetentionHours}h")
                }
                Slider(value = s.historyRetentionHours.toFloat(),
                    onValueChange = { v -> vm.prefs.update { x -> x.copy(historyRetentionHours = v.toInt()) } },
                    valueRange = 0f..720f, steps = 24)
                Text("0 = never clear. Older items are removed when the app opens.",
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                Spacer(Modifier.height(6.dp))
                TextButton(onClick = { vm.clearHistory() }) { Text("Clear history now") }
            }
        }
    }
    SectionLabel("WHEN VIDEO ENDS")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            SettingDropdown("End action", s.endAction, END_ACTIONS, { v ->
                vm.prefs.update { x -> x.copy(endAction = v) }
            })
            if (s.endAction == "return") {
                Spacer(Modifier.height(8.dp))
                Row {
                    Text("Wait before returning", modifier = Modifier.weight(1f))
                    Text(String.format(Locale.US, "%.1fs", s.endReturnDelaySecs))
                }
                Slider(
                    value = s.endReturnDelaySecs,
                    onValueChange = { v -> vm.prefs.update { x -> x.copy(endReturnDelaySecs = v) } },
                    valueRange = 0f..10f,
                    steps = 20,
                )
            }
            Text(
                "These apply to all videos. The player's Loop file / Loop playlist toggles still work at runtime.",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
    Text(
        "These control app behaviour. Per-file toggles in the player still take precedence.",
        style = MaterialTheme.typography.labelMedium,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
    )

    SectionLabel("A/V SYNCHRONIZATION")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            Text(
                "Default delays applied to every file. Positive delays shift that track later. You can override these per file, folder or session in the player.",
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Spacer(Modifier.height(8.dp))
            DelaySlider("Video delay", s.videoDelay, { v ->
                vm.prefs.update("videoDelay") { x -> x.copy(videoDelay = v) }; vm.applyVideoSettings()
            })
            DelaySlider("Audio delay", s.audioDelay, { v ->
                vm.prefs.update("audioDelay") { x -> x.copy(audioDelay = v) }; vm.applyVideoSettings()
            })
            DelaySlider("Subtitle delay", s.subDelay, { v ->
                vm.prefs.update("subDelay") { x -> x.copy(subDelay = v) }; vm.applyVideoSettings()
            })
        }
    }
}

@Composable
private fun DelaySlider(label: String, value: Float, onChange: (Float) -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(label, style = MaterialTheme.typography.bodyLarge, modifier = Modifier.weight(1f))
        if (kotlin.math.abs(value) > 0.005f) {
            TextButton(onClick = { onChange(0f) }) { Text("0s") }
        }
        Text(String.format(java.util.Locale.US, "%+.2fs", value), color = MaterialTheme.colorScheme.primary)
    }
    Slider(
        value = value.coerceIn(-5f, 5f),
        onValueChange = { raw ->
            val snapped = if (kotlin.math.abs(raw) < 0.025f) 0f else (kotlin.math.round(raw * 20f) / 20f)
            onChange(snapped)
        },
        valueRange = -5f..5f,
        steps = 199,
    )
}

// ---------------------------------------------------------------- General tab

@Composable
private fun GeneralTab(vm: AppViewModel, s: Settings, expanded: Boolean, onExpand: (Boolean) -> Unit, showInline: Boolean = true) {
    if (showInline) {
    ExpandablePreview(
        title = "General sample",
        description = "Watch seek steps animate along a timeline.",
        expanded = expanded,
        onToggle = onExpand,
    ) { GeneralSample(s) }
    }

    SectionLabel("GENERAL")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            Row {
                Text("Seek step", style = MaterialTheme.typography.bodyLarge, modifier = Modifier.weight(1f))
                Text("${s.seekStep}s", color = MaterialTheme.colorScheme.primary)
            }
            Slider(
                value = s.seekStep.toFloat(),
                onValueChange = { v -> vm.prefs.update { x -> x.copy(seekStep = v.toInt()) } },
                valueRange = 5f..60f,
                steps = 10,
            )
            Text("Double-tap left/right in the player.",
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
            Spacer(Modifier.height(8.dp))
            SettingDropdown("Seek mode", s.seekMode, SEEK_MODES, { v ->
                vm.prefs.update { x -> x.copy(seekMode = v) }
            })
            Spacer(Modifier.height(6.dp))
            SwitchRow("Next skips chapters",
                "The Next button jumps to the next chapter instead of the next file.",
                s.nextSkipChapters,
                { v -> vm.prefs.update { x -> x.copy(nextSkipChapters = v) } })
            Spacer(Modifier.height(6.dp))
            SwitchRow("Skip intro",
                "Skip chapters named \"intro\" or \"opening\" when playback starts.",
                s.skipIntro,
                { v -> vm.prefs.update { x -> x.copy(skipIntro = v) } })
        }
    }

    SectionLabel("CONTROLS & TIME-SCALE SHUTTLE")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            SwitchRow(
                "Gesture-based player controls",
                "Swipe to seek, adjust brightness (left) and volume (right), and switch the SDF player HUD to a clean minimal layout.",
                s.gesturePlayerControls,
                { v -> vm.prefs.update { x -> x.copy(gesturePlayerControls = v) } },
            )
            Spacer(Modifier.height(6.dp))
            SwitchRow(
                "Show player status chips (HDR / 3D / HW)",
                "Show quick-toggle pills for SDR/HDR tone mapping, 3D layout, aspect ratio, and HW/SW decoder in the player.",
                s.showPlayerChips,
                { v -> vm.prefs.update { x -> x.copy(showPlayerChips = v) } },
            )
            Spacer(Modifier.height(6.dp))
            SwitchRow(
                "Press-and-hold Play for time-scale",
                "Hold the Play/Pause button and slide left for slow-motion/reverse or right for fast-forward.",
                s.playHoldTimeScale,
                { v -> vm.prefs.update { x -> x.copy(playHoldTimeScale = v) } },
            )
            Spacer(Modifier.height(6.dp))
            SwitchRow(
                "Allow reverse playback (slide left)",
                "Sliding further left past 0.25x plays media backwards (-0.5x to -2x).",
                s.timeScaleAllowReverse,
                { v -> vm.prefs.update { x -> x.copy(timeScaleAllowReverse = v) } },
            )
            Spacer(Modifier.height(6.dp))
            SwitchRow(
                "Keep time-scale speed on release",
                "Stay at the selected speed after lifting your finger instead of returning to normal playback.",
                s.timeScaleSticky,
                { v -> vm.prefs.update { x -> x.copy(timeScaleSticky = v) } },
            )
            Spacer(Modifier.height(8.dp))
            SettingDropdown(
                "Max forward speed",
                "${s.timeScaleMaxSpeed.toInt()}x",
                listOf(
                    OptionInfo("2x", "Up to 2.0x fast-forward when sliding right."),
                    OptionInfo("3x", "Up to 3.0x fast-forward when sliding right."),
                    OptionInfo("4x", "Up to 4.0x fast-forward when sliding right."),
                    OptionInfo("8x", "Up to 8.0x fast-forward when sliding right."),
                ),
                { v ->
                    val spd = v.removeSuffix("x").toFloatOrNull() ?: 4.0f
                    vm.prefs.update { x -> x.copy(timeScaleMaxSpeed = spd) }
                },
            )
            Spacer(Modifier.height(10.dp))
            Row {
                Text("Slide sensitivity", style = MaterialTheme.typography.bodyLarge, modifier = Modifier.weight(1f))
                Text(String.format(java.util.Locale.US, "%.1fx", s.timeScaleSensitivity), color = MaterialTheme.colorScheme.primary)
            }
            Slider(
                value = s.timeScaleSensitivity,
                onValueChange = { v ->
                    val snapped = kotlin.math.round(v * 10f) / 10f
                    vm.prefs.update { x -> x.copy(timeScaleSensitivity = snapped.coerceIn(0.5f, 2.0f)) }
                },
                valueRange = 0.5f..2.0f,
                steps = 14,
            )
        }
    }
}

// ---------------------------------------------------------------- Video tab

@Composable
private fun VideoTab(
    vm: AppViewModel, s: Settings, overrides: Set<String>,
    expanded: Boolean, onExpand: (Boolean) -> Unit, showInline: Boolean = true,
    preview: PreviewPlayer, stats: PreviewStats,
    previewPaused: Boolean, onTogglePause: () -> Unit,
    previewCurrent: Boolean, onPreviewCurrent: (Boolean) -> Unit,
    liveVideo: Boolean = false, onResumeVideo: () -> Unit = {},
    shaderUrl: String, onShaderUrl: (String) -> Unit,
    onAddFromUrl: () -> Unit, onAddFromFile: () -> Unit,
) {
    var showMoreShaders by remember { mutableStateOf(false) }
    var showSaveAs by remember { mutableStateOf(false) }
    var saveAsName by remember { mutableStateOf("") }
    if (showInline) {
    ExpandablePreview(
        title = "Live video preview",
        description = "Render a sample clip with these settings.",
        expanded = expanded,
        onToggle = onExpand,
    ) {
        VideoPreviewBody(
            vm = vm, preview = preview, stats = stats,
            live = liveVideo, onResume = onResumeVideo,
            paused = previewPaused, onTogglePause = onTogglePause,
            loopCurrent = previewCurrent, onLoopCurrent = onPreviewCurrent,
        )
    }
    }

    SectionLabel("QUALITY PROFILE")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            val abCompare by vm.abCompare.collectAsStateWithLifecycle()
            val profiles = vm.profiles()
            profiles.forEach { profile ->
                val selected = s.profile == profile.id
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier.fillMaxWidth().clickable {
                        vm.applyProfile(profile.id); vm.consumeSettingsFromPlayer()
                    }.padding(vertical = 7.dp),
                ) {
                    RadioButton(selected = selected, onClick = {
                        vm.applyProfile(profile.id); vm.consumeSettingsFromPlayer()
                    })
                    Spacer(Modifier.width(8.dp))
                    Column(Modifier.weight(1f)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(profile.name, style = MaterialTheme.typography.bodyLarge)
                            if (profile.isUser) {
                                Spacer(Modifier.width(6.dp)); TagChip("custom")
                            }
                        }
                        Text(
                            if (profile.isUser) "Your saved profile"
                            else (QualityProfile.entries.firstOrNull { it.name == profile.id }?.description
                                ?: "Preset"),
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
            }
            Spacer(Modifier.height(4.dp))
            Text(
                "Profiles replace quality settings only. Personal settings stay as you set them.",
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Spacer(Modifier.height(8.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                TextButton(onClick = {
                    vm.toggleAbCompare()
                }) {
                    Text(if (abCompare) "A/B: defaults" else "A/B: compare")
                }
                val activeIsUser = profiles.firstOrNull { it.id == s.profile }?.isUser == true
                if (activeIsUser) {
                    TextButton(onClick = { vm.saveProfile() }) { Text("Save") }
                }
                TextButton(onClick = { showSaveAs = true }) { Text("Save As") }
            }
            if (overrides.isNotEmpty()) {
                Spacer(Modifier.height(8.dp))
                HorizontalDivider(color = MaterialTheme.colorScheme.outline)
                Spacer(Modifier.height(8.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text(
                            "${overrides.size} setting${if (overrides.size == 1) "" else "s"} overridden",
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.primary,
                        )
                        Text(
                            overrides.sorted().joinToString(", "),
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    TextButton(onClick = { vm.applyProfile(s.profile) }) { Text("Reset") }
                }
            }
        }
    }

    if (showSaveAs) {
        AlertDialog(
            onDismissRequest = { showSaveAs = false },
            title = { Text("Save as profile") },
            text = {
                OutlinedTextField(
                    value = saveAsName,
                    onValueChange = { saveAsName = it },
                    label = { Text("Profile name") },
                    singleLine = true,
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    vm.saveProfileAs(saveAsName)
                    saveAsName = ""
                    showSaveAs = false
                }) { Text("Save") }
            },
            dismissButton = { TextButton(onClick = { showSaveAs = false }) { Text("Cancel") } },
        )
    }

    SectionLabel("SCALERS & FILTERS")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            SettingDropdown("Hardware decoding", s.hwdec, HWDECS, { v ->
                vm.prefs.update { x -> x.copy(hwdec = v) }
                vm.applyVideoSettings()
            }, "hwdec" in overrides)
            Text("On by default. Applies immediately and reopens the decoder.",
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
            Spacer(Modifier.height(8.dp))
            SettingDropdown("Player toggles", s.chipPersist, CHIP_PERSIST, { v ->
                vm.setChipPersist(v)
            })
            Text(
                "HW, HDR, 3D, and aspect chips. A chip is coloured only when it differs from this default. Per file remembers each video. This session resets when you leave the player. Permanent saves the choice as the new default and leaves the chip plain.",
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Spacer(Modifier.height(8.dp))
            SettingDropdown("Upscaler", s.upscaler, UPSCALERS, { v ->
                vm.prefs.update { x -> x.copy(upscaler = v) }; vm.applyVideoSettings()
            }, "upscaler" in overrides)
            SettingDropdown("Chroma upscaler", s.chromaUpscaler, UPSCALERS, { v ->
                vm.prefs.update { x -> x.copy(chromaUpscaler = v) }; vm.applyVideoSettings()
            }, "chromaUpscaler" in overrides)
            SettingDropdown("Downscaler", s.downscaler, DOWNSCALERS, { v ->
                vm.prefs.update { x -> x.copy(downscaler = v) }; vm.applyVideoSettings()
            }, "downscaler" in overrides)
            SettingDropdown("Dithering", s.dither, DITHERS, { v ->
                vm.prefs.update { x -> x.copy(dither = v) }; vm.applyVideoSettings()
            }, "dither" in overrides)
            Spacer(Modifier.height(4.dp))
            SwitchRow("Debanding", "Smooths colour banding in gradients.", s.deband,
                { v -> vm.prefs.update { x -> x.copy(deband = v) }; vm.applyVideoSettings() },
                "deband" in overrides)
            Text("Scalers take effect on the next frame; heavier filters use more GPU.",
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }

    SectionLabel("HDR & COLOUR")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            Text(
                HdrMapping.screenSummary(LocalContext.current),
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Spacer(Modifier.height(8.dp))
            SwitchRow(
                "Tone map HDR to SDR",
                "Compress HDR video when this screen is SDR. Off clips highlights instead.",
                s.toneMapHdr,
                { v ->
                    vm.prefs.update { it.copy(toneMapHdr = v) }
                    vm.applyVideoSettings()
                },
            )
            Spacer(Modifier.height(6.dp))
            SwitchRow(
                "Inverse tone map SDR to HDR",
                "Expand SDR video when this screen is HDR. Off leaves SDR video in SDR.",
                s.inverseToneMap,
                { v ->
                    vm.prefs.update { it.copy(inverseToneMap = v) }
                    vm.applyVideoSettings()
                },
            )
            Spacer(Modifier.height(8.dp))
            SettingDropdown("Tone mapping", s.toneMapping, TONE_MAPPINGS, { v ->
                vm.prefs.update { it.copy(toneMapping = v) }
                vm.applyVideoSettings()
            })
            Spacer(Modifier.height(6.dp))
            Row {
                Text("Tone mapping exposure", modifier = Modifier.weight(1f),
                    style = MaterialTheme.typography.bodyMedium)
                Text(String.format(Locale.US, "%+.2f", s.toneMappingExposure))
            }
            Slider(
                value = s.toneMappingExposure,
                onValueChange = { v ->
                    vm.prefs.update { it.copy(toneMappingExposure = v) }
                    vm.applyVideoSettings()
                },
                valueRange = -1f..1f,
                steps = 20,
            )
            Text("Higher values brighten HDR highlights; 0 keeps mpv's default.",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
            Spacer(Modifier.height(8.dp))
            SettingDropdown("HDR peak detection", s.hdrPeakDetect, HDR_PEAK_DETECT, { v ->
                vm.prefs.update { it.copy(hdrPeakDetect = v) }
                vm.applyVideoSettings()
            })
            Spacer(Modifier.height(8.dp))
            SettingDropdown("Gamut mapping", s.gamutMapping, GAMUT_MAPPINGS, { v ->
                vm.prefs.update { it.copy(gamutMapping = v) }
                vm.applyVideoSettings()
            })
            Spacer(Modifier.height(8.dp))
            SettingDropdown("Video output levels", s.videoOutputLevels, OUTPUT_LEVELS, { v ->
                vm.prefs.update { it.copy(videoOutputLevels = v) }
                vm.applyVideoSettings()
            })
            Spacer(Modifier.height(6.dp))
            Text(
                "Tone mapping is the curve used when HDR is compressed onto an SDR screen. " +
                    "mpv applies these on the next frame; use the preview above to compare.",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }

    SectionLabel("3D")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            SwitchRow(
                "Play 3D as 2D",
                "Show one eye of a 3D video. Off keeps the source layout, or the output chosen below.",
                s.stereoPlayAs2d,
                { v ->
                    vm.prefs.update { it.copy(stereoPlayAs2d = v) }
                    vm.applyVideoSettings()
                },
            )
            Spacer(Modifier.height(8.dp))
            SettingDropdown("Layout", s.stereoLayout, STEREO_LAYOUTS, { v ->
                vm.prefs.update { it.copy(stereoLayout = v) }
                vm.applyVideoSettings()
            })
            Text(
                "Auto detects side-by-side, top-and-bottom, alternate-frame, and anaglyph from the file. A fixed layout is used for every video.",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Spacer(Modifier.height(8.dp))
            SettingDropdown("Output", s.stereoOutput, STEREO_OUTPUTS, { v ->
                vm.prefs.update { it.copy(stereoOutput = v) }
                vm.applyVideoSettings()
            })
            SettingDropdown("2D eye", s.stereoMonoEye, STEREO_EYES, { v ->
                vm.prefs.update { it.copy(stereoMonoEye = v) }
                vm.applyVideoSettings()
            })
            Spacer(Modifier.height(8.dp))
            SettingDropdown("Side-by-side width", s.stereoSbsWidth, STEREO_PACKING, { v ->
                vm.prefs.update { it.copy(stereoSbsWidth = v) }
                vm.applyVideoSettings()
            })
            SwitchRow(
                "Swap side-by-side eyes",
                "Treat the right half as the left eye.",
                s.stereoSbsSwap,
                { v ->
                    vm.prefs.update { it.copy(stereoSbsSwap = v) }
                    vm.applyVideoSettings()
                },
            )
            Spacer(Modifier.height(8.dp))
            SettingDropdown("Top-and-bottom height", s.stereoTabHeight, STEREO_PACKING, { v ->
                vm.prefs.update { it.copy(stereoTabHeight = v) }
                vm.applyVideoSettings()
            })
            SwitchRow(
                "Swap top-and-bottom eyes",
                "Treat the bottom half as the top eye.",
                s.stereoTabSwap,
                { v ->
                    vm.prefs.update { it.copy(stereoTabSwap = v) }
                    vm.applyVideoSettings()
                },
            )
            Spacer(Modifier.height(8.dp))
            SwitchRow(
                "Swap alternate frames",
                "Start alternate-frame playback on the other eye.",
                s.stereoAfrSwap,
                { v ->
                    vm.prefs.update { it.copy(stereoAfrSwap = v) }
                    vm.applyVideoSettings()
                },
            )
            Spacer(Modifier.height(8.dp))
            SettingDropdown("Anaglyph colours", s.stereoAnaglyph, STEREO_ANAGLYPH, { v ->
                vm.prefs.update { it.copy(stereoAnaglyph = v) }
                vm.applyVideoSettings()
            })
            Spacer(Modifier.height(6.dp))
            Text(
                "Conversions are best-effort. Side-by-side, top-and-bottom, alternate-frame, and anaglyph can look wrong. " +
                    "Alternate-frame video only has one eye in each frame, so a 2D view flickers and other layouts repeat that frame.",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }

    SectionLabel("INTERPOLATION")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            SwitchRow("Frame interpolation",
                "Blends frames for smoother motion. Needs GPU headroom.",
                s.interpolation,
                { on ->
                    vm.prefs.update { x -> x.copy(
                        interpolation = on,
                        videoSync = if (on && x.videoSync == "audio") "display-resample" else x.videoSync,
                    ) }
                    vm.applyVideoSettings()
                }, "interpolation" in overrides)
            Spacer(Modifier.height(6.dp))
            SettingDropdown("Temporal scaler (tscale)", s.tscale, TSCALES, { v ->
                vm.prefs.update { x -> x.copy(tscale = v) }; vm.applyVideoSettings()
            }, "tscale" in overrides)
            SettingDropdown("Video sync", s.videoSync, VIDEO_SYNCS, { v ->
                vm.prefs.update { x -> x.copy(videoSync = v) }; vm.applyVideoSettings()
            }, "videoSync" in overrides)
            Text("Use display-resample for the smoothest interpolation.",
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }

    SectionLabel("SHADERS")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            Text("Shader chain", style = MaterialTheme.typography.bodyLarge)
            Text("Enabled shaders run top to bottom. Changes apply immediately.",
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
            Text("Scroll up to compare in the live preview.",
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
            Spacer(Modifier.height(6.dp))
            s.shaders.forEach { shader ->
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(shader.name, style = MaterialTheme.typography.bodyMedium)
                            if (shader.builtIn) {
                                Spacer(Modifier.width(6.dp)); TagChip("upscaler")
                            }
                        }
                        Text(if (shader.builtIn) "AMD FidelityFX; sharpens while upscaling." else shader.source,
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    Switch(checked = shader.enabled, onCheckedChange = { vm.setShaderEnabled(shader, it) })
                    IconButton(onClick = { vm.removeShader(shader) }) {
                        Icon(Icons.Filled.Delete, contentDescription = "Remove shader")
                    }
                }
            }
            if (s.shaders.isEmpty()) {
                Text("No shaders added.", style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            Spacer(Modifier.height(8.dp))
            OutlinedButton(
                onClick = { showMoreShaders = !showMoreShaders },
                modifier = Modifier.fillMaxWidth(),
            ) {
                Text(if (showMoreShaders) "Less" else "More shaders")
            }
            if (showMoreShaders) {
                Spacer(Modifier.height(8.dp))
                val builtInInstalled = s.shaders.filter { it.builtIn }
                val userShaders = s.shaders.filter { !it.builtIn }
                Text("BUILT-IN", style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                Text("Use one luma upscaler at a time, then add sharpeners or chroma shaders after it.",
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                Spacer(Modifier.height(4.dp))
                BUILT_IN_SHADERS.forEach { preset ->
                    val installed = builtInInstalled.any { it.id == preset.id }
                    Row(verticalAlignment = Alignment.Top,
                        modifier = Modifier.fillMaxWidth().padding(vertical = 5.dp)) {
                        Column(Modifier.weight(1f)) {
                            Text(preset.name, style = MaterialTheme.typography.bodyMedium)
                            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                preset.tags.forEach { TagChip(it) }
                            }
                            Spacer(Modifier.height(2.dp))
                            Text(preset.description, style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                        Spacer(Modifier.width(8.dp))
                        TextButton(onClick = { vm.addBuiltInShader(preset) }, enabled = !installed) {
                            Text(if (installed) "Added" else "Add")
                        }
                    }
                }
                Spacer(Modifier.height(8.dp))
                Text("USER-ADDED", style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                if (userShaders.isEmpty()) {
                    Text("No imported shaders yet.", style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                } else {
                    userShaders.forEach { shader ->
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(shader.name, style = MaterialTheme.typography.bodyMedium,
                                modifier = Modifier.weight(1f))
                            IconButton(onClick = { vm.removeShader(shader) }) {
                                Icon(Icons.Filled.Delete, contentDescription = "Remove shader")
                            }
                        }
                    }
                }
                Spacer(Modifier.height(8.dp))
                OutlinedTextField(
                    value = shaderUrl, onValueChange = onShaderUrl,
                    label = { Text("Shader URL (.glsl or .hook)") },
                    singleLine = true, modifier = Modifier.fillMaxWidth(),
                )
                Spacer(Modifier.height(6.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedButton(onClick = onAddFromUrl, enabled = shaderUrl.isNotBlank(),
                        modifier = Modifier.weight(1f)) { Text("Add from URL") }
                    OutlinedButton(onClick = onAddFromFile, modifier = Modifier.weight(1f)) {
                        Text("Add from file")
                    }
                }
                Spacer(Modifier.height(4.dp))
                Text("Files are copied into the app; URLs are downloaded once.",
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

// ---------------------------------------------------------------- Audio tab

@Composable
private fun AudioTab(vm: AppViewModel, s: Settings, overrides: Set<String>,
                     expanded: Boolean, onExpand: (Boolean) -> Unit, showInline: Boolean = true) {
    var shaderImportName by remember { mutableStateOf("") }
    val context = LocalContext.current
    val vizPicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) {
            val text = try {
                context.contentResolver.openInputStream(uri)?.bufferedReader()?.readText()
            } catch (_: Exception) { null }
            if (text != null) {
                vm.addVisualizerShader(shaderImportName.ifBlank { "Imported shader" }, text)
                shaderImportName = ""
            }
        }
    }
    if (showInline) {
    ExpandablePreview(
        title = "Audio sample",
        description = "An animated level meter for the audio output.",
        expanded = expanded,
        onToggle = onExpand,
    ) { AudioSample() }
    }

    SectionLabel("AUDIO")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            Text(
                "Audio output uses Android AudioTrack with OpenSLES as fallback. " +
                    "Track selection and volume are available in the player controls.",
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Spacer(Modifier.height(8.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("Cache size", style = MaterialTheme.typography.bodyLarge,
                    modifier = Modifier.weight(1f))
                if ("cacheMb" in overrides) TagChip("Modified")
            }
            Text("Larger buffers smooth out network hiccups at the cost of memory.",
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
            Row {
                Text("${s.cacheMb} MB", color = MaterialTheme.colorScheme.primary)
            }
            Slider(
                value = s.cacheMb.toFloat().coerceIn(16f, 512f),
                onValueChange = { v ->
                    vm.prefs.update { x -> x.copy(cacheMb = v.toInt()) }
                    vm.applyVideoSettings()
                },
                valueRange = 16f..512f,
                steps = 15,
            )
        }
    }

    SectionLabel("VOLUME & TRACKS")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            Row {
                Text("Max volume", style = MaterialTheme.typography.bodyLarge, modifier = Modifier.weight(1f))
                Text("${s.volumeMax.toInt()}%", color = MaterialTheme.colorScheme.primary)
            }
            Slider(value = s.volumeMax,
                onValueChange = { v -> vm.prefs.update { x -> x.copy(volumeMax = v) } },
                valueRange = 100f..200f, steps = 10)
            Text("Boost above 100% can distort. Applies to the next playback session.",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
            Spacer(Modifier.height(8.dp))
            SettingDropdown("Audio track", s.audioTrackPolicy, AUDIO_TRACK_POLICIES, { v ->
                vm.prefs.update { x -> x.copy(audioTrackPolicy = v) }
            })
            if (s.audioTrackPolicy == "best-lang") {
                OutlinedTextField(value = s.audioLang,
                    onValueChange = { v -> vm.prefs.update { x -> x.copy(audioLang = v) } },
                    label = { Text("Preferred language (ISO code)") },
                    singleLine = true, modifier = Modifier.fillMaxWidth())
            }
            Spacer(Modifier.height(6.dp))
            SwitchRow("Start videos muted", "Begin playback with audio muted.",
                s.startMuted, { v -> vm.prefs.update { x -> x.copy(startMuted = v) } })
            Spacer(Modifier.height(6.dp))
            SwitchRow("Auto lip-sync", "Correct audio pitch when adjusting playback speed.",
                s.audioLipsync, { v -> vm.prefs.update { x -> x.copy(audioLipsync = v) } })
            Spacer(Modifier.height(8.dp))
            Row {
                Text("Default speed", modifier = Modifier.weight(1f))
                Text(String.format(Locale.US, "%.2fx", s.defaultSpeed))
            }
            Slider(value = s.defaultSpeed,
                onValueChange = { v -> vm.prefs.update { x -> x.copy(defaultSpeed = v) } },
                valueRange = 0.25f..4f, steps = 100)
            Row {
                Text("Default pitch (semitones)", modifier = Modifier.weight(1f))
                Text("${s.defaultPitchSemitones}")
            }
            Slider(value = s.defaultPitchSemitones.toFloat(),
                onValueChange = { v -> vm.prefs.update { x -> x.copy(defaultPitchSemitones = v.toInt()) } },
                valueRange = -12f..12f, steps = 24)
        }
    }

    SectionLabel("AUDIO EFFECTS")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            SettingDropdown("Dynamics", s.audioCompression, AUDIO_COMPRESSION, { v ->
                vm.prefs.update { x -> x.copy(audioCompression = v) }
            })
            SettingDropdown("Channels", s.stereoMode, AUDIO_CHANNELS, { v ->
                vm.prefs.update { x -> x.copy(stereoMode = v) }
            })
            Spacer(Modifier.height(6.dp))
            SwitchRow("Binaural (headphones)", "Bauer stereo-to-binaural processing.",
                s.binaural, { v -> vm.prefs.update { x -> x.copy(binaural = v) } })
            Spacer(Modifier.height(6.dp))
            Row {
                Text("Stereo widening", style = MaterialTheme.typography.bodyLarge, modifier = Modifier.weight(1f))
                Text("${(s.stereoWiden * 100).toInt()}%", color = MaterialTheme.colorScheme.primary)
            }
            Slider(value = s.stereoWiden,
                onValueChange = { v -> vm.prefs.update { x -> x.copy(stereoWiden = v) } },
                valueRange = 0f..1f, steps = 10)
            Spacer(Modifier.height(8.dp))
            SwitchRow("Equalizer", "Apply a simple 3-band EQ (bass / mid / treble).",
                s.eqEnabled, { v -> vm.prefs.update { x -> x.copy(eqEnabled = v) } })
            if (s.eqEnabled) {
                Spacer(Modifier.height(6.dp))
                Text("Bass", style = MaterialTheme.typography.labelMedium)
                Slider(value = s.eqBass,
                    onValueChange = { v -> vm.prefs.update { x -> x.copy(eqBass = v) } },
                    valueRange = -12f..12f, steps = 12)
                Text("Mid", style = MaterialTheme.typography.labelMedium)
                Slider(value = s.eqMid,
                    onValueChange = { v -> vm.prefs.update { x -> x.copy(eqMid = v) } },
                    valueRange = -12f..12f, steps = 12)
                Text("Treble", style = MaterialTheme.typography.labelMedium)
                Slider(value = s.eqTreble,
                    onValueChange = { v -> vm.prefs.update { x -> x.copy(eqTreble = v) } },
                    valueRange = -12f..12f, steps = 12)
            }
            Spacer(Modifier.height(4.dp))
            Text("Effects take effect on the next frame; the player is updated immediately.",
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }

    SectionLabel("MUSIC DISPLAY")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            Text("Shown when playing music in the player and in this preview.",
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
            Spacer(Modifier.height(8.dp))
            SwitchRow("Show cover art", "Display the track's cover art.",
                s.musicShowCover, { v -> vm.prefs.update { x -> x.copy(musicShowCover = v) } })
            Spacer(Modifier.height(6.dp))
            SwitchRow("Show lyrics", "Display a sibling .lrc file's current line.",
                s.musicShowLyrics, { v -> vm.prefs.update { x -> x.copy(musicShowLyrics = v) } })
            Spacer(Modifier.height(8.dp))
            SettingDropdown("Visualizer", s.musicVisualizer, MUSIC_VISUALIZERS, { v ->
                vm.prefs.update { x -> x.copy(musicVisualizer = v) }
            })
            if (s.musicVisualizer == "shader") {
                Spacer(Modifier.height(6.dp))
                Text("Visualizer shaders", style = MaterialTheme.typography.bodyMedium)
                s.visualizerShaders.forEach { sh ->
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        RadioButton(selected = sh.id == s.musicShaderId,
                            onClick = { vm.prefs.update { x -> x.copy(musicShaderId = sh.id) } })
                        Text(sh.name, style = MaterialTheme.typography.bodyMedium,
                            modifier = Modifier.weight(1f))
                        IconButton(onClick = { vm.removeVisualizerShader(sh) }) {
                            Icon(Icons.Filled.Delete, contentDescription = "Remove shader")
                        }
                    }
                }
                Spacer(Modifier.height(6.dp))
                OutlinedTextField(value = shaderImportName, onValueChange = { shaderImportName = it },
                    label = { Text("Shader name") }, singleLine = true,
                    modifier = Modifier.fillMaxWidth())
                Spacer(Modifier.height(4.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedButton(onClick = { vizPicker.launch(arrayOf("*/*")) },
                        modifier = Modifier.weight(1f)) { Text("Import .glsl") }
                    OutlinedButton(onClick = {
                        val src = DEFAULT_VISUALIZER_SHADER
                        vm.addVisualizerShader(shaderImportName.ifBlank { "My shader" }, src)
                        shaderImportName = ""
                    }, enabled = true, modifier = Modifier.weight(1f)) { Text("Add default") }
                }
                Text("Imported shaders get u_time, u_level and u_resolution uniforms.",
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }

    SectionLabel("LYRICS APPEARANCE")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            Text("Applied to lyrics shown in the music display.",
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
            Spacer(Modifier.height(8.dp))
            Row {
                Text("Font size", modifier = Modifier.weight(1f))
                Text("${s.lyricFontSize.toInt()}")
            }
            Slider(value = s.lyricFontSize,
                onValueChange = { v -> vm.prefs.update { x -> x.copy(lyricFontSize = v) } },
                valueRange = 14f..56f, steps = 14)
            OutlinedTextField(value = s.lyricColor,
                onValueChange = { v -> vm.prefs.update { x -> x.copy(lyricColor = v) } },
                label = { Text("Text colour (#RRGGBB/#AARRGGBB)") }, singleLine = true,
                modifier = Modifier.fillMaxWidth())
            Spacer(Modifier.height(4.dp))
            Row {
                Text("Text opacity", modifier = Modifier.weight(1f))
                Text("${(s.lyricOpacity * 100).toInt()}%")
            }
            Slider(value = s.lyricOpacity,
                onValueChange = { v -> vm.prefs.update { x -> x.copy(lyricOpacity = v) } },
                valueRange = 0f..1f, steps = 20)
            Spacer(Modifier.height(8.dp))
            SettingDropdown("Position", s.lyricPosition, LYRIC_POSITIONS, { v ->
                vm.prefs.update { x -> x.copy(lyricPosition = v) }
            })
            SettingDropdown("Alignment", s.lyricAlign, LYRIC_ALIGNS, { v ->
                vm.prefs.update { x -> x.copy(lyricAlign = v) }
            })
            SwitchRow("Bold", "", s.lyricBold, { v -> vm.prefs.update { x -> x.copy(lyricBold = v) } })
            SwitchRow("Italic", "", s.lyricItalic, { v -> vm.prefs.update { x -> x.copy(lyricItalic = v) } })
            Spacer(Modifier.height(8.dp))
            OutlinedTextField(value = s.lyricActiveColor,
                onValueChange = { v -> vm.prefs.update { x -> x.copy(lyricActiveColor = v) } },
                label = { Text("Active line colour") }, singleLine = true,
                modifier = Modifier.fillMaxWidth())
            OutlinedTextField(value = s.lyricInactiveColor,
                onValueChange = { v -> vm.prefs.update { x -> x.copy(lyricInactiveColor = v) } },
                label = { Text("Next line colour") }, singleLine = true,
                modifier = Modifier.fillMaxWidth())
            Spacer(Modifier.height(8.dp))
            SwitchRow("Lyric background", "Draw a box behind the lyric text.",
                s.lyricBgEnabled, { v -> vm.prefs.update { x -> x.copy(lyricBgEnabled = v) } })
            if (s.lyricBgEnabled) {
                OutlinedTextField(value = s.lyricBgColor,
                    onValueChange = { v -> vm.prefs.update { x -> x.copy(lyricBgColor = v) } },
                    label = { Text("Background colour") }, singleLine = true,
                    modifier = Modifier.fillMaxWidth())
                Row {
                    Text("Background opacity", modifier = Modifier.weight(1f))
                    Text("${(s.lyricBgOpacity * 100).toInt()}%")
                }
                Slider(value = s.lyricBgOpacity,
                    onValueChange = { v -> vm.prefs.update { x -> x.copy(lyricBgOpacity = v) } },
                    valueRange = 0f..1f, steps = 20)
            }
            Spacer(Modifier.height(8.dp))
            SwitchRow("Lyric shadow", "Draw a drop shadow behind the text.",
                s.lyricShadowEnabled, { v -> vm.prefs.update { x -> x.copy(lyricShadowEnabled = v) } })
            if (s.lyricShadowEnabled) {
                OutlinedTextField(value = s.lyricShadowColor,
                    onValueChange = { v -> vm.prefs.update { x -> x.copy(lyricShadowColor = v) } },
                    label = { Text("Shadow colour") }, singleLine = true,
                    modifier = Modifier.fillMaxWidth())
                Row {
                    Text("Shadow opacity", modifier = Modifier.weight(1f))
                    Text("${(s.lyricShadowOpacity * 100).toInt()}%")
                }
                Slider(value = s.lyricShadowOpacity,
                    onValueChange = { v -> vm.prefs.update { x -> x.copy(lyricShadowOpacity = v) } },
                    valueRange = 0f..1f, steps = 20)
                Row {
                    Text("Shadow radius", modifier = Modifier.weight(1f))
                    Text(String.format(Locale.US, "%.1f", s.lyricShadowRadius))
                }
                Slider(value = s.lyricShadowRadius,
                    onValueChange = { v -> vm.prefs.update { x -> x.copy(lyricShadowRadius = v) } },
                    valueRange = 0f..16f, steps = 16)
            }
            Spacer(Modifier.height(8.dp))
            SwitchRow("GPU lyric compositing (experimental)",
                "Composite lyrics through the GLSL visualizer shader when available.",
                s.lyricGpuEnabled, { v -> vm.prefs.update { x -> x.copy(lyricGpuEnabled = v) } })
        }
    }
}

// ---------------------------------------------------------------- Subtitles tab

@Composable
private fun SubtitleTab(vm: AppViewModel, s: Settings, subText: String,
                        expanded: Boolean, onExpand: (Boolean) -> Unit, showInline: Boolean = true) {
    if (showInline) {
    ExpandablePreview(
        title = "Subtitle sample",
        description = "Preview how captions look with these settings.",
        expanded = expanded,
        onToggle = onExpand,
    ) { SubtitleSample(s, subText) }
    }

    SectionLabel("SUBTITLES")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            OutlinedTextField(
                value = s.subLang,
                onValueChange = { v -> vm.prefs.update { x -> x.copy(subLang = v) } },
                label = { Text("Default subtitle language") },
                supportingText = { Text("ISO code, e.g. eng, deu, jpn") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth(),
            )
            Spacer(Modifier.height(8.dp))
            SwitchRow("Auto-add matching subtitles",
                "Adds the first sibling subtitle matching the language code.",
                s.autoExternalSubs,
                { v -> vm.prefs.update { x -> x.copy(autoExternalSubs = v) } })
            Spacer(Modifier.height(8.dp))
            SettingDropdown("Track selection", s.subTrackPolicy, SUB_TRACK_POLICIES, { v ->
                vm.prefs.update { x -> x.copy(subTrackPolicy = v) }
            })
        }
    }

    SectionLabel("SUBTITLE STYLE")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            OutlinedTextField(value = s.subFontColor,
                onValueChange = { v -> vm.prefs.update { x -> x.copy(subFontColor = v) } },
                label = { Text("Text colour (#RRGGBB)") }, singleLine = true,
                modifier = Modifier.fillMaxWidth())
            Spacer(Modifier.height(8.dp))
            Row {
                Text("Font size", style = MaterialTheme.typography.bodyLarge, modifier = Modifier.weight(1f))
                Text("${s.subFontSize.toInt()}")
            }
            Slider(value = s.subFontSize,
                onValueChange = { v -> vm.prefs.update { x -> x.copy(subFontSize = v) } },
                valueRange = 16f..80f, steps = 16)
            Row {
                Text("Outline", style = MaterialTheme.typography.bodyLarge, modifier = Modifier.weight(1f))
                Text(String.format(Locale.US, "%.1f", s.subOutlineSize))
            }
            Slider(value = s.subOutlineSize,
                onValueChange = { v -> vm.prefs.update { x -> x.copy(subOutlineSize = v) } },
                valueRange = 0f..6f, steps = 12)
            Spacer(Modifier.height(6.dp))
            SwitchRow("Bold", "", s.subBold, { v -> vm.prefs.update { x -> x.copy(subBold = v) } })
            SwitchRow("Italic", "", s.subItalic, { v -> vm.prefs.update { x -> x.copy(subItalic = v) } })
        }
    }

    SectionLabel("BACKGROUND & SHADOW")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            SwitchRow("Subtitle background",
                "Draw a coloured box behind the text.", s.subBgEnabled,
                { v -> vm.prefs.update { x -> x.copy(subBgEnabled = v) } })
            if (s.subBgEnabled) {
                OutlinedTextField(value = s.subBgColor,
                    onValueChange = { v -> vm.prefs.update { x -> x.copy(subBgColor = v) } },
                    label = { Text("Background colour (#RRGGBB)") }, singleLine = true,
                    modifier = Modifier.fillMaxWidth())
                Spacer(Modifier.height(4.dp))
                Row {
                    Text("Background opacity", modifier = Modifier.weight(1f))
                    Text("${(s.subBgOpacity * 100).toInt()}%")
                }
                Slider(value = s.subBgOpacity,
                    onValueChange = { v -> vm.prefs.update { x -> x.copy(subBgOpacity = v) } },
                    valueRange = 0f..1f, steps = 20)
            }
            Spacer(Modifier.height(8.dp))
            SwitchRow("Text shadow", "Draw a drop shadow behind the text.", s.subShadowEnabled,
                { v -> vm.prefs.update { x -> x.copy(subShadowEnabled = v) } })
            if (s.subShadowEnabled) {
                OutlinedTextField(value = s.subShadowColor,
                    onValueChange = { v -> vm.prefs.update { x -> x.copy(subShadowColor = v) } },
                    label = { Text("Shadow colour (#RRGGBB)") }, singleLine = true,
                    modifier = Modifier.fillMaxWidth())
                Spacer(Modifier.height(4.dp))
                Row {
                    Text("Shadow opacity", modifier = Modifier.weight(1f))
                    Text("${(s.subShadowOpacity * 100).toInt()}%")
                }
                Slider(value = s.subShadowOpacity,
                    onValueChange = { v -> vm.prefs.update { x -> x.copy(subShadowOpacity = v) } },
                    valueRange = 0f..1f, steps = 20)
            }
            Text("Opacity 100% is fully opaque; 0% is invisible.",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }

    SectionLabel("TIMING & CONTENT")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            SwitchRow("Fix sub timing", "Correct common timestamp issues automatically.",
                s.subFixTiming, { v -> vm.prefs.update { x -> x.copy(subFixTiming = v) } })
            Spacer(Modifier.height(8.dp))
            Text("Subtitle delay is under App → A/V synchronization.",
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
            Spacer(Modifier.height(8.dp))
            Text("Live text replacement (applies to displayed lyrics):",
                style = MaterialTheme.typography.bodyLarge)
            OutlinedTextField(value = s.subContentReplace,
                onValueChange = { v -> vm.prefs.update { x -> x.copy(subContentReplace = v) } },
                label = { Text("Find") }, singleLine = true, modifier = Modifier.fillMaxWidth())
            Spacer(Modifier.height(4.dp))
            OutlinedTextField(value = s.subContentWith,
                onValueChange = { v -> vm.prefs.update { x -> x.copy(subContentWith = v) } },
                label = { Text("Replace with") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        }
    }
}

// ---------------------------------------------------------------- Network tab

@Composable
private fun NetworkTab(vm: AppViewModel, s: Settings, core: CoreUiState,
                       expanded: Boolean, onExpand: (Boolean) -> Unit,
                       onViewLog: () -> Unit, onDiagnostics: () -> Unit = {},
                       showInline: Boolean = true) {
    if (showInline) {
    ExpandablePreview(
        title = "Connection sample",
        description = "Live core status and activity indicator.",
        expanded = expanded,
        onToggle = onExpand,
    ) { NetworkSample(core) }
    }

    SectionLabel("CORE & NETWORK")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(
                        when (core.phase) {
                            CorePhase.Online -> "Core online"
                            CorePhase.Starting -> "Core starting…"
                            CorePhase.Offline -> "Core offline"
                        },
                        style = MaterialTheme.typography.bodyLarge,
                    )
                    Text(
                        buildString {
                            core.info?.let { append("${it.name} ${it.version} (proto ${it.proto})") }
                            core.error?.let { if (isNotEmpty()) append(" · "); append(it) }
                        }.ifBlank { "network shares unavailable" },
                        style = MaterialTheme.typography.labelMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                IconButton(onClick = { vm.startCore() }) {
                    Icon(Icons.Filled.Refresh, contentDescription = "Restart core")
                }
            }
            Spacer(Modifier.height(8.dp))
            OutlinedButton(onClick = onViewLog) { Text("View core log") }
            Spacer(Modifier.width(8.dp))
            OutlinedButton(onClick = onDiagnostics) { Text("Diagnostics") }
        }
    }

    SectionLabel("LEGACY SMB PROTOCOLS")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            SwitchRow("Allow SMB1 fallback",
                "Try the legacy SMB1 protocol when SMB2 fails. Insecure; off by default.",
                s.allowSmb1,
                { v -> vm.prefs.update { it.copy(allowSmb1 = v) } })
            Spacer(Modifier.height(6.dp))
            SwitchRow("Allow NTLMv1 fallback",
                "Retry authentication with NTLMv1 if NTLMv2 is rejected. Insecure; off by default.",
                s.allowNtlmv1,
                { v -> vm.prefs.update { it.copy(allowNtlmv1 = v) } })
            Text(
                "Changes apply when the core restarts. Enable only for legacy servers that require them.",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }

    SectionLabel("CASTING")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            SwitchRow("Enable casting",
                "Discover DLNA/UPnP renderers and cast media to them. Off by default.",
                s.castEnabled,
                { v -> vm.prefs.update { it.copy(castEnabled = v) } })
            Text(
                "When enabled, a Cast button appears on the home and player screens. " +
                    "The core serves streams on your local network so a TV can fetch them directly.",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }

    SectionLabel("STREAMING")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            SettingDropdown("Cache mode", s.networkCacheMode, NETWORK_CACHE_MODES, { v ->
                vm.prefs.update { x ->
                    x.copy(
                        networkCacheMode = v,
                        // Presets also set a sensible read-ahead; Custom keeps
                        // whatever the user has dialled in.
                        networkReadaheadSecs = if (v == "custom") x.networkReadaheadSecs
                        else presetReadAhead(v),
                    )
                }
                vm.applyVideoSettings()
            })
            Text(
                "Large keeps a 15s buffer. Normal uses 8s. Low-latency turns buffering off. " +
                    "Moving the read-ahead slider switches the mode to Custom and applies that many seconds.",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
            Spacer(Modifier.height(12.dp))
            SettingDropdown("Cache refresh", s.cacheRefreshMode, CACHE_REFRESH_MODES, { v ->
                vm.setCacheRefresh(v, s.cachePaceKbps, s.cachePaceFixed)
            })
            Text(
                "Smooth holds the read-ahead buffer and ramps the download up and down. " +
                    "Bursty fills as fast as the server sends.",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
            if (s.cacheRefreshMode == "smooth") {
                Spacer(Modifier.height(8.dp))
                SwitchRow(
                    "Fixed rate",
                    "Use a chosen kB/s instead of the buffer cruise. For tests.",
                    s.cachePaceFixed,
                    { on -> vm.setCacheRefresh("smooth", s.cachePaceKbps, on) },
                )
                if (s.cachePaceFixed) {
                    Spacer(Modifier.height(8.dp))
                    Row {
                        Text("Target rate", modifier = Modifier.weight(1f))
                        Text("${s.cachePaceKbps} kB/s", color = MaterialTheme.colorScheme.primary)
                    }
                    Slider(
                        value = s.cachePaceKbps.toFloat().coerceIn(50f, 2000f),
                        onValueChange = { v -> vm.setCacheRefresh("smooth", v.toInt(), true) },
                        valueRange = 50f..2000f,
                        steps = 19,
                    )
                }
            }
            Spacer(Modifier.height(8.dp))
            Row {
                Text("Read ahead", modifier = Modifier.weight(1f))
                Text(String.format(Locale.US, "%.1fs", s.networkReadaheadSecs))
            }
            Slider(value = s.networkReadaheadSecs.coerceIn(0f, 10f),
                onValueChange = { v ->
                    vm.prefs.update { x ->
                        x.copy(networkReadaheadSecs = v, networkCacheMode = "custom")
                    }
                    vm.applyVideoSettings()
                },
                valueRange = 0f..10f, steps = 20)
            Spacer(Modifier.height(12.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("Bandwidth limit", modifier = Modifier.weight(1f),
                    style = MaterialTheme.typography.bodyLarge)
                Text(
                    if (!s.bandwidthLimitEnabled) "Unlimited"
                    else "${s.bandwidthLimitKbps} kbps",
                    color = MaterialTheme.colorScheme.primary,
                )
            }
            SwitchRow(
                "Enabled",
                "Shows the slider. Off is unlimited, so the limit cannot land on zero.",
                s.bandwidthLimitEnabled,
                { on -> vm.setBandwidthLimit(on) },
            )
            if (s.bandwidthLimitEnabled) {
                Spacer(Modifier.height(8.dp))
                Slider(
                    value = s.bandwidthLimitKbps.toFloat().coerceIn(
                        BandwidthLimit.MIN.toFloat(),
                        BandwidthLimit.MAX.toFloat(),
                    ),
                    onValueChange = { v -> vm.setBandwidthLimit(true, v.toInt()) },
                    valueRange = BandwidthLimit.MIN.toFloat()..BandwidthLimit.MAX.toFloat(),
                )
                Text(
                    "Caps the core's stream rate from ${BandwidthLimit.MIN} kbps up. The next request uses it.",
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
    }

    SectionLabel("ABOUT")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            Text("bplay ${BuildConfig.VERSION_NAME}", fontWeight = FontWeight.SemiBold)
            Spacer(Modifier.height(4.dp))
            Text(
                "Local and LAN media player. Playback by libmpv (GPLv3), UI in Jetpack Compose.",
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}
private data class OptionInfo(
    val value: String,
    val description: String,
    val tags: List<String> = emptyList(),
    val label: String = value,
)

@Composable
private fun LibraryTab(vm: AppViewModel, s: app.bplay.data.Settings) {
    SectionLabel("METADATA")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            SwitchRow("Use internet metadata",
                "Look up titles and cover art online. Off by default.",
                s.libraryInternetMetadata,
                { v -> vm.prefs.update { it.copy(libraryInternetMetadata = v) } })
            Spacer(Modifier.height(10.dp))
            Text("Metadata provider", style = MaterialTheme.typography.bodyMedium)
            OutlinedTextField(
                value = s.libraryMetadataServer,
                onValueChange = { v -> vm.prefs.update { it.copy(libraryMetadataServer = v) } },
                label = { Text("Server address (optional)") },
                placeholder = { Text("http://nas.example.com:8080") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth(),
            )
            Text(
                "A custom provider is queried at {address}/api/search?q=...&, when set, takes priority over the internet.",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Spacer(Modifier.height(8.dp))
            OutlinedTextField(
                value = s.libraryMetadataApiKey,
                onValueChange = { v -> vm.prefs.update { it.copy(libraryMetadataApiKey = v) } },
                label = { Text("API key (optional)") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth(),
            )
            Spacer(Modifier.height(10.dp))
            Text(
                "With no provider set and internet metadata on, a public music/movie catalogue is used.",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
    SectionLabel("CONTENT")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            Text(
                "The Library groups your playback history into Video and Audio, and shows the saved playlist. " +
                    "Use the Library tile on the home screen to open it.",
                style = MaterialTheme.typography.bodyMedium,
            )
        }
    }
}

private val END_ACTIONS = listOf(
    OptionInfo("auto", "Play the next item; stop at the end of the queue.", listOf("default", "next")),
    OptionInfo("return", "Go back to the previous screen when the video finishes.", listOf("back")),
    OptionInfo("ask", "Show Replay / Next / Loop / Done buttons on screen.", listOf("buttons", "choose")),
    OptionInfo("idle", "Hold on the last frame and do nothing.", listOf("still", "pause")),
    OptionInfo("loop", "Restart the same video from the first frame.", listOf("repeat", "file")),
    OptionInfo("loop-playlist", "Kiosk mode: loop the whole queue forever.", listOf("kiosk", "repeat")),
)

private val CACHE_REFRESH_MODES = listOf(
    OptionInfo("bursty", "Fill as fast as the network allows; best for Wi-Fi and mobile.", listOf("default", "fast")),
    OptionInfo("smooth", "Hold the read-ahead buffer. The rate ramps like cruise control.", listOf("steady", "paced")),
)

private val CHIP_PERSIST = listOf(
    OptionInfo("file", "Remember the change for this video only.", listOf("per file")),
    OptionInfo("session", "Keep the change until you leave the player, then use the default again.", listOf("default")),
    OptionInfo("permanent", "Save the change as the new default. The chip stays plain.", listOf("saved")),
)

private val BROWSE_VIEWS = listOf(
    OptionInfo("auto", "Intelligent: large cards for media folders, compact list otherwise.", listOf("default", "smart")),
    OptionInfo("list", "Compact list with a small thumbnail and one-line names.", listOf("compact")),
    OptionInfo("cards", "Large card grid with two-line titles, date and size.", listOf("grid", "large")),
)

private val BROWSE_NAME_MODES = listOf(
    OptionInfo("scroll", "Slide through a long name, pause, then slide back.", listOf("default")),
    OptionInfo("wrap", "Show the whole name on extra lines. Shrinks only when a line still will not fit.", listOf("tall")),
    OptionInfo("middle", "Keep the start and the end. Leave the middle out.", listOf("ellipsis")),
    OptionInfo("cycle", "Show the ends, then the middle. Hold each for 3 seconds.", listOf("animate")),
)

private val NOW_PLAYING_MODES = listOf(
    OptionInfo("thumbnail", "Show a captured frame; saved on pause and periodically.", listOf("still", "image")),
    OptionInfo("mini-player", "Embed the live video surface like the preview.", listOf("live", "video")),
)

private val NETWORK_CACHE_MODES = listOf(
    OptionInfo("low-latency", "No buffering; lowest delay, may stutter.", listOf("fast", "low")),
    OptionInfo("normal", "Balanced caching (mpv default).", listOf("default")),
    OptionInfo("large", "Big cache; smoothest playback on unreliable networks.", listOf("quality")),
    OptionInfo("custom", "Use your own read-ahead and bandwidth values.", listOf("manual")),
)

/** Read-ahead applied when a preset is chosen (Custom keeps the user's value). */
private fun presetReadAhead(mode: String): Float = when (mode) {
    "low-latency" -> 1f
    "normal" -> 3f
    "large" -> 8f
    else -> 3f
}

private val MINI_DOCK_MODES = listOf(
    OptionInfo("bottom", "Above the navigation bar (default).", listOf("default"), "Bottom"),
    OptionInfo("top", "Below the status bar.", emptyList(), "Top"),
)

private val RESUME_MODES = listOf(
    OptionInfo("always", "Jump straight to the saved position when opening a file (default).",
        listOf("automatic", "default"), "Always"),
    OptionInfo("ask", "Offer Resume / Play from start when a saved position exists.",
        listOf("default", "prompt"), "Ask"),
    OptionInfo("never", "Always start a file from the beginning.", listOf("off"), "Never"),
)

private val LOOP_MODE_OPTIONS = listOf(
    "filetype" to "Yes (by file type)",
    "short" to "Yes (by length)",
    "file" to "Yes (single file)",
    "playlist" to "Yes (playlist)",
)

private fun loopModeDescription(key: String): String = when (key) {
    "filetype" -> "Loop files whose extension is in the list below."
    "short" -> "Loop files shorter than the duration below."
    "file" -> "Always loop the current file (mpv loop-file)."
    "playlist" -> "Loop the whole queue (mpv loop-playlist)."
    else -> ""
}

private val STARTUP_SCREENS = listOf(
    OptionInfo("home", "Open the Home screen (shares, recents).", listOf("default")),
    OptionInfo("now-playing", "Open the player if media is loaded, otherwise Home.", listOf("media")),
    OptionInfo("library", "Open the Library view.", listOf("network")),
)

private val LYRIC_POSITIONS = listOf(
    OptionInfo("bottom", "Near the bottom of the display.", listOf("default")),
    OptionInfo("center", "Centred vertically.", listOf("balanced")),
    OptionInfo("top", "Near the top of the display.", listOf("custom")),
)

private val LYRIC_ALIGNS = listOf(
    OptionInfo("center", "Centred text.", listOf("default")),
    OptionInfo("start", "Left-aligned.", listOf("custom")),
    OptionInfo("end", "Right-aligned.", listOf("custom")),
)

private val SUB_TRACK_POLICIES = listOf(
    OptionInfo("container", "Follow the container's default subtitle track.", listOf("default")),
    OptionInfo("best-lang", "Choose a track in the default subtitle language.", listOf("quality")),
    OptionInfo("none", "No subtitles by default.", listOf("off")),
)

private val MUSIC_VISUALIZERS = listOf(
    OptionInfo("none", "No visualizer — just cover art and lyrics.", listOf("default")),
    OptionInfo("bars", "Animated level bars.", listOf("fast")),
    OptionInfo("wave", "A flowing waveform.", listOf("smooth")),
    OptionInfo("spectrogram", "Scrolling colour spectrogram.", listOf("colour")),
    OptionInfo("meter", "Stereo peak meter.", listOf("precise")),
    OptionInfo("shader", "A user-imported GLSL visualizer shader.", listOf("custom", "heavy")),
)

private val DEFAULT_VISUALIZER_SHADER = """
precision mediump float;
uniform float u_time;
uniform float u_level;
uniform vec2 u_resolution;
void main() {
    vec2 uv = gl_FragCoord.xy / u_resolution.xy;
    vec2 c = uv - 0.5;
    float d = length(c);
    float r = 0.2 + 0.3 * u_level + 0.05 * sin(u_time * 4.0);
    float v = smoothstep(r, r - 0.05, d);
    gl_FragColor = vec4(v * uv.x, v * uv.y, v, 1.0);
}
""".trimIndent()

private val AUDIO_TRACK_POLICIES = listOf(
    OptionInfo("container", "Follow the container's default audio track.", listOf("default")),
    OptionInfo("best-lang", "Pick the highest-quality track in your preferred language.", listOf("quality")),
    OptionInfo("best-any", "Pick the highest-quality track regardless of language.", listOf("quality", "fast")),
    OptionInfo("none", "No audio (silent).", listOf("off")),
)

private val AUDIO_COMPRESSION = listOf(
    OptionInfo("off", "No dynamic range processing.", listOf("default")),
    OptionInfo("acompressor", "Compress peaks for more even volume.", listOf("quiet")),
    OptionInfo("acontrast", "Simple compression/expansion of dynamics.", listOf("balanced")),
    OptionInfo("adrc", "Spectral dynamic range control.", listOf("quality")),
)

private val AUDIO_CHANNELS = listOf(
    OptionInfo("auto-safe", "Use the source layout (safe downmix).", listOf("default")),
    OptionInfo("stereo", "Downmix to stereo (e.g. 5.1 → 2.0).", listOf("downmix")),
    OptionInfo("mono", "Downmix everything to mono.", listOf("downmix", "efficient")),
)

private val SEEK_MODES = listOf(
    OptionInfo("keyframe", "Fast seek to the nearest keyframe. May land slightly off.", listOf("fast")),
    OptionInfo("exact", "Frame-exact seek. Slower but precise.", listOf("precise", "heavy")),
    OptionInfo("chapter", "Jump to the previous/next chapter mark.", listOf("chapters")),
)

private val HWDECS = listOf(
    OptionInfo("off", "Software decoding. Most compatible; highest CPU and battery use.", listOf("compatible", "cpu")),
    OptionInfo("auto-safe", "Hardware only for known-safe codecs. Recommended.", listOf("default", "balanced")),
    OptionInfo("auto", "Try hardware for everything. Fastest, but a bad driver can glitch.", listOf("fast")),
    OptionInfo("mediacodec", "Android MediaCodec path. Lowest power on phones.", listOf("android", "efficient")),
)

private val UPSCALERS = listOf(
    OptionInfo("bilinear", "Fast and soft; lowest GPU cost.", listOf("fast", "soft")),
    OptionInfo("bicubic", "Smooth middle ground with mild sharpening.", listOf("balanced")),
    OptionInfo("spline16", "Sharper than bicubic; slight ringing.", listOf("sharp")),
    OptionInfo("spline36", "Sharp with low ringing; a good all-rounder.", listOf("sharp", "balanced")),
    OptionInfo("lanczos", "Very sharp; can ring on hard edges.", listOf("sharp", "ringing")),
    OptionInfo("ewa_lanczos", "Sharp, Jinc-like; strong all-round upscaler.", listOf("sharp", "balanced")),
    OptionInfo("ewa_lanczossharp", "Extra sharp; more ringing and GPU load.", listOf("sharp", "heavy")),
    OptionInfo("mitchell", "Soft, no ringing; good for noisy or low-res sources.", listOf("soft", "clean")),
    OptionInfo("nearest", "Pixel-perfect blocks; for pixel art and retro games.", listOf("retro", "fast")),
)

private val DOWNSCALERS = listOf(
    OptionInfo("bilinear", "Fast and soft; avoids shimmer.", listOf("fast", "soft")),
    OptionInfo("bicubic", "Smooth, balanced downscale.", listOf("balanced")),
    OptionInfo("spline36", "Sharp with low ringing; good default.", listOf("sharp", "balanced")),
    OptionInfo("lanczos", "Sharpest; may shimmer or ring.", listOf("sharp", "ringing")),
    OptionInfo("ewa_lanczos", "Sharp and balanced; heavier.", listOf("sharp", "heavy")),
)

private val DITHERS = listOf(
    OptionInfo("fruit", "Fruit ordered dithering; mpv default and best balance.", listOf("default")),
    OptionInfo("no", "Off; may show banding in gradients.", listOf("fast")),
    OptionInfo("ordered", "Fixed pattern; cheap and stable.", listOf("fast")),
    OptionInfo("error-diffusion", "Highest quality; most GPU.", listOf("quality", "heavy")),
)

private val TSCALES = listOf(
    OptionInfo("mitchell", "Soft, no ringing; safe default.", listOf("default", "soft")),
    OptionInfo("linear", "Simple blend; cheapest.", listOf("fast")),
    OptionInfo("oversample", "Repeats frames; no blending.", listOf("fast", "judder")),
    OptionInfo("cubic", "Smooth with some ringing.", listOf("balanced")),
    OptionInfo("catmull_rom", "Sharper cubic; more ringing.", listOf("sharp")),
    OptionInfo("gaussian", "Soft blur; smooth motion.", listOf("soft")),
    OptionInfo("lanczos", "Sharp; can ghost or ring.", listOf("sharp", "heavy")),
    OptionInfo("spline36", "Sharp with low ringing.", listOf("sharp", "balanced")),
)

private val VIDEO_SYNCS = listOf(
    OptionInfo("audio", "Audio clock. Safest for normal playback.", listOf("default")),
    OptionInfo("display-resample", "Resamples audio to the display; best for interpolation.", listOf("smooth", "interpolation")),
    OptionInfo("display-vdrop", "Drops video frames to match the display.", listOf("judder")),
    OptionInfo("display-adrop", "Drops audio samples to match the display.", listOf("audio-drop")),
)

private val TONE_MAPPINGS = listOf(
    OptionInfo("auto", "mpv default: clip for SDR, a perceptual curve for HDR.", listOf("default")),
    OptionInfo("clip", "Hard clip to the display range. Fastest.", listOf("fast")),
    OptionInfo("mobius", "Mobius curve; a good general-purpose HDR tone map.", listOf("hdr")),
    OptionInfo("reinhard", "Reinhard curve; gentle roll-off.", listOf("hdr")),
    OptionInfo("hable", "Hable / Uncharted 2 filmic curve.", listOf("film")),
    OptionInfo("bt.2390", "ITU-R BT.2390 broadcast tone mapping.", listOf("broadcast")),
    OptionInfo("bt.2446a", "ITU-R BT.2446 method A.", listOf("broadcast")),
    OptionInfo("spline", "Spline-based tone mapping.", listOf("hdr")),
    OptionInfo("st2094-40", "SMPTE ST 2094-40 (HDR10+ style).", listOf("advanced")),
    OptionInfo("st2094-10", "SMPTE ST 2094-10 (SL-HDR style).", listOf("advanced")),
    OptionInfo("linear", "Linear scaling; can look washed out.", listOf("simple")),
    OptionInfo("gamma", "Gamma-based tone mapping.", listOf("simple")),
)

private val HDR_PEAK_DETECT = listOf(
    OptionInfo("auto", "Let mpv decide based on the video output.", listOf("default")),
    OptionInfo("yes", "Compute the HDR peak dynamically; better highlights, more GPU work.", listOf("quality")),
    OptionInfo("no", "Use the metadata peak only. Fastest.", listOf("fast")),
)

private val GAMUT_MAPPINGS = listOf(
    OptionInfo("auto", "mpv default colour gamut mapping.", listOf("default")),
    OptionInfo("clip", "Hard clip out-of-gamut colours.", listOf("fast")),
    OptionInfo("perceptual", "Perceptual gamut mapping.", listOf("quality")),
    OptionInfo("relative", "Relative colorimetric.", listOf("colour")),
    OptionInfo("saturation", "Preserve saturation.", listOf("colour")),
    OptionInfo("absolute", "Absolute colorimetric.", listOf("colour")),
    OptionInfo("desaturate", "Desaturate out-of-gamut colours.", listOf("colour")),
    OptionInfo("darken", "Darken out-of-gamut colours.", listOf("colour")),
    OptionInfo("linear", "Linear gamut mapping.", listOf("colour")),
)

private val STEREO_LAYOUTS = listOf(
    OptionInfo("auto", "Detect the layout from the file name and metadata.", listOf("default")),
    OptionInfo("sbs", "Side-by-side. Left and right eyes share the frame.", listOf("sbs")),
    OptionInfo("tab", "Top-and-bottom. Eyes are stacked.", listOf("tab")),
    OptionInfo("afr", "Alternate-frame rendering. Eyes take turns each frame.", listOf("afr")),
    OptionInfo("a3d", "Anaglyph 3D. Colour-encoded eyes.", listOf("anaglyph")),
)

private val STEREO_OUTPUTS = listOf(
    OptionInfo("sbs", "Side-by-side.", listOf("sbs")),
    OptionInfo("tab", "Top-and-bottom.", listOf("tab")),
    OptionInfo("afr", "Alternate-frame rendering.", listOf("afr")),
    OptionInfo("a3d", "Anaglyph 3D.", listOf("anaglyph")),
)

private val STEREO_EYES = listOf(
    OptionInfo("left", "Left eye, or the top eye.", listOf("default")),
    OptionInfo("right", "Right eye, or the bottom eye.", listOf("eye")),
)

private val STEREO_PACKING = listOf(
    OptionInfo("auto", "Half for a normal frame, full when it is very wide or tall.", listOf("default")),
    OptionInfo("half", "Each eye is squeezed into half of the frame.", listOf("packed")),
    OptionInfo("full", "Each eye keeps its own pixels.", listOf("full")),
)

private val STEREO_ANAGLYPH = listOf(
    OptionInfo("red-cyan", "Red left eye, cyan right eye.", listOf("default")),
    OptionInfo("green-magenta", "Green left eye, magenta right eye.", listOf("glasses")),
    OptionInfo("red-blue", "Red left eye, blue right eye.", listOf("glasses")),
    OptionInfo("red-green", "Red left eye, green right eye.", listOf("glasses")),
)

private val OUTPUT_LEVELS = listOf(
    OptionInfo("auto", "Let mpv pick limited or full range.", listOf("default")),
    OptionInfo("limited", "Video range 16-235 (TV).", listOf("tv")),
    OptionInfo("full", "Full range 0-255 (PC).", listOf("pc")),
)

private val BACKUP_MODES = listOf(
    OptionInfo("merge", "Add new items, refresh matching ones, keep everything else.", listOf("recommended"), "Merge"),
    OptionInfo("overwrite", "Replace this whole group with what is in the backup.", emptyList(), "Overwrite"),
    OptionInfo("skip", "Leave this group exactly as it is.", emptyList(), "Skip"),
)

private data class BackupGroupDef(val label: String, val categories: List<BackupCategory>)

private val BACKUP_GROUPS = listOf(
    BackupGroupDef("Network Configuration", listOf(BackupCategory.SHARES, BackupCategory.NETWORK)),
    BackupGroupDef("App Configuration", listOf(
        BackupCategory.PREFERENCES, BackupCategory.PROFILES,
        BackupCategory.FAVOURITES, BackupCategory.PER_FILE,
    )),
    BackupGroupDef("User History", listOf(
        BackupCategory.HISTORY, BackupCategory.PROGRESS, BackupCategory.PLAYLIST,
    )),
)

/** Windows-style tri-state box: unchecked, filled square, or checked. */
@Composable
private fun TriStateBox(count: Int, total: Int, onClick: () -> Unit) {
    Box(
        modifier = Modifier
            .size(20.dp)
            .clip(RoundedCornerShape(3.dp))
            .border(2.dp, MaterialTheme.colorScheme.primary)
            .clickable(onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        when {
            count <= 0 -> Unit
            count >= total -> Text("✓", color = MaterialTheme.colorScheme.primary,
                style = MaterialTheme.typography.labelMedium)
            else -> Box(Modifier.size(10.dp).background(MaterialTheme.colorScheme.primary))
        }
    }
}

@Composable
private fun BackupTab(vm: AppViewModel, onMessage: (String) -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var selected by remember { mutableStateOf(BackupCategory.all.toSet()) }
    var importRaw by remember { mutableStateOf<String?>(null) }
    var modes by remember { mutableStateOf(emptyMap<BackupCategory, BackupMode>()) }
    var summary by remember { mutableStateOf<BackupSummary?>(null) }
    var expandedExport by remember { mutableStateOf(emptySet<String>()) }
    var expandedImport by remember { mutableStateOf(emptySet<String>()) }
    var busy by remember { mutableStateOf(false) }

    val exportLauncher = rememberLauncherForActivityResult(CreateDocument("application/json")) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        scope.launch {
            busy = true
            runCatching {
                val json = vm.backup.export(selected)
                context.contentResolver.openOutputStream(uri)?.use {
                    it.write(json.toByteArray(Charsets.UTF_8))
                } ?: error("Could not open the file")
            }.onSuccess { onMessage("Settings exported") }
                .onFailure { onMessage("Export failed: ${it.message}") }
            busy = false
        }
    }
    val importLauncher = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        scope.launch {
            busy = true
            val text = runCatching {
                context.contentResolver.openInputStream(uri)?.bufferedReader()?.use { it.readText() }
            }.getOrNull()
            if (text.isNullOrBlank()) {
                onMessage("Could not read that file")
            } else {
                runCatching { vm.backup.parse(text) }
                    .onSuccess { found ->
                        importRaw = text
                        modes = found.associateWith { BackupMode.MERGE }
                        summary = runCatching { vm.backup.summarize(text, modes) }
                            .onFailure { onMessage("Summary failed: ${it.message}") }
                            .getOrNull()
                    }
                    .onFailure { onMessage("Not an bplay backup: ${it.message}") }
            }
            busy = false
        }
    }

    fun changeMode(c: BackupCategory, mode: BackupMode) {
        modes = modes + (c to mode)
        importRaw?.let { raw ->
            scope.launch {
                summary = runCatching { vm.backup.summarize(raw, modes) }.getOrNull()
            }
        }
    }

    fun toggleExportGroup(g: BackupGroupDef) {
        val all = g.categories.all { it in selected }
        selected = if (all) selected - g.categories.toSet() else selected + g.categories.toSet()
    }

    fun toggleImportGroup(g: BackupGroupDef) {
        val included = g.categories.filter { it in (summary?.included ?: emptySet()) }
        if (included.isEmpty()) return
        val allOn = included.all { (modes[it] ?: BackupMode.MERGE) != BackupMode.SKIP }
        val next = modes.toMutableMap()
        included.forEach { next[it] = if (allOn) BackupMode.SKIP else BackupMode.MERGE }
        modes = next
        importRaw?.let { raw ->
            scope.launch { summary = runCatching { vm.backup.summarize(raw, modes) }.getOrNull() }
        }
    }

    SectionLabel("EXPORT SETTINGS")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                TriStateBox(selected.size, BackupCategory.all.size) {
                    selected = if (selected.size == BackupCategory.all.size) {
                        emptySet()
                    } else BackupCategory.all.toSet()
                }
                Spacer(Modifier.width(10.dp))
                Text("Everything", style = MaterialTheme.typography.bodyLarge)
            }
            BACKUP_GROUPS.forEach { g ->
                val count = g.categories.count { it in selected }
                val open = g.label in expandedExport
                Column {
                    Row(verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier.clickable {
                            expandedExport = if (open) expandedExport - g.label else expandedExport + g.label
                        }) {
                        TriStateBox(count, g.categories.size) { toggleExportGroup(g) }
                        Spacer(Modifier.width(10.dp))
                        Text(g.label, style = MaterialTheme.typography.bodyLarge,
                            modifier = Modifier.weight(1f))
                        Text(if (open) "▴" else "▾")
                    }
                    if (open) {
                        g.categories.forEach { c ->
                            Row(verticalAlignment = Alignment.CenterVertically,
                                modifier = Modifier.padding(start = 30.dp).clickable {
                                    selected = if (c in selected) selected - c else selected + c
                                }) {
                                Checkbox(checked = c in selected, onCheckedChange = null)
                                Column {
                                    Text(c.label, style = MaterialTheme.typography.bodyMedium)
                                    Text(c.description, style = MaterialTheme.typography.labelSmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                                }
                            }
                        }
                    }
                }
            }
            Spacer(Modifier.height(8.dp))
            Button(onClick = { exportLauncher.launch("bplay-backup.json") },
                enabled = selected.isNotEmpty() && !busy) {
                Text("Export selected…")
            }
        }
    }

    SectionLabel("IMPORT SETTINGS")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            Text("Choose a backup file, then decide what to do with each group.",
                style = MaterialTheme.typography.bodyMedium)
            Spacer(Modifier.height(8.dp))
            Button(onClick = { importLauncher.launch(arrayOf("*/*")) }, enabled = !busy) {
                Text("Choose backup file…")
            }
            val s = summary
            if (s != null) {
                Spacer(Modifier.height(12.dp))
                Text("Import summary", style = MaterialTheme.typography.titleSmall)
                BACKUP_GROUPS.forEach { g ->
                    val inGroup = g.categories.filter { it in s.included }
                    if (inGroup.isEmpty()) return@forEach
                    val onCount = inGroup.count { (modes[it] ?: BackupMode.MERGE) != BackupMode.SKIP }
                    val open = g.label in expandedImport
                    Spacer(Modifier.height(6.dp))
                    Row(verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier.clickable {
                            expandedImport = if (open) expandedImport - g.label else expandedImport + g.label
                        }) {
                        TriStateBox(onCount, inGroup.size) { toggleImportGroup(g) }
                        Spacer(Modifier.width(10.dp))
                        Text(g.label, style = MaterialTheme.typography.bodyLarge,
                            modifier = Modifier.weight(1f))
                        Text(if (open) "▴" else "▾")
                    }
                    if (open) {
                        inGroup.forEach { c ->
                            Spacer(Modifier.height(4.dp))
                            Text(c.label, style = MaterialTheme.typography.bodyMedium,
                                modifier = Modifier.padding(start = 30.dp))
                            val line = s.lines.firstOrNull { it.label == c.label }
                            if (line != null) Text(line.detail,
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.padding(start = 30.dp))
                            val mode = modes[c] ?: BackupMode.MERGE
                            val value = when (mode) {
                                BackupMode.MERGE -> "merge"
                                BackupMode.OVERWRITE -> "overwrite"
                                BackupMode.SKIP -> "skip"
                            }
                            SettingDropdown("Action", value, BACKUP_MODES, { v ->
                                changeMode(c, when (v) {
                                    "overwrite" -> BackupMode.OVERWRITE
                                    "skip" -> BackupMode.SKIP
                                    else -> BackupMode.MERGE
                                })
                            })
                        }
                    }
                }
                s.lines.filter { it.label !in BackupCategory.all.map { c -> c.label } }
                    .forEach { line ->
                        Text("${line.label}: ${line.detail}", style = MaterialTheme.typography.labelSmall)
                    }
                s.warnings.forEach { warning ->
                    Spacer(Modifier.height(4.dp))
                    Text(warning, style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.error)
                }
                Spacer(Modifier.height(10.dp))
                Button(onClick = {
                    val raw = importRaw ?: return@Button
                    scope.launch {
                        busy = true
                        runCatching {
                            vm.backup.apply(raw, modes)
                            vm.refreshShares()
                            vm.refreshHistory()
                            vm.refreshLibrary()
                        }.onSuccess {
                            onMessage("Settings imported")
                            importRaw = null
                            summary = null
                        }.onFailure { onMessage("Import failed: ${it.message}") }
                        busy = false
                    }
                }, enabled = !busy) { Text("Apply import") }
            }
        }
    }
}

@Composable
private fun LoopModesRow(s: Settings, vm: AppViewModel) {
    val modes = s.loopModes
    fun toggle(key: String, enabled: Boolean) {
        val next = if (enabled) modes + key else modes - key
        vm.prefs.update { it.copy(loopModes = next) }
    }
    Column(Modifier.fillMaxWidth()) {
        Text("Loop by default", style = MaterialTheme.typography.bodyMedium)
        Text(
            "Pick any combination. Used when End action is Auto.",
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Spacer(Modifier.height(6.dp))
        Row(
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier.clickable { vm.prefs.update { it.copy(loopModes = emptySet()) } },
        ) {
            Checkbox(
                checked = modes.isEmpty(),
                onCheckedChange = { on -> if (on) vm.prefs.update { it.copy(loopModes = emptySet()) } },
            )
            Column {
                Text("No", style = MaterialTheme.typography.bodyMedium)
                Text("Never loop by default.", style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        LOOP_MODE_OPTIONS.forEach { (key, label) ->
            Row(verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.clickable { toggle(key, key !in modes) }) {
                Checkbox(checked = key in modes, onCheckedChange = { on -> toggle(key, on) })
                Column {
                    Text(label, style = MaterialTheme.typography.bodyMedium)
                    Text(loopModeDescription(key), style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        }
        if ("short" in modes) {
            Spacer(Modifier.height(4.dp))
            Text("Loop files under ${s.loopShortSecs}s", style = MaterialTheme.typography.bodySmall)
            Slider(
                value = s.loopShortSecs.toFloat(),
                onValueChange = { v -> vm.prefs.update { it.copy(loopShortSecs = v.toInt()) } },
                valueRange = 1f..60f,
                steps = 59,
            )
        }
        if ("filetype" in modes) {
            Spacer(Modifier.height(4.dp))
            OutlinedTextField(
                value = s.loopFileTypes,
                onValueChange = { v -> vm.prefs.update { it.copy(loopFileTypes = v) } },
                label = { Text("Extensions to loop") },
                placeholder = { Text("gif, webm") },
                supportingText = { Text("Comma separated, with or without the dot.") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth(),
            )
        }
        Text(
            "If Single file or Playlist is on, it wins over the conditional rules.",
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

@Composable
private fun SettingDropdown(
    label: String,
    value: String,
    options: List<OptionInfo>,
    onSelect: (String) -> Unit,
    overridden: Boolean = false,
) {
    var expanded by remember { mutableStateOf(false) }
    val selected = options.firstOrNull { it.value == value }
    Column(Modifier.fillMaxWidth()) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(label, style = MaterialTheme.typography.bodyMedium)
            if (overridden) {
                Spacer(Modifier.width(6.dp))
                TagChip("Modified")
            }
        }
        Spacer(Modifier.height(4.dp))
        Box {
            OutlinedButton(onClick = { expanded = true }, modifier = Modifier.fillMaxWidth()) {
                Text(selected?.label ?: value, modifier = Modifier.weight(1f))
                Text("▾")
            }
            DropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
                options.forEach { option ->
                    DropdownMenuItem(
                        text = {
                            Column {
                                Text(option.label)
                                Text(
                                    option.description,
                                    style = MaterialTheme.typography.labelSmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                )
                            }
                        },
                        onClick = {
                            onSelect(option.value)
                            expanded = false
                        },
                    )
                }
            }
        }
        if (selected != null) {
            Spacer(Modifier.height(4.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                selected.tags.forEach { TagChip(it) }
            }
            Spacer(Modifier.height(2.dp))
            Text(
                selected.description,
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        Spacer(Modifier.height(8.dp))
    }
}

@Composable
private fun TagChip(text: String) {
    val tint = TagColors.colorFor(text)
    Surface(
        shape = RoundedCornerShape(50),
        color = tint.copy(alpha = 0.16f),
    ) {
        Text(
            text,
            style = MaterialTheme.typography.labelSmall,
            color = tint,
            modifier = Modifier.padding(horizontal = 8.dp, vertical = 2.dp),
        )
    }
}

@Composable
fun StatChip(text: String) {
    Surface(
        shape = RoundedCornerShape(50),
        color = MaterialTheme.colorScheme.surfaceVariant,
    ) {
        Text(
            text,
            style = MaterialTheme.typography.labelSmall,
            modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp),
        )
    }
}
