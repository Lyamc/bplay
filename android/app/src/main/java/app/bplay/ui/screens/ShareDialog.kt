package app.bplay.ui.screens

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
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
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import app.bplay.data.ShareDraft
import app.bplay.data.TestResult
import app.bplay.data.looksLikeIpv4
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import java.net.Inet4Address
import java.net.InetAddress

private val protocols = listOf(
    "smb" to "SMB",
    "ftp" to "FTP",
    "http" to "WebDAV (HTTP)",
)

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ShareDialog(
    initial: ShareDraft = ShareDraft(),
    isEdit: Boolean = false,
    title: String? = null,
    onTest: (ShareDraft, (TestResult) -> Unit) -> Unit,
    onSave: (ShareDraft) -> Unit,
    onDismiss: () -> Unit,
) {
    var draft by remember { mutableStateOf(initial) }
    var protocolMenu by remember { mutableStateOf(false) }
    var testing by remember { mutableStateOf(false) }
    var result by remember { mutableStateOf<TestResult?>(null) }
    var resolvedHost by remember { mutableStateOf<String?>(null) }
    var resolveFailed by remember { mutableStateOf(false) }

    // Resolve the typed host for the hint only. The name itself stays in the
    // field and is what gets saved; the core is handed the address separately.
    LaunchedEffect(draft.host) {
        val raw = draft.host.trim()
        resolvedHost = null
        resolveFailed = false
        if (raw.isEmpty() || looksLikeIpv4(raw)) return@LaunchedEffect
        delay(350)
        val addr = withContext(Dispatchers.IO) {
            runCatching {
                val all = InetAddress.getAllByName(raw)
                (all.firstOrNull { it is Inet4Address } ?: all.firstOrNull())?.hostAddress
            }.getOrNull()
        }
        if (addr == null) {
            resolveFailed = true
        } else if (addr != raw) {
            resolvedHost = addr
        }
    }

    val protocolLabel = protocols.firstOrNull { it.first == draft.scheme }?.second ?: draft.scheme
    val canSave = draft.name.isNotBlank() && draft.host.isNotBlank()
    // With the keyboard open, leave room for the whole form + action row above it.
    val imeBottom = WindowInsets.ime.getBottom(LocalDensity.current)
    val maxFormHeight = if (imeBottom > 0) 220.dp else 460.dp

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false),
    ) {
        Surface(
            shape = RoundedCornerShape(28.dp),
            color = MaterialTheme.colorScheme.surface,
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 24.dp)
                .imePadding(),
        ) {
            Column(modifier = Modifier.padding(24.dp)) {
                Text(
                    title ?: if (isEdit) "Edit share" else "Add network share",
                    style = MaterialTheme.typography.headlineSmall,
                )
                Spacer(Modifier.height(12.dp))

                Column(
                    modifier = Modifier
                        .heightIn(max = maxFormHeight)
                        .imePadding()
                        .verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    OutlinedTextField(
                        value = draft.name,
                        onValueChange = { draft = draft.copy(name = it) },
                        label = { Text("Name") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth(),
                    )

                    Box {
                        OutlinedButton(
                            onClick = { protocolMenu = true },
                            modifier = Modifier.fillMaxWidth(),
                        ) {
                            Text("Protocol: $protocolLabel", modifier = Modifier.weight(1f))
                            Text("▾")
                        }
                        DropdownMenu(
                            expanded = protocolMenu,
                            onDismissRequest = { protocolMenu = false },
                        ) {
                            protocols.forEach { (scheme, label) ->
                                DropdownMenuItem(
                                    text = { Text(label) },
                                    onClick = {
                                        draft = draft.copy(scheme = scheme)
                                        protocolMenu = false
                                    },
                                )
                            }
                        }
                    }

                    Column {
                        OutlinedTextField(
                            value = draft.host,
                            onValueChange = {
                                // Keep the host field bare (no port/path) so password
                                // autofill can match just the hostname or IP.
                                val (h, p) = ShareDraft.splitHostPort(it.substringBefore('/'))
                                draft = draft.copy(host = h, port = p)
                            },
                            label = { Text("Host / IP") },
                            singleLine = true,
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri),
                            modifier = Modifier.fillMaxWidth(),
                        )
                        val hintModifier = Modifier.padding(start = 16.dp, top = 4.dp)
                        when {
                            resolveFailed -> Text(
                                "Could not resolve this name",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.error,
                                modifier = hintModifier,
                            )
                            resolvedHost != null -> Text(
                                "Resolves to $resolvedHost",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = hintModifier,
                            )
                        }
                    }
                    OutlinedTextField(
                        value = draft.port,
                        onValueChange = { draft = draft.copy(port = it.filter(Char::isDigit)) },
                        label = { Text("Port (optional)") },
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                        supportingText = { Text("Leave blank for the default port") },
                        modifier = Modifier.fillMaxWidth(),
                    )
                    OutlinedTextField(
                        value = draft.share,
                        onValueChange = { draft = draft.copy(share = it) },
                        label = { Text(if (draft.scheme == "smb") "Share name" else "Share (optional)") },
                        singleLine = true,
                        supportingText = {
                            Text(
                                if (draft.scheme == "smb")
                                    "The top-level share to open, e.g. media. Leave blank to test the host only."
                                else "Folder at the server root (optional)."
                            )
                        },
                        modifier = Modifier.fillMaxWidth(),
                    )
                    OutlinedTextField(
                        value = draft.path,
                        onValueChange = { draft = draft.copy(path = it) },
                        label = { Text("Sub-path (optional)") },
                        singleLine = true,
                        supportingText = { Text("A folder inside that share, e.g. Movies/2024") },
                        modifier = Modifier.fillMaxWidth(),
                    )
                    // Native fields so autofill can be given the host as a web
                    // domain. Compose fields only advertise the app package.
                    AutofillTextField(
                        value = draft.user,
                        onValueChange = { draft = draft.copy(user = it) },
                        label = "Username",
                        webDomain = draft.host.trim().ifEmpty { null },
                    )
                    AutofillTextField(
                        value = draft.pass,
                        onValueChange = { draft = draft.copy(pass = it) },
                        label = if (isEdit) "Password (leave blank to keep)" else "Password",
                        webDomain = draft.host.trim().ifEmpty { null },
                        password = true,
                    )
                    if (draft.scheme == "smb") {
                        OutlinedTextField(
                            value = draft.domain,
                            onValueChange = { draft = draft.copy(domain = it) },
                            label = { Text("Domain (optional)") },
                            singleLine = true,
                            modifier = Modifier.fillMaxWidth(),
                        )
                    }

                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        modifier = Modifier.padding(top = 4.dp),
                    ) {
                        OutlinedButton(
                            onClick = {
                                testing = true
                                result = null
                                onTest(draft) {
                                    result = it
                                    testing = false
                                }
                            },
                            enabled = canSave && !testing,
                        ) {
                            if (testing) {
                                CircularProgressIndicator(
                                    modifier = Modifier.padding(end = 8.dp),
                                    strokeWidth = 2.dp,
                                )
                            }
                            Text(if (testing) "Testing…" else "Test")
                        }
                        val r = result
                        if (r != null) {
                            Text(
                                text = if (r.ok) "✓ ${r.message}" else "✗ ${r.message}",
                                style = MaterialTheme.typography.bodyMedium,
                                color = if (r.ok) MaterialTheme.colorScheme.primary
                                else MaterialTheme.colorScheme.error,
                            )
                        }
                    }

                    // Actions live inside the scrollable content so they stay
                    // reachable while the on-screen keyboard is open.
                    Row(
                        horizontalArrangement = Arrangement.End,
                        modifier = Modifier.fillMaxWidth().padding(top = 8.dp),
                    ) {
                        TextButton(onClick = onDismiss) { Text("Cancel") }
                        TextButton(onClick = { onSave(draft) }, enabled = canSave) {
                            Text("Save")
                        }
                    }
                }
            }
        }
    }
}
