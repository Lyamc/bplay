package app.bplay.ui.screens

import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.bplay.data.CorePhase
import app.bplay.data.CoreUiState
import app.bplay.data.Settings
import app.bplay.ui.theme.AccentAmber
import app.bplay.ui.theme.AccentViolet
import app.bplay.ui.theme.PrimaryTeal
import kotlinx.coroutines.delay
import kotlin.math.sin

@Composable
fun AppSample(s: Settings) {
    val accent = when (s.accent) {
        "amber" -> AccentAmber
        "violet" -> AccentViolet
        else -> PrimaryTeal
    }
    Column {
        Text("Aa — The quick brown fox", style = MaterialTheme.typography.bodyLarge,
            color = accent, fontWeight = FontWeight.SemiBold)
        Text("Sample text at ${(s.appTextScale * 100).toInt()}%",
            style = MaterialTheme.typography.bodyMedium)
        Text("Larger text is easier to read at a distance.",
            style = MaterialTheme.typography.labelMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
fun GeneralSample(s: Settings) {
    var tick by remember { mutableStateOf(0) }
    LaunchedEffect(Unit) {
        while (true) {
            delay(700)
            tick++
        }
    }
    val steps = 8
    val position = (tick % steps).toFloat() / steps
    Column {
        Text("Seek step ${s.seekStep}s", style = MaterialTheme.typography.bodyMedium)
        Spacer(Modifier.height(8.dp))
        Box(Modifier.fillMaxWidth().height(8.dp).clip(RoundedCornerShape(4.dp))
            .background(MaterialTheme.colorScheme.surfaceVariant)) {
            Box(Modifier.fillMaxWidth(position).height(8.dp)
                .background(MaterialTheme.colorScheme.primary))
        }
        Spacer(Modifier.height(6.dp))
        Text("Each jump moves ${s.seekStep}s — markers animate to show the step.",
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

/** When audio is playing, show the real music display; otherwise the test sample. */
@Composable
fun AudioPreview(
    settings: Settings,
    vm: app.bplay.AppViewModel,
    lyrics: List<app.bplay.data.LyricLine>,
    compact: Boolean = true,
) {
    val queue by vm.queue.collectAsStateWithLifecycle()
    val current = queue.current
    val playing by vm.controller.state.collectAsStateWithLifecycle()
    if (current != null && playing.playing && current.kind == "audio") {
        MusicDisplay(
            settings = settings,
            title = current.title,
            coverUrl = current.uri,
            coverFile = vm.nowPlayingThumbnail(),
            lyrics = lyrics,
            position = { vm.controller.state.value.position },
            compact = compact,
            playing = !playing.paused,
        )
    } else {
        AudioSample()
    }
}

private enum class AudioView(val label: String) {
    Visual("Visual"), Spectrogram("Spectrogram"), Meter("Meter"),
}

// AudioSample below is a style preview used only when nothing is playing.
// Actual playback uses MusicDisplay / AudioTap (real libmpv audio).

private enum class VisualMode(val label: String) {
    Bars("Bars"), Wave("Wave"), Dots("Dots"),
}

private enum class SpecMode(val label: String) {
    Db("dB"), Linear("linear"),
}

@Composable
fun AudioSample() {
    var view by remember { mutableStateOf(AudioView.Visual) }
    var visual by remember { mutableStateOf(VisualMode.Bars) }
    var spec by remember { mutableStateOf(SpecMode.Linear) }
    var frame by remember { mutableStateOf(0) }
    LaunchedEffect(Unit) {
        while (true) {
            delay(80)
            frame++
        }
    }

    Column {
        // Top-level mode
        SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
            AudioView.entries.forEachIndexed { i, v ->
                SegmentedButton(
                    selected = view == v,
                    onClick = { view = v },
                    shape = SegmentedButtonDefaults.itemShape(i, AudioView.entries.size),
                ) { Text(v.label) }
            }
        }
        Spacer(Modifier.height(8.dp))
        // Sub-mode row
        when (view) {
            AudioView.Visual -> SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                VisualMode.entries.forEachIndexed { i, m ->
                    SegmentedButton(
                        selected = visual == m,
                        onClick = { visual = m },
                        shape = SegmentedButtonDefaults.itemShape(i, VisualMode.entries.size),
                    ) { Text(m.label) }
                }
            }
            AudioView.Spectrogram -> SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                SpecMode.entries.forEachIndexed { i, m ->
                    SegmentedButton(
                        selected = spec == m,
                        onClick = { spec = m },
                        shape = SegmentedButtonDefaults.itemShape(i, SpecMode.entries.size),
                    ) { Text(m.label) }
                }
            }
            AudioView.Meter -> {}
        }
        Spacer(Modifier.height(10.dp))
        when (view) {
            AudioView.Visual -> when (visual) {
                VisualMode.Bars -> VisualBars(frame)
                VisualMode.Wave -> VisualWave(frame)
                VisualMode.Dots -> VisualDots(frame)
            }
            AudioView.Spectrogram -> when (spec) {
                SpecMode.Db -> SpectrogramDb(frame)
                SpecMode.Linear -> SpectrogramLinear(frame)
            }
            AudioView.Meter -> MeterView(frame)
        }
        Spacer(Modifier.height(6.dp))
        Text(
            when {
                view == AudioView.Visual -> "Style preview: ${visual.label.lowercase()} visual (live audio is used during playback)."
                view == AudioView.Spectrogram -> "Spectrogram style preview (${spec.label}); live audio is used during playback."
                else -> "Peak meter style preview; live audio is used during playback."
            },
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

@Composable
private fun VisualBars(frame: Int) {
    val bars = 24
    Row(Modifier.fillMaxWidth().height(56.dp), verticalAlignment = Alignment.Bottom) {
        repeat(bars) { i ->
            val h = (16 + 40 * kotlin.math.abs(sin(frame * 0.12 + i * 0.5))).toInt()
            Spacer(Modifier.height(h.dp).weight(1f).padding(horizontal = 1.dp)
                .clip(RoundedCornerShape(2.dp))
                .background(MaterialTheme.colorScheme.primary))
        }
    }
}

@Composable
private fun VisualWave(frame: Int) {
    val tint = MaterialTheme.colorScheme.primary
    Canvas(Modifier.fillMaxWidth().height(56.dp)) {
        val w = size.width
        val h = size.height
        val points = 80
        val step = w / points
        for (x in 0 until points - 1) {
            val a1 = kotlin.math.sin(x * 0.35 + frame * 0.15).toFloat()
            val b1 = kotlin.math.sin(x * 0.07 + frame * 0.04).toFloat()
            val a2 = kotlin.math.sin((x + 1) * 0.35 + frame * 0.15).toFloat()
            val b2 = kotlin.math.sin((x + 1) * 0.07 + frame * 0.04).toFloat()
            val y1 = h / 2 + a1 * h * 0.35f * b1
            val y2 = h / 2 + a2 * h * 0.35f * b2
            drawLine(
                color = tint,
                start = Offset(x * step, y1),
                end = Offset((x + 1) * step, y2),
                strokeWidth = 3f,
            )
        }
    }
}

@Composable
private fun VisualDots(frame: Int) {
    val tint = MaterialTheme.colorScheme.primary
    Canvas(Modifier.fillMaxWidth().height(56.dp)) {
        val cols = 24
        val rows = 6
        val cw = size.width / cols
        val ch = size.height / rows
        for (x in 0 until cols) {
            for (y in 0 until rows) {
                val v = (kotlin.math.sin((x * 0.6 + y * 0.9 + frame * 0.2).toDouble()) + 1) / 2
                drawCircle(
                    color = tint.copy(alpha = (0.15 + v * 0.85).toFloat()),
                    radius = (cw.coerceAtMost(ch) * 0.35f * v.toFloat()).coerceAtLeast(1f),
                    center = Offset(x * cw + cw / 2, y * ch + ch / 2),
                )
            }
        }
    }
}

/** The original spectrogram design: a grid of cells lit by energy, with the
 *  palette mapped by level (white → yellow → red → purple → black). */
@Composable
private fun SpectrogramLinear(frame: Int) {
    val palette = listOf(
        Color(0xFFFFFFFF), Color(0xFFFFF200), Color(0xFFFF3D00),
        Color(0xFF9C27B0), Color(0xFF000000),
    )
    Canvas(
        Modifier.fillMaxWidth().height(88.dp).clip(RoundedCornerShape(8.dp))
    ) {
        val cols = 32
        val rows = 12
        val cw = size.width / cols
        val ch = size.height / rows
        for (x in 0 until cols) {
            val energy = (kotlin.math.abs(kotlin.math.sin(frame * 0.09 + x * 0.4)) * rows).toInt() + 1
            for (y in 0 until rows) {
                val level = (rows - 1 - y).coerceIn(0, rows - 1)
                val idx = (level.toFloat() / rows * (palette.size - 1)).toInt()
                    .coerceIn(0, palette.size - 1)
                drawRect(
                    color = if (level < energy) palette[idx] else Color(0xFF111111),
                    topLeft = Offset(x * cw, y * ch),
                    size = Size(cw + 1f, ch + 1f),
                )
            }
        }
    }
}

/** dB spectrogram: scrolling, log-scaled (low frequencies stronger). */
@Composable
private fun SpectrogramDb(frame: Int) {
    val palette = listOf(
        Color(0xFFFFFFFF), Color(0xFFFFF200), Color(0xFFFF3D00),
        Color(0xFF9C27B0), Color(0xFF000000),
    )
    Canvas(
        Modifier.fillMaxWidth().height(88.dp).clip(RoundedCornerShape(8.dp))
    ) {
        val cols = 40
        val rows = 14
        val cw = size.width / cols
        val ch = size.height / rows
        for (x in 0 until cols) {
            val age = cols - 1 - x
            val t = frame - age
            for (y in 0 until rows) {
                // Log-like frequency axis: low rows (bass) carry more energy.
                val freqBias = 1f - (y.toFloat() / rows) * 0.7f
                val wave = ((kotlin.math.sin((t * 0.15 + y * 0.55).toDouble()) *
                    kotlin.math.sin((t * 0.07 + x * 0.31).toDouble())).toFloat() + 1f) / 2f
                val energy = (wave * freqBias).coerceIn(0f, 1f)
                val fade = (1f - age.toFloat() / cols).coerceIn(0.15f, 1f)
                val level = (energy * fade * (palette.size - 1)).toInt()
                    .coerceIn(0, palette.size - 1)
                drawRect(
                    color = palette[palette.size - 1 - level],
                    topLeft = Offset(x * cw, y * ch),
                    size = Size(cw + 1f, ch + 1f),
                )
            }
        }
    }
}

/** Stereo peak meter with a clipping indicator. */
@Composable
private fun MeterView(frame: Int) {
    // Occasional simulated peaks that hit the clip threshold.
    val left = (60 + 38 * kotlin.math.abs(sin(frame * 0.07))).toInt().coerceIn(0, 100)
    val right = (55 + 42 * kotlin.math.abs(sin(frame * 0.09 + 1.2))).toInt().coerceIn(0, 100)
    val clipped = left >= 98 || right >= 98
    Column {
        MeterChannel("L", left)
        Spacer(Modifier.height(6.dp))
        MeterChannel("R", right)
        Spacer(Modifier.height(8.dp))
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(
                Modifier.width(12.dp).height(12.dp).clip(RoundedCornerShape(2.dp))
                    .background(if (clipped) Color(0xFFF44336) else Color(0xFF333333))
            )
            Spacer(Modifier.width(6.dp))
            Text(
                if (clipped) "CLIP" else "No clipping",
                style = MaterialTheme.typography.labelMedium,
                color = if (clipped) Color(0xFFF44336) else MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

@Composable
private fun MeterChannel(label: String, level: Int) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(label, style = MaterialTheme.typography.labelMedium,
            modifier = Modifier.width(16.dp))
        Box(Modifier.fillMaxWidth().height(10.dp).clip(RoundedCornerShape(5.dp))
            .background(MaterialTheme.colorScheme.surfaceVariant)) {
            Box(
                Modifier.fillMaxWidth(level / 100f).height(10.dp)
                    .background(
                        Brush.horizontalGradient(
                            listOf(Color(0xFF4CAF50), Color(0xFFFFEB3B), Color(0xFFF44336))
                        )
                    )
            )
        }
        Spacer(Modifier.width(6.dp))
        Text("$level", style = MaterialTheme.typography.labelSmall,
            modifier = Modifier.width(28.dp))
    }
}

@Composable
fun SubtitleSample(s: Settings, liveText: String) {
    var sample by remember { mutableStateOf(0) } // 0=None, 1=A, 2=B, 3=C
    val samples = listOf(
        "None" to "Show the subtitle currently playing in the video.",
        "A" to "Short line — tests basic placement and timing.",
        "B" to "A much longer caption that wraps across two lines to test line breaking and box sizing.",
        "C" to "123: Hello, world! — tests numbers, punctuation and mixed case.",
    )
    val text = when (sample) {
        0 -> liveText.ifBlank { "(no subtitle playing)" }
        1 -> samples[1].first
        2 -> samples[2].first
        else -> samples[3].first
    }
    Column {
        Text("Default language: ${s.subLang}", style = MaterialTheme.typography.bodyMedium)
        Spacer(Modifier.height(8.dp))
        SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
            samples.forEachIndexed { i, (label, _) ->
                SegmentedButton(
                    selected = sample == i,
                    onClick = { sample = i },
                    shape = SegmentedButtonDefaults.itemShape(i, samples.size),
                ) { Text(label) }
            }
        }
        Spacer(Modifier.height(10.dp))
        Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(8.dp))
            .background(Color.Black).padding(12.dp)) {
            Text(
                text,
                color = Color.White,
                style = MaterialTheme.typography.bodyLarge,
                modifier = Modifier.align(Alignment.Center),
            )
        }
        Spacer(Modifier.height(6.dp))
        Text(samples[sample].second,
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text("Auto-add ${if (s.autoExternalSubs) "is on" else "is off"}.",
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
fun NetworkSample(
    core: CoreUiState,
    player: app.bplay.player.PlayerUiState? = null,
    coreState: (() -> CoreUiState)? = null,
    playerState: (() -> app.bplay.player.PlayerUiState)? = null,
) {
    val color = when (core.phase) {
        CorePhase.Online -> Color(0xFF4CAF50)
        CorePhase.Starting -> AccentAmber
        CorePhase.Offline -> Color(0xFFF44336)
    }
    var pulse by remember { mutableStateOf(0f) }
    LaunchedEffect(Unit) {
        while (true) {
            delay(1000)
            pulse = (pulse + 1f) % 2f
        }
    }
    Column {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Spacer(Modifier.size(10.dp).clip(RoundedCornerShape(5.dp)).background(color))
            Spacer(Modifier.width(8.dp))
            Text("Core ${core.phase.name.lowercase()}", style = MaterialTheme.typography.bodyMedium)
        }
        Spacer(Modifier.height(8.dp))
        LinearProgressIndicator(progress = { pulse }, modifier = Modifier.fillMaxWidth())
        Spacer(Modifier.height(6.dp))
        Text(
            core.info?.let { "${it.name} ${it.version}" } ?: "Network shares unavailable",
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        if (playerState != null && coreState != null) {
            Spacer(Modifier.height(10.dp))
            NetworkStatsGraph(coreState, playerState)
        } else if (player != null) {
            Spacer(Modifier.height(10.dp))
            NetworkStatsGraph({ core }, { player })
        }
    }
}
