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

// ---------------------------------------------------------------- App tab

@Composable
internal fun AppTab(vm: AppViewModel, s: Settings, expanded: Boolean, onExpand: (Boolean) -> Unit, showInline: Boolean = true) {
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
internal fun DelaySlider(label: String, value: Float, onChange: (Float) -> Unit) {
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
internal fun GeneralTab(vm: AppViewModel, s: Settings, expanded: Boolean, onExpand: (Boolean) -> Unit, showInline: Boolean = true) {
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

