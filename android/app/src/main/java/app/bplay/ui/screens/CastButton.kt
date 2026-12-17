package app.bplay.ui.screens

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Cast
import androidx.compose.material.icons.filled.CastConnected
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.bplay.AppViewModel
import app.bplay.player.CastDevice

/**
 * Cast button + device picker for DLNA/UPnP renderers. Visible only when
 * casting is enabled in Settings (off by default).
 */
@Composable
fun CastButton(vm: AppViewModel) {
    var open by remember { mutableStateOf(false) }
    val casting by vm.castController.casting.collectAsStateWithLifecycle()
    IconButton(onClick = { open = true }) {
        Icon(
            if (casting) Icons.Filled.CastConnected else Icons.Filled.Cast,
            contentDescription = "Cast",
            tint = if (casting) MaterialTheme.colorScheme.primary
            else MaterialTheme.colorScheme.onSurface,
        )
    }
    if (open) CastDialog(vm, onDismiss = { open = false })
}

@Composable
private fun CastDialog(vm: AppViewModel, onDismiss: () -> Unit) {
    val devices by vm.castController.devices.collectAsStateWithLifecycle()
    val selected by vm.castController.selected.collectAsStateWithLifecycle()
    val casting by vm.castController.casting.collectAsStateWithLifecycle()
    val paused by vm.castController.paused.collectAsStateWithLifecycle()
    val busy by vm.castController.busy.collectAsStateWithLifecycle()
    val status by vm.castController.status.collectAsStateWithLifecycle()

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Cast to a device") },
        text = {
            Column {
                Text("Scan your network for DLNA/UPnP renderers.",
                    style = MaterialTheme.typography.bodySmall)
                Spacer(Modifier.height(8.dp))
                OutlinedButton(onClick = { vm.scanCastDevices() }, enabled = !busy) {
                    if (busy) CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
                    else Text("Scan for devices")
                }
                Spacer(Modifier.height(8.dp))
                if (status != null) Text(status!!, style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                Spacer(Modifier.height(8.dp))
                LazyColumn(Modifier.heightIn(max = 260.dp)) {
                    items(devices, key = { it.udn }) { d ->
                        DeviceRow(d, selected = selected?.udn == d.udn,
                            onClick = { vm.selectCastDevice(d) })
                    }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = {
                vm.castCurrent()
                onDismiss()
            }, enabled = selected != null) { Text("Cast") }
        },
        dismissButton = {
            Row {
                if (casting) {
                    if (paused) {
                        TextButton(onClick = { vm.castResume() }) { Text("Play") }
                    } else {
                        TextButton(onClick = { vm.castPause() }) { Text("Pause") }
                    }
                    TextButton(onClick = { vm.castStop() }) { Text("Stop") }
                }
                TextButton(onClick = onDismiss) { Text("Close") }
            }
        },
    )
}

@Composable
private fun DeviceRow(d: CastDevice, selected: Boolean, onClick: () -> Unit) {
    Card(
        modifier = Modifier.fillMaxWidth().padding(vertical = 3.dp).clickable { onClick() },
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
    ) {
        Row(Modifier.padding(10.dp), verticalAlignment = Alignment.CenterVertically) {
            RadioButton(selected = selected, onClick = onClick)
            Column(Modifier.weight(1f)) {
                Text(d.name, style = MaterialTheme.typography.bodyMedium)
                Text(d.location, style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
            }
        }
    }
}
