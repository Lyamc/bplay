package app.bplay.player

import android.content.Context
import android.graphics.Rect
import android.media.MediaCodec
import android.media.MediaDataSource
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.net.Uri
import app.bplay.data.BendApi
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.Closeable
import java.io.File
import java.io.IOException
import java.nio.ByteBuffer
import java.util.Locale

/** Crop region in stored (pre-rotation) source pixels. Zero width/height means
 *  "to the right/bottom edge" and is resolved from the source video size. */
data class CropRegion(
    val x: Int = 0,
    val y: Int = 0,
    val width: Int = 0,
    val height: Int = 0,
)

/** Options for a clip export (stream copy or MediaCodec re-encode + crop). */
data class ExportOptions(
    val sourceUrl: String,
    val outputPath: String = "",
    val outputUri: Uri? = null,
    val start: Double? = null,
    val end: Double? = null,
    val reencode: Boolean = false,
    val crop: CropRegion? = null,
    val videoBitrateKbps: Int? = null,
    val audioBitrateKbps: Int = 128,
    /** Optional exact MediaCodec encoder name; used by device/encoder tests
     *  to exercise specific software/hardware encoders. Null selects the
     *  default software-first AVC/HEVC encoder order. */
    val preferredVideoEncoder: String? = null,
)

/**
 * Exports a clip from local files, SAF documents, direct HTTP(S), or
 * SMB/FTP/WebDAV shares.
 *
 * - **Stream copy** uses Android's [MediaExtractor] + [MediaMuxer] to copy
 *   audio/video tracks into MP4 with optional keyframe-accurate trim.
 * - **Re-encode** decodes video/audio with [MediaCodec] and encodes H.264
 *   (falling back to HEVC) + AAC-LC via [MediaTranscoder], which also applies
 *   optional pixel cropping and avoids the bundled decoder-only libavcodec.
 * - Network shares are opened through the native stream token table via a
 *   seekable [MediaDataSource], so credentials never enter a URL.
 */
class ExportWorker(private val context: Context) {
    @Volatile
    private var cancelled = false

    companion object {
        private const val TAG = "BPlayExport"
    }

    fun release() {
        cancelled = true
    }

    suspend fun export(
        opts: ExportOptions,
        onProgress: (String) -> Unit = {},
    ): Result<Unit> = withContext(Dispatchers.IO) {
        val tempFiles = mutableListOf<File>()
        var opened: OpenedSource? = null
        var outputFile: File? = null
        var published = false
        var stage = "prepare"
        try {
            cancelled = false
            onProgress("Preparing source")
            val source = opts.sourceUrl.trim()
            if (source.isEmpty()) throw IOException("No source selected")
            val startUs = ((opts.start ?: 0.0).coerceAtLeast(0.0) * 1_000_000.0).toLong()
            val endUs = opts.end?.takeIf { it > 0.0 }?.let { (it * 1_000_000.0).toLong() }
            if (endUs != null && endUs <= startUs) throw IOException("End must be after start")

            val destination = if (opts.outputUri != null) {
                File(context.cacheDir, "bplay-export-${System.nanoTime()}.mp4").also {
                    tempFiles += it
                }
            } else {
                File(opts.outputPath.ifBlank { throw IOException("No output path") })
            }
            outputFile = destination
            destination.parentFile?.mkdirs()
            if (destination.exists()) destination.delete()

            stage = "open source"
            val src = openSource(source)
            opened = src
            val ex = src.extractor

            var videoTrack = -1
            var audioTrack = -1
            var videoFormat: MediaFormat? = null
            var audioFormat: MediaFormat? = null
            for (i in 0 until ex.trackCount) {
                val fmt = ex.getTrackFormat(i)
                val mime = fmt.getString(MediaFormat.KEY_MIME) ?: continue
                if (isPictureTrack(mime)) continue
                if (mime.startsWith("video/") && videoTrack < 0) {
                    videoTrack = i
                    videoFormat = fmt
                } else if (mime.startsWith("audio/") && audioTrack < 0) {
                    audioTrack = i
                    audioFormat = fmt
                }
            }
            if (videoTrack < 0 && audioTrack < 0) {
                throw IOException("Source has no audio or video track")
            }
            val durationUs = maxOf(
                formatDurationUs(videoFormat),
                formatDurationUs(audioFormat),
            )

            if (opts.reencode) {
                stage = "re-encode"
                exportTranscoded(
                    ex, videoTrack, videoFormat, audioTrack, audioFormat,
                    opts, startUs, endUs, durationUs, destination, tempFiles, onProgress,
                )
            } else {
                if (opts.crop != null && !opts.crop.isFullFrameRequest()) {
                    throw IOException("Cropping requires re-encode to be enabled")
                }
                stage = "stream copy"
                exportCopy(
                    ex, videoTrack, audioTrack, videoFormat,
                    startUs, endUs, durationUs, destination, onProgress,
                )
            }

            // Close the source before copying a cache export to SAF so the
            // network handle/token is released as early as possible.
            opened?.close()
            opened = null

            if (opts.outputUri != null) {
                stage = "save output"
                onProgress("Saving")
                val input = destination
                val out = runCatching {
                    context.contentResolver.openOutputStream(opts.outputUri, "wt")
                }.getOrNull() ?: context.contentResolver.openOutputStream(opts.outputUri)
                    ?: throw IOException("Could not open output file")
                out.use { dst -> input.inputStream().use { srcStream -> srcStream.copyTo(dst) } }
            }
            published = true
            Result.success(Unit)
        } catch (e: Throwable) {
            if (cancelled || e.message.equals("Export cancelled", ignoreCase = true)) {
                android.util.Log.i(TAG, "export cancelled (${sourceKind(opts.sourceUrl)})")
            } else {
                android.util.Log.w(
                    TAG,
                    "export failed at $stage (${sourceKind(opts.sourceUrl)}): " +
                        "${e.javaClass.simpleName}: ${e.message}",
                )
            }
            Result.failure(if (e is IOException) e else IOException(e.message ?: "Export failed", e))
        } finally {
            runCatching { opened?.close() }
            tempFiles.forEach { runCatching { it.delete() } }
            // Do not leave a truncated direct-to-path export behind on failure.
            if (!published && outputFile != null && outputFile !in tempFiles) {
                runCatching { outputFile?.delete() }
            }
        }
    }

    private suspend fun exportTranscoded(
        ex: MediaExtractor,
        videoTrack: Int,
        videoFormat: MediaFormat?,
        audioTrack: Int,
        audioFormat: MediaFormat?,
        opts: ExportOptions,
        startUs: Long,
        endUs: Long?,
        durationUs: Long,
        destination: File,
        tempFiles: MutableList<File>,
        onProgress: (String) -> Unit,
    ) {
        val transcoder = MediaTranscoder(
            isCancelled = { cancelled },
            onProgress = onProgress,
            preferredVideoEncoder = opts.preferredVideoEncoder,
        )
        val parts = mutableListOf<File>()
        var baseUs = startUs
        var rotation = 0
        if (videoTrack >= 0 && videoFormat != null) {
            val srcW = videoFormat.getInteger(MediaFormat.KEY_WIDTH)
            val srcH = videoFormat.getInteger(MediaFormat.KEY_HEIGHT)
            if (srcW <= 0 || srcH <= 0) throw IOException("Video track has no dimensions")
            val crop = resolveCrop(opts.crop, srcW, srcH)
            rotation = if (videoFormat.containsKey(MediaFormat.KEY_ROTATION)) {
                videoFormat.getInteger(MediaFormat.KEY_ROTATION)
            } else {
                0
            }
            val bitrate = opts.videoBitrateKbps?.takeIf { it > 0 }?.let { it * 1000 }
                ?: sourceVideoBitrate(videoFormat)
                ?: (crop.width() * crop.height() * 4).coerceIn(1_000_000, 12_000_000)
            val tempVideo = File(context.cacheDir, "bplay-export-v-${System.nanoTime()}.mp4")
            tempFiles += tempVideo
            ex.selectTrack(videoTrack)
            ex.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            onProgress("Encoding video 0%")
            val video = transcoder.transcodeVideo(
                ex, videoFormat, crop, startUs, endUs, bitrate, tempVideo, durationUs,
            )
            baseUs = video.firstPtsUs
            parts += video.file
            ex.unselectTrack(videoTrack)
        }
        if (audioTrack >= 0 && audioFormat != null) {
            val tempAudio = File(context.cacheDir, "bplay-export-a-${System.nanoTime()}.m4a")
            tempFiles += tempAudio
            ex.selectTrack(audioTrack)
            ex.seekTo(baseUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            onProgress("Encoding audio 0%")
            val audioFile = transcoder.transcodeAudio(
                ex, audioFormat, baseUs, endUs,
                opts.audioBitrateKbps * 1000, tempAudio, durationUs,
            )
            parts += audioFile
            ex.unselectTrack(audioTrack)
        }
        if (parts.isEmpty()) throw IOException("Nothing to export in the selected range")
        transcoder.combineEncoded(parts, destination, rotation, baseUs, endUs, durationUs)
    }

    private fun exportCopy(
        ex: MediaExtractor,
        videoTrack: Int,
        audioTrack: Int,
        videoFormat: MediaFormat?,
        startUs: Long,
        endUs: Long?,
        durationUs: Long,
        destination: File,
        onProgress: (String) -> Unit,
    ) {
        val mux = MediaMuxer(destination.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        var muxer: MediaMuxer? = mux
        try {
            val muxTrackFor = HashMap<Int, Int>()
            if (videoTrack >= 0 && videoFormat != null) {
                muxTrackFor[videoTrack] = mux.addTrack(videoFormat)
                runCatching {
                    val rotation = if (videoFormat.containsKey(MediaFormat.KEY_ROTATION)) {
                        videoFormat.getInteger(MediaFormat.KEY_ROTATION)
                    } else {
                        0
                    }
                    if (rotation != 0) mux.setOrientationHint(rotation)
                }
            }
            if (audioTrack >= 0) {
                val fmt = ex.getTrackFormat(audioTrack)
                muxTrackFor[audioTrack] = mux.addTrack(fmt)
            }

            if (videoTrack >= 0) ex.selectTrack(videoTrack)
            if (audioTrack >= 0) ex.selectTrack(audioTrack)
            if (startUs > 0) ex.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)

            mux.start()
            val buffer = ByteBuffer.allocateDirect(8 * 1024 * 1024)
            val info = MediaCodec.BufferInfo()
            var videoStarted = videoTrack < 0
            var wrote = false
            val baseUs = startUs
            val totalUs = ((endUs ?: durationUs) - baseUs).coerceAtLeast(1L)
            var lastPct = -1
            while (true) {
                if (cancelled) throw IOException("Export cancelled")
                val track = ex.sampleTrackIndex
                if (track < 0) break
                val pts = ex.sampleTime
                if (endUs != null && pts > endUs) break
                if (pts < startUs) {
                    ex.advance()
                    continue
                }
                if (track == videoTrack && !videoStarted) {
                    // Start video on a sync frame >= the requested trim point so
                    // the remuxed clip is decodable from its first frame.
                    if ((ex.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC) == 0) {
                        ex.advance()
                        continue
                    }
                    videoStarted = true
                }
                val outTrack = muxTrackFor[track]
                if (outTrack == null) {
                    ex.advance()
                    continue
                }
                buffer.clear()
                val size = ex.readSampleData(buffer, 0)
                if (size < 0) break
                buffer.position(0)
                buffer.limit(size)
                val sampleFlags = ex.sampleFlags
                val codecFlags = if ((sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC) != 0) {
                    MediaCodec.BUFFER_FLAG_KEY_FRAME
                } else {
                    0
                }
                info.set(0, size, (pts - baseUs).coerceAtLeast(0L), codecFlags)
                mux.writeSampleData(outTrack, buffer, info)
                wrote = true
                val pct = (((pts - baseUs).coerceAtLeast(0L) * 100L) / totalUs)
                    .toInt().coerceIn(0, 100)
                if (pct != lastPct) {
                    lastPct = pct
                    onProgress("Copying $pct%")
                }
                ex.advance()
            }
            if (!wrote) throw IOException("Nothing to export in the selected range")
            mux.stop()
            mux.release()
            muxer = null
        } finally {
            runCatching { muxer?.stop() }
            runCatching { muxer?.release() }
        }
    }

    private fun resolveCrop(requested: CropRegion?, srcW: Int, srcH: Int): Rect {
        if (requested == null) return Rect(0, 0, srcW, srcH)
        val x = requested.x.coerceAtLeast(0)
        val y = requested.y.coerceAtLeast(0)
        if (x >= srcW || y >= srcH) {
            throw IOException("Crop origin is outside the ${srcW}x${srcH} video frame")
        }
        val right = if (requested.width > 0) (x + requested.width).coerceAtMost(srcW) else srcW
        val bottom = if (requested.height > 0) (y + requested.height).coerceAtMost(srcH) else srcH
        val w = right - x
        val h = bottom - y
        if (w <= 0 || h <= 0) {
            throw IOException("Crop region is outside the ${srcW}x${srcH} video frame")
        }
        return Rect(x, y, right, bottom)
    }

    private fun sourceVideoBitrate(format: MediaFormat): Int? {
        if (!format.containsKey(MediaFormat.KEY_BIT_RATE)) return null
        val br = runCatching { format.getInteger(MediaFormat.KEY_BIT_RATE) }.getOrNull() ?: return null
        return br.takeIf { it in 100_000..80_000_000 }
    }

    private fun formatDurationUs(format: MediaFormat?): Long {
        if (format == null) return 0L
        if (!format.containsKey(MediaFormat.KEY_DURATION)) return 0L
        return runCatching { format.getLong(MediaFormat.KEY_DURATION) }.getOrDefault(0L)
    }

    private fun sourceKind(source: String): String {
        val scheme = source.substringBefore("://", "").lowercase(Locale.US)
        return when {
            scheme in setOf("smb", "smbs", "ftp", "ftps", "http", "https") -> scheme
            scheme == "content" -> "content"
            scheme == "file" || source.startsWith("/") -> "local"
            else -> "other"
        }
    }

    private fun isPictureTrack(mime: String): Boolean =
        mime.startsWith("image/") || mime.equals("video/x-mjpeg", true) ||
            mime.equals("video/mjpeg", true)

    private fun CropRegion.isFullFrameRequest(): Boolean =
        x <= 0 && y <= 0 && width <= 0 && height <= 0

    private suspend fun openSource(source: String): OpenedSource {
        val lower = source.lowercase(Locale.US)
        when {
            lower.startsWith("bpsmb://") || lower.startsWith("bpftp://") ||
                lower.startsWith("bpdav://") -> {
                return openNative(source)
            }
            lower.startsWith("smb://") || lower.startsWith("smbs://") ||
                lower.startsWith("ftp://") || lower.startsWith("ftps://") -> {
                return openShare(source)
                    ?: throw IOException("Could not open share (check credentials and network)")
            }
            lower.startsWith("http://") || lower.startsWith("https://") -> {
                val direct = runCatching { openDirect(source) }
                if (direct.isSuccess) return direct.getOrThrow()
                val bridged = runCatching { openShare(source) }.getOrNull()
                if (bridged != null) return bridged
                throw direct.exceptionOrNull() ?: IOException("Could not open URL")
            }
            else -> return openDirect(source)
        }
    }

    private suspend fun openShare(source: String): OpenedSource? {
        if (!BendApi.isReady()) return null
        val streamUrl = PlayerHolder.resolveNativeStreamUrl(source, TokenScope.EPHEMERAL)
            ?: return null
        val token = streamUrl.substringAfter("://", "").takeIf { it.isNotBlank() }
        return try {
            openNative(streamUrl, tokenToRelease = token)
        } catch (e: Throwable) {
            if (token != null) PlayerHolder.releaseToken(token)
            null
        }
    }

    private fun openNative(source: String, tokenToRelease: String? = null): OpenedSource {
        val ds = NativeMediaDataSource(source)
        val ex = MediaExtractor()
        try {
            ex.setDataSource(ds)
            val cleanup = {
                runCatching { ds.close() }
                if (tokenToRelease != null) PlayerHolder.releaseToken(tokenToRelease)
            }
            return OpenedSource(ex, cleanup)
        } catch (e: Throwable) {
            runCatching { ex.release() }
            runCatching { ds.close() }
            if (tokenToRelease != null) PlayerHolder.releaseToken(tokenToRelease)
            throw if (e is IOException) e else IOException(e.message ?: "Could not open stream", e)
        }
    }

    private fun openDirect(source: String): OpenedSource {
        val ex = MediaExtractor()
        try {
            val lower = source.lowercase(Locale.US)
            when {
                lower.startsWith("content://") ->
                    ex.setDataSource(context, Uri.parse(source), null)
                lower.startsWith("file://") ->
                    ex.setDataSource(Uri.parse(source).path ?: source)
                else -> ex.setDataSource(source)
            }
            return OpenedSource(ex)
        } catch (e: Throwable) {
            runCatching { ex.release() }
            throw if (e is IOException) e else IOException(e.message ?: "Could not open source", e)
        }
    }

    private class OpenedSource(
        val extractor: MediaExtractor,
        private val cleanup: (() -> Unit)? = null,
    ) : Closeable {
        private var closed = false

        override fun close() {
            if (closed) return
            closed = true
            runCatching { extractor.release() }
            cleanup?.invoke()
        }
    }

    /**
     * [MediaExtractor] data source backed by a native token stream handle
     * (`bpsmb://`, `bpftp://`, `bpdav://`). Supports arbitrary positioned reads
     * so MP4/MKV index seeking works over SMB/FTP/WebDAV without exposing a
     * local HTTP server or credentials.
     *
     * A read-ahead window avoids resetting the native stream pipeline on every
     * small sequential extractor read; only reads that leave the window seek.
     */
    private class NativeMediaDataSource(uri: String) : MediaDataSource() {
        private val lock = Any()
        private var handle: Long = NativeSmbStream.openStream(uri)
        private val window = ByteArray(WINDOW_BYTES)
        private var windowStart = -1L
        private var windowLength = 0
        private var streamPos = 0L
        private var cachedSize = -2L

        init {
            if (handle == 0L) throw IOException("Could not open network stream")
        }

        private fun sizeLocked(): Long {
            if (cachedSize == -2L) {
                val size = if (handle == 0L) -1L else {
                    runCatching { NativeSmbStream.streamSize(handle) }.getOrDefault(-1L)
                }
                cachedSize = if (size > 0L) size else -1L
            }
            return cachedSize
        }

        override fun getSize(): Long = synchronized(lock) { sizeLocked() }

        override fun readAt(position: Long, buffer: ByteArray, offset: Int, size: Int): Int =
            synchronized(lock) {
                val h = handle
                if (h == 0L) return -1
                if (size <= 0) return 0
                if (position < 0L) return -1
                val totalSize = sizeLocked()
                if (totalSize >= 0L && position >= totalSize) return -1
                var done = 0
                while (done < size) {
                    val cur = position + done
                    if (totalSize >= 0L && cur >= totalSize) break
                    if (cur < windowStart || cur >= windowStart + windowLength) {
                        if (!fillWindow(h, cur, totalSize)) break
                    }
                    val avail = windowStart + windowLength - cur
                    if (avail <= 0L) break
                    val take = minOf((size - done).toLong(), avail).toInt()
                    System.arraycopy(
                        window, (cur - windowStart).toInt(), buffer, offset + done, take,
                    )
                    done += take
                }
                if (done > 0) done else -1
            }

        private fun fillWindow(h: Long, position: Long, totalSize: Long): Boolean {
            if (totalSize >= 0L && position >= totalSize) return false
            if (streamPos != position) {
                val seek = runCatching { NativeSmbStream.streamSeek(h, position) }.getOrDefault(-1L)
                if (seek < 0L) return false
                streamPos = position
            }
            val want = if (totalSize >= 0L) {
                minOf(WINDOW_BYTES.toLong(), totalSize - position).toInt()
            } else {
                WINDOW_BYTES
            }
            if (want <= 0) return false
            var got = 0
            while (got < want) {
                val n = runCatching {
                    NativeSmbStream.streamRead(h, window, got, want - got)
                }.getOrDefault(-1)
                if (n <= 0) break
                got += n
            }
            windowStart = position
            windowLength = got
            streamPos = position + got
            return got > 0
        }

        override fun close() {
            synchronized(lock) {
                val h = handle
                handle = 0L
                if (h != 0L) runCatching { NativeSmbStream.streamClose(h) }
            }
        }

        private companion object {
            const val WINDOW_BYTES = 512 * 1024
        }
    }
}
