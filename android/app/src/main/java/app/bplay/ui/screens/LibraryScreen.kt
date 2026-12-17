package app.bplay.ui.screens

import androidx.activity.compose.BackHandler
import app.bplay.data.DisplayNames
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import app.bplay.ui.LazyListFastScrollbar
import app.bplay.ui.rememberMomentumFlingBehavior
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.FolderOpen
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Star
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.ScrollableTabRow
import androidx.compose.material3.Tab
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.draw.clip
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.bplay.AppViewModel
import app.bplay.data.HistoryItem
import app.bplay.data.MediaItem
import app.bplay.data.MediaMetadata
import app.bplay.data.PlaylistEntry
import app.bplay.data.kindForName
import app.bplay.ui.components.KindIcon
import app.bplay.ui.components.Thumbnail
import app.bplay.ui.components.formatSize
import app.bplay.ui.components.formatTime

private val LIBRARY_TABS = listOf("Libraries", "History", "Playlists", "Favourites")

/**
 * A library of media gathered from playback history and the core's saved
 * playlist, grouped into Video, Audio and Playlists sections. Optionally
 * enriched with metadata from a configured provider or the internet.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun LibraryScreen(vm: AppViewModel) {
    BackHandler { if (!vm.goBack()) vm.backToHome() }
    val history by vm.history.collectAsStateWithLifecycle()
    val playlist by vm.playlist.collectAsStateWithLifecycle()
    val favourites by vm.favourites.collectAsStateWithLifecycle()
    val meta by vm.libraryMeta.collectAsStateWithLifecycle()
    val settings by vm.prefs.settings.collectAsStateWithLifecycle()
    val metadataEnabled = settings.libraryInternetMetadata || settings.libraryMetadataServer.isNotBlank()

    var tab by remember { mutableStateOf(0) }
    var showCreateLibrary by remember { mutableStateOf(false) }
    var editingLibrary by remember { mutableStateOf<app.bplay.data.MediaLibrary?>(null) }
    LaunchedEffect(Unit) { vm.refreshLibrary() }

    // Fetch metadata for everything currently on screen when enabled.
    LaunchedEffect(history, playlist, metadataEnabled) {
        if (!metadataEnabled) return@LaunchedEffect
        (history.map { it.title to kindForName(it.title) } +
            playlist.map { it.title to kindForName(it.title) })
            .distinct()
            .forEach { (title, kind) -> vm.lookupMetadata(title, kind) }
    }

    Scaffold(
        containerColor = MaterialTheme.colorScheme.background,
        contentWindowInsets = WindowInsets(0, 0, 0, 0),
        topBar = {
            TopAppBar(
                windowInsets = WindowInsets(0, 0, 0, 0),
                title = { Text("Libraries") },
                navigationIcon = {
                    IconButton(onClick = { if (!vm.goBack()) vm.backToHome() }) {
                        Icon(Icons.Filled.ArrowBack, contentDescription = "Navigate back")
                    }
                },
                actions = {
                    IconButton(onClick = { showCreateLibrary = true }) {
                        Icon(Icons.Filled.Add, contentDescription = "Create Library")
                    }
                    IconButton(onClick = { vm.refreshLibrary(); vm.refreshHistory() }) {
                        Icon(Icons.Filled.Refresh, contentDescription = "Refresh")
                    }
                    IconButton(onClick = { vm.openSettings(7) }) {
                        Icon(Icons.Filled.Settings, contentDescription = "Library Settings")
                    }
                    if (tab == 2 && playlist.isNotEmpty()) {
                        TextButton(onClick = { vm.clearPlaylist() }) {
                            Text("Clear")
                        }
                    }
                },
                colors = TopAppBarDefaults.topAppBarColors(
                    containerColor = MaterialTheme.colorScheme.background,
                ),
            )
        },
    ) { padding ->
        Column(Modifier.fillMaxSize().padding(padding)) {
            ScrollableTabRow(
                selectedTabIndex = tab,
                edgePadding = 8.dp,
                containerColor = MaterialTheme.colorScheme.background,
                contentColor = MaterialTheme.colorScheme.primary,
            ) {
                LIBRARY_TABS.forEachIndexed { i, name ->
                    Tab(selected = tab == i, onClick = { tab = i }, text = { Text(name) })
                }
            }

            val videos = history.filter { kindForName(it.title) == "video" }
            val audios = history.filter { kindForName(it.title) == "audio" }
            val listState = rememberLazyListState()
            val fling = rememberMomentumFlingBehavior(settings.scrollMomentum)

            Box(Modifier.fillMaxSize()) {
            LazyColumn(
                state = listState,
                modifier = Modifier.fillMaxSize().padding(start = 16.dp, end = 22.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
                flingBehavior = fling,
            ) {
                when (tab) {
                    0 -> {
                        item {
                            Text(
                                "YOUR LIBRARIES (${settings.libraries.size})",
                                style = MaterialTheme.typography.labelMedium,
                                color = MaterialTheme.colorScheme.primary,
                                modifier = Modifier.padding(top = 8.dp, bottom = 2.dp),
                            )
                        }
                        if (settings.libraries.isEmpty()) {
                            item {
                                Text(
                                    "No libraries yet. Tap + above to create a library from a whole share or selected subfolders.",
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    modifier = Modifier.padding(vertical = 12.dp),
                                )
                            }
                        }
                        items(settings.libraries, key = { "lib-${it.id}" }) { lib ->
                            Card(
                                modifier = Modifier.fillMaxWidth().clickable { vm.openMediaLibrary(lib) },
                                colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
                            ) {
                                Row(
                                    modifier = Modifier.fillMaxWidth().padding(12.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Icon(
                                        Icons.Filled.FolderOpen,
                                        contentDescription = null,
                                        tint = MaterialTheme.colorScheme.primary,
                                    )
                                    Spacer(Modifier.width(12.dp))
                                    Column(Modifier.weight(1f)) {
                                        Text(lib.name, style = MaterialTheme.typography.bodyLarge, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                        val desc = when (lib.folders.size) {
                                            0 -> "No folders attached"
                                            1 -> lib.folders[0].label
                                            else -> "${lib.folders.size} folders · ${lib.folders.joinToString(", ") { it.label }}"
                                        }
                                        Text(
                                            desc,
                                            style = MaterialTheme.typography.labelMedium,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                            maxLines = 2,
                                            overflow = TextOverflow.Ellipsis,
                                        )
                                    }
                                    IconButton(onClick = { editingLibrary = lib }) {
                                        Icon(Icons.Filled.Edit, contentDescription = "Edit library", modifier = Modifier.size(18.dp))
                                    }
                                    IconButton(onClick = { vm.deleteLibrary(lib.id) }) {
                                        Icon(
                                            Icons.Filled.Delete,
                                            contentDescription = "Delete library",
                                            tint = MaterialTheme.colorScheme.error,
                                            modifier = Modifier.size(18.dp),
                                        )
                                    }
                                }
                            }
                        }
                    }
                    1 -> section("HISTORY", history, vm, meta, metadataEnabled, showProgress = true)
                    2 -> section("PLAYLIST", playlist.map { it.toHistory() }, vm, meta, metadataEnabled, showProgress = false)
                    3 -> {
                        item {
                            Text("FAVOURITES", style = MaterialTheme.typography.labelMedium,
                                color = MaterialTheme.colorScheme.primary,
                                modifier = Modifier.padding(top = 8.dp, bottom = 2.dp))
                        }
                        if (favourites.isEmpty()) {
                            item {
                                Text("No favourites yet. Star a file or folder in the browser or on the home screen.",
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    modifier = Modifier.padding(vertical = 12.dp))
                            }
                        }
                        items(favourites, key = { "fav-${it.uri}-${it.title}" }) { fav ->
                            FavouriteLibraryRow(
                                fav = fav,
                                onOpen = { vm.openFavourite(fav) },
                                onRemove = { vm.removeFavourite(fav) },
                            )
                        }
                    }
                }
                item { Spacer(Modifier.padding(bottom = 24.dp)) }
            }
            LazyListFastScrollbar(state = listState)
            }
        }
    }

    if (showCreateLibrary || editingLibrary != null) {
        LibraryEditorDialog(
            vm = vm,
            existing = editingLibrary,
            onDismiss = {
                showCreateLibrary = false
                editingLibrary = null
            },
        )
    }
}

private fun PlaylistEntry.toHistory() = HistoryItem(
    uri = uri, title = title, pos = 0.0, dur = duration, at = 0L,
)

private fun androidx.compose.foundation.lazy.LazyListScope.section(
    label: String,
    items: List<HistoryItem>,
    vm: AppViewModel,
    meta: Map<String, MediaMetadata>,
    metadataEnabled: Boolean,
    showProgress: Boolean,
) {
    if (items.isEmpty()) return
    item {
        Text(label, style = MaterialTheme.typography.labelMedium,
            color = MaterialTheme.colorScheme.primary,
            modifier = Modifier.padding(top = 8.dp, bottom = 2.dp))
    }
    items(items, key = { it.uri + it.title }) { item ->
        LibraryRow(item, vm, meta, metadataEnabled, showProgress)
    }
}

@Composable
private fun FavouriteLibraryRow(
    fav: app.bplay.data.Favourite,
    onOpen: () -> Unit,
    onRemove: () -> Unit,
) {
    Card(
        modifier = Modifier.fillMaxWidth().clickable { onOpen() },
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
    ) {
        Row(Modifier.padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
            if (fav.kind == "dir") {
                Box(
                    Modifier.size(72.dp, 52.dp).clip(RoundedCornerShape(8.dp))
                        .background(MaterialTheme.colorScheme.surfaceVariant),
                    contentAlignment = Alignment.Center,
                ) { KindIcon("dir", Modifier.size(26.dp)) }
            } else {
                Thumbnail(
                    url = null, key = fav.uri, kind = fav.kind, savedFile = null,
                    modifier = Modifier.size(72.dp, 52.dp),
                )
            }
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f)) {
                Text(DisplayNames.humanize(fav.title), style = MaterialTheme.typography.bodyLarge, maxLines = 1,
                    overflow = TextOverflow.Ellipsis)
                Text(
                    if (fav.kind == "dir") "Folder" else fav.kind.uppercase(),
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            IconButton(onClick = onRemove) {
                Icon(Icons.Filled.Star, contentDescription = "Remove favourite",
                    tint = MaterialTheme.colorScheme.primary)
            }
        }
    }
}

@Composable
private fun LibraryRow(
    item: HistoryItem,
    vm: AppViewModel,
    meta: Map<String, MediaMetadata>,
    metadataEnabled: Boolean,
    showProgress: Boolean,
) {
    val kind = kindForName(item.title)
    val info = meta["$kind|${item.title}"]
    var art by remember(item.uri) { mutableStateOf<androidx.compose.ui.graphics.ImageBitmap?>(null) }
    LaunchedEffect(info?.posterUrl) {
        val url = info?.posterUrl ?: return@LaunchedEffect
        art = vm.metadataArtwork(url)
    }

    Card(
        modifier = Modifier.fillMaxWidth().clickable { vm.playHistory(item) },
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
    ) {
        Row(Modifier.padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
            if (art != null) {
                androidx.compose.foundation.Image(
                    bitmap = art!!, contentDescription = null,
                    modifier = Modifier.size(72.dp, 52.dp),
                    contentScale = androidx.compose.ui.layout.ContentScale.Crop,
                )
            } else {
                Thumbnail(
                    url = null, key = item.uri, kind = kind,
                    savedFile = vm.historyThumbnail(item),
                    modifier = Modifier.size(72.dp, 52.dp),
                )
            }
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f)) {
                Text(
                    info?.title?.takeIf { it.isNotBlank() }?.let(DisplayNames::humanize)
                        ?: DisplayNames.humanize(item.title),
                    style = MaterialTheme.typography.bodyLarge, maxLines = 1,
                    overflow = TextOverflow.Ellipsis)
                val detail = buildString {
                    if (metadataEnabled && info?.year?.isNotEmpty() == true) append(info.year)
                    if (item.dur > 0) {
                        if (isNotEmpty()) append(" · ")
                        append(formatTime(item.dur))
                    }
                    if (item.at == 0L) {
                        if (isNotEmpty()) append(" · ")
                        append("Playlist")
                    }
                }
                if (detail.isNotBlank()) Text(detail, style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1,
                    overflow = TextOverflow.Ellipsis)
                if (showProgress && item.progress > 0f) {
                    LinearProgressIndicator(progress = { item.progress },
                        modifier = Modifier.fillMaxWidth().padding(top = 4.dp))
                }
                if (metadataEnabled && info?.overview?.isNotBlank() == true) {
                    Text(info.overview, style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 2,
                        overflow = TextOverflow.Ellipsis)
                }
            }
            IconButton(onClick = {
                vm.addToPlaylist(MediaItem(item.uri, item.title, kind))
            }) {
                Icon(Icons.Filled.PlayArrow, contentDescription = "Add to playlist",
                    tint = MaterialTheme.colorScheme.primary)
            }
        }
    }
}
