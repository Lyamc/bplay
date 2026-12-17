package app.bplay.ui.components

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.util.LruCache
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Folder
import androidx.compose.material.icons.filled.InsertDriveFile
import androidx.compose.material.icons.filled.Movie
import androidx.compose.material.icons.filled.MusicNote
import androidx.compose.material.icons.filled.Subtitles
import androidx.compose.material.icons.filled.Image as ImageIcon
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import app.bplay.player.ChapterMark
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import java.util.Locale
import kotlin.math.roundToInt

fun formatTime(seconds: Double): String {
    if (!seconds.isFinite() || seconds < 0) return "0:00"
    val total = seconds.roundToInt()
    val h = total / 3600
    val m = (total % 3600) / 60
    val s = total % 60
    return if (h > 0) String.format(Locale.US, "%d:%02d:%02d", h, m, s)
    else String.format(Locale.US, "%d:%02d", m, s)
}

fun formatSize(bytes: Long): String {
    if (bytes <= 0) return ""
    val units = arrayOf("B", "KB", "MB", "GB", "TB")
    var value = bytes.toDouble()
    var i = 0
    while (value >= 1024 && i < units.size - 1) {
        value /= 1024
        i++
    }
    return if (i == 0) "${bytes} B" else String.format(Locale.US, "%.1f %s", value, units[i])
}

@Composable
fun KindIcon(kind: String, modifier: Modifier = Modifier.size(24.dp)) {
    val icon = when (kind) {
        "dir" -> Icons.Filled.Folder
        "video" -> Icons.Filled.Movie
        "audio" -> Icons.Filled.MusicNote
        "image" -> Icons.Filled.ImageIcon
        "sub" -> Icons.Filled.Subtitles
        else -> Icons.Filled.InsertDriveFile
    }
    Icon(icon, contentDescription = kind, modifier = modifier, tint = MaterialTheme.colorScheme.primary)
}

object ThumbnailCache {
    private val cache = object : LruCache<String, Bitmap>(16 * 1024) {
        override fun sizeOf(key: String, value: Bitmap): Int = value.byteCount / 1024
    }
    // Remote thumbnails are produced by MediaMetadataRetriever probing a
    // network video. Limit concurrency so a fast scroll can't start dozens of
    // SMB connections at once, and remember failures to avoid retry storms.
    private val remoteSlots = Semaphore(2)
    private val failed = java.util.Collections.newSetFromMap(java.util.concurrent.ConcurrentHashMap<String, Boolean>())

    fun peek(key: String): ImageBitmap? = cache.get(key)?.asImageBitmap()

    suspend fun loadFile(key: String, file: java.io.File): ImageBitmap? =
        withContext(Dispatchers.IO) {
            cache.get(key)?.let { return@withContext it.asImageBitmap() }
            val bitmap = runCatching { android.graphics.BitmapFactory.decodeFile(file.absolutePath) }
                .getOrNull() ?: return@withContext null
            cache.put(key, bitmap)
            bitmap.asImageBitmap()
        }

    fun invalidate(key: String) {
        cache.remove(key)
        failed.remove(key)
    }

    suspend fun load(context: Context, key: String, url: String): ImageBitmap? =
        withContext(Dispatchers.IO) {
            cache.get(key)?.let { return@withContext it.asImageBitmap() }
            if (failed.contains(key)) return@withContext null
            val remote = url.startsWith("http://") || url.startsWith("https://")
            suspend fun decode(): ImageBitmap? {
                val retriever = MediaMetadataRetriever()
                return try {
                    if (url.startsWith("http://") || url.startsWith("https://")) {
                        retriever.setDataSource(url, emptyMap<String, String>())
                    } else if (url.startsWith("content://")) {
                        retriever.setDataSource(context, Uri.parse(url))
                    } else {
                        retriever.setDataSource(url)
                    }
                    val frame = retriever.getFrameAtTime(2_000_000, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                        ?: retriever.frameAtTime
                        ?: return null
                    val targetW = frame.width.coerceAtMost(480).coerceAtLeast(1)
                    val targetH = (frame.height.toDouble() * targetW / frame.width.coerceAtLeast(1))
                        .roundToInt().coerceAtLeast(1)
                    val scaled = if (targetW != frame.width) {
                        Bitmap.createScaledBitmap(frame, targetW, targetH, true)
                    } else {
                        frame
                    }
                    cache.put(key, scaled)
                    scaled.asImageBitmap()
                } catch (_: Exception) {
                    null
                } finally {
                    runCatching { retriever.release() }
                }
            }
            val result = if (remote) remoteSlots.withPermit { decode() } else decode()
            if (result == null && remote) failed.add(key)
            result
        }

    /** Album art / cover image: embedded picture first, then a video frame. */
    suspend fun loadCover(context: Context, key: String, url: String): ImageBitmap? =
        withContext(Dispatchers.IO) {
            cache.get(key)?.let { return@withContext it.asImageBitmap() }
            if (failed.contains(key)) return@withContext null
            val remote = url.startsWith("http://") || url.startsWith("https://")
            suspend fun decode(): ImageBitmap? {
                val retriever = MediaMetadataRetriever()
                return try {
                    if (remote) {
                        retriever.setDataSource(url, emptyMap<String, String>())
                    } else if (url.startsWith("content://")) {
                        retriever.setDataSource(context, Uri.parse(url))
                    } else {
                        retriever.setDataSource(url.removePrefix("file://"))
                    }
                    val embedded = retriever.embeddedPicture
                    val raw = if (embedded != null) {
                        android.graphics.BitmapFactory.decodeByteArray(embedded, 0, embedded.size)
                    } else {
                        retriever.getFrameAtTime(2_000_000, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                            ?: retriever.frameAtTime
                    }
                    val frame = raw ?: return null
                    val targetW = frame.width.coerceAtMost(640).coerceAtLeast(1)
                    val targetH = (frame.height.toDouble() * targetW / frame.width.coerceAtLeast(1))
                        .roundToInt().coerceAtLeast(1)
                    val scaled = if (targetW != frame.width) {
                        Bitmap.createScaledBitmap(frame, targetW, targetH, true)
                    } else frame
                    cache.put(key, scaled)
                    scaled.asImageBitmap()
                } catch (_: Exception) {
                    null
                } finally {
                    runCatching { retriever.release() }
                }
            }
            val result = if (remote) remoteSlots.withPermit { decode() } else decode()
            if (result == null && remote) failed.add(key)
            result
        }
}

@Composable
fun Thumbnail(
    url: String?,
    key: String,
    kind: String,
    savedFile: java.io.File? = null,
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    var bitmap by remember(key) {
        mutableStateOf(ThumbnailCache.peek(key))
    }
    LaunchedEffect(key, url, savedFile?.absolutePath) {
        if (savedFile != null) {
            val cached = ThumbnailCache.loadFile(key, savedFile)
            if (cached != null) {
                bitmap = cached
                return@LaunchedEffect
            }
        }
        if (bitmap == null && url != null) {
            bitmap = ThumbnailCache.load(context, key, url)
        }
    }

    Box(
        modifier = modifier
            .clip(RoundedCornerShape(8.dp))
            .background(MaterialTheme.colorScheme.surfaceVariant),
        contentAlignment = Alignment.Center,
    ) {
        val img = bitmap
        if (img != null) {
            androidx.compose.foundation.Image(
                bitmap = img,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize(),
            )
        } else {
            KindIcon(kind = if (kind == "dir") "dir" else kind, modifier = Modifier.size(26.dp))
        }
    }
}

/**
 * Seek bar with buffered range and chapter marks. Uses a single pointer loop
 * so tap-to-seek and drag-to-scrub do not fight each other.
 */
@Composable
fun SeekBar(
    position: Double,
    duration: Double,
    buffered: Double,
    chapters: List<ChapterMark>,
    modifier: Modifier = Modifier,
    onSeek: (Double) -> Unit,
    onScrub: (Double?) -> Unit = {},
) {
    var dragFraction by remember { mutableStateOf<Float?>(null) }
    val primary = MaterialTheme.colorScheme.primary
    val track = Color.White.copy(alpha = 0.24f)
    val bufferedColor = Color.White.copy(alpha = 0.42f)

    Canvas(
        modifier = modifier
            .fillMaxWidth()
            .height(34.dp)
            .pointerInput(duration) {
                if (duration <= 0) return@pointerInput
                awaitEachGesture {
                    val down = awaitFirstDown()
                    var fraction = (down.position.x / size.width.toFloat()).coerceIn(0f, 1f)
                    dragFraction = fraction
                    onScrub(fraction * duration)
                    down.consume()
                    while (true) {
                        val event = awaitPointerEvent()
                        val change = event.changes.firstOrNull() ?: break
                        fraction = (change.position.x / size.width.toFloat()).coerceIn(0f, 1f)
                        dragFraction = fraction
                        onScrub(fraction * duration)
                        change.consume()
                        if (!change.pressed) break
                    }
                    onSeek(fraction.toDouble() * duration)
                    dragFraction = null
                    onScrub(null)
                }
            },
    ) {
        val h = size.height
        val centerY = h / 2f
        val barHeight = 4.dp.toPx()
        val radius = CornerRadius(barHeight / 2f, barHeight / 2f)
        val fraction = dragFraction ?: if (duration > 0) (position / duration).toFloat().coerceIn(0f, 1f) else 0f

        drawRoundRect(
            color = track,
            topLeft = Offset(0f, centerY - barHeight / 2f),
            size = Size(size.width, barHeight),
            cornerRadius = radius,
        )
        if (duration > 0 && buffered > 0) {
            drawRoundRect(
                color = bufferedColor,
                topLeft = Offset(0f, centerY - barHeight / 2f),
                size = Size(size.width * (buffered / duration).toFloat().coerceIn(0f, 1f), barHeight),
                cornerRadius = radius,
            )
        }
        if (duration > 0) {
            drawRoundRect(
                color = primary,
                topLeft = Offset(0f, centerY - barHeight / 2f),
                size = Size(size.width * fraction, barHeight),
                cornerRadius = radius,
            )
        }
        chapters.forEach { chapter ->
            if (duration > 0 && chapter.time > 0) {
                val x = size.width * (chapter.time / duration).toFloat().coerceIn(0f, 1f)
                drawRect(
                    color = Color.White.copy(alpha = 0.65f),
                    topLeft = Offset(x - 1.dp.toPx() / 2f, centerY - 6.dp.toPx()),
                    size = Size(1.dp.toPx(), 12.dp.toPx()),
                )
            }
        }
        drawCircle(
            color = Color.White,
            radius = 7.dp.toPx(),
            center = Offset(size.width * fraction, centerY),
        )
        drawCircle(
            color = primary,
            radius = 5.dp.toPx(),
            center = Offset(size.width * fraction, centerY),
        )
    }
}
