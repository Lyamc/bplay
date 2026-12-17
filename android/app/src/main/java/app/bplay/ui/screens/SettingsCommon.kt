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

// ---------------------------------------------------------------- shared rows

@Composable
internal fun SwitchRow(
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

internal data class OptionInfo(
    val value: String,
    val description: String,
    val tags: List<String> = emptyList(),
    val label: String = value,
)

internal val END_ACTIONS = listOf(
    OptionInfo("auto", "Play the next item; stop at the end of the queue.", listOf("default", "next")),
    OptionInfo("return", "Go back to the previous screen when the video finishes.", listOf("back")),
    OptionInfo("ask", "Show Replay / Next / Loop / Done buttons on screen.", listOf("buttons", "choose")),
    OptionInfo("idle", "Hold on the last frame and do nothing.", listOf("still", "pause")),
    OptionInfo("loop", "Restart the same video from the first frame.", listOf("repeat", "file")),
    OptionInfo("loop-playlist", "Kiosk mode: loop the whole queue forever.", listOf("kiosk", "repeat")),
)

internal val CACHE_REFRESH_MODES = listOf(
    OptionInfo("bursty", "Fill as fast as the network allows; best for Wi-Fi and mobile.", listOf("default", "fast")),
    OptionInfo("smooth", "Hold the read-ahead buffer. The rate ramps like cruise control.", listOf("steady", "paced")),
)

internal val CHIP_PERSIST = listOf(
    OptionInfo("file", "Remember the change for this video only.", listOf("per file")),
    OptionInfo("session", "Keep the change until you leave the player, then use the default again.", listOf("default")),
    OptionInfo("permanent", "Save the change as the new default. The chip stays plain.", listOf("saved")),
)

internal val BROWSE_VIEWS = listOf(
    OptionInfo("auto", "Intelligent: large cards for media folders, compact list otherwise.", listOf("default", "smart")),
    OptionInfo("list", "Compact list with a small thumbnail and one-line names.", listOf("compact")),
    OptionInfo("cards", "Large card grid with two-line titles, date and size.", listOf("grid", "large")),
)

internal val BROWSE_NAME_MODES = listOf(
    OptionInfo("scroll", "Slide through a long name, pause, then slide back.", listOf("default")),
    OptionInfo("wrap", "Show the whole name on extra lines. Shrinks only when a line still will not fit.", listOf("tall")),
    OptionInfo("middle", "Keep the start and the end. Leave the middle out.", listOf("ellipsis")),
    OptionInfo("cycle", "Show the ends, then the middle. Hold each for 3 seconds.", listOf("animate")),
)

internal val NOW_PLAYING_MODES = listOf(
    OptionInfo("thumbnail", "Show a captured frame; saved on pause and periodically.", listOf("still", "image")),
    OptionInfo("mini-player", "Embed the live video surface like the preview.", listOf("live", "video")),
)

internal val NETWORK_CACHE_MODES = listOf(
    OptionInfo("low-latency", "No buffering; lowest delay, may stutter.", listOf("fast", "low")),
    OptionInfo("normal", "Balanced caching (mpv default).", listOf("default")),
    OptionInfo("large", "Big cache; smoothest playback on unreliable networks.", listOf("quality")),
    OptionInfo("custom", "Use your own read-ahead and bandwidth values.", listOf("manual")),
)

/** Read-ahead applied when a preset is chosen (Custom keeps the user's value). */
internal fun presetReadAhead(mode: String): Float = when (mode) {
    "low-latency" -> 1f
    "normal" -> 3f
    "large" -> 8f
    else -> 3f
}

internal val MINI_DOCK_MODES = listOf(
    OptionInfo("bottom", "Above the navigation bar (default).", listOf("default"), "Bottom"),
    OptionInfo("top", "Below the status bar.", emptyList(), "Top"),
)

internal val RESUME_MODES = listOf(
    OptionInfo("always", "Jump straight to the saved position when opening a file (default).",
        listOf("automatic", "default"), "Always"),
    OptionInfo("ask", "Offer Resume / Play from start when a saved position exists.",
        listOf("default", "prompt"), "Ask"),
    OptionInfo("never", "Always start a file from the beginning.", listOf("off"), "Never"),
)

internal val LOOP_MODE_OPTIONS = listOf(
    "filetype" to "Yes (by file type)",
    "short" to "Yes (by length)",
    "file" to "Yes (single file)",
    "playlist" to "Yes (playlist)",
)

internal fun loopModeDescription(key: String): String = when (key) {
    "filetype" -> "Loop files whose extension is in the list below."
    "short" -> "Loop files shorter than the duration below."
    "file" -> "Always loop the current file (mpv loop-file)."
    "playlist" -> "Loop the whole queue (mpv loop-playlist)."
    else -> ""
}

internal val STARTUP_SCREENS = listOf(
    OptionInfo("home", "Open the Home screen (shares, recents).", listOf("default")),
    OptionInfo("now-playing", "Open the player if media is loaded, otherwise Home.", listOf("media")),
    OptionInfo("library", "Open the Library view.", listOf("network")),
)

internal val LYRIC_POSITIONS = listOf(
    OptionInfo("bottom", "Near the bottom of the display.", listOf("default")),
    OptionInfo("center", "Centred vertically.", listOf("balanced")),
    OptionInfo("top", "Near the top of the display.", listOf("custom")),
)

internal val LYRIC_ALIGNS = listOf(
    OptionInfo("center", "Centred text.", listOf("default")),
    OptionInfo("start", "Left-aligned.", listOf("custom")),
    OptionInfo("end", "Right-aligned.", listOf("custom")),
)

internal val SUB_TRACK_POLICIES = listOf(
    OptionInfo("container", "Follow the container's default subtitle track.", listOf("default")),
    OptionInfo("best-lang", "Choose a track in the default subtitle language.", listOf("quality")),
    OptionInfo("none", "No subtitles by default.", listOf("off")),
)

internal val MUSIC_VISUALIZERS = listOf(
    OptionInfo("none", "No visualizer — just cover art and lyrics.", listOf("default")),
    OptionInfo("bars", "Live FFT level bars tapped from libmpv.", listOf("fast", "live")),
    OptionInfo("wave", "Live waveform captured from libmpv.", listOf("smooth", "live")),
    OptionInfo("spectrogram", "Scrolling colour spectrogram of the live FFT.", listOf("colour", "live")),
    OptionInfo("meter", "Live output-level meter.", listOf("precise", "live")),
    OptionInfo("shader", "GLSL shader driven by live bands, level and optional lyrics.", listOf("custom", "heavy")),
)

internal val DEFAULT_VISUALIZER_SHADER = """
precision mediump float;
uniform float u_time;
uniform float u_level;
uniform float u_bass;
uniform float u_mid;
uniform float u_treble;
uniform float u_bands[32];
uniform vec2 u_resolution;
uniform sampler2D u_lyric;
uniform float u_lyric_alpha;
void main() {
    vec2 uv = gl_FragCoord.xy / u_resolution.xy;
    vec2 c = uv - 0.5;
    float d = length(c);
    float t = max(0.0, 1.0 - d * 1.8);
    float bands = (u_bands[2] + u_bands[8] + u_bands[14] + u_bands[20] + u_bands[26]) * 0.2;
    float r = 0.18 + 0.22 * u_level + 0.10 * u_bass + 0.08 * bands;
    float v = smoothstep(r, r - 0.06, d);
    vec3 col = vec3(v * (0.25 + uv.x), v * (0.35 + 0.4 * u_mid), v * (0.55 + 0.4 * u_treble));
    vec4 lyr = texture2D(u_lyric, vec2(uv.x, 1.0 - uv.y)) * u_lyric_alpha;
    col = mix(col, lyr.rgb, lyr.a * 0.65);
    gl_FragColor = vec4(col + lyr.rgb * lyr.a * 0.35, 1.0);
}
""".trimIndent()

internal val AUDIO_TRACK_POLICIES = listOf(
    OptionInfo("container", "Follow the container's default audio track.", listOf("default")),
    OptionInfo("best-lang", "Pick the highest-quality track in your preferred language.", listOf("quality")),
    OptionInfo("best-any", "Pick the highest-quality track regardless of language.", listOf("quality", "fast")),
    OptionInfo("none", "No audio (silent).", listOf("off")),
)

internal val AUDIO_COMPRESSION = listOf(
    OptionInfo("off", "No dynamic range processing.", listOf("default")),
    OptionInfo("acompressor", "Compress peaks for more even volume.", listOf("quiet")),
    OptionInfo("acontrast", "Simple compression/expansion of dynamics.", listOf("balanced")),
    OptionInfo("adrc", "Spectral dynamic range control.", listOf("quality")),
)

internal val AUDIO_CHANNELS = listOf(
    OptionInfo("auto-safe", "Use the source layout (safe downmix).", listOf("default")),
    OptionInfo("stereo", "Downmix to stereo (e.g. 5.1 → 2.0).", listOf("downmix")),
    OptionInfo("mono", "Downmix everything to mono.", listOf("downmix", "efficient")),
)

internal val SEEK_MODES = listOf(
    OptionInfo("keyframe", "Fast seek to the nearest keyframe. May land slightly off.", listOf("fast")),
    OptionInfo("exact", "Frame-exact seek. Slower but precise.", listOf("precise", "heavy")),
    OptionInfo("chapter", "Jump to the previous/next chapter mark.", listOf("chapters")),
)

internal val HWDECS = listOf(
    OptionInfo("off", "Software decoding. Most compatible; highest CPU and battery use.", listOf("compatible", "cpu")),
    OptionInfo("auto-safe", "Hardware only for known-safe codecs. Recommended.", listOf("default", "balanced")),
    OptionInfo("auto", "Try hardware for everything. Fastest, but a bad driver can glitch.", listOf("fast")),
    OptionInfo("mediacodec", "Android MediaCodec path. Lowest power on phones.", listOf("android", "efficient")),
)

internal val UPSCALERS = listOf(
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

internal val DOWNSCALERS = listOf(
    OptionInfo("bilinear", "Fast and soft; avoids shimmer.", listOf("fast", "soft")),
    OptionInfo("bicubic", "Smooth, balanced downscale.", listOf("balanced")),
    OptionInfo("spline36", "Sharp with low ringing; good default.", listOf("sharp", "balanced")),
    OptionInfo("lanczos", "Sharpest; may shimmer or ring.", listOf("sharp", "ringing")),
    OptionInfo("ewa_lanczos", "Sharp and balanced; heavier.", listOf("sharp", "heavy")),
)

internal val DITHERS = listOf(
    OptionInfo("fruit", "Fruit ordered dithering; mpv default and best balance.", listOf("default")),
    OptionInfo("no", "Off; may show banding in gradients.", listOf("fast")),
    OptionInfo("ordered", "Fixed pattern; cheap and stable.", listOf("fast")),
    OptionInfo("error-diffusion", "Highest quality; most GPU.", listOf("quality", "heavy")),
)

internal val TSCALES = listOf(
    OptionInfo("mitchell", "Soft, no ringing; safe default.", listOf("default", "soft")),
    OptionInfo("linear", "Simple blend; cheapest.", listOf("fast")),
    OptionInfo("oversample", "Repeats frames; no blending.", listOf("fast", "judder")),
    OptionInfo("cubic", "Smooth with some ringing.", listOf("balanced")),
    OptionInfo("catmull_rom", "Sharper cubic; more ringing.", listOf("sharp")),
    OptionInfo("gaussian", "Soft blur; smooth motion.", listOf("soft")),
    OptionInfo("lanczos", "Sharp; can ghost or ring.", listOf("sharp", "heavy")),
    OptionInfo("spline36", "Sharp with low ringing.", listOf("sharp", "balanced")),
)

internal val VIDEO_SYNCS = listOf(
    OptionInfo("audio", "Audio clock. Safest for normal playback.", listOf("default")),
    OptionInfo("display-resample", "Resamples audio to the display; best for interpolation.", listOf("smooth", "interpolation")),
    OptionInfo("display-vdrop", "Drops video frames to match the display.", listOf("judder")),
    OptionInfo("display-adrop", "Drops audio samples to match the display.", listOf("audio-drop")),
)

internal val TONE_MAPPINGS = listOf(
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

internal val HDR_PEAK_DETECT = listOf(
    OptionInfo("auto", "Let mpv decide based on the video output.", listOf("default")),
    OptionInfo("yes", "Compute the HDR peak dynamically; better highlights, more GPU work.", listOf("quality")),
    OptionInfo("no", "Use the metadata peak only. Fastest.", listOf("fast")),
)

internal val GAMUT_MAPPINGS = listOf(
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

internal val STEREO_LAYOUTS = listOf(
    OptionInfo("auto", "Detect the layout from the file name and metadata.", listOf("default")),
    OptionInfo("sbs", "Side-by-side. Left and right eyes share the frame.", listOf("sbs")),
    OptionInfo("tab", "Top-and-bottom. Eyes are stacked.", listOf("tab")),
    OptionInfo("afr", "Alternate-frame rendering. Eyes take turns each frame.", listOf("afr")),
    OptionInfo("a3d", "Anaglyph 3D. Colour-encoded eyes.", listOf("anaglyph")),
)

internal val STEREO_OUTPUTS = listOf(
    OptionInfo("sbs", "Side-by-side.", listOf("sbs")),
    OptionInfo("tab", "Top-and-bottom.", listOf("tab")),
    OptionInfo("afr", "Alternate-frame rendering.", listOf("afr")),
    OptionInfo("a3d", "Anaglyph 3D.", listOf("anaglyph")),
)

internal val STEREO_EYES = listOf(
    OptionInfo("left", "Left eye, or the top eye.", listOf("default")),
    OptionInfo("right", "Right eye, or the bottom eye.", listOf("eye")),
)

internal val STEREO_PACKING = listOf(
    OptionInfo("auto", "Half for a normal frame, full when it is very wide or tall.", listOf("default")),
    OptionInfo("half", "Each eye is squeezed into half of the frame.", listOf("packed")),
    OptionInfo("full", "Each eye keeps its own pixels.", listOf("full")),
)

internal val STEREO_ANAGLYPH = listOf(
    OptionInfo("red-cyan", "Red left eye, cyan right eye.", listOf("default")),
    OptionInfo("green-magenta", "Green left eye, magenta right eye.", listOf("glasses")),
    OptionInfo("red-blue", "Red left eye, blue right eye.", listOf("glasses")),
    OptionInfo("red-green", "Red left eye, green right eye.", listOf("glasses")),
)

internal val OUTPUT_LEVELS = listOf(
    OptionInfo("auto", "Let mpv pick limited or full range.", listOf("default")),
    OptionInfo("limited", "Video range 16-235 (TV).", listOf("tv")),
    OptionInfo("full", "Full range 0-255 (PC).", listOf("pc")),
)

internal val BACKUP_MODES = listOf(
    OptionInfo("merge", "Add new items, refresh matching ones, keep everything else.", listOf("recommended"), "Merge"),
    OptionInfo("overwrite", "Replace this whole group with what is in the backup.", emptyList(), "Overwrite"),
    OptionInfo("skip", "Leave this group exactly as it is.", emptyList(), "Skip"),
)

internal data class BackupGroupDef(val label: String, val categories: List<BackupCategory>)

internal val BACKUP_GROUPS = listOf(
    BackupGroupDef("Network Configuration", listOf(BackupCategory.SHARES, BackupCategory.NETWORK)),
    BackupGroupDef("App Configuration", listOf(
        BackupCategory.PREFERENCES, BackupCategory.PROFILES,
        BackupCategory.FAVOURITES, BackupCategory.PER_FILE,
    )),
    BackupGroupDef("User History", listOf(
        BackupCategory.HISTORY, BackupCategory.PROGRESS, BackupCategory.PLAYLIST,
    )),
)

@Composable
internal fun LoopModesRow(s: Settings, vm: AppViewModel) {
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
internal fun SettingDropdown(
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
internal fun TagChip(text: String) {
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
