package app.bplay.sdf

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.bplay.MainActivity
import app.bplay.data.AppPrefs
import app.bplay.player.AudioTap
import app.bplay.player.PlayerHolder
import app.bplay.player.PlayerUiState
import app.bplay.ui.theme.BPlayTheme
import kotlinx.coroutines.flow.MutableStateFlow

/**
 * BPlay SDF diagnostic shell.
 *
 * The SDF flavor deliberately is not a second full front end. It launches this
 * focused diagnostic surface backed by the shared process-wide [PlayerHolder]
 * and [AudioTap]: a raymarched SDF scene driven by real libmpv audio plus live
 * GL/FPS/player/audio diagnostics. Browsing, playback, settings and libraries
 * remain in the single Compose shell; incoming media intents and the button
 * below hand off to [MainActivity].
 */
class SdfActivity : ComponentActivity() {

    private val audioPermission = registerForActivityResult(
        ActivityResultContracts.RequestPermission(),
    ) { granted ->
        audioGranted = granted
        if (granted) AudioTap.acquire()
    }

    private var audioGranted by mutableStateOf(false)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        if (forwardIncomingIntent(intent)) return
        // Ensure the shared session id exists even if mpv has not been created
        // yet in this process (e.g. cold launch straight into diagnostics).
        AudioTap.sessionId(applicationContext)
        audioGranted = ContextCompat.checkSelfPermission(
            this, Manifest.permission.RECORD_AUDIO,
        ) == PackageManager.PERMISSION_GRANTED
        if (audioGranted) AudioTap.acquire()
        val prefs = AppPrefs(applicationContext)
        setContent {
            val settings by prefs.settings.collectAsStateWithLifecycle()
            BPlayTheme(accent = settings.accent, textScale = settings.appTextScale) {
                SdfDiagnosticScreen(
                    audioGranted = audioGranted,
                    onRequestAudio = {
                        audioPermission.launch(Manifest.permission.RECORD_AUDIO)
                    },
                    onOpenApp = {
                        startActivity(Intent(this, MainActivity::class.java))
                        finish()
                    },
                )
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        forwardIncomingIntent(intent)
    }

    override fun onDestroy() {
        if (audioGranted) AudioTap.release()
        super.onDestroy()
    }

    /** Media intents belong to the shared Compose shell, not the diagnostic view. */
    private fun forwardIncomingIntent(intent: Intent?): Boolean {
        intent ?: return false
        val action = intent.action
        val media = action == Intent.ACTION_VIEW || action == Intent.ACTION_SEND ||
            action == MainActivity.ACTION_PLAY_URI || action == MainActivity.ACTION_SHOW_PLAYER ||
            action == MainActivity.ACTION_ENTER_PIP
        if (!media) return false
        startActivity(Intent(intent).setClass(this, MainActivity::class.java))
        finish()
        return true
    }
}

@Composable
private fun SdfDiagnosticScreen(
    audioGranted: Boolean,
    onRequestAudio: () -> Unit,
    onOpenApp: () -> Unit,
) {
    val idle = remember { MutableStateFlow(PlayerUiState(available = false)) }
    val controller = remember { PlayerHolder.peek() }
    val stateFlow = remember(controller) { controller?.state ?: idle }
    val player by stateFlow.collectAsStateWithLifecycle()
    val audio by AudioTap.frame.collectAsState()
    val tapError by AudioTap.error.collectAsState()
    var info by remember { mutableStateOf(Stats()) }
    val listener = remember {
        object : BPlaySdfView.StatsListener {
            override fun onStats(fps: Float, renderer: String, version: String, error: String) {
                info = Stats(fps, renderer, version, error)
            }
        }
    }

    Box(Modifier.fillMaxSize().background(Color(0xFF05070C))) {
        AndroidView(
            factory = { ctx ->
                BPlaySdfView(ctx).also { view ->
                    view.setStatsListener(listener)
                    view.setAudioFrame(
                        audio.level, audio.bands, audio.bass, audio.mid, audio.treble,
                    )
                }
            },
            update = { view ->
                view.setAudioFrame(
                    audio.level, audio.bands, audio.bass, audio.mid, audio.treble,
                )
            },
            modifier = Modifier.fillMaxSize(),
        )

        Column(
            modifier = Modifier
                .align(Alignment.TopStart)
                .padding(16.dp)
                .fillMaxWidth(0.72f)
                .verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Surface(
                color = Color.Black.copy(alpha = 0.62f),
                shape = RoundedCornerShape(12.dp),
            ) {
                Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(
                        "BPlay SDF diagnostic shell",
                        color = Color.White,
                        style = MaterialTheme.typography.titleMedium,
                    )
                    Text(
                        "OpenGL ES 3.0 raymarched SDF scene driven by the real libmpv audio tap. " +
                            "The full app (browse, player, settings) lives in the shared Compose shell.",
                        color = Color.White.copy(alpha = 0.72f),
                        style = MaterialTheme.typography.labelSmall,
                    )
                    Text(
                        "FPS ${"%.1f".format(info.fps)}   ${info.renderer}   ${info.version}",
                        color = Color(0xFF80CBC4),
                        style = MaterialTheme.typography.labelSmall,
                        fontFamily = FontFamily.Monospace,
                    )
                    if (info.error.isNotBlank()) {
                        Text(
                            info.error,
                            color = Color(0xFFFF8A80),
                            style = MaterialTheme.typography.labelSmall,
                        )
                    }
                    Text(
                        "player=${if (controller != null) "active" else "idle"}  " +
                            "media=${player.title.ifBlank { "-" }}  " +
                            "playing=${player.playing && !player.paused}  " +
                            "pos=${"%.1f".format(player.position)}s",
                        color = Color.White.copy(alpha = 0.8f),
                        style = MaterialTheme.typography.labelSmall,
                        fontFamily = FontFamily.Monospace,
                    )
                    Text(
                        if (audioGranted) {
                            "audio tap: level=${"%.2f".format(audio.level)} bass=${"%.2f".format(audio.bass)} " +
                                "mid=${"%.2f".format(audio.mid)} treble=${"%.2f".format(audio.treble)}" +
                                (tapError?.let { "  err=$it" } ?: "")
                        } else {
                            "audio tap: permission not granted (required by Android Visualizer; " +
                                "only BPlay's playback session is analysed, no microphone capture)"
                        },
                        color = if (audioGranted) Color(0xFF80CBC4) else Color(0xFFFFB74D),
                        style = MaterialTheme.typography.labelSmall,
                        fontFamily = FontFamily.Monospace,
                    )
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Button(onClick = onOpenApp) { Text("Open full BPlay") }
                        if (!audioGranted) {
                            OutlinedButton(onClick = onRequestAudio) { Text("Enable audio tap") }
                        }
                    }
                    if (audioGranted) {
                        AudioBandStrip(audio.bands)
                    }
                }
            }
        }
    }
}

private data class Stats(
    val fps: Float = 0f,
    val renderer: String = "",
    val version: String = "",
    val error: String = "",
)

@Composable
private fun AudioBandStrip(bands: FloatArray) {
    Row(
        modifier = Modifier.fillMaxWidth().height(30.dp),
        horizontalArrangement = Arrangement.spacedBy(1.dp),
        verticalAlignment = Alignment.Bottom,
    ) {
        bands.forEach { v ->
            Box(
                Modifier
                    .weight(1f)
                    .height((2 + 28 * v.coerceIn(0f, 1f)).dp)
                    .background(Color(0xFF4DB6AC)),
            )
        }
    }
}
