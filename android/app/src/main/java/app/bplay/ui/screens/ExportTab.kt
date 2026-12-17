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
import app.bplay.player.ExportOptions
import kotlinx.coroutines.launch

@Composable
fun ExportTab(vm: AppViewModel) {
    val progress by vm.exportProgress.collectAsStateWithLifecycle()
    val scope = androidx.compose.runtime.rememberCoroutineScope()

    var sourceUrl by remember { mutableStateOf("") }
    var startText by remember { mutableStateOf("") }
    var endText by remember { mutableStateOf("") }

    val sourcePicker = rememberLauncherForActivityResult(
        ActivityResultContracts.OpenDocument(),
    ) { uri: Uri? ->
        if (uri != null) sourceUrl = uri.toString()
    }

    val saveLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.CreateDocument("video/mp4"),
    ) { uri: Uri? ->
        if (uri == null) return@rememberLauncherForActivityResult
        val opts = ExportOptions(
            sourceUrl = sourceUrl.trim(),
            outputUri = uri,
            start = startText.toDoubleOrNull(),
            end = endText.toDoubleOrNull(),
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
                    label = { Text("Source file path or content:// URI") },
                    supportingText = { Text("Local files, SAF documents, or direct HTTP(S) URLs.") },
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
                    "Streams are copied without re-encoding, so trimming snaps to the nearest " +
                        "keyframe. The output container is MP4; sources with MP4-compatible " +
                        "audio/video codecs (e.g. H.264/HEVC + AAC) work best.",
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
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
