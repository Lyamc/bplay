package app.bplay.ui.screens

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import app.bplay.data.BendApi
import app.bplay.data.CorePhase
import app.bplay.data.CoreUiState
import app.bplay.player.PlayerUiState
import kotlinx.coroutines.delay

data class NetSample(
    val bandwidthKbps: Float,
    val latencyMs: Float,
    val cacheSeconds: Float,
    val bufferingPct: Float,
)

/**
 * Live network performance graph. State is supplied via lambdas and read with
 * [rememberUpdatedState] so the sampler loop always sees the latest values
 * (capturing a PlayerUiState object in LaunchedEffect(Unit) would freeze it).
 */
@Composable
fun NetworkStatsGraph(
    coreState: () -> CoreUiState,
    playerState: () -> PlayerUiState,
) {
    val samples = remember { mutableStateListOf<NetSample>() }
    val currentCore = rememberUpdatedState(coreState)
    val currentPlayer = rememberUpdatedState(playerState)

    LaunchedEffect(Unit) {
        // The ring lives in the engine (`core/telemetry.bend`), so it also
        // survives this composable being recreated while a sample tab is open.
        BendApi.telemetryClear()
        while (true) {
            val core = currentCore.value()
            val player = currentPlayer.value()
            val bandwidth = (player.cacheSpeed / 1024.0).coerceIn(0.0, 20000.0).toInt()
            val latency = if (core.phase == CorePhase.Online) 12 else 999
            val cache = player.cacheDuration.coerceIn(0.0, 300.0).toInt()
            val buffering = (player.bufferingState * 100.0).coerceIn(0.0, 100.0).toInt()
            val remote = BendApi.telemetryPush(bandwidth, latency, cache, buffering)
            if (remote != null) {
                samples.clear()
                remote.forEach {
                    samples.add(
                        NetSample(
                            bandwidthKbps = it.bandwidthKbps.toFloat(),
                            latencyMs = it.latencyMs.toFloat(),
                            cacheSeconds = it.cacheSeconds.toFloat(),
                            bufferingPct = it.bufferingPct.toFloat(),
                        )
                    )
                }
            } else {
                samples.add(
                    NetSample(
                        bandwidthKbps = bandwidth.toFloat(),
                        latencyMs = latency.toFloat(),
                        cacheSeconds = cache.toFloat(),
                        bufferingPct = buffering.toFloat(),
                    )
                )
                if (samples.size > 60) samples.removeAt(0)
            }
            delay(500)
        }
    }

    val core = currentCore.value()
    val player = currentPlayer.value()
    val bwColor = Color(0xFF64B5F6)
    val latColor = Color(0xFFFFC107)
    val cacheColor = Color(0xFF81C784)

    Column {
        Row {
            Text("Bandwidth", color = bwColor, style = MaterialTheme.typography.labelSmall)
            Spacer(Modifier.weight(1f))
            Text("${(player.cacheSpeed / 1024).toInt()} KB/s",
                style = MaterialTheme.typography.labelSmall)
        }
        Row {
            Text("Latency", color = latColor, style = MaterialTheme.typography.labelSmall)
            Spacer(Modifier.weight(1f))
            Text(if (core.phase == CorePhase.Online) "~12 ms" else "offline",
                style = MaterialTheme.typography.labelSmall)
        }
        Row {
            Text("Cache", color = cacheColor, style = MaterialTheme.typography.labelSmall)
            Spacer(Modifier.weight(1f))
            Text("${player.cacheDuration.toInt()}s / ${(player.bufferingState * 100).toInt()}%",
                style = MaterialTheme.typography.labelSmall)
        }
        Spacer(Modifier.height(8.dp))
        Canvas(Modifier.fillMaxWidth().height(100.dp)) {
            val w = size.width
            val h = size.height
            if (samples.isEmpty()) return@Canvas
            fun drawSeries(get: (NetSample) -> Float, max: Float, color: Color) {
                for (i in 1 until samples.size) {
                    val x0 = (i - 1) * w / 60f
                    val x1 = i * w / 60f
                    val y0 = h - (get(samples[i - 1]).coerceIn(0f, max) / max) * h
                    val y1 = h - (get(samples[i]).coerceIn(0f, max) / max) * h
                    drawLine(color, Offset(x0, y0), Offset(x1, y1), 2f)
                }
            }
            drawSeries({ it.latencyMs }, 1000f, latColor)
            drawSeries({ it.cacheSeconds }, 300f, cacheColor)
            drawSeries({ it.bandwidthKbps }, 20000f, bwColor)
        }
        Text("Graph: blue bandwidth, amber latency, green cache (last 30s).",
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}
