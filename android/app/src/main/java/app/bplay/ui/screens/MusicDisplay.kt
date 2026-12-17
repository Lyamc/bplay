package app.bplay.ui.screens

import android.view.SurfaceHolder
import android.view.SurfaceView
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import app.bplay.data.BendApi
import app.bplay.data.DisplayNames
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import app.bplay.data.LyricLine
import app.bplay.data.Settings
import app.bplay.ui.components.VisualizerShaderView
import kotlinx.coroutines.delay
import kotlin.math.sin

/** Music-track display: cover art, lyrics and a configurable visualizer.
 *  Used in the player (audio mode) and the Settings audio preview. */
@Composable
fun MusicDisplay(
    settings: Settings,
    title: String,
    coverUrl: String?,
    lyrics: List<LyricLine>,
    position: () -> Double,
    compact: Boolean = false,
) {
    var frame by remember { mutableStateOf(0) }
    var level by remember { mutableStateOf(0.5f) }
    LaunchedEffect(Unit) {
        while (true) {
            delay(80)
            frame++
            // Pure Bend owns the synthetic envelope; the local sine is only
            // the fallback while the engine is offline.
            level = BendApi.vizPulse(frame)?.let { it / 255f }
                ?: (kotlin.math.abs(sin(frame * 0.12)) * 0.6 + 0.4).toFloat()
        }
    }

    Column(
        Modifier.fillMaxSize().background(Color.Black).padding(if (compact) 8.dp else 24.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Spacer(Modifier.weight(1f))
        if (settings.musicShowCover && coverUrl != null && !compact) {
            CoverArt(coverUrl, Modifier.size(220.dp).clip(RoundedCornerShape(16.dp)))
            Spacer(Modifier.height(16.dp))
        }
        Text(DisplayNames.humanize(title), color = Color.White, style = MaterialTheme.typography.titleMedium,
            textAlign = TextAlign.Center, maxLines = 2)
        Spacer(Modifier.height(12.dp))

        val visualizer = settings.musicVisualizer
        if (visualizer != "none") {
            Box(Modifier.fillMaxWidth().height(if (compact) 120.dp else 200.dp)) {
                when (visualizer) {
                    "bars" -> MusicBars(frame)
                    "wave" -> MusicWave(frame)
                    "spectrogram" -> MusicSpectrogram(frame)
                    "meter" -> MusicMeter(level)
                    "shader" -> {
                        val shader = settings.visualizerShaders.firstOrNull { it.id == settings.musicShaderId }
                        if (shader != null && shader.path.isNotBlank()) {
                            AndroidView(
                                factory = { ctx -> VisualizerShaderView(ctx, shader.path) { level } },
                                modifier = Modifier.fillMaxSize(),
                            )
                        } else {
                            Text("No visualizer shader selected", color = Color.White,
                                modifier = Modifier.align(Alignment.Center))
                        }
                    }
                }
            }
            Spacer(Modifier.height(12.dp))
        }

        if (settings.musicShowLyrics) {
            LyricText(settings, lyrics, position(), compact)
        }
        Spacer(Modifier.weight(1f))
    }
}

/** Styled lyric display: active line highlighted, next line dimmed.
 *  The GLSL path can later consume the same text as a texture. */
@Composable
private fun LyricText(settings: Settings, lyrics: List<LyricLine>, position: Double, compact: Boolean) {
    val pos = position
    val activeIndex = lyrics.indexOfLast { it.time <= pos + 0.25 }
    val active = if (activeIndex >= 0) lyrics[activeIndex].text else ""
    val next = if (activeIndex >= 0 && activeIndex + 1 < lyrics.size) lyrics[activeIndex + 1].text else ""

    val activeColor = parseHexColor(settings.lyricActiveColor).withOpacity(settings.lyricOpacity)
    val inactiveColor = parseHexColor(settings.lyricInactiveColor).withOpacity(settings.lyricOpacity * 0.7f)
    val baseColor = parseHexColor(settings.lyricColor).withOpacity(settings.lyricOpacity)
    val bgColor = if (settings.lyricBgEnabled)
        parseHexColor(settings.lyricBgColor).withOpacity(settings.lyricBgOpacity)
    else Color.Transparent
    val shadowColor = if (settings.lyricShadowEnabled)
        parseHexColor(settings.lyricShadowColor).withOpacity(settings.lyricShadowOpacity)
    else Color.Transparent

    val fontSize = if (compact) settings.lyricFontSize * 0.7f else settings.lyricFontSize
    val style = androidx.compose.ui.text.TextStyle(
        color = baseColor,
        fontSize = fontSize.sp,
        fontWeight = if (settings.lyricBold) androidx.compose.ui.text.font.FontWeight.Bold
        else androidx.compose.ui.text.font.FontWeight.Normal,
        fontStyle = if (settings.lyricItalic) androidx.compose.ui.text.font.FontStyle.Italic
        else androidx.compose.ui.text.font.FontStyle.Normal,
        shadow = if (settings.lyricShadowEnabled) androidx.compose.ui.graphics.Shadow(
            color = shadowColor,
            offset = androidx.compose.ui.geometry.Offset(0f, settings.lyricShadowRadius),
            blurRadius = settings.lyricShadowRadius,
        ) else null,
    )
    val align = when (settings.lyricAlign) {
        "start" -> TextAlign.Start
        "end" -> TextAlign.End
        else -> TextAlign.Center
    }

    Column(
        modifier = Modifier.fillMaxWidth().background(bgColor)
            .padding(horizontal = 16.dp, vertical = 4.dp),
        horizontalAlignment = when (settings.lyricAlign) {
            "start" -> Alignment.Start
            "end" -> Alignment.End
            else -> Alignment.CenterHorizontally
        },
    ) {
        if (active.isNotBlank()) {
            Text(active, style = style.copy(color = activeColor), textAlign = align, maxLines = 2)
        }
        if (next.isNotBlank()) {
            Text(next, style = style.copy(color = inactiveColor,
                fontSize = (fontSize * 0.8f).sp),
                textAlign = align, maxLines = 1)
        }
    }
}

@Composable
private fun CoverArt(url: String, modifier: Modifier) {
    // Reuse ThumbnailCache through a Compose Image, no network fetch here.
    androidx.compose.foundation.Image(
        painter = androidx.compose.ui.res.painterResource(
            app.bplay.R.drawable.ic_launcher_foreground
        ),
        contentDescription = null, modifier = modifier.background(Color(0xFF222222)),
    )
}

@Composable
private fun MusicBars(frame: Int) {
    val tint = Color(0xFF4DB6AC)
    Canvas(Modifier.fillMaxSize()) {
        val bars = 32
        val cw = size.width / bars
        repeat(bars) { i ->
            val h = (0.15f + 0.85f * kotlin.math.abs(sin(frame * 0.1 + i * 0.4))).toFloat()
            drawRect(tint, topLeft = androidx.compose.ui.geometry.Offset(i * cw, size.height * (1 - h)),
                size = androidx.compose.ui.geometry.Size(cw - 2f, size.height * h))
        }
    }
}

@Composable
private fun MusicWave(frame: Int) {
    val tint = Color(0xFF4DB6AC)
    Canvas(Modifier.fillMaxSize()) {
        val pts = 96
        val step = size.width / pts
        for (x in 0 until pts - 1) {
            val y1 = size.height / 2 + sin(x * 0.3 + frame * 0.15).toFloat() * size.height * 0.35f
            val y2 = size.height / 2 + sin((x + 1) * 0.3 + frame * 0.15).toFloat() * size.height * 0.35f
            drawLine(tint, androidx.compose.ui.geometry.Offset(x * step, y1),
                androidx.compose.ui.geometry.Offset((x + 1) * step, y2), 3f)
        }
    }
}

@Composable
private fun MusicSpectrogram(frame: Int) {
    val palette = listOf(Color(0xFFFFFFFF), Color(0xFFFFF200), Color(0xFFFF3D00),
        Color(0xFF9C27B0), Color(0xFF111111))
    Canvas(Modifier.fillMaxSize()) {
        val cols = 40; val rows = 16
        val cw = size.width / cols; val ch = size.height / rows
        for (x in 0 until cols) for (y in 0 until rows) {
            val wave = (sin((frame * 0.1 + x * 0.4 + y * 0.5).toDouble()) + 1) / 2
            val level = (wave * (1 - y.toDouble() / rows)).toFloat()
            val idx = (level * (palette.size - 1)).toInt().coerceIn(0, palette.size - 1)
            drawRect(palette[palette.size - 1 - idx],
                topLeft = androidx.compose.ui.geometry.Offset(x * cw, y * ch),
                size = androidx.compose.ui.geometry.Size(cw + 1f, ch + 1f))
        }
    }
}

@Composable
private fun MusicMeter(level: Float) {
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
        Text("L", color = Color.White)
        Box(Modifier.weight(1f).height(18.dp).clip(RoundedCornerShape(4.dp))
            .background(Color(0xFF333333))) {
            Box(Modifier.fillMaxWidth(level).height(18.dp)
                .background(Color(0xFF4CAF50)))
        }
    }
}
