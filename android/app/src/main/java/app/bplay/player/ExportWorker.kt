package app.bplay.player

import android.content.Context
import dev.jdtech.mpv.MPVLib
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import java.io.File

/** Options for an export (transcode or crop/trim). */
data class ExportOptions(
    val sourceUrl: String,
    val outputPath: String,
    val videoCodec: String = "libx264",
    val audioCodec: String = "aac",
    val crf: Int = 23,
    val preset: String = "veryfast",
    val start: Double? = null,
    val end: Double? = null,
    val crop: CropRegion? = null,
)

data class CropRegion(val width: Int, val height: Int, val x: Int, val y: Int)

/** Exports a file using libmpv's encoding mode (`--o=`). */
class ExportWorker(private val context: Context) {
    private var mpv: MPVLib? = null

    /** Minimal observer: mpv-android declares all these as abstract. */
    private inner class Observer(
        private val outputPath: String,
        private val done: CompletableDeferred<Result<Unit>>,
        private val mpvRef: () -> MPVLib?,
    ) : MPVLib.EventObserver {
        override fun event(eventId: Int) {
            if (eventId == MPVLib.MpvEvent.MPV_EVENT_END_FILE) {
                val file = File(outputPath)
                if (file.exists() && file.length() > 0) done.complete(Result.success(Unit))
                else done.complete(Result.failure(Exception("Export produced no file")))
            }
        }
        override fun eventProperty(p: String) {}
        override fun eventProperty(p: String, v: Long) {}
        override fun eventProperty(p: String, v: Double) {}
        override fun eventProperty(p: String, v: Boolean) {}
        override fun eventProperty(p: String, v: String) {}
    }

    suspend fun export(opts: ExportOptions): Result<Unit> = withContext(Dispatchers.IO) {
        val done = CompletableDeferred<Result<Unit>>()
        try {
            val lib = MPVLib.create(context)
                ?: return@withContext Result.failure(Exception("mpv unavailable"))
            mpv = lib

            // Encode mode sets its own vo/ao; do not force null devices.
            lib.setOptionString("o", opts.outputPath)
            lib.setOptionString("of", "mp4")
            lib.setOptionString("ovc", opts.videoCodec)
            lib.setOptionString("oac", opts.audioCodec)
            lib.setOptionString("ovcopts-add", "crf=${opts.crf}")
            lib.setOptionString("ovcopts-add", "preset=${opts.preset}")
            opts.start?.let { lib.setOptionString("start", it.toString()) }
            opts.end?.let { lib.setOptionString("end", it.toString()) }
            if (opts.crop != null) {
                val c = opts.crop
                lib.setOptionString("vf", "lavfi=[crop=${c.width}:${c.height}:${c.x}:${c.y}]")
            }
            lib.setOptionString("msg-level", "all=warn")
            lib.addObserver(Observer(opts.outputPath, done) { mpv })

            lib.init()
            lib.command(arrayOf("loadfile", opts.sourceUrl, "replace"))
            withTimeout(15 * 60 * 1000L) { done.await() }
        } catch (e: Exception) {
            Result.failure(e)
        } finally {
            release()
        }
    }

    fun release() {
        mpv?.let { lib ->
            runCatching { lib.command(arrayOf("stop")) }
            runCatching { lib.destroy() }
        }
        mpv = null
    }
}
