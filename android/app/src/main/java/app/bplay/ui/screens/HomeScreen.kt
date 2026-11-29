package app.bplay.ui.screens

import android.content.Intent
import app.bplay.data.DisplayNames
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.FolderOpen
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.QueueMusic
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.Storage
import androidx.compose.material.icons.filled.Wifi
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.bplay.AppViewModel
import app.bplay.data.CorePhase
import app.bplay.data.DiscoverHost
import app.bplay.data.Favourite
import app.bplay.data.Entry
import app.bplay.data.HistoryItem
import app.bplay.data.Share
import app.bplay.data.ShareDraft
import app.bplay.data.kindForName
import app.bplay.ui.PlayerSurfaceSlot
import app.bplay.ui.components.Thumbnail
import app.bplay.ui.components.formatTime
import app.bplay.ui.components.formatSize
import java.util.Locale

@OptIn(ExperimentalMaterial3Api::class, ExperimentalFoundationApi::class)
@Composable
fun HomeScreen(vm: AppViewModel) {
    BackHandler { vm.goBack() }
    val core by vm.coreState.collectAsStateWithLifecycle()
    val shares by vm.shares.collectAsStateWithLifecycle()
    val resolvedIps by vm.resolvedIps.collectAsStateWithLifecycle()
    val history by vm.history.collectAsStateWithLifecycle()
    val favourites by vm.favourites.collectAsStateWithLifecycle()
    val hosts by vm.hosts.collectAsStateWithLifecycle()
    val discovering by vm.discovering.collectAsStateWithLifecycle()
    val queue by vm.queue.collectAsStateWithLifecycle()
    val playerState by vm.controller.state.collectAsStateWithLifecycle()
    val settings by vm.prefs.settings.collectAsStateWithLifecycle()
    val currentItem = queue.current
    val context = LocalContext.current

    var showDialog by remember { mutableStateOf(false) }
    var editDraft by remember { mutableStateOf(ShareDraft()) }
    var isEdit by remember { mutableStateOf(false) }
    var editingId by remember { mutableStateOf<String?>(null) }
    var deleteTarget by remember { mutableStateOf<Share?>(null) }
    var confirmDeleteShare by remember { mutableStateOf<Share?>(null) }
    var showDiscover by remember { mutableStateOf(false) }
    var addHostPrefill by remember { mutableStateOf<DiscoverHost?>(null) }

    val filePicker = rememberLauncherForActivityResult(
        ActivityResultContracts.OpenDocument(),
    ) { uri: Uri? ->
        if (uri != null) {
            runCatching {
                context.contentResolver.takePersistableUriPermission(
                    uri, Intent.FLAG_GRANT_READ_URI_PERMISSION,
                )
            }
            val name = app.bplay.data.LocalMedia.displayName(context, uri)
                ?: "Local media"
            vm.playEntry(
                Entry(
                    name = name,
                    uri = uri.toString(),
                    dir = false,
                    size = app.bplay.data.LocalMedia.sizeOf(context, uri),
                    kind = kindForName(name),
                ),
            )
        }
    }

    val folderPicker = rememberLauncherForActivityResult(
        ActivityResultContracts.OpenDocumentTree(),
    ) { uri: Uri? ->
        if (uri != null) vm.openLocalTree(uri)
    }

    LaunchedEffect(showDiscover, hosts) {
        if (showDiscover && hosts.isNotEmpty()) {
            // keep dialog open
        }
    }

    Scaffold(
        containerColor = MaterialTheme.colorScheme.background,
        contentWindowInsets = WindowInsets(0, 0, 0, 0),
        topBar = {
            TopAppBar(
                windowInsets = WindowInsets(0, 0, 0, 0),
                title = {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text("bplay", fontWeight = FontWeight.SemiBold)
                        Spacer(Modifier.width(10.dp))
                        val dot = when (core.phase) {
                            CorePhase.Online -> MaterialTheme.colorScheme.primary
                            CorePhase.Starting -> MaterialTheme.colorScheme.onSurfaceVariant
                            CorePhase.Offline -> MaterialTheme.colorScheme.error
                        }
                        Box(
                            Modifier
                                .size(8.dp)
                                .clip(RoundedCornerShape(50))
                                .background(dot),
                        )
                    }
                },
                colors = TopAppBarDefaults.topAppBarColors(
                    containerColor = MaterialTheme.colorScheme.background,
                ),
                actions = {
                    if (settings.castEnabled) {
                        CastButton(vm)
                    }
                    IconButton(onClick = { vm.refreshShares(); vm.refreshHistory() }) {
                        Icon(Icons.Filled.Refresh, contentDescription = "Refresh")
                    }
                    IconButton(onClick = { vm.openSettings() }) {
                        Icon(Icons.Filled.Settings, contentDescription = "Settings")
                    }
                },
            )
        },
    ) { padding ->
        LazyColumn(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .padding(horizontal = 16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            if (currentItem != null) {
                item {
                    NowPlayingCard(
                        title = currentItem.title,
                        playing = playerState.playing && !playerState.paused,
                        position = playerState.position,
                        duration = playerState.duration,
                        mode = settings.nowPlayingMode,
                        thumbnail = vm.nowPlayingThumbnail(),
                        kind = kindForName(currentItem.title),
                        key = currentItem.uri,
                        onOpen = { vm.showPlayer() },
                        onClose = { vm.leavePlayer() },
                    )
                }
            }
            if (core.phase != CorePhase.Online) {
                item {
                    Surface(
                        color = if (core.phase == CorePhase.Offline)
                            MaterialTheme.colorScheme.error.copy(alpha = 0.16f)
                        else MaterialTheme.colorScheme.surfaceVariant,
                        shape = RoundedCornerShape(10.dp),
                    ) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(12.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Icon(
                                Icons.Filled.Wifi,
                                contentDescription = null,
                                tint = if (core.phase == CorePhase.Offline)
                                    MaterialTheme.colorScheme.error
                                else MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.size(18.dp),
                            )
                            Spacer(Modifier.width(10.dp))
                            Column {
                                Text(
                                    text = if (core.phase == CorePhase.Offline)
                                        "core offline — network shares unavailable"
                                    else "starting core…",
                                    style = MaterialTheme.typography.bodyMedium,
                                )
                                if (core.error != null) {
                                    Text(
                                        core.error!!,
                                        style = MaterialTheme.typography.labelMedium,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    )
                                }
                            }
                            Spacer(Modifier.weight(1f))
                            if (core.phase == CorePhase.Offline) {
                                TextButton(onClick = { vm.startCore() }) { Text("Retry") }
                            } else {
                                CircularProgressIndicator(
                                    modifier = Modifier.size(18.dp),
                                    strokeWidth = 2.dp,
                                )
                            }
                        }
                    }
                }
            }

            item {
                Card(
                    colors = CardDefaults.cardColors(
                        containerColor = MaterialTheme.colorScheme.surface,
                    ),
                ) {
                    Column(Modifier.padding(16.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Icon(
                                Icons.Filled.FolderOpen,
                                contentDescription = null,
                                tint = MaterialTheme.colorScheme.primary,
                            )
                            Spacer(Modifier.width(10.dp))
                            Text("Local files", style = MaterialTheme.typography.titleMedium)
                        }
                        Spacer(Modifier.height(6.dp))
                        Text(
                            "Play a file from device storage, or browse a folder.",
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Spacer(Modifier.height(12.dp))
                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            Button(onClick = {
                                filePicker.launch(arrayOf("video/*", "audio/*", "application/octet-stream"))
                            }) {
                                Icon(Icons.Filled.PlayArrow, contentDescription = null)
                                Spacer(Modifier.width(6.dp))
                                Text("Open file")
                            }
                            OutlinedButton(onClick = { folderPicker.launch(null) }) {
                                Text("Open folder")
                            }
                        }
                        if (vm.prefs.localTreeUri != null) {
                            Spacer(Modifier.height(8.dp))
                            TextButton(onClick = { vm.reopenLocalTree() }) {
                                Text("Browse last folder")
                            }
                        }
                    }
                }
            }

            item {
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Card(
                        modifier = Modifier
                            .weight(1f)
                            .combinedClickable(
                                onClick = { vm.openLibrary() },
                                onLongClick = {},
                            ),
                        colors = CardDefaults.cardColors(
                            containerColor = MaterialTheme.colorScheme.surface,
                        ),
                    ) {
                        Column(Modifier.padding(14.dp)) {
                            Icon(
                                Icons.Filled.QueueMusic,
                                contentDescription = null,
                                tint = MaterialTheme.colorScheme.primary,
                            )
                            Spacer(Modifier.height(8.dp))
                            Text("Library", style = MaterialTheme.typography.titleMedium)
                            Text(
                                "Video, audio, playlists",
                                style = MaterialTheme.typography.labelMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                    Card(
                        modifier = Modifier
                            .weight(1f)
                            .combinedClickable(
                                onClick = {
                                    editDraft = ShareDraft()
                                    isEdit = false
                                    editingId = null
                                    showDialog = true
                                },
                                onLongClick = {},
                            ),
                        colors = CardDefaults.cardColors(
                            containerColor = MaterialTheme.colorScheme.surface,
                        ),
                    ) {
                        Column(Modifier.padding(14.dp)) {
                            Icon(
                                Icons.Filled.Add,
                                contentDescription = null,
                                tint = MaterialTheme.colorScheme.primary,
                            )
                            Spacer(Modifier.height(8.dp))
                            Text("Add SMB share", style = MaterialTheme.typography.titleMedium)
                            Text(
                                "SMB, FTP or WebDAV",
                                style = MaterialTheme.typography.labelMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                    Card(
                        modifier = Modifier
                            .weight(1f)
                            .combinedClickable(
                                onClick = {
                                    showDiscover = true
                                    vm.discover()
                                },
                                onLongClick = {},
                            ),
                        colors = CardDefaults.cardColors(
                            containerColor = MaterialTheme.colorScheme.surface,
                        ),
                    ) {
                        Column(Modifier.padding(14.dp)) {
                            Icon(
                                Icons.Filled.Storage,
                                contentDescription = null,
                                tint = MaterialTheme.colorScheme.primary,
                            )
                            Spacer(Modifier.height(8.dp))
                            Text("Discover", style = MaterialTheme.typography.titleMedium)
                            Text(
                                "Find hosts on your LAN",
                                style = MaterialTheme.typography.labelMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                }
            }

            if (shares.isNotEmpty()) {
                item {
                    Text(
                        "SHARES",
                        style = MaterialTheme.typography.labelMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(top = 4.dp),
                    )
                }
                items(shares, key = { "share-${it.id}" }) { share ->
                    Card(
                        modifier = Modifier
                            .fillMaxWidth()
                            .combinedClickable(
                                onClick = {
                                    val root = "${share.scheme}://${share.id}/" +
                                        share.path.trimStart('/')
                                    vm.openBrowser(root, share.name)
                                },
                                onLongClick = { deleteTarget = share },
                            ),
                        colors = CardDefaults.cardColors(
                            containerColor = MaterialTheme.colorScheme.surface,
                        ),
                    ) {
                        Row(
                            modifier = Modifier.padding(14.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Icon(
                                Icons.Filled.Storage,
                                contentDescription = null,
                                tint = MaterialTheme.colorScheme.primary,
                            )
                            Spacer(Modifier.width(12.dp))
                            Column(Modifier.weight(1f)) {
                                Text(share.name, style = MaterialTheme.typography.bodyLarge)
                                Text(
                                    "${share.scheme.uppercase(Locale.US)} · ${share.displayHost}${if (share.share.isNotEmpty()) "/${share.share}" else ""}",
                                    style = MaterialTheme.typography.labelMedium,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                                (resolvedIps[share.id] ?: share.resolvedHost)?.let { ip ->
                                    Text(
                                        "→ $ip",
                                        style = MaterialTheme.typography.labelSmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                }
                                share.user?.takeIf { it.isNotBlank() }?.let { user ->
                                    Text(
                                        "User: $user",
                                        style = MaterialTheme.typography.labelSmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                }
                                Text(
                                    "ID: ${share.id}",
                                    style = MaterialTheme.typography.labelSmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            }
                            IconButton(onClick = { deleteTarget = share }) {
                                Icon(
                                    Icons.Filled.Delete,
                                    contentDescription = "Delete share",
                                    tint = MaterialTheme.colorScheme.onSurfaceVariant,
                                )
                            }
                        }
                    }
                }
            }

            if (favourites.isNotEmpty()) {
                item {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier.padding(top = 4.dp),
                    ) {
                        Icon(
                            Icons.Filled.Star,
                            contentDescription = null,
                            tint = MaterialTheme.colorScheme.primary,
                            modifier = Modifier.size(18.dp),
                        )
                        Spacer(Modifier.width(6.dp))
                        Text(
                            "FAVOURITES",
                            style = MaterialTheme.typography.labelMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
                items(favourites.take(20), key = { "fav-${it.uri}-${it.title}" }) { fav ->
                    FavouriteRow(
                        fav = fav,
                        onOpen = { vm.openFavourite(fav) },
                        onRemove = { vm.removeFavourite(fav) },
                    )
                }
            }

            if (history.isNotEmpty()) {
                item {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier.padding(top = 4.dp),
                    ) {
                        Icon(
                            Icons.Filled.History,
                            contentDescription = null,
                            modifier = Modifier.size(16.dp),
                            tint = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Spacer(Modifier.width(6.dp))
                        Text(
                            "RECENT",
                            style = MaterialTheme.typography.labelMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
                items(history.take(20), key = { "hist-${it.uri}" }) { item ->
                    HistoryRow(
                        item = item,
                        savedThumbnail = vm.historyThumbnail(item),
                        isFav = vm.isFavourite(item.uri, item.title),
                        onToggleFavourite = {
                            vm.toggleFavourite(item.uri, item.title, false, kindForName(item.title))
                        },
                        onClick = { vm.playHistory(item) },
                        onOpenDirectory = { vm.openHistoryDirectory(item) },
                        onPlayFromStart = { vm.playHistoryFromStart(item) },
                        onStartPlaylist = { vm.startPlaylistHere(item.uri, item.title) },
                        onRemove = { vm.removeHistory(item) },
                    )
                }
            }

            item { Spacer(Modifier.height(24.dp)) }
        }
    }

    if (showDialog) {
        ShareDialog(
            initial = editDraft,
            isEdit = isEdit,
            onTest = { draft, cb -> vm.testShare(draft, cb) },
            onSave = { draft ->
                val oldId = editingId
                val finish: (Boolean, String) -> Unit = { ok, msg ->
                    vm.message(msg)
                    if (ok) {
                        showDialog = false
                        editingId = null
                    }
                }
                if (oldId != null && isEdit) {
                    vm.replaceShare(oldId, draft, finish)
                } else {
                    vm.addShare(draft, finish)
                }
            },
            onDismiss = { showDialog = false },
        )
    }

    deleteTarget?.let { share ->
        AlertDialog(
            onDismissRequest = { deleteTarget = null },
            title = { Text(share.name) },
            text = { Text("Edit this share, or remove it from bplay.") },
            confirmButton = {
                TextButton(onClick = {
                    editDraft = ShareDraft.fromShare(share)
                    isEdit = true
                    editingId = share.id
                    deleteTarget = null
                    showDialog = true
                }) { Text("Edit") }
            },
            dismissButton = {
                Row {
                    TextButton(onClick = {
                        deleteTarget = null
                        confirmDeleteShare = share
                    }) {
                        Text("Delete", color = MaterialTheme.colorScheme.error)
                    }
                    TextButton(onClick = { deleteTarget = null }) { Text("Cancel") }
                }
            },
        )
    }

    confirmDeleteShare?.let { share ->
        AlertDialog(
            onDismissRequest = { confirmDeleteShare = null },
            title = { Text("Delete ${share.name}?") },
            text = { Text("This removes the saved connection from bplay. Files on the server are not deleted.") },
            confirmButton = {
                TextButton(onClick = {
                    vm.deleteShare(share)
                    confirmDeleteShare = null
                }) { Text("Delete", color = MaterialTheme.colorScheme.error) }
            },
            dismissButton = {
                TextButton(onClick = { confirmDeleteShare = null }) { Text("Cancel") }
            },
        )
    }

    if (showDiscover) {
        AlertDialog(
            onDismissRequest = { showDiscover = false },
            title = { Text("Discovered hosts") },
            text = {
                Column {
                    if (discovering) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            CircularProgressIndicator(
                                modifier = Modifier.size(18.dp),
                                strokeWidth = 2.dp,
                            )
                            Spacer(Modifier.width(10.dp))
                            Text("Scanning the network…")
                        }
                    } else if (hosts.isEmpty()) {
                        Text("No hosts found. NetBIOS discovery is best-effort.")
                    } else {
                        hosts.forEach { host ->
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(vertical = 6.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Column(Modifier.weight(1f)) {
                                    Text(host.name, style = MaterialTheme.typography.bodyLarge)
                                    Text(
                                        host.addr,
                                        style = MaterialTheme.typography.labelMedium,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    )
                                }
                                Spacer(Modifier.width(4.dp))
                                TextButton(onClick = {
                                    vm.openDiscoveredHost(host)
                                    showDiscover = false
                                }) { Text("Open") }
                                TextButton(onClick = {
                                    addHostPrefill = host
                                    showDiscover = false
                                }) { Text("Add") }
                            }
                            HorizontalDivider(color = MaterialTheme.colorScheme.outline)
                        }
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = { showDiscover = false }) { Text("Close") }
            },
        )
    }

    addHostPrefill?.let { host ->
        ShareDialog(
            initial = ShareDraft(name = host.name, host = host.addr),
            onTest = { draft, cb -> vm.testShare(draft, cb) },
            onSave = { draft ->
                vm.addShare(draft) { ok, msg ->
                    vm.message(msg)
                    if (ok) addHostPrefill = null
                }
            },
            onDismiss = { addHostPrefill = null },
        )
    }
}

@Composable
private fun NowPlayingCard(
    title: String,
    playing: Boolean,
    position: Double,
    duration: Double,
    mode: String,
    thumbnail: java.io.File?,
    kind: String,
    key: String,
    onOpen: () -> Unit,
    onClose: () -> Unit,
) {
    // Not a Card. The live hole uses BlendMode.Clear, and a card graphics
    // layer lets that clear erase the title drawn in the same layer.
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .background(
                MaterialTheme.colorScheme.primary.copy(alpha = 0.12f),
                RoundedCornerShape(12.dp),
            )
            .clickable(onClick = onOpen)
            .padding(12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        when (mode) {
            "mini-player" -> {
                // Live mpv surface, just like the Settings preview but
                // compact. Tapping the card opens the full player.
                Box(
                    Modifier
                        .size(112.dp, 64.dp)
                        .background(androidx.compose.ui.graphics.Color.Black),
                ) {
                    PlayerSurfaceSlot(Modifier.fillMaxSize())
                }
            }
            else -> {
                Thumbnail(
                    url = null,
                    key = key,
                    kind = kind,
                    savedFile = thumbnail,
                    modifier = Modifier.size(112.dp, 64.dp),
                )
            }
        }
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(
                "NOW PLAYING",
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.primary,
            )
            Text(
                DisplayNames.humanize(title),
                style = MaterialTheme.typography.bodyLarge,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                if (playing) "Playing" else "Paused",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            if (duration > 0) {
                Text(
                    "${formatTime(position)} / ${formatTime(maxOf(duration, position))}",
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
        IconButton(onClick = onClose) {
            Icon(
                Icons.Filled.Close,
                contentDescription = "Stop playback",
                tint = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

@Composable
private fun FavouriteRow(
    fav: Favourite,
    onOpen: () -> Unit,
    onRemove: () -> Unit,
) {
    Card(
        modifier = Modifier.fillMaxWidth().clickable { onOpen() },
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
    ) {
        Row(
            modifier = Modifier.padding(12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (fav.kind == "dir") {
                Box(
                    Modifier.size(64.dp, 40.dp).clip(RoundedCornerShape(8.dp))
                        .background(MaterialTheme.colorScheme.surfaceVariant),
                    contentAlignment = Alignment.Center,
                ) {
                    app.bplay.ui.components.KindIcon("dir", Modifier.size(24.dp))
                }
            } else {
                app.bplay.ui.components.Thumbnail(
                    url = null, key = fav.uri, kind = fav.kind,
                    savedFile = null, modifier = Modifier.size(64.dp, 40.dp),
                )
            }
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f)) {
                Text(DisplayNames.humanize(fav.title), style = MaterialTheme.typography.bodyLarge,
                    maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(
                    if (fav.kind == "dir") "Folder" else fav.kind.uppercase(Locale.US),
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            IconButton(onClick = onRemove) {
                Icon(
                    Icons.Filled.Star,
                    contentDescription = "Remove favourite",
                    tint = MaterialTheme.colorScheme.primary,
                )
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun HistoryRow(
    item: HistoryItem,
    savedThumbnail: java.io.File?,
    isFav: Boolean,
    onToggleFavourite: () -> Unit,
    onClick: () -> Unit,
    onOpenDirectory: () -> Unit,
    onPlayFromStart: () -> Unit,
    onStartPlaylist: () -> Unit,
    onRemove: () -> Unit,
) {
    var menu by remember { mutableStateOf(false) }
    Box {
        Card(
            modifier = Modifier
                .fillMaxWidth()
                .combinedClickable(onClick = onClick, onLongClick = { menu = true }),
            colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
        ) {
            Row(
                modifier = Modifier.padding(12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                app.bplay.ui.components.Thumbnail(
                    url = null,
                    key = item.uri,
                    kind = kindForName(item.title),
                    savedFile = savedThumbnail,
                    modifier = Modifier.size(64.dp, 40.dp),
                )
                Spacer(Modifier.width(12.dp))
                Column(Modifier.weight(1f)) {
                    Text(
                        DisplayNames.humanize(item.title),
                        style = MaterialTheme.typography.bodyLarge,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Spacer(Modifier.height(4.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            "${formatTime(item.pos)} / ${formatTime(item.dur)}",
                            style = MaterialTheme.typography.labelMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    Spacer(Modifier.height(4.dp))
                    LinearProgressIndicator(
                        progress = { item.progress },
                        modifier = Modifier.fillMaxWidth().height(3.dp),
                    )
                }
                Spacer(Modifier.width(8.dp))
                Icon(
                    Icons.Filled.PlayArrow,
                    contentDescription = "Play",
                    tint = MaterialTheme.colorScheme.primary,
                )
            }
        }
        DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
            DropdownMenuItem(
                text = { Text("Open directory") },
                leadingIcon = { Icon(Icons.Filled.FolderOpen, contentDescription = null) },
                onClick = {
                    menu = false
                    onOpenDirectory()
                },
            )
            DropdownMenuItem(
                text = { Text("Play from start") },
                leadingIcon = { Icon(Icons.Filled.PlayArrow, contentDescription = null) },
                onClick = {
                    menu = false
                    onPlayFromStart()
                },
            )
            DropdownMenuItem(
                text = { Text("Start playlist here") },
                leadingIcon = { Icon(Icons.Filled.QueueMusic, contentDescription = null) },
                onClick = {
                    menu = false
                    onStartPlaylist()
                },
            )
            DropdownMenuItem(
                text = { Text(if (isFav) "Remove from favourites" else "Add to favourites") },
                leadingIcon = { Icon(Icons.Filled.Star, contentDescription = null) },
                onClick = {
                    menu = false
                    onToggleFavourite()
                },
            )
            DropdownMenuItem(
                text = { Text("Remove from history") },
                leadingIcon = { Icon(Icons.Filled.Delete, contentDescription = null) },
                onClick = {
                    menu = false
                    onRemove()
                },
            )
        }
    }
}
