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

// ---------------------------------------------------------------- Audio tab

@Composable
internal fun AudioTab(vm: AppViewModel, s: Settings, overrides: Set<String>,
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
        title = "Audio preview",
        description = "Live music visualizer and sample styles.",
        expanded = expanded,
        onToggle = onExpand,
    ) { AudioPreview(settings = s, vm = vm, lyrics = vm.lyrics.collectAsStateWithLifecycle().value) }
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
            SwitchRow("Binaural (headphones)",
                "Android headphone spatializer (Virtualizer); works best with headphones.",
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
            Text("Effects process the Android AudioTrack playback session in real time; " +
                "support depends on the device audio effect engine.",
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }

    SectionLabel("MUSIC DISPLAY")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            Text("Shown when playing music in the player and in this preview. " +
                "Visualizers use a real-time tap of libmpv's own AudioTrack session. " +
                "Android requires the microphone permission for its Visualizer API; " +
                "BPlay does not record microphone audio.",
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
                Text("Imported shaders get u_time, u_level, u_bass, u_mid, u_treble, " +
                    "u_bands[32], u_resolution, u_lyric and u_lyric_alpha.",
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

