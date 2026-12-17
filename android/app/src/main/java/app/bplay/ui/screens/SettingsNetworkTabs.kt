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

// ---------------------------------------------------------------- Subtitles tab

@Composable
internal fun SubtitleTab(vm: AppViewModel, s: Settings, subText: String,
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
internal fun NetworkTab(vm: AppViewModel, s: Settings, core: CoreUiState,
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

    SectionLabel("SMB AUTHENTICATION")
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(14.dp)) {
            SwitchRow("Allow NTLMv1 fallback",
                "Retry SMB2 authentication with NTLMv1 if NTLMv2 is rejected. Insecure; off by default.",
                s.allowNtlmv1,
                { v -> vm.prefs.update { it.copy(allowNtlmv1 = v) } })
            Text(
                "SMB1 servers are not supported by the native SMB2/SMB3 stream client. " +
                    "NTLMv1 changes apply when the core restarts and should only be enabled " +
                    "for legacy servers that require it.",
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
                "When enabled, a Cast button appears on the player and home screen. " +
                    "Direct HTTP(S) URLs are sent to the renderer; local files/content and " +
                    "SMB/FTP/authenticated WebDAV streams are bridged through a temporary " +
                    "LAN HTTP URL using the native stream tokens.",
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
@Composable
internal fun LibraryTab(vm: AppViewModel, s: app.bplay.data.Settings) {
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

