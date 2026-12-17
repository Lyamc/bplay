package app.bplay.ui.screens

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Storage
import androidx.compose.material.icons.filled.Wifi
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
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
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.bplay.AppViewModel
import app.bplay.data.DiscoverHost
import app.bplay.data.NetworkProbe
import app.bplay.data.Share
import app.bplay.data.ShareDraft
import app.bplay.ui.LazyListFastScrollbar
import app.bplay.ui.rememberMomentumFlingBehavior
import java.util.Locale

@OptIn(ExperimentalMaterial3Api::class, ExperimentalFoundationApi::class)
@Composable
fun SharesScreen(vm: AppViewModel) {
    BackHandler { if (!vm.goBack()) vm.backToHome() }

    val shares by vm.shares.collectAsStateWithLifecycle()
    val hosts by vm.hosts.collectAsStateWithLifecycle()
    val discovering by vm.discovering.collectAsStateWithLifecycle()
    val shareLatencies by vm.shareLatencies.collectAsStateWithLifecycle()
    val hostLatencies by vm.hostLatencies.collectAsStateWithLifecycle()
    val resolvedIps by vm.resolvedIps.collectAsStateWithLifecycle()
    val settings by vm.prefs.settings.collectAsStateWithLifecycle()

    var filterType by remember { mutableStateOf("All") }
    var showShareDialog by remember { mutableStateOf(false) }
    var editDraft by remember { mutableStateOf(ShareDraft()) }
    var editingId by remember { mutableStateOf<String?>(null) }
    var confirmDelete by remember { mutableStateOf<Share?>(null) }
    var hasSearchedLan by remember { mutableStateOf(false) }

    LaunchedEffect(Unit) {
        vm.refreshShares()
    }

    val filteredShares = remember(shares, filterType) {
        if (filterType == "All") shares
        else shares.filter { NetworkProbe.protocolGroup(it.scheme) == filterType }
    }
    val groupedShares = remember(filteredShares) {
        filteredShares
            .groupBy { NetworkProbe.protocolGroup(it.scheme) }
            .entries
            .sortedBy { NetworkProbe.protocolOrder(it.key) }
    }
    val filteredHosts = remember(hosts, filterType) {
        if (filterType == "All") hosts
        else hosts.filter { NetworkProbe.protocolGroup(it.kind) == filterType }
    }
    val groupedHosts = remember(filteredHosts) {
        filteredHosts
            .groupBy { NetworkProbe.protocolGroup(it.kind) }
            .entries
            .sortedBy { NetworkProbe.protocolOrder(it.key) }
    }

    Scaffold(
        containerColor = MaterialTheme.colorScheme.background,
        contentWindowInsets = WindowInsets(0, 0, 0, 0),
        topBar = {
            TopAppBar(
                windowInsets = WindowInsets(0, 0, 0, 0),
                navigationIcon = {
                    IconButton(onClick = { if (!vm.goBack()) vm.backToHome() }) {
                        Icon(Icons.Filled.ArrowBack, contentDescription = "Back")
                    }
                },
                title = { Text("Network Shares") },
                colors = TopAppBarDefaults.topAppBarColors(
                    containerColor = MaterialTheme.colorScheme.background,
                ),
                actions = {
                    IconButton(onClick = {
                        hasSearchedLan = true
                        vm.discover()
                    }) {
                        if (discovering) {
                            CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
                        } else {
                            Icon(Icons.Filled.Wifi, contentDescription = "Discover LAN")
                        }
                    }
                    IconButton(onClick = {
                        editingId = null
                        editDraft = ShareDraft()
                        showShareDialog = true
                    }) {
                        Icon(Icons.Filled.Add, contentDescription = "Add share")
                    }
                    IconButton(onClick = { vm.openSettings(5) }) {
                        Icon(Icons.Filled.Settings, contentDescription = "Network settings")
                    }
                },
            )
        },
    ) { padding ->
        val listState = rememberLazyListState()
        val fling = rememberMomentumFlingBehavior(settings.scrollMomentum)

        Column(Modifier.fillMaxSize().padding(padding)) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp, vertical = 4.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                NetworkProbe.FILTER_TYPES.forEach { type ->
                    FilterChip(
                        selected = filterType == type,
                        onClick = { filterType = type },
                        label = { Text(type) },
                    )
                }
                Spacer(Modifier.weight(1f))
                IconButton(
                    onClick = { vm.probeShareLatencies() },
                    modifier = Modifier.size(32.dp),
                ) {
                    Icon(Icons.Filled.Refresh, contentDescription = "Measure response times", modifier = Modifier.size(18.dp))
                }
            }

            Box(Modifier.weight(1f).fillMaxWidth()) {
                LazyColumn(
                    state = listState,
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(start = 16.dp, end = 22.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                    flingBehavior = fling,
                ) {
                    item {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            OutlinedButton(
                                onClick = {
                                    hasSearchedLan = true
                                    vm.discover()
                                },
                                modifier = Modifier.weight(1f),
                                enabled = !discovering,
                            ) {
                                Icon(Icons.Filled.Wifi, contentDescription = null, modifier = Modifier.size(18.dp))
                                Spacer(Modifier.width(6.dp))
                                Text(if (discovering) "Discovering…" else "Discover LAN")
                            }
                            OutlinedButton(
                                onClick = {
                                    editingId = null
                                    editDraft = ShareDraft()
                                    showShareDialog = true
                                },
                                modifier = Modifier.weight(1f),
                            ) {
                                Icon(Icons.Filled.Add, contentDescription = null, modifier = Modifier.size(18.dp))
                                Spacer(Modifier.width(6.dp))
                                Text("Add Share")
                            }
                        }
                    }

                    if (groupedShares.isEmpty() && groupedHosts.isEmpty()) {
                        item {
                            Card(
                                colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
                            ) {
                                Column(Modifier.fillMaxWidth().padding(18.dp)) {
                                    Text(
                                        if (filterType == "All") "No network shares yet"
                                        else "No $filterType shares",
                                        style = MaterialTheme.typography.titleMedium,
                                    )
                                    Spacer(Modifier.height(4.dp))
                                    Text(
                                        "Tap Discover LAN to scan your network or Add Share to configure SMB, WebDAV, or FTP.",
                                        style = MaterialTheme.typography.bodyMedium,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    )
                                }
                            }
                        }
                    }

                    groupedShares.forEach { (group, groupItems) ->
                        item(key = "hdr-$group") {
                            Text(
                                "${group.uppercase(Locale.US)} (${groupItems.size})",
                                style = MaterialTheme.typography.labelMedium,
                                color = MaterialTheme.colorScheme.primary,
                                fontWeight = FontWeight.SemiBold,
                                modifier = Modifier.padding(top = 6.dp),
                            )
                        }
                        items(groupItems, key = { "sh-${it.id}" }) { share ->
                            val lat = shareLatencies[share.id]
                            val latText = NetworkProbe.formatLatency(lat)
                            Card(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .combinedClickable(
                                        onClick = {
                                            val root = "${share.scheme}://${share.id}/" +
                                                share.path.trimStart('/')
                                            vm.openBrowser(root, share.name)
                                        },
                                        onLongClick = {
                                            editingId = share.id
                                            editDraft = ShareDraft.fromShare(share)
                                            showShareDialog = true
                                        },
                                    ),
                                colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
                            ) {
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(12.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Icon(
                                        Icons.Filled.Storage,
                                        contentDescription = null,
                                        tint = MaterialTheme.colorScheme.primary,
                                    )
                                    Spacer(Modifier.width(12.dp))
                                    Column(Modifier.weight(1f)) {
                                        Row(verticalAlignment = Alignment.CenterVertically) {
                                            Text(
                                                share.name,
                                                style = MaterialTheme.typography.bodyLarge,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis,
                                                modifier = Modifier.weight(1f, fill = false),
                                            )
                                            if (latText.isNotEmpty()) {
                                                Spacer(Modifier.width(8.dp))
                                                LatencyBadge(latText, offline = lat != null && lat < 0L)
                                            }
                                        }
                                        val suffix = if (share.share.isNotBlank()) "/${share.share}" else ""
                                        val ipNote = resolvedIps[share.id]?.takeIf { !share.displayHost.contains(it) }
                                            ?.let { " → $it" }.orEmpty()
                                        Text(
                                            "${share.scheme.uppercase(Locale.US)} · ${share.displayHost}$suffix$ipNote",
                                            style = MaterialTheme.typography.labelMedium,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                        )
                                    }
                                    IconButton(
                                        onClick = {
                                            editingId = share.id
                                            editDraft = ShareDraft.fromShare(share)
                                            showShareDialog = true
                                        },
                                    ) {
                                        Icon(Icons.Filled.Edit, contentDescription = "Edit share", modifier = Modifier.size(18.dp))
                                    }
                                    IconButton(onClick = { confirmDelete = share }) {
                                        Icon(
                                            Icons.Filled.Delete,
                                            contentDescription = "Delete share",
                                            tint = MaterialTheme.colorScheme.error,
                                            modifier = Modifier.size(18.dp),
                                        )
                                    }
                                }
                            }
                        }
                    }

                    if (hasSearchedLan && groupedHosts.isNotEmpty()) {
                        groupedHosts.forEach { (group, groupHosts) ->
                            item(key = "lan-hdr-$group") {
                                Text(
                                    "DISCOVERED ON LAN · ${group.uppercase(Locale.US)} (${groupHosts.size})",
                                    style = MaterialTheme.typography.labelMedium,
                                    color = MaterialTheme.colorScheme.secondary,
                                    fontWeight = FontWeight.SemiBold,
                                    modifier = Modifier.padding(top = 8.dp),
                                )
                            }
                            items(groupHosts, key = { "host-${it.addr}-${it.kind}" }) { host ->
                                val key = "${host.addr}|${host.kind}"
                                val lat = hostLatencies[key]
                                val latText = NetworkProbe.formatLatency(lat)
                                Card(
                                    colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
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
                                            tint = MaterialTheme.colorScheme.secondary,
                                        )
                                        Spacer(Modifier.width(12.dp))
                                        Column(Modifier.weight(1f)) {
                                            Row(verticalAlignment = Alignment.CenterVertically) {
                                                Text(
                                                    host.name,
                                                    style = MaterialTheme.typography.bodyLarge,
                                                    maxLines = 1,
                                                    overflow = TextOverflow.Ellipsis,
                                                    modifier = Modifier.weight(1f, fill = false),
                                                )
                                                if (latText.isNotEmpty()) {
                                                    Spacer(Modifier.width(8.dp))
                                                    LatencyBadge(latText, offline = lat != null && lat < 0L)
                                                }
                                            }
                                            Text(
                                                "${host.addr} · ${NetworkProbe.protocolGroup(host.kind)}",
                                                style = MaterialTheme.typography.labelMedium,
                                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                            )
                                        }
                                        TextButton(onClick = { vm.openDiscoveredHost(host) }) {
                                            Text("Open")
                                        }
                                        TextButton(onClick = {
                                            editingId = null
                                            editDraft = ShareDraft(
                                                name = host.name,
                                                scheme = host.kind.ifBlank { "smb" }.lowercase(Locale.US),
                                                host = host.addr,
                                            )
                                            showShareDialog = true
                                        }) {
                                            Text("Add")
                                        }
                                    }
                                }
                            }
                        }
                    }

                    item { Spacer(Modifier.height(24.dp)) }
                }
                LazyListFastScrollbar(state = listState)
            }
        }
    }

    if (showShareDialog) {
        val currentEditId = editingId
        ShareDialog(
            initial = editDraft,
            isEdit = currentEditId != null,
            onTest = { draft, cb -> vm.testShare(draft, cb) },
            onSave = { draft ->
                if (currentEditId == null) {
                    vm.addShare(draft) { ok, msg ->
                        vm.message(msg)
                        if (ok) showShareDialog = false
                    }
                } else {
                    vm.replaceShare(currentEditId, draft) { ok, msg ->
                        vm.message(msg)
                        if (ok) showShareDialog = false
                    }
                }
            },
            onDismiss = { showShareDialog = false },
        )
    }

    confirmDelete?.let { target ->
        AlertDialog(
            onDismissRequest = { confirmDelete = null },
            title = { Text("Delete ${target.name}?") },
            text = { Text("Remove this saved share from BPlay?") },
            confirmButton = {
                TextButton(onClick = {
                    vm.deleteShare(target)
                    confirmDelete = null
                }) { Text("Delete", color = MaterialTheme.colorScheme.error) }
            },
            dismissButton = {
                TextButton(onClick = { confirmDelete = null }) { Text("Cancel") }
            },
        )
    }
}

@Composable
private fun LatencyBadge(label: String, offline: Boolean) {
    Surface(
        color = if (offline) MaterialTheme.colorScheme.error.copy(alpha = 0.16f)
        else MaterialTheme.colorScheme.primary.copy(alpha = 0.16f),
        shape = RoundedCornerShape(6.dp),
    ) {
        Text(
            text = label,
            style = MaterialTheme.typography.labelSmall,
            color = if (offline) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.primary,
            modifier = Modifier.padding(horizontal = 6.dp, vertical = 2.dp),
        )
    }
}
