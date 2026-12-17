package app.bplay.ui.screens

import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.bplay.AppViewModel
import app.bplay.player.CropRegion
import app.bplay.player.ExportOptions
import kotlinx.coroutines.launch

@Composable
fun ExportTab(vm: AppViewModel) {
    val progress by vm.exportProgress.collectAsStateWithLifecycle()
    val scope = androidx.compose.runtime.rememberCoroutineScope()

    var sourceUrl by remember { mutableStateOf("") }
    var startText by remember { mutableStateOf("") }
    var endText by remember { mutableStateOf("") }
    var reencode by remember { mutableStateOf(false) }
    var cropX by remember { mutableStateOf("") }
    var cropY by remember { mutableStateOf("") }
    var cropW by remember { mutableStateOf("") }
    var cropH by remember { mutableStateOf("") }
    var videoBitrate by remember { mutableStateOf("") }
    var audioBitrate by remember { mutableStateOf("128") }

    val sourcePicker = rememberLauncherForActivityResult(
        ActivityResultContracts.OpenDocument(),
    ) { uri: Uri? ->
        if (uri != null) sourceUrl = uri.toString()
    }

    val saveLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.CreateDocument("video/mp4"),
    ) { uri: Uri? ->
        if (uri == null) return@rememberLauncherForActivityResult
        val crop = if (reencode && listOf(cropX, cropY, cropW, cropH).any { it.isNotBlank() }) {
            CropRegion(
                x = cropX.trim().toIntOrNull()?.coerceAtLeast(0) ?: 0,
                y = cropY.trim().toIntOrNull()?.coerceAtLeast(0) ?: 0,
                width = cropW.trim().toIntOrNull()?.coerceAtLeast(0) ?: 0,
                height = cropH.trim().toIntOrNull()?.coerceAtLeast(0) ?: 0,
            )
        } else {
            null
        }
        val opts = ExportOptions(
            sourceUrl = sourceUrl.trim(),
            outputUri = uri,
            start = startText.toDoubleOrNull(),
            end = endText.toDoubleOrNull(),
            reencode = reencode,
            crop = crop,
            videoBitrateKbps = videoBitrate.trim().toIntOrNull()?.takeIf { it > 0 },
            audioBitrateKbps = audioBitrate.trim().toIntOrNull()?.takeIf { it > 0 } ?: 128,
        )
        scope.launch { vm.runExport(opts) }
    }

    Column(
        Modifier.fillMaxWidth().verticalScroll(rememberScrollState()),
    ) {
        if (progress != null) {
            Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
                Row(Modifier.padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
                    CircularProgressIndicator(Modifier.height(20.dp).width(20.dp))
                    Spacer(Modifier.width(10.dp))
                    Text("$progress")
                    Spacer(Modifier.weight(1f))
                    OutlinedButton(onClick = { vm.cancelExport() }) { Text("Cancel") }
                }
            }
            Spacer(Modifier.height(12.dp))
        }

        SectionLabel("SOURCE")
        Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
            Column(Modifier.padding(14.dp)) {
                OutlinedTextField(
                    value = sourceUrl, onValueChange = { sourceUrl = it },
                    label = { Text("Source file path or URI") },
                    supportingText = {
                        Text("Local files, SAF documents, direct HTTP(S), or SMB/FTP/WebDAV shares.")
                    },
                    modifier = Modifier.fillMaxWidth(), singleLine = true,
                )
                Spacer(Modifier.height(6.dp))
                OutlinedButton(
                    onClick = { sourcePicker.launch(arrayOf("video/*", "audio/*")) },
                    modifier = Modifier.fillMaxWidth(),
                ) { Text("Pick source file") }
            }
        }

        SectionLabel("TRIM")
        Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
            Column(Modifier.padding(14.dp)) {
                Row {
                    OutlinedTextField(value = startText, onValueChange = { startText = it },
                        label = { Text("Start (s)") }, modifier = Modifier.weight(1f),
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                        singleLine = true)
                    Spacer(Modifier.width(8.dp))
                    OutlinedTextField(value = endText, onValueChange = { endText = it },
                        label = { Text("End (s)") }, modifier = Modifier.weight(1f),
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                        singleLine = true)
                }
                Spacer(Modifier.height(6.dp))
                Text(
                    "Stream copy keeps the original tracks and snaps the video start to the " +
                        "next keyframe. The output container is MP4.",
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }

        SectionLabel("RENDER")
        Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
            Column(Modifier.padding(14.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text("Re-encode H.264 + AAC")
                        Text(
                            "Decodes and encodes with Android MediaCodec. Required for " +
                                "cropping and for codecs MP4 playback devices cannot decode.",
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    Spacer(Modifier.width(8.dp))
                    Switch(checked = reencode, onCheckedChange = { reencode = it })
                }
                if (reencode) {
                    Spacer(Modifier.height(10.dp))
                    Text(
                        "CROP (STORED PIXELS, 0 = EDGE)",
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Spacer(Modifier.height(4.dp))
                    Row {
                        OutlinedTextField(value = cropX, onValueChange = { cropX = it },
                            label = { Text("Left") }, modifier = Modifier.weight(1f),
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                            singleLine = true)
                        Spacer(Modifier.width(8.dp))
                        OutlinedTextField(value = cropY, onValueChange = { cropY = it },
                            label = { Text("Top") }, modifier = Modifier.weight(1f),
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                            singleLine = true)
                    }
                    Spacer(Modifier.height(6.dp))
                    Row {
                        OutlinedTextField(value = cropW, onValueChange = { cropW = it },
                            label = { Text("Width") }, modifier = Modifier.weight(1f),
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                            singleLine = true)
                        Spacer(Modifier.width(8.dp))
                        OutlinedTextField(value = cropH, onValueChange = { cropH = it },
                            label = { Text("Height") }, modifier = Modifier.weight(1f),
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                            singleLine = true)
                    }
                    Spacer(Modifier.height(6.dp))
                    Text(
                        "Crop values are in the stored (pre-rotation) frame; width and height " +
                            "are rounded down to even numbers. Blank fields mean the full frame/edge.",
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Spacer(Modifier.height(8.dp))
                    Row {
                        OutlinedTextField(value = videoBitrate, onValueChange = { videoBitrate = it },
                            label = { Text("Video kbps (auto)") }, modifier = Modifier.weight(1f),
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                            singleLine = true)
                        Spacer(Modifier.width(8.dp))
                        OutlinedTextField(value = audioBitrate, onValueChange = { audioBitrate = it },
                            label = { Text("Audio kbps") }, modifier = Modifier.weight(1f),
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                            singleLine = true)
                    }
                }
                Spacer(Modifier.height(10.dp))
                Button(
                    onClick = { saveLauncher.launch("clip.mp4") },
                    enabled = sourceUrl.isNotBlank() && progress == null,
                    modifier = Modifier.fillMaxWidth(),
                ) { Text(if (reencode) "Export re-encoded clip" else "Export clip") }
            }
        }
    }
}
