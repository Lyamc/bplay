package app.bplay.ui.screens

import android.Manifest
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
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
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.MusicNote
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.bplay.data.DisplayNames
import app.bplay.data.LyricLine
import app.bplay.data.Settings
import app.bplay.player.AudioFrame
import app.bplay.player.AudioTap
import app.bplay.ui.components.ThumbnailCache
import app.bplay.ui.components.VisualizerShaderView
import java.io.File

/** Music-track display: cover art, lyrics and a configurable visualizer.
 *  Used in the player (audio mode) and the Settings audio preview.
 *
 *  Visualizer data comes from [AudioTap], a real capture of libmpv's own
 *  AudioTrack session. No synthetic animation is used when the tap is idle. */
@Composable
fun MusicDisplay(
    settings: Settings,
    title: String,
    coverUrl: String?,
    lyrics: List<LyricLine>,
    position: () -> Double,
    compact: Boolean = false,
    playing: Boolean = true,
    coverFile: File? = null,
) {
    val context = LocalContext.current
    val visualizer = settings.musicVisualizer
    var hasPermission by remember {
        mutableStateOf(
            ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO) ==
                PackageManager.PERMISSION_GRANTED,
        )
    }
    var askedPermission by remember { mutableStateOf(false) }
    val permissionLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestPermission(),
    ) { granted ->
        hasPermission = granted
        askedPermission = true
    }
    val wantTap = visualizer != "none" && playing
    LaunchedEffect(wantTap) {
        if (wantTap && !hasPermission && !askedPermission) {
            askedPermission = true
            permissionLauncher.launch(Manifest.permission.RECORD_AUDIO)
        }
    }
    DisposableEffect(hasPermission, wantTap) {
        val held = hasPermission && wantTap
        if (held) AudioTap.acquire()
        onDispose { if (held) AudioTap.release() }
    }

    val audio by AudioTap.frame.collectAsStateWithLifecycle()
    val tapError by AudioTap.error.collectAsStateWithLifecycle()
    val pos = position()
    val activeIndex = lyrics.indexOfLast { it.time <= pos + 0.25 }
    val activeLyric = if (activeIndex >= 0) lyrics[activeIndex].text else ""
    val nextLyric = if (activeIndex >= 0 && activeIndex + 1 < lyrics.size) {
        lyrics[activeIndex + 1].text
    } else ""
    val previousLyric = if (activeIndex > 0) lyrics[activeIndex - 1].text else ""
    val lyricPos = settings.lyricPosition
    val showLyrics = settings.musicShowLyrics

    Box(Modifier.fillMaxSize().background(Color.Black)) {
        Column(
            Modifier.fillMaxSize().padding(if (compact) 8.dp else 24.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.Center,
        ) {
            if (settings.musicShowCover && !compact && (coverUrl != null || coverFile != null)) {
                CoverArt(coverUrl, coverFile, Modifier.size(220.dp).clip(RoundedCornerShape(16.dp)))
                Spacer(Modifier.height(16.dp))
            }
            Text(
                DisplayNames.humanize(title),
                color = Color.White,
                style = MaterialTheme.typography.titleMedium,
                textAlign = TextAlign.Center,
                maxLines = 2,
            )
            if (showLyrics && lyricPos == "center") {
                Spacer(Modifier.height(8.dp))
                LyricText(settings, previousLyric, activeLyric, nextLyric, compact)
            }
            Spacer(Modifier.height(12.dp))

            if (visualizer != "none" && !hasPermission) {
                Text(
                    "The visualizer analyses BPlay's own playback. Android requires microphone " +
                        "permission for its Visualizer API; no microphone audio is recorded.",
                    color = Color.White.copy(alpha = 0.72f),
                    style = MaterialTheme.typography.labelSmall,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.padding(horizontal = 8.dp),
                )
                TextButton(onClick = {
                    permissionLauncher.launch(Manifest.permission.RECORD_AUDIO)
                }) { Text("Enable audio visualizer") }
            }

            if (visualizer != "none") {
                Box(Modifier.fillMaxWidth().height(if (compact) 120.dp else 200.dp)) {
                    when (visualizer) {
                        "bars" -> MusicBars(audio.bands)
                        "wave" -> MusicWave(audio.waveform)
                        "spectrogram" -> MusicSpectrogram(audio.bands)
                        "meter" -> MusicMeter(audio.level)
                        "shader" -> {
                            val shader = settings.visualizerShaders.firstOrNull { it.id == settings.musicShaderId }
                            val source = shader?.source?.takeIf { it.isNotBlank() }
                                ?: shader?.path.orEmpty()
                            if (shader != null && source.isNotBlank()) {
                                var shaderError by remember(shader.id) { mutableStateOf<String?>(null) }
                                val lyricBitmap: Bitmap? = if (
                                    settings.lyricGpuEnabled && showLyrics &&
                                    activeLyric.isNotBlank()
                                ) {
                                    remember(previousLyric, activeLyric, nextLyric,
                                        settings.lyricFontSize, settings.lyricColor,
                                        settings.lyricOpacity, settings.lyricActiveColor,
                                        settings.lyricInactiveColor) {
                                        renderLyricBitmap(settings, previousLyric, activeLyric, nextLyric)
                                    }
                                } else null
                                key(shader.id) {
                                    AndroidView(
                                        factory = { ctx ->
                                            VisualizerShaderView(
                                                context = ctx,
                                                source = source,
                                                audioProvider = { AudioTap.frame.value },
                                                onError = { msg -> shaderError = msg },
                                            )
                                        },
                                        update = { view -> view.setLyricTexture(lyricBitmap) },
                                        modifier = Modifier.fillMaxSize(),
                                    )
                                }
                                shaderError?.let { err ->
                                    Text(
                                        err,
                                        color = Color(0xFFFF8A80),
                                        style = MaterialTheme.typography.labelSmall,
                                        modifier = Modifier.align(Alignment.BottomCenter),
                                    )
                                }
                            } else {
                                Text(
                                    "No visualizer shader selected",
                                    color = Color.White,
                                    modifier = Modifier.align(Alignment.Center),
                                )
                            }
                        }
                    }
                    if (tapError != null && hasPermission) {
                        Text(
                            "Audio tap unavailable: $tapError",
                            color = Color(0xFFFFB74D),
                            style = MaterialTheme.typography.labelSmall,
                            modifier = Modifier.align(Alignment.TopEnd),
                        )
                    }
                }
            }
        }

        if (showLyrics && lyricPos != "center") {
            Box(
                Modifier.fillMaxSize().padding(if (compact) 8.dp else 16.dp),
                contentAlignment = if (lyricPos == "top") Alignment.TopCenter else Alignment.BottomCenter,
            ) {
                LyricText(settings, previousLyric, activeLyric, nextLyric, compact)
            }
        }
    }
}

/** Styled lyric display: previous/active/next lines. */
@Composable
private fun LyricText(
    settings: Settings,
    previous: String,
    active: String,
    next: String,
    compact: Boolean,
) {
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
        if (previous.isNotBlank()) {
            Text(
                previous,
                style = style.copy(
                    color = baseColor.copy(alpha = baseColor.alpha * 0.55f),
                    fontSize = (fontSize * 0.75f).sp,
                ),
                textAlign = align,
                maxLines = 1,
            )
        }
        if (active.isNotBlank()) {
            Text(active, style = style.copy(color = activeColor), textAlign = align, maxLines = 2)
        }
        if (next.isNotBlank()) {
            Text(
                next,
                style = style.copy(
                    color = inactiveColor,
                    fontSize = (fontSize * 0.8f).sp,
                ),
                textAlign = align,
                maxLines = 1,
            )
        }
    }
}

/** Compose the lyric lines into a bitmap for shaders sampling u_lyric. */
private fun renderLyricBitmap(
    settings: Settings,
    previous: String,
    active: String,
    next: String,
): Bitmap {
    val w = 512
    val h = 180
    val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bmp)
    if (settings.lyricBgEnabled) {
        canvas.drawColor(parseHexColor(settings.lyricBgColor).withOpacity(settings.lyricBgOpacity).toArgb())
    }
    val scale = (settings.lyricFontSize / 24f).coerceIn(0.6f, 2.0f)
    fun paint(color: Color, size: Float, bold: Boolean): Paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textAlign = when (settings.lyricAlign) {
            "start" -> Paint.Align.LEFT
            "end" -> Paint.Align.RIGHT
            else -> Paint.Align.CENTER
        }
        textSize = size
        this.color = color.toArgb()
        typeface = Typeface.create(
            Typeface.DEFAULT,
            (if (bold) Typeface.BOLD else Typeface.NORMAL) or
                (if (settings.lyricItalic) Typeface.ITALIC else 0),
        )
        if (settings.lyricShadowEnabled) {
            setShadowLayer(
                settings.lyricShadowRadius.coerceAtLeast(0.1f),
                0f,
                settings.lyricShadowRadius * 0.5f,
                parseHexColor(settings.lyricShadowColor).withOpacity(settings.lyricShadowOpacity).toArgb(),
            )
        }
    }
    val x = when (settings.lyricAlign) {
        "start" -> 16f
        "end" -> w - 16f
        else -> w / 2f
    }
    val activePaint = paint(
        parseHexColor(settings.lyricActiveColor).withOpacity(settings.lyricOpacity),
        30f * scale, settings.lyricBold,
    )
    val nextPaint = paint(
        parseHexColor(settings.lyricInactiveColor).withOpacity(settings.lyricOpacity * 0.7f),
        22f * scale, false,
    )
    val base = parseHexColor(settings.lyricColor).withOpacity(settings.lyricOpacity)
    val prevPaint = paint(
        base.copy(alpha = base.alpha * 0.55f),
        18f * scale, false,
    )
    fun fit(text: String, p: Paint, maxWidth: Float): String {
        if (text.isEmpty()) return text
        var t = text
        while (p.measureText(t) > maxWidth && t.length > 4) t = t.dropLast(2).trimEnd() + "\u2026"
        return t
    }
    if (previous.isNotBlank()) {
        canvas.drawText(fit(previous, prevPaint, w - 24f), x, 38f, prevPaint)
    }
    canvas.drawText(fit(active, activePaint, w - 24f), x, 98f, activePaint)
    if (next.isNotBlank()) {
        canvas.drawText(fit(next, nextPaint, w - 24f), x, 150f, nextPaint)
    }
    return bmp
}

@Composable
private fun CoverArt(url: String?, file: File?, modifier: Modifier) {
    val context = LocalContext.current
    val key = "cover:" + (url ?: file?.absolutePath ?: "")
    var bitmap by remember(key) { mutableStateOf<ImageBitmap?>(null) }
    LaunchedEffect(key, url, file?.absolutePath) {
        val fromUrl = if (!url.isNullOrBlank() && isRetrievableUrl(url)) {
            loadCoverFromUrl(context, key, url)
        } else null
        bitmap = fromUrl ?: file?.takeIf { it.isFile }?.let { ThumbnailCache.loadFile(key, it) }
    }
    Box(
        modifier = modifier.background(Color(0xFF222222)),
        contentAlignment = Alignment.Center,
    ) {
        val img = bitmap
        if (img != null) {
            Image(
                bitmap = img,
                contentDescription = "Cover art",
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize(),
            )
        } else {
            Icon(
                Icons.Filled.MusicNote,
                contentDescription = null,
                tint = Color.White.copy(alpha = 0.55f),
                modifier = Modifier.size(64.dp),
            )
        }
    }
}

private fun isRetrievableUrl(url: String): Boolean =
    url.startsWith("content://") || url.startsWith("file://") ||
        url.startsWith("http://") || url.startsWith("https://") ||
        url.startsWith("smb://") || url.startsWith("smbs://") ||
        url.startsWith("ftp://") || url.startsWith("ftps://") ||
        (!url.contains("://") && url.isNotBlank())

/** Load cover art for local/content URLs directly; for LAN share URLs bridge
 *  the native stream token through a temporary loopback-only HTTP server so
 *  MediaMetadataRetriever can read the embedded picture without downloading
 *  the whole media file. */
private suspend fun loadCoverFromUrl(
    context: android.content.Context,
    key: String,
    url: String,
): ImageBitmap? {
    if (url.startsWith("content://") || url.startsWith("file://") ||
        !url.contains("://")
    ) {
        return ThumbnailCache.loadCover(context, key, url)
    }
    if (url.startsWith("http://") || url.startsWith("https://")) {
        ThumbnailCache.loadCover(context, key, url)?.let { return it }
        // Direct HTTP failed (e.g. authenticated WebDAV): retry through the
        // native token bridge with a distinct cache key.
        return loadCoverViaBridge(context, "$key#bridge", url)
    }
    return loadCoverViaBridge(context, key, url)
}

private suspend fun loadCoverViaBridge(
    context: android.content.Context,
    key: String,
    url: String,
): ImageBitmap? {
    if (!app.bplay.data.BendApi.isReady()) return null
    val streamUrl = runCatching {
        app.bplay.player.PlayerHolder.resolveNativeStreamUrl(url, app.bplay.player.TokenScope.EPHEMERAL)
    }.getOrNull() ?: return null
    val token = streamUrl.substringAfter("://", "")
    val name = android.net.Uri.parse(url).lastPathSegment?.takeIf { it.isNotBlank() } ?: "cover"
    val server = app.bplay.player.LocalCastServer(context)
    return try {
        val localUrl = server.start(streamUrl, name, bindHost = "127.0.0.1") ?: return null
        ThumbnailCache.loadCover(context, key, localUrl)
    } finally {
        server.stop()
        if (token.isNotBlank()) app.bplay.player.PlayerHolder.releaseToken(token)
    }
}

@Composable
private fun MusicBars(bands: FloatArray) {
    val tint = Color(0xFF4DB6AC)
    Canvas(Modifier.fillMaxSize()) {
        val bars = bands.size.coerceAtLeast(1)
        val gap = 2f
        val cw = size.width / bars
        for (i in 0 until bars) {
            val v = bands.getOrElse(i) { 0f }.coerceIn(0f, 1f)
            val h = size.height * (0.04f + 0.96f * v)
            drawRect(
                tint,
                topLeft = Offset(i * cw, size.height - h),
                size = Size((cw - gap).coerceAtLeast(1f), h),
            )
        }
    }
}

@Composable
private fun MusicWave(waveform: FloatArray) {
    val tint = Color(0xFF4DB6AC)
    Canvas(Modifier.fillMaxSize()) {
        val pts = waveform.size.coerceAtLeast(2)
        val step = size.width / (pts - 1)
        var prevX = 0f
        var prevY = size.height / 2f
        for (i in 0 until pts) {
            val sample = waveform.getOrElse(i) { 0f }.coerceIn(-1f, 1f)
            val x = i * step
            val y = size.height / 2f - sample * size.height * 0.45f
            if (i > 0) drawLine(tint, Offset(prevX, prevY), Offset(x, y), 3f)
            prevX = x
            prevY = y
        }
    }
}

@Composable
private fun MusicSpectrogram(bands: FloatArray) {
    val palette = listOf(
        Color(0xFF111111), Color(0xFF9C27B0), Color(0xFFFF3D00),
        Color(0xFFFFF200), Color(0xFFFFFFFF),
    )
    val history = remember { mutableStateListOf<FloatArray>() }
    LaunchedEffect(bands) {
        if (history.isEmpty() || !history.last().contentEquals(bands)) {
            history.add(bands.copyOf())
            while (history.size > 48) history.removeAt(0)
        }
    }
    Canvas(Modifier.fillMaxSize()) {
        val cols = 48
        val rows = 16
        val cw = size.width / cols
        val ch = size.height / rows
        val frames = history.toList()
        for (x in 0 until cols) {
            val idx = frames.size - cols + x
            if (idx < 0 || idx >= frames.size) continue
            val frame = frames[idx]
            val bandsPerRow = frame.size / rows
            for (y in 0 until rows) {
                val top = rows - 1 - y
                var v = 0f
                if (bandsPerRow > 0) {
                    val start = top * bandsPerRow
                    val end = ((top + 1) * bandsPerRow).coerceAtMost(frame.size)
                    for (b in start until end) if (frame[b] > v) v = frame[b]
                }
                val pidx = (v.coerceIn(0f, 1f) * (palette.size - 1)).toInt()
                    .coerceIn(0, palette.size - 1)
                drawRect(
                    palette[pidx],
                    topLeft = Offset(x * cw, y * ch),
                    size = Size(cw + 1f, ch + 1f),
                )
            }
        }
    }
}

@Composable
private fun MusicMeter(level: Float) {
    val v = level.coerceIn(0f, 1f)
    Column(Modifier.fillMaxWidth()) {
        Text(
            "OUTPUT LEVEL ${(v * 100).toInt()}%",
            color = Color.White.copy(alpha = 0.75f),
            style = MaterialTheme.typography.labelSmall,
        )
        Spacer(Modifier.height(8.dp))
        Box(
            Modifier.fillMaxWidth().height(18.dp).clip(RoundedCornerShape(4.dp))
                .background(Color(0xFF333333)),
        ) {
            Box(
                Modifier.fillMaxWidth(v).height(18.dp)
                    .background(
                        androidx.compose.ui.graphics.Brush.horizontalGradient(
                            listOf(Color(0xFF4CAF50), Color(0xFFFFEB3B), Color(0xFFF44336)),
                        ),
                    ),
            )
        }
        Spacer(Modifier.height(8.dp))
        Text(
            if (v <= 0.001f) "Silent" else "Live audio from libmpv",
            color = Color.White.copy(alpha = 0.55f),
            style = MaterialTheme.typography.labelSmall,
        )
    }
}
