package app.bplay.player

import android.content.Context
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.net.Uri
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.io.IOException

/** Options for a clip export (stream copy remux with optional trim). */
data class ExportOptions(
    val sourceUrl: String,
    val outputPath: String = "",
    val outputUri: Uri? = null,
    val start: Double? = null,
    val end: Double? = null,
)

/**
 * Exports a clip by copying the audio/video tracks with Android's
 * [MediaExtractor] and [MediaMuxer].
 *
 * The bundled libmpv/libavcodec is built with `--disable-muxers
 * --disable-encoders --disable-filters`, so mpv's encoding mode and lavfi
 * crop cannot work in this app. MediaMuxer gives us a real, dependency-free
 * export path for MP4-compatible sources; the output is written to a cache
 * file first and then copied into the SAF destination URI.
 */
class ExportWorker(private val context: Context) {
    @Volatile
    private var cancelled = false

    fun release() {
        cancelled = true
    }

    suspend fun export(opts: ExportOptions): Result<Unit> = withContext(Dispatchers.IO) {
        var extractor: MediaExtractor? = null
        var muxer: MediaMuxer? = null
        var tempFile: File? = null
        try {
            cancelled = false
            val source = opts.sourceUrl.trim()
            if (source.isEmpty()) throw IOException("No source selected")
            val startUs = ((opts.start ?: 0.0).coerceAtLeast(0.0) * 1_000_000.0).toLong()
            val endUs = opts.end?.takeIf { it > 0.0 }?.let { (it * 1_000_000.0).toLong() }
            if (endUs != null && endUs <= startUs) throw IOException("End must be after start")

            val destination = if (opts.outputUri != null) {
                File(context.cacheDir, "bplay-export-${System.nanoTime()}.mp4").also { tempFile = it }
            } else {
                File(opts.outputPath.ifBlank { throw IOException("No output path") })
            }
            destination.parentFile?.mkdirs()
            if (destination.exists()) destination.delete()

            val ex = MediaExtractor()
            extractor = ex
            when {
                source.startsWith("content://") ->
                    ex.setDataSource(context, Uri.parse(source), null)
                source.startsWith("file://") ->
                    ex.setDataSource(Uri.parse(source).path ?: source)
                source.startsWith("http://") || source.startsWith("https://") ->
                    ex.setDataSource(source, emptyMap())
                else -> ex.setDataSource(source)
            }

            var videoTrack = -1
            var audioTrack = -1
            var videoFormat: MediaFormat? = null
            var audioFormat: MediaFormat? = null
            for (i in 0 until ex.trackCount) {
                val fmt = ex.getTrackFormat(i)
                val mime = fmt.getString(MediaFormat.KEY_MIME) ?: continue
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

            val mux = MediaMuxer(destination.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            muxer = mux
            val muxTrackFor = HashMap<Int, Int>()
            videoFormat?.let { fmt ->
                muxTrackFor[videoTrack] = mux.addTrack(fmt)
                runCatching {
                    val rotation = if (fmt.containsKey(MediaFormat.KEY_ROTATION)) {
                        fmt.getInteger(MediaFormat.KEY_ROTATION)
                    } else 0
                    if (rotation != 0) mux.setOrientationHint(rotation)
                }
            }
            audioFormat?.let { fmt ->
                muxTrackFor[audioTrack] = mux.addTrack(fmt)
            }

            if (videoTrack >= 0) ex.selectTrack(videoTrack)
            if (audioTrack >= 0) ex.selectTrack(audioTrack)
            if (startUs > 0) ex.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)

            mux.start()
            val buffer = java.nio.ByteBuffer.allocateDirect(2 * 1024 * 1024)
            val info = MediaCodec.BufferInfo()
            var videoStarted = videoTrack < 0
            var wrote = false
            val baseUs = startUs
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
                } else 0
                info.set(0, size, (pts - baseUs).coerceAtLeast(0L), codecFlags)
                mux.writeSampleData(outTrack, buffer, info)
                wrote = true
                ex.advance()
            }
            if (!wrote) throw IOException("Nothing to export in the selected range")
            mux.stop()
            mux.release()
            muxer = null
            ex.release()
            extractor = null

            if (opts.outputUri != null) {
                val input = destination
                val out = runCatching {
                    context.contentResolver.openOutputStream(opts.outputUri, "wt")
                }.getOrNull() ?: context.contentResolver.openOutputStream(opts.outputUri)
                    ?: throw IOException("Could not open output file")
                out.use { dst -> input.inputStream().use { src -> src.copyTo(dst) } }
            }
            Result.success(Unit)
        } catch (e: Throwable) {
            Result.failure(if (e is IOException) e else IOException(e.message ?: "Export failed", e))
        } finally {
            runCatching { muxer?.stop() }
            runCatching { muxer?.release() }
            runCatching { extractor?.release() }
            runCatching { tempFile?.delete() }
        }
    }
}
