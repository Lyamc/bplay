package app.bplay.ui.screens

import android.content.Context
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
import androidx.compose.material3.Slider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.bplay.AppViewModel
import app.bplay.player.CropRegion
import app.bplay.player.ExportOptions
import java.io.File

@Composable
fun ExportTab(vm: AppViewModel) {
    val context = LocalContext.current
    val progress by vm.exportProgress.collectAsStateWithLifecycle()
    val scope = androidx.compose.runtime.rememberCoroutineScope()

    var sourceUrl by remember { mutableStateOf("") }
    var videoCodec by remember { mutableStateOf("libx264") }
    var audioCodec by remember { mutableStateOf("aac") }
    var crf by remember { mutableStateOf(23f) }
    var startText by remember { mutableStateOf("") }
    var endText by remember { mutableStateOf("") }
    var cropEnabled by remember { mutableStateOf(false) }
    var cropW by remember { mutableStateOf("1280") }
    var cropH by remember { mutableStateOf("720") }
    var cropX by remember { mutableStateOf("0") }
    var cropY by remember { mutableStateOf("0") }

    val saveLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.CreateDocument("video/mp4")
    ) { uri: Uri? ->
        if (uri == null) return@rememberLauncherForActivityResult
        val path = uriToPath(context, uri)
        if (path == null) {
            vm.message("Could not resolve output path")
            return@rememberLauncherForActivityResult
        }
        val opts = ExportOptions(
            sourceUrl = sourceUrl.trim(),
            outputPath = path,
            videoCodec = videoCodec.trim().ifBlank { "copy" },
            audioCodec = audioCodec.trim().ifBlank { "copy" },
            crf = crf.toInt(),
            start = startText.toDoubleOrNull(),
            end = endText.toDoubleOrNull(),
            crop = if (cropEnabled) CropRegion(
                cropW.toIntOrNull() ?: 1280, cropH.toIntOrNull() ?: 720,
                cropX.toIntOrNull() ?: 0, cropY.toIntOrNull() ?: 0,
            ) else null,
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
                    Text("$progress  (this may take a while)")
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
                    label = { Text("Source URL or file path") },
                    supportingText = { Text("Use the stream URL from the player, or a local file path.") },
                    modifier = Modifier.fillMaxWidth(), singleLine = true,
                )
            }
        }

        SectionLabel("TRANSCODE")
        Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
            Column(Modifier.padding(14.dp)) {
                OutlinedTextField(value = videoCodec, onValueChange = { videoCodec = it },
                    label = { Text("Video codec") },
                    supportingText = { Text("libx264, libx265, libvpx-vp9, or copy") },
                    modifier = Modifier.fillMaxWidth(), singleLine = true)
                Spacer(Modifier.height(6.dp))
                OutlinedTextField(value = audioCodec, onValueChange = { audioCodec = it },
                    label = { Text("Audio codec") },
                    supportingText = { Text("aac, libopus, or copy") },
                    modifier = Modifier.fillMaxWidth(), singleLine = true)
                Spacer(Modifier.height(8.dp))
                Row {
                    Text("Quality (CRF)", style = MaterialTheme.typography.bodyLarge,
                        modifier = Modifier.weight(1f))
                    Text("${crf.toInt()}")
                }
                Slider(value = crf, onValueChange = { crf = it }, valueRange = 0f..51f, steps = 25)
                Text("Lower CRF = higher quality and bigger file.",
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                Spacer(Modifier.height(10.dp))
                Button(
                    onClick = { saveLauncher.launch("transcoded.mp4") },
                    enabled = sourceUrl.isNotBlank() && progress == null,
                    modifier = Modifier.fillMaxWidth(),
                ) { Text("Transcode & save") }
            }
        }

        SectionLabel("CROP & TRIM")
        Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
            Column(Modifier.padding(14.dp)) {
                Row {
                    OutlinedTextField(value = startText, onValueChange = { startText = it },
                        label = { Text("Start (s)") }, modifier = Modifier.weight(1f),
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), singleLine = true)
                    Spacer(Modifier.width(8.dp))
                    OutlinedTextField(value = endText, onValueChange = { endText = it },
                        label = { Text("End (s)") }, modifier = Modifier.weight(1f),
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), singleLine = true)
                }
                Spacer(Modifier.height(8.dp))
                androidx.compose.material3.Switch(
                    checked = cropEnabled, onCheckedChange = { cropEnabled = it },
                )
                Text("Crop region (leave off to keep full frame)",
                    style = MaterialTheme.typography.labelMedium)
                if (cropEnabled) {
                    Spacer(Modifier.height(6.dp))
                    Row {
                        OutlinedTextField(value = cropW, onValueChange = { cropW = it },
                            label = { Text("Width") }, modifier = Modifier.weight(1f), singleLine = true)
                        Spacer(Modifier.width(8.dp))
                        OutlinedTextField(value = cropH, onValueChange = { cropH = it },
                            label = { Text("Height") }, modifier = Modifier.weight(1f), singleLine = true)
                    }
                    Spacer(Modifier.height(6.dp))
                    Row {
                        OutlinedTextField(value = cropX, onValueChange = { cropX = it },
                            label = { Text("X") }, modifier = Modifier.weight(1f), singleLine = true)
                        Spacer(Modifier.width(8.dp))
                        OutlinedTextField(value = cropY, onValueChange = { cropY = it },
                            label = { Text("Y") }, modifier = Modifier.weight(1f), singleLine = true)
                    }
                    Spacer(Modifier.height(4.dp))
                    Text("Crop x/y are offsets from the top-left of the source frame.",
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                Spacer(Modifier.height(10.dp))
                Button(
                    onClick = { saveLauncher.launch("clip.mp4") },
                    enabled = sourceUrl.isNotBlank() && progress == null,
                    modifier = Modifier.fillMaxWidth(),
                ) { Text("Export clip") }
            }
        }
    }
}

private fun uriToPath(context: Context, uri: Uri): String? {
    return try {
        val resolver = context.contentResolver
        val projection = arrayOf(android.provider.MediaStore.MediaColumns.DATA)
        resolver.query(uri, projection, null, null, null)?.use { c ->
            if (c.moveToFirst()) {
                val idx = c.getColumnIndex(android.provider.MediaStore.MediaColumns.DATA)
                if (idx >= 0) return c.getString(idx)
            }
        }
        // Fall back to the URI string (works for file:// and some providers).
        uri.toString().removePrefix("file://")
    } catch (_: Exception) {
        null
    }
}
