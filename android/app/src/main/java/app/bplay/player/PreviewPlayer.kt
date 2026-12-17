package app.bplay.player

import android.content.Context
import android.os.Process
import android.os.SystemClock
import android.view.Surface
import app.bplay.data.Settings
import dev.jdtech.mpv.MPVLib
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import java.io.File
import java.util.Locale

data class PreviewStats(
    val cpuPercent: Int = 0,
    val gpuPercent: Int? = null,
    val playing: Boolean = false,
    val error: String? = null,
    val subText: String = "",
)

/** A 3-second window of the currently loaded media, for the Settings preview. */
data class PreviewSource(val url: String, val start: Double, val end: Double)

/**
 * A small, muted, looping mpv instance used by Settings. It applies the same
 * scaler/interpolation/shader settings as the real player, so the preview is
 * an honest sample of the current configuration.
 */
class PreviewPlayer(private val context: Context) : MPVLib.LogObserver {
    private var mpv: MPVLib? = null
    private var surface: Surface? = null
    private var settings: Settings = Settings()
    private var statsJob: Job? = null
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val _stats = MutableStateFlow(PreviewStats())
    val stats: StateFlow<PreviewStats> = _stats

    private var enabled = true

    fun setEnabled(on: Boolean) {
        enabled = on
        if (!on) stopMpv()
        else if (surface != null) start()
    }

    fun attach(surface: Surface) {
        this.surface = surface
        if (enabled) start()
    }

    fun detach() {
        surface = null
        stopMpv()
    }

    fun apply(s: Settings) {
        settings = s
        mpv?.let { applySettings(it, s) }
    }

    fun setPaused(paused: Boolean) {
        runCatching { mpv?.setPropertyBoolean("pause", paused) }
        _stats.value = _stats.value.copy(playing = !paused)
    }

    /** Reload the preview, optionally around a 3-second window of [url]. */
    fun load(url: String, start: Double? = null, end: Double? = null) {
        val lib = mpv ?: return
        runCatching { lib.setPropertyString("start", start?.let { fmt(it) } ?: "none") }
        runCatching { lib.setPropertyString("end", end?.let { fmt(it) } ?: "none") }
        runCatching { lib.command(arrayOf("loadfile", url, "replace")) }
        _stats.value = _stats.value.copy(playing = true, error = null)
    }

    fun loadBundled() {
        load(ensurePreviewFile().absolutePath)
    }

    fun release() {
        statsJob?.cancel()
        statsJob = null
        stopMpv()
    }

    private fun start() {
        val surf = surface ?: return
        stopMpv()
        try {
            val lib = MPVLib.create(context)
                ?: throw IllegalStateException("mpv could not be created")
            lib.setOptionString("profile", "fast")
            lib.setOptionString("vo", "gpu")
            lib.setOptionString("gpu-context", "android")
            lib.setOptionString("opengl-es", "yes")
            lib.setOptionString("ao", "null")
            lib.setOptionString("mute", "yes")
            lib.setOptionString("hwdec", "no")
            lib.setOptionString("loop-file", "inf")
            lib.setOptionString("keep-open", "no")
            lib.setOptionString("osc", "no")
            lib.setOptionString("osd-level", "0")
            lib.setOptionString("input-default-bindings", "no")
            lib.setOptionString("input-vo-keyboard", "no")
            lib.setOptionString("force-window", "no")
            lib.setOptionString("idle", "yes")
            lib.init()
            lib.attachSurface(surf)
            lib.setOptionString("force-window", "yes")
            lib.setPropertyString("vo", "gpu")
            lib.addLogObserver(this)
            applySettings(lib, settings)
            mpv = lib
            loadBundled()
            _stats.value = PreviewStats(playing = true)
            startStats()
        } catch (t: Throwable) {
            _stats.value = PreviewStats(error = t.message ?: "preview failed")
            stopMpv()
        }
    }

    private fun applySettings(lib: MPVLib, s: Settings) {
        _stats.value = _stats.value.copy(error = null)
        runCatching { lib.setPropertyString("scale", s.upscaler) }
        runCatching { lib.setPropertyString("cscale", s.chromaUpscaler) }
        runCatching { lib.setPropertyString("dscale", s.downscaler) }
        runCatching { lib.setPropertyString("dither", when (s.dither) { "no", "fruit", "ordered", "error-diffusion" -> s.dither; else -> "fruit" }) }
        runCatching { lib.setPropertyString("deband", if (s.deband) "yes" else "no") }
        runCatching { lib.setPropertyString("interpolation", if (s.interpolation) "yes" else "no") }
        runCatching { lib.setPropertyString("tscale", s.tscale) }
        // The preview is silent, so an audio clock cannot drive interpolation.
        val sync = if (s.interpolation && s.videoSync == "audio") "display-resample" else s.videoSync
        runCatching { lib.setPropertyString("video-sync", sync) }
        HdrMapping.apply(lib, context, s, videoHdr = false)
        runCatching { lib.setPropertyDouble("tone-mapping-param", s.toneMappingExposure.toDouble()) }
        runCatching { lib.setPropertyString("hdr-compute-peak", s.hdrPeakDetect) }
        runCatching { lib.setPropertyString("gamut-mapping-mode", s.gamutMapping) }
        runCatching { lib.setPropertyString("video-output-levels", s.videoOutputLevels) }
        runCatching { lib.command(arrayOf("change-list", "glsl-shaders", "clr", "")) }
        s.shaders
            .filter { it.enabled && File(it.path).isFile }
            .forEach { shader ->
                runCatching { lib.command(arrayOf("change-list", "glsl-shaders", "append", shader.path)) }
            }
    }

    private fun ensurePreviewFile(): File {
        val out = File(context.filesDir, "preview.mp4")
        if (!out.exists() || out.length() == 0L) {
            context.assets.open("preview.mp4").use { input ->
                out.outputStream().use { output -> input.copyTo(output) }
            }
        }
        return out
    }

    private fun startStats() {
        statsJob?.cancel()
        statsJob = scope.launch {
            var lastCpu = Process.getElapsedCpuTime()
            var lastWall = SystemClock.elapsedRealtime()
            val cores = Runtime.getRuntime().availableProcessors().coerceAtLeast(1)
            while (isActive) {
                delay(700)
                val nowCpu = Process.getElapsedCpuTime()
                val nowWall = SystemClock.elapsedRealtime()
                val wall = (nowWall - lastWall).coerceAtLeast(1)
                val cpu = ((nowCpu - lastCpu).toDouble() / (wall * cores) * 100.0)
                    .toInt().coerceIn(0, 100)
                val sub = mpv?.let { runCatching { it.getPropertyString("sub-text") }.getOrNull() }.orEmpty()
                _stats.value = _stats.value.copy(
                    cpuPercent = cpu,
                    gpuPercent = readGpu(),
                    playing = true,
                    subText = sub,
                )
                lastCpu = nowCpu
                lastWall = nowWall
            }
        }
    }

    private fun readGpu(): Int? = runCatching {
        val raw = File("/sys/class/kgsl/kgsl-3d0/gpu_busy_percentage").readText()
        raw.filter { it.isDigit() }.toIntOrNull()
    }.getOrNull()

    private fun stopMpv() {
        statsJob?.cancel()
        statsJob = null
        val lib = mpv ?: return
        mpv = null
        runCatching { lib.removeLogObserver(this) }
        runCatching { lib.command(arrayOf("stop")) }
        runCatching { lib.setPropertyString("vo", "null") }
        runCatching { lib.detachSurface() }
        runCatching { lib.destroy() }
    }

    override fun logMessage(prefix: String, level: Int, text: String) {
        val low = text.lowercase()
        val bad = (low.contains("shader") &&
            (low.contains("error") || low.contains("fail") || low.contains("invalid"))) ||
            low.contains("failed to open") ||
            low.contains("could not open")
        if (bad) {
            _stats.value = _stats.value.copy(error = "$prefix $text".take(240))
        }
    }

    private fun fmt(v: Double): String =
        String.format(Locale.US, "%.3f", v)
}
