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

// ---------------------------------------------------------------- Video tab

@Composable
internal fun VideoTab(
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

