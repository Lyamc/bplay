package app.bplay.ui.screens

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.aspectRatio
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
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items as gridItems
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Queue
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Sort
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.ViewModule
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.Star
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.bplay.AppViewModel
import app.bplay.data.BendApi
import app.bplay.ui.LazyGridFastScrollbar
import app.bplay.ui.LazyListFastScrollbar
import app.bplay.ui.rememberMomentumFlingBehavior
import app.bplay.data.DisplayNames
import app.bplay.data.Entry
import app.bplay.data.MediaItem
import app.bplay.data.Screen
import app.bplay.ui.components.FileNameText
import app.bplay.ui.components.NAME_CYCLE
import app.bplay.ui.components.NAME_MIDDLE
import app.bplay.ui.components.NAME_SCROLL
import app.bplay.ui.components.NAME_WRAP
import app.bplay.ui.components.KindIcon
import app.bplay.ui.components.Thumbnail
import app.bplay.ui.components.formatSize
import java.util.Locale

@OptIn(ExperimentalMaterial3Api::class, ExperimentalFoundationApi::class)
@Composable
fun BrowserScreen(vm: AppViewModel) {
    val browse by vm.browse.collectAsStateWithLifecycle()
    val screen by vm.screen.collectAsStateWithLifecycle()
    val favourites by vm.favourites.collectAsStateWithLifecycle()
    val shares by vm.shares.collectAsStateWithLifecycle()
    val resolvedIps by vm.resolvedIps.collectAsStateWithLifecycle()
    val history by vm.history.collectAsStateWithLifecycle()
    val settings by vm.prefs.settings.collectAsStateWithLifecycle()
    val local = (screen as? Screen.Browser)?.local == true

    var query by remember { mutableStateOf("") }
    var searchOpen by remember { mutableStateOf(false) }
    var sortMenu by remember { mutableStateOf(false) }
    var viewMenu by remember { mutableStateOf(false) }
    var moreMenu by remember { mutableStateOf(false) }
    var sort by remember { mutableStateOf(vm.prefs.settings.value.sort) }
    var view by remember { mutableStateOf(settings.browseView) }
    var selection by remember { mutableStateOf(setOf<String>()) }
    val selectionMode = selection.isNotEmpty()

    fun goBack() {
        if (selectionMode) {
            selection = emptySet()
            return
        }
        if (local && vm.localParent()) return
        if (vm.browserBack()) return
        if (!vm.goBack()) vm.backToHome()
    }

    BackHandler { goBack() }

    // The first frame uses the local policy; the engine's pure Bend ordering
    // replaces it as soon as the round-trip lands (or stays local if offline).
    var filtered by remember(browse.entries, query, sort) {
        mutableStateOf(BendApi.orderBrowseLocal(browse.entries, sort, query))
    }
    LaunchedEffect(browse.entries, query, sort) {
        filtered = BendApi.orderBrowse(browse.entries, sort, query)
    }

    // "Intelligent" picks the roomier card layout when this looks like a
    // media folder (several videos/audio/images), like Explorer does.
    val cardView = remember(view, filtered) {
        when (view) {
            "cards" -> true
            "list" -> false
            else -> {
                val files = filtered.filter { !it.dir }
                val media = files.count { it.kind in setOf("video", "audio", "image") }
                media >= 1 && media * 2 >= files.size.coerceAtLeast(1)
            }
        }
    }

    val selectedEntries = remember(browse.entries, selection) {
        browse.entries.filter { it.uri in selection }
    }
    val playable = remember(filtered) { filtered.filter { it.isPlayable } }

    val listState = rememberLazyListState()
    val gridState = rememberLazyGridState()
    LaunchedEffect(browse.uri) {
        val saved = vm.savedBrowseScroll(browse.uri)
        if (saved > 0) {
            listState.scrollToItem(saved)
            gridState.scrollToItem(saved.coerceAtMost((filtered.size - 1).coerceAtLeast(0)))
        }
    }
    DisposableEffect(browse.uri) {
        onDispose { vm.saveBrowseScroll(browse.uri, listState.firstVisibleItemIndex) }
    }
    val thumbnailsIdle = !listState.isScrollInProgress && !gridState.isScrollInProgress

    val entryContent: @Composable (Entry) -> Unit = { entry ->
        val h = history.firstOrNull { it.uri == entry.uri }
        val progress = if (h != null && h.dur > 0) {
            (h.pos / h.dur).coerceIn(0.0, 1.0).toFloat()
        } else 0f
        val watched = progress >= 0.9f
        if (cardView) {
            EntryCard(
                entry = entry,
                selected = entry.uri in selection,
                selectionMode = selectionMode,
                thumbUrl = if (thumbnailsIdle) vm.entryThumbUrl(entry) else null,
                savedFile = vm.entryThumbnail(entry),
                animateName = thumbnailsIdle,
                progress = progress,
                watched = watched,
                onMarkPlayed = { vm.markPlayed(entry) },
                favourite = vm.isFavourite(entry.uri, entry.name),
                nameMode = settings.browseNameMode,
                onToggleFavourite = {
                    vm.toggleFavourite(
                        entry.uri, entry.name, entry.dir,
                        if (entry.dir) "dir" else entry.kind,
                    )
                },
                onClick = {
                    when {
                        selectionMode -> selection = if (entry.uri in selection)
                            selection - entry.uri else selection + entry.uri
                        entry.dir -> if (local) vm.localOpen(entry) else vm.openBrowser(
                            entry.uri, entry.name,
                        )
                        else -> vm.playEntry(entry)
                    }
                },
                onLongClick = {
                    if (!entry.dir) {
                        selection = if (entry.uri in selection) emptySet()
                        else setOf(entry.uri)
                    }
                },
            )
        } else {
            EntryRow(
                entry = entry,
                selected = entry.uri in selection,
                selectionMode = selectionMode,
                thumbUrl = if (thumbnailsIdle) vm.entryThumbUrl(entry) else null,
                savedFile = vm.entryThumbnail(entry),
                animateName = thumbnailsIdle,
                progress = progress,
                watched = watched,
                onMarkPlayed = { vm.markPlayed(entry) },
                favourite = vm.isFavourite(entry.uri, entry.name),
                nameMode = settings.browseNameMode,
                onToggleFavourite = {
                    vm.toggleFavourite(
                        entry.uri, entry.name, entry.dir,
                        if (entry.dir) "dir" else entry.kind,
                    )
                },
                onClick = {
                    when {
                        selectionMode -> selection = if (entry.uri in selection)
                            selection - entry.uri else selection + entry.uri
                        entry.dir -> if (local) vm.localOpen(entry) else vm.openBrowser(
                            entry.uri, entry.name,
                        )
                        else -> vm.playEntry(entry)
                    }
                },
                onLongClick = {
                    if (!entry.dir) {
                        selection = if (entry.uri in selection) emptySet()
                        else setOf(entry.uri)
                    }
                },
            )
        }
    }

    Scaffold(
        containerColor = MaterialTheme.colorScheme.background,
        contentWindowInsets = WindowInsets(0, 0, 0, 0),
        topBar = {
            TopAppBar(
                windowInsets = WindowInsets(0, 0, 0, 0),
                navigationIcon = {
                    IconButton(onClick = { goBack() }) {
                        Icon(
                            if (selectionMode) Icons.Filled.Close else Icons.Filled.ArrowBack,
                            contentDescription = if (selectionMode) "Clear selection" else "Navigate back",
                        )
                    }
                },
                title = {
                    Text(
                        if (selectionMode) "${selection.size} selected"
                        else DisplayNames.humanize((screen as? Screen.Browser)?.title ?: "Browse"),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                },
                colors = TopAppBarDefaults.topAppBarColors(
                    containerColor = MaterialTheme.colorScheme.background,
                ),
                actions = {
                    if (!selectionMode) {
                        if (browse.crumbs.size >= 2) {
                            IconButton(onClick = {
                                if (local) vm.localParent() else vm.browseUpDirectory()
                            }) {
                                Icon(Icons.Filled.ArrowUpward, contentDescription = "Up a directory")
                            }
                        }
                        IconButton(onClick = { vm.reloadBrowse() }) {
                            Icon(Icons.Filled.Refresh, contentDescription = "Refresh")
                        }
                        IconButton(onClick = { vm.openSettings(5) }) {
                            Icon(Icons.Filled.Settings, contentDescription = "Network settings")
                        }
                        IconButton(onClick = { searchOpen = !searchOpen; if (!searchOpen) query = "" }) {
                            Icon(Icons.Filled.Search, contentDescription = "Search")
                        }
                        Box {
                            IconButton(onClick = { viewMenu = true }) {
                                Icon(Icons.Filled.ViewModule, contentDescription = "View")
                            }
                            DropdownMenu(expanded = viewMenu, onDismissRequest = { viewMenu = false }) {
                                listOf("auto" to "Intelligent", "list" to "List", "cards" to "Cards").forEach { (key, label) ->
                                    DropdownMenuItem(
                                        text = { Text(if (key == view) "✓ $label" else label) },
                                        onClick = {
                                            view = key
                                            vm.prefs.update { it.copy(browseView = key) }
                                            viewMenu = false
                                        },
                                    )
                                }
                            }
                        }
                        Box {
                            IconButton(onClick = { sortMenu = true }) {
                                Icon(Icons.Filled.Sort, contentDescription = "Sort")
                            }
                            DropdownMenu(expanded = sortMenu, onDismissRequest = { sortMenu = false }) {
                                listOf("name" to "Name", "size" to "Size", "date" to "Date").forEach { (key, label) ->
                                    DropdownMenuItem(
                                        text = { Text(if (key == sort) "✓ $label" else label) },
                                        onClick = {
                                            sort = key
                                            vm.prefs.update { it.copy(sort = key) }
                                            sortMenu = false
                                        },
                                    )
                                }
                            }
                        }
                        Box {
                            IconButton(onClick = { moreMenu = true }) {
                                Icon(Icons.Filled.MoreVert, contentDescription = "More")
                            }
                            DropdownMenu(expanded = moreMenu, onDismissRequest = { moreMenu = false }) {
                                DropdownMenuItem(
                                    text = { Text("Play all in folder") },
                                    onClick = {
                                        moreMenu = false
                                        if (playable.isNotEmpty()) {
                                            vm.startPlayback(
                                                playable.map { MediaItem(it.uri, it.name, it.kind) },
                                                0,
                                            )
                                        }
                                    },
                                    enabled = playable.isNotEmpty(),
                                )
                                DropdownMenuItem(
                                    text = { Text("Start playlist here (sorted)") },
                                    onClick = {
                                        moreMenu = false
                                        vm.startFolderPlaylist(browse.uri)
                                    },
                                )
                                DropdownMenuItem(
                                    text = { Text("Queue all in folder") },
                                    onClick = {
                                        moreMenu = false
                                        vm.enqueue(playable.map { MediaItem(it.uri, it.name, it.kind) })
                                    },
                                    enabled = playable.isNotEmpty(),
                                )
                                DropdownMenuItem(
                                    text = { Text("Select all") },
                                    onClick = {
                                        moreMenu = false
                                        selection = browse.entries.filter { !it.dir }.map { it.uri }.toSet()
                                    },
                                )
                                DropdownMenuItem(
                                    text = { Text("Refresh") },
                                    onClick = {
                                        moreMenu = false
                                        vm.reloadBrowse()
                                    },
                                )
                                DropdownMenuItem(
                                    text = { Text("Long names") },
                                    enabled = false,
                                    onClick = {},
                                )
                                listOf(
                                    NAME_SCROLL to "Scroll",
                                    NAME_WRAP to "Wrap",
                                    NAME_MIDDLE to "Cut the middle",
                                    NAME_CYCLE to "Ends, then middle",
                                ).forEach { (key, label) ->
                                    DropdownMenuItem(
                                        text = {
                                            Text(if (settings.browseNameMode == key) "✓ $label" else label)
                                        },
                                        onClick = {
                                            vm.prefs.update { it.copy(browseNameMode = key) }
                                            moreMenu = false
                                        },
                                    )
                                }
                            }
                        }
                    }
                },
            )
        },
        bottomBar = {
            if (selectionMode) {
                Surface(color = MaterialTheme.colorScheme.surface) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 8.dp, vertical = 4.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        TextButton(
                            onClick = {
                                if (selectedEntries.isNotEmpty()) {
                                    vm.startPlayback(
                                        selectedEntries.map { MediaItem(it.uri, it.name, it.kind) },
                                        0,
                                    )
                                }
                            },
                        ) {
                            Icon(Icons.Filled.PlayArrow, contentDescription = null)
                            Spacer(Modifier.width(4.dp))
                            Text("Play")
                        }
                        TextButton(
                            onClick = {
                                vm.enqueue(selectedEntries.map { MediaItem(it.uri, it.name, it.kind) })
                                selection = emptySet()
                            },
                        ) {
                            Icon(Icons.Filled.Queue, contentDescription = null)
                            Spacer(Modifier.width(4.dp))
                            Text("Queue")
                        }
                        Spacer(Modifier.weight(1f))
                        if (local) {
                            TextButton(
                                onClick = {
                                    selectedEntries.filter { !it.dir }.forEach { vm.deleteLocalEntry(it) }
                                    selection = emptySet()
                                },
                            ) {
                                Icon(
                                    Icons.Filled.Delete,
                                    contentDescription = null,
                                    tint = MaterialTheme.colorScheme.error,
                                )
                                Spacer(Modifier.width(4.dp))
                                Text("Delete", color = MaterialTheme.colorScheme.error)
                            }
                        }
                    }
                }
            }
        },
    ) { padding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding),
        ) {
            // Breadcrumbs: collapse long paths as [share] > [..] > [parent] > [current]
            if (browse.crumbs.isNotEmpty()) {
                var showCollapsedMenu by remember(browse.uri) { mutableStateOf(false) }
                val crumbs = browse.crumbs
                val collapsed = if (crumbs.size > 4) crumbs.subList(1, crumbs.size - 2) else emptyList()
                val visibleCrumbs = if (crumbs.size > 4) {
                    listOf(crumbs.first(), null, crumbs[crumbs.size - 2], crumbs.last())
                } else {
                    crumbs
                }
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(rememberScrollState())
                        .padding(horizontal = 12.dp, vertical = 2.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    visibleCrumbs.forEachIndexed { index, crumb ->
                        if (crumb == null) {
                            Box {
                                TextButton(
                                    onClick = { showCollapsedMenu = true },
                                    contentPadding = PaddingValues(6.dp, 2.dp),
                                ) {
                                    Text(
                                        "..",
                                        style = MaterialTheme.typography.labelLarge,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    )
                                }
                                DropdownMenu(
                                    expanded = showCollapsedMenu,
                                    onDismissRequest = { showCollapsedMenu = false },
                                ) {
                                    collapsed.forEach { mid ->
                                        DropdownMenuItem(
                                            text = { Text(mid.label) },
                                            onClick = {
                                                showCollapsedMenu = false
                                                vm.navigateCrumb(mid)
                                            },
                                        )
                                    }
                                }
                            }
                        } else {
                            TextButton(
                                onClick = { vm.navigateCrumb(crumb) },
                                contentPadding = PaddingValues(6.dp, 2.dp),
                            ) {
                                Text(
                                    crumb.label,
                                    style = MaterialTheme.typography.labelLarge,
                                    color = if (index == visibleCrumbs.lastIndex)
                                        MaterialTheme.colorScheme.primary
                                    else MaterialTheme.colorScheme.onSurfaceVariant,
                                    maxLines = 1,
                                )
                            }
                        }
                        if (index < visibleCrumbs.lastIndex) {
                            Icon(
                                Icons.Filled.KeyboardArrowRight,
                                contentDescription = null,
                                modifier = Modifier.size(16.dp),
                                tint = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                }
                // Show the address actually in use, so a stale/wrong DNS
                // answer for a friendly hostname is obvious.
                if (!local) {
                    val id = browse.uri.substringAfter("://", "").substringBefore('/')
                    val ip = resolvedIps[id]
                    val typedHost = shares.firstOrNull { it.id == id }?.displayHost.orEmpty()
                    if (ip != null && !typedHost.contains(ip)) {
                        Text(
                            "→ $ip",
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.padding(horizontal = 16.dp),
                        )
                    }
                }
                Text(
                    if (filtered.size == 1) "1 item" else "${filtered.size} items",
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(horizontal = 16.dp),
                )
            }

            if (searchOpen) {
                OutlinedTextField(
                    value = query,
                    onValueChange = { query = it },
                    placeholder = { Text("Filter this folder") },
                    singleLine = true,
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 12.dp, vertical = 4.dp),
                    trailingIcon = {
                        if (query.isNotEmpty()) {
                            IconButton(onClick = { query = "" }) {
                                Icon(Icons.Filled.Close, contentDescription = "Clear")
                            }
                        }
                    },
                )
            }

            when {
                browse.loading -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator()
                }

                browse.error != null -> Box(
                    Modifier
                        .fillMaxSize()
                        .padding(24.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        Text(
                            "Could not list this folder",
                            style = MaterialTheme.typography.titleMedium,
                        )
                        Spacer(Modifier.height(6.dp))
                        Text(
                            browse.error.orEmpty(),
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Spacer(Modifier.height(12.dp))
                        TextButton(onClick = { vm.reloadBrowse() }) {
                            Icon(Icons.Filled.Refresh, contentDescription = null)
                            Spacer(Modifier.width(6.dp))
                            Text("Retry")
                        }
                    }
                }

                filtered.isEmpty() -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    Text(
                        if (query.isNotEmpty()) "Nothing matches \"$query\""
                        else "This folder is empty",
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }

                cardView -> Box(Modifier.fillMaxSize()) {
                    val fling = rememberMomentumFlingBehavior(settings.scrollMomentum)
                    LazyVerticalGrid(
                        state = gridState,
                        columns = GridCells.Adaptive(minSize = 200.dp),
                        modifier = Modifier.fillMaxSize(),
                        contentPadding = PaddingValues(start = 12.dp, top = 12.dp, end = 22.dp, bottom = 12.dp),
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp),
                        flingBehavior = fling,
                    ) {
                        gridItems(filtered, key = { it.uri + it.name }) { entry -> entryContent(entry) }
                    }
                    LazyGridFastScrollbar(
                        state = gridState,
                        labelForIndex = { idx ->
                            val lead = filtered.getOrNull(idx)?.name?.trim()?.firstOrNull()?.uppercaseChar()?.toString().orEmpty()
                            if (lead.isNotEmpty()) "$lead · ${idx + 1}/${filtered.size}" else "${idx + 1}/${filtered.size}"
                        },
                    )
                }

                else -> Box(Modifier.fillMaxSize()) {
                    val fling = rememberMomentumFlingBehavior(settings.scrollMomentum)
                    LazyColumn(
                        modifier = Modifier.fillMaxSize(),
                        state = listState,
                        contentPadding = PaddingValues(end = 14.dp),
                        flingBehavior = fling,
                    ) {
                        items(filtered, key = { it.uri + it.name }) { entry -> entryContent(entry) }
                        item {
                            HorizontalDivider(color = MaterialTheme.colorScheme.outline.copy(alpha = 0.4f))
                        }
                    }
                    LazyListFastScrollbar(
                        state = listState,
                        labelForIndex = { idx ->
                            val lead = filtered.getOrNull(idx)?.name?.trim()?.firstOrNull()?.uppercaseChar()?.toString().orEmpty()
                            if (lead.isNotEmpty()) "$lead · ${idx + 1}/${filtered.size}" else "${idx + 1}/${filtered.size}"
                        },
                    )
                }
            }
        }
    }
}

private fun formatDate(seconds: Long): String? {
    if (seconds <= 0) return null
    return try {
        java.text.SimpleDateFormat("dd MMM yyyy", Locale.US)
            .format(java.util.Date(seconds * 1000L))
    } catch (e: Exception) {
        null
    }
}

/** Jellyfin-style progress bar and played checkmark. */
@Composable
private fun PlayedBadge(progress: Float, watched: Boolean, onMarkPlayed: () -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        if (progress > 0f && progress < 0.95f) {
            LinearProgressIndicator(
                progress = { progress },
                modifier = Modifier.width(36.dp).height(3.dp),
            )
            Spacer(Modifier.width(4.dp))
        }
        IconButton(
            onClick = onMarkPlayed,
            enabled = !watched,
            modifier = Modifier.size(28.dp),
        ) {
            Icon(
                if (watched) Icons.Filled.CheckCircle else Icons.Outlined.CheckCircle,
                contentDescription = if (watched) "Played" else "Mark as played",
                tint = if (watched) MaterialTheme.colorScheme.primary
                else MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

/** Roomy card used by the Cards / Intelligent browse views. The taller
 *  thumbnail leaves room for a two-line title plus date and size. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun EntryCard(
    entry: Entry,
    selected: Boolean,
    selectionMode: Boolean,
    thumbUrl: String?,
    savedFile: java.io.File? = null,
    animateName: Boolean = true,
    progress: Float,
    watched: Boolean,
    onMarkPlayed: () -> Unit,
    favourite: Boolean,
    nameMode: String,
    onToggleFavourite: () -> Unit,
    onClick: () -> Unit,
    onLongClick: () -> Unit,
) {
    Card(
        colors = CardDefaults.cardColors(
            containerColor = if (selected) MaterialTheme.colorScheme.primaryContainer
            else MaterialTheme.colorScheme.surface,
        ),
        modifier = Modifier
            .fillMaxWidth()
            .combinedClickable(onClick = onClick, onLongClick = onLongClick),
    ) {
        Box(
            Modifier
                .fillMaxWidth()
                .aspectRatio(16f / 9f)
                .background(Color.Black),
        ) {
            if (entry.dir) {
                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    KindIcon("dir", Modifier.size(56.dp))
                }
            } else {
                Thumbnail(
                    url = thumbUrl,
                    key = entry.uri,
                    kind = entry.kind,
                    savedFile = savedFile,
                    modifier = Modifier.fillMaxSize(),
                )
            }
            if (selectionMode) {
                Checkbox(
                    checked = selected,
                    onCheckedChange = { onClick() },
                    modifier = Modifier.align(Alignment.TopStart).padding(6.dp),
                )
            }
        }
        Column(Modifier.padding(12.dp)) {
            FileNameText(
                text = entry.name,
                style = MaterialTheme.typography.bodyLarge,
                color = MaterialTheme.colorScheme.onSurface,
                mode = nameMode,
                animate = animateName,
            )
            Spacer(Modifier.height(6.dp))
            val meta = listOfNotNull(
                formatDate(entry.mtime),
                formatSize(entry.size).takeIf { it.isNotEmpty() && !entry.dir },
            ).joinToString(" · ")
            Text(
                meta.ifBlank { if (entry.dir) "Folder" else entry.kind.uppercase(Locale.US) },
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                if (entry.dir) {
                    Icon(
                        Icons.Filled.KeyboardArrowRight,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                } else {
                    PlayedBadge(progress, watched, onMarkPlayed)
                }
                Spacer(Modifier.weight(1f))
                IconButton(onClick = onToggleFavourite) {
                    Icon(
                        if (favourite) Icons.Filled.Star else Icons.Outlined.Star,
                        contentDescription = if (favourite) "Remove favourite" else "Add favourite",
                        tint = if (favourite) MaterialTheme.colorScheme.primary
                        else MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun EntryRow(
    entry: Entry,
    selected: Boolean,
    selectionMode: Boolean,
    thumbUrl: String?,
    savedFile: java.io.File? = null,
    animateName: Boolean = true,
    progress: Float,
    watched: Boolean,
    onMarkPlayed: () -> Unit,
    favourite: Boolean,
    nameMode: String,
    onToggleFavourite: () -> Unit,
    onClick: () -> Unit,
    onLongClick: () -> Unit,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .combinedClickable(onClick = onClick, onLongClick = onLongClick)
            .padding(horizontal = 12.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (selectionMode) {
            Checkbox(
                checked = selected,
                onCheckedChange = { onClick() },
                modifier = Modifier.size(40.dp),
            )
        }
        if (entry.dir) {
            Box(
                modifier = Modifier.size(92.dp, 52.dp),
                contentAlignment = Alignment.Center,
            ) {
                KindIcon("dir", Modifier.size(30.dp))
            }
        } else {
            Thumbnail(
                url = thumbUrl,
                key = entry.uri,
                kind = entry.kind,
                savedFile = savedFile,
                modifier = Modifier.size(92.dp, 52.dp),
            )
        }
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            FileNameText(
                text = entry.name,
                style = MaterialTheme.typography.bodyLarge,
                color = MaterialTheme.colorScheme.onSurface,
                mode = nameMode,
                animate = animateName,
            )
            Text(
                if (entry.dir) {
                    listOfNotNull("Folder", formatDate(entry.mtime)).joinToString(" · ")
                } else {
                    listOfNotNull(
                        entry.kind.uppercase(Locale.US).takeIf { it.isNotBlank() && it != "OTHER" },
                        formatSize(entry.size).takeIf { it.isNotEmpty() },
                        formatDate(entry.mtime),
                    ).joinToString(" · ")
                },
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        if (entry.dir) {
            Icon(
                Icons.Filled.KeyboardArrowRight,
                contentDescription = null,
                tint = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        } else {
            PlayedBadge(progress, watched, onMarkPlayed)
        }
        IconButton(onClick = onToggleFavourite) {
            Icon(
                if (favourite) Icons.Filled.Star else Icons.Outlined.Star,
                contentDescription = if (favourite) "Remove favourite" else "Add favourite",
                tint = if (favourite) MaterialTheme.colorScheme.primary
                else MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}
