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

/** Windows-style tri-state box: unchecked, filled square, or checked. */
@Composable
internal fun TriStateBox(count: Int, total: Int, onClick: () -> Unit) {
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
internal fun BackupTab(vm: AppViewModel, onMessage: (String) -> Unit) {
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

