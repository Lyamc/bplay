package app.bplay.ui.screens

import android.content.Intent
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Folder
import androidx.compose.material.icons.filled.PhoneAndroid
import androidx.compose.material.icons.filled.Storage
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.bplay.AppViewModel
import app.bplay.data.Entry
import app.bplay.data.LibraryFolder
import app.bplay.data.LocalMedia
import app.bplay.data.MediaLibrary
import app.bplay.data.NetworkProbe
import java.util.UUID

@Composable
fun LibraryEditorDialog(
    vm: AppViewModel,
    existing: MediaLibrary?,
    onDismiss: () -> Unit,
) {
    val context = LocalContext.current
    var name by remember(existing) { mutableStateOf(existing?.name.orEmpty()) }
    var kind by remember(existing) { mutableStateOf(existing?.kind ?: "mixed") }
    var folders by remember(existing) { mutableStateOf(existing?.folders ?: emptyList()) }
    var showNetworkPicker by remember { mutableStateOf(false) }

    val phoneFolderLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.OpenDocumentTree(),
    ) { treeUri ->
        if (treeUri != null) {
            runCatching {
                context.contentResolver.takePersistableUriPermission(
                    treeUri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION,
                )
            }
            val label = LocalMedia.treeDisplayLabel(context, treeUri)
            val uriStr = treeUri.toString()
            if (folders.none { it.uri == uriStr }) {
                folders = folders + LibraryFolder(uriStr, label)
            }
        }
    }

    val preview = MediaLibrary(id = "tmp", name = "tmp", folders = folders)
    val netConns = preview.networkConnectionCount
    val locCount = preview.localFolderCount
    val headerText = when {
        folders.isEmpty() -> "Paths (0)"
        netConns > 0 && locCount > 0 ->
            "Paths (${folders.size}) · $netConns network ${if (netConns == 1) "connection" else "connections"} + $locCount on phone"
        netConns > 0 ->
            "Paths (${folders.size}) · $netConns network ${if (netConns == 1) "connection" else "connections"}"
        else -> "Paths (${folders.size}) · on phone"
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(if (existing == null) "Create Library" else "Edit ${existing.name}") },
        text = {
            Column(Modifier.fillMaxWidth()) {
                OutlinedTextField(
                    value = name,
                    onValueChange = { name = it },
                    label = { Text("Library name") },
                    placeholder = { Text("Movies, Shows, Music…") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
                Spacer(Modifier.height(8.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    listOf("mixed" to "Mixed", "video" to "Video", "audio" to "Audio").forEach { (k, lbl) ->
                        FilterChip(
                            selected = kind == k,
                            onClick = { kind = k },
                            label = { Text(lbl) },
                        )
                    }
                }
                Spacer(Modifier.height(8.dp))
                Text(
                    headerText,
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.primary,
                )
                Spacer(Modifier.height(4.dp))
                if (folders.isEmpty()) {
                    Text(
                        "Add folders from your phone or network shares below.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                } else {
                    LazyColumn(Modifier.fillMaxWidth().heightIn(max = 170.dp)) {
                        items(folders, key = { it.uri }) { f ->
                            Row(
                                modifier = Modifier.fillMaxWidth().padding(vertical = 2.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Icon(
                                    if (f.isLocal) Icons.Filled.PhoneAndroid else Icons.Filled.Folder,
                                    contentDescription = null,
                                    tint = MaterialTheme.colorScheme.primary,
                                    modifier = Modifier.size(16.dp),
                                )
                                Spacer(Modifier.width(6.dp))
                                Text(
                                    f.label,
                                    modifier = Modifier.weight(1f),
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    style = MaterialTheme.typography.bodyMedium,
                                )
                                IconButton(
                                    onClick = { folders = folders.filterNot { it.uri == f.uri } },
                                    modifier = Modifier.size(28.dp),
                                ) {
                                    Icon(Icons.Filled.Close, contentDescription = "Remove", modifier = Modifier.size(16.dp))
                                }
                            }
                            HorizontalDivider(color = MaterialTheme.colorScheme.outline.copy(alpha = 0.35f))
                        }
                    }
                }
                Spacer(Modifier.height(10.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedButton(
                        onClick = { phoneFolderLauncher.launch(null) },
                        modifier = Modifier.weight(1f),
                    ) {
                        Text("+ Phone", maxLines = 1)
                    }
                    OutlinedButton(
                        onClick = { showNetworkPicker = true },
                        modifier = Modifier.weight(1f),
                    ) {
                        Text("+ Network", maxLines = 1)
                    }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = {
                val updated = MediaLibrary(
                    id = existing?.id ?: ("lib-" + UUID.randomUUID().toString().take(8)),
                    name = name.trim().ifBlank { "My Library" },
                    kind = kind,
                    folders = folders,
                )
                vm.saveLibrary(updated)
                onDismiss()
            }) { Text("Save") }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text("Cancel") }
        },
    )

    if (showNetworkPicker) {
        NetworkPathPickerDialog(
            vm = vm,
            selected = folders,
            onToggle = { chosen ->
                folders = if (folders.any { it.uri == chosen.uri }) {
                    folders.filterNot { it.uri == chosen.uri }
                } else {
                    folders + chosen
                }
            },
            onDismiss = { showNetworkPicker = false },
        )
    }
}

@Composable
private fun NetworkPathPickerDialog(
    vm: AppViewModel,
    selected: List<LibraryFolder>,
    onToggle: (LibraryFolder) -> Unit,
    onDismiss: () -> Unit,
) {
    val shares by vm.shares.collectAsStateWithLifecycle()
    var currentUri by remember { mutableStateOf<String?>(null) }
    var currentLabel by remember { mutableStateOf("Network Shares") }
    var currentShareRoot by remember { mutableStateOf<String?>(null) }
    var currentShareName by remember { mutableStateOf("") }
    var loading by remember { mutableStateOf(false) }
    var subdirs by remember { mutableStateOf<List<Entry>>(emptyList()) }

    LaunchedEffect(currentUri) {
        val u = currentUri ?: return@LaunchedEffect
        loading = true
        subdirs = vm.listSubfolders(u)
        loading = false
    }

    fun parentOf(uri: String): String? {
        if (uri == currentShareRoot) return null
        val trimmed = uri.trimEnd('/')
        val schemeIdx = trimmed.indexOf("://")
        if (schemeIdx < 0) return null
        val rootSlash = trimmed.indexOf('/', schemeIdx + 3)
        if (rootSlash < 0) return null
        val lastSlash = trimmed.lastIndexOf('/')
        if (lastSlash <= rootSlash) return null
        return trimmed.substring(0, lastSlash + 1)
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = {
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (currentUri != null) {
                    IconButton(
                        onClick = {
                            val up = parentOf(currentUri!!)
                            if (up == null) {
                                currentUri = null
                                currentLabel = "Network Shares"
                            } else {
                                currentUri = up
                                val rel = up.removePrefix(currentShareRoot.orEmpty()).trim('/')
                                currentLabel = if (rel.isEmpty()) currentShareName
                                else "$currentShareName/${Uri.decode(rel)}"
                            }
                        },
                        modifier = Modifier.size(30.dp),
                    ) {
                        Icon(Icons.Filled.ArrowUpward, contentDescription = "Up", modifier = Modifier.size(18.dp))
                    }
                    Spacer(Modifier.width(6.dp))
                }
                Text(currentLabel, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        },
        text = {
            if (currentUri == null) {
                if (shares.isEmpty()) {
                    Text("No saved shares yet. Add a share under Browse Network first.")
                } else {
                    LazyColumn(Modifier.heightIn(max = 280.dp)) {
                        items(shares, key = { it.id }) { sh ->
                            val path = sh.path.trim('/')
                            val uri = "${sh.scheme}://${sh.id}/" + if (path.isEmpty()) "" else "$path/"
                            val added = selected.any { it.uri == uri }
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clickable {
                                        currentUri = uri
                                        currentShareRoot = uri
                                        currentShareName = sh.name
                                        currentLabel = sh.name
                                    }
                                    .padding(vertical = 8.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Icon(Icons.Filled.Storage, contentDescription = null, tint = MaterialTheme.colorScheme.primary)
                                Spacer(Modifier.width(10.dp))
                                Column(Modifier.weight(1f)) {
                                    Text(sh.name, style = MaterialTheme.typography.bodyLarge)
                                    Text(
                                        "${NetworkProbe.protocolGroup(sh.scheme)} · ${sh.displayHost}",
                                        style = MaterialTheme.typography.labelSmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    )
                                }
                                IconButton(onClick = { onToggle(LibraryFolder(uri, sh.name)) }) {
                                    Icon(
                                        if (added) Icons.Filled.Check else Icons.Filled.Add,
                                        contentDescription = if (added) "Added" else "Add",
                                    )
                                }
                            }
                            HorizontalDivider(color = MaterialTheme.colorScheme.outline.copy(alpha = 0.35f))
                        }
                    }
                }
            } else if (loading) {
                Row(
                    modifier = Modifier.fillMaxWidth().padding(20.dp),
                    horizontalArrangement = Arrangement.Center,
                ) {
                    CircularProgressIndicator(Modifier.size(24.dp), strokeWidth = 2.dp)
                }
            } else {
                LazyColumn(Modifier.heightIn(max = 280.dp)) {
                    if (subdirs.isEmpty()) {
                        item {
                            Text(
                                "No subfolders here — tap Add Here below to select it.",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.padding(vertical = 8.dp),
                            )
                        }
                    }
                    items(subdirs, key = { it.uri }) { dir ->
                        val dirLabel = "$currentLabel/${dir.name}"
                        val added = selected.any { it.uri == dir.uri }
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clickable {
                                    currentUri = dir.uri
                                    currentLabel = dirLabel
                                }
                                .padding(vertical = 8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Icon(Icons.Filled.Folder, contentDescription = null, tint = MaterialTheme.colorScheme.primary)
                            Spacer(Modifier.width(10.dp))
                            Text(
                                dir.name,
                                modifier = Modifier.weight(1f),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                            IconButton(onClick = { onToggle(LibraryFolder(dir.uri, dirLabel)) }) {
                                Icon(
                                    if (added) Icons.Filled.Check else Icons.Filled.Add,
                                    contentDescription = if (added) "Added" else "Add",
                                )
                            }
                        }
                        HorizontalDivider(color = MaterialTheme.colorScheme.outline.copy(alpha = 0.35f))
                    }
                }
            }
        },
        confirmButton = {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                val cur = currentUri
                if (cur != null) {
                    val curAdded = selected.any { it.uri == cur }
                    TextButton(onClick = { onToggle(LibraryFolder(cur, currentLabel)) }) {
                        Text(if (curAdded) "Remove Here" else "+ Add Here")
                    }
                }
                TextButton(onClick = onDismiss) { Text("Done") }
            }
        },
    )
}
