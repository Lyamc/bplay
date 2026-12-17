package app.bplay.player

import android.content.Context
import android.media.AudioManager
import android.media.audiofx.Visualizer
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.hypot
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.pow
import kotlin.math.sqrt

/**
 * One real analysis frame tapped from libmpv's own AudioTrack output.
 *
 * The Android Visualizer effect is attached to the unique audio session that
 * `MpvController` passes to mpv (`--audiotrack-session-id`). It therefore sees
 * only BPlay's playback, never the microphone or other apps. Android requires
 * RECORD_AUDIO for the Visualizer API even for a session-scoped effect; BPlay
 * requests it only when a visualizer is active and never records audio.
 */
data class AudioFrame(
    val level: Float = 0f,
    val bands: FloatArray = FloatArray(AudioTap.BAND_COUNT),
    val waveform: FloatArray = FloatArray(AudioTap.WAVE_SIZE),
    val bass: Float = 0f,
    val mid: Float = 0f,
    val treble: Float = 0f,
    val active: Boolean = false,
)

/**
 * Process-wide real-time audio tap.
 *
 * The mpv AudioTrack uses a generated session id (see [sessionId]); [acquire]
 * / [release] reference-count consumers (Compose music display, SDF diagnostic
 * shell) and create/release the Android [Visualizer] on a private Looper
 * thread. The callback runs at the maximum Visualizer rate (20 Hz), computes
 * 32 log-spaced frequency bands plus an RMS envelope and waveform, and emits
 * them through [frame].
 */
object AudioTap {
    const val BAND_COUNT = 32
    const val WAVE_SIZE = 64

    private val _frame = MutableStateFlow(AudioFrame())
    val frame: StateFlow<AudioFrame> = _frame.asStateFlow()

    private val _error = MutableStateFlow<String?>(null)
    val error: StateFlow<String?> = _error.asStateFlow()

    @Volatile
    private var session: Int = 0

    private val lock = Any()
    private var clients = 0
    private var thread: HandlerThread? = null
    private var handler: Handler? = null
    private var visualizer: Visualizer? = null
    private var previousBands = FloatArray(BAND_COUNT)
    private var previousLevel = 0f
    private var lastEmitNs = 0L
    private var latestFft: ByteArray? = null
    private var latestWave: ByteArray? = null
    private var latestSampleRate = 0

    /** Generate (once) the audio session id shared by mpv's AudioTrack and the tap. */
    @Synchronized
    fun sessionId(context: Context): Int {
        if (session == 0) {
            val am = context.applicationContext.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            session = am?.generateAudioSessionId()?.takeIf { it != 0 }
                ?: runCatching {
                    // Extremely unlikely fallback; still unique per process.
                    (android.os.Process.myPid() and 0x7fff) * 16 + (System.nanoTime().toInt() and 0xF)
                }.getOrDefault(1)
        }
        return session
    }

    fun sessionIdOrZero(): Int = session

    /** Attach a consumer. Idempotent for repeated calls only paired with [release]. */
    fun acquire() {
        synchronized(lock) {
            clients += 1
            if (clients == 1) postStartLocked()
        }
    }

    fun release() {
        synchronized(lock) {
            clients = (clients - 1).coerceAtLeast(0)
            if (clients == 0) postStopLocked()
        }
    }

    /** Release any active effect and clear the published frame (e.g. on player stop). */
    fun reset() {
        synchronized(lock) {
            clients = 0
            postStopLocked()
        }
    }

    private fun ensureHandlerLocked(): Handler {
        val h = handler
        if (h != null) return h
        val t = HandlerThread("bplay-audio-tap").apply { start() }
        thread = t
        val created = Handler(t.looper)
        handler = created
        return created
    }

    private fun postStartLocked() {
        val h = ensureHandlerLocked()
        h.post { startOnWorker() }
    }

    private fun postStopLocked() {
        val h = handler ?: return
        h.post { stopOnWorker() }
    }

    private fun startOnWorker() {
        if (Looper.myLooper() != handler?.looper) return
        if (session == 0) {
            _error.value = "audio session not initialised"
            return
        }
        if (visualizer != null) return
        try {
            val v = Visualizer(session)
            val range = Visualizer.getCaptureSizeRange()
            val cap = if (range != null && range.size >= 2) {
                val min = range[0]
                val maxv = range[1]
                var size = 1024
                while (size > maxv) size /= 2
                while (size < min) size *= 2
                size
            } else 1024
            runCatching { v.captureSize = cap }
            runCatching { v.scalingMode = Visualizer.SCALING_MODE_NORMALIZED }
            val rate = runCatching { Visualizer.getMaxCaptureRate() }.getOrDefault(20_000)
                .coerceAtLeast(10_000)
            v.setDataCaptureListener(object : Visualizer.OnDataCaptureListener {
                override fun onWaveFormDataCapture(
                    visualizer: Visualizer?,
                    waveform: ByteArray?,
                    samplingRate: Int,
                ) {
                    if (waveform == null) return
                    latestWave = waveform.copyOf()
                    latestSampleRate = samplingRate
                    maybePublish()
                }

                override fun onFftDataCapture(
                    visualizer: Visualizer?,
                    fft: ByteArray?,
                    samplingRate: Int,
                ) {
                    if (fft == null) return
                    latestFft = fft.copyOf()
                    latestSampleRate = samplingRate
                    maybePublish()
                }
            }, rate, true, true)
            v.enabled = true
            visualizer = v
            _error.value = null
        } catch (t: Throwable) {
            visualizer = null
            _error.value = t.message ?: "visualizer unavailable"
            _frame.value = AudioFrame()
        }
    }

    private fun stopOnWorker() {
        val v = visualizer
        visualizer = null
        if (v != null) {
            runCatching { v.enabled = false }
            runCatching { v.setDataCaptureListener(null, 0, false, false) }
            runCatching { v.release() }
        }
        latestFft = null
        latestWave = null
        previousBands = FloatArray(BAND_COUNT)
        previousLevel = 0f
        lastEmitNs = 0L
        _frame.value = AudioFrame()
    }

    private fun maybePublish() {
        val now = System.nanoTime()
        // Both waveform and FFT callbacks can arrive per period. Publish at
        // most once per ~40 ms, using the freshest copy of each.
        if (lastEmitNs != 0L && now - lastEmitNs < 35_000_000L) return
        val fft = latestFft
        val wave = latestWave
        if (fft == null && wave == null) return
        lastEmitNs = now
        publish(fft, wave, latestSampleRate)
    }

    private fun publish(fft: ByteArray?, wave: ByteArray?, samplingRateMilliHertz: Int) {
        val bands = FloatArray(BAND_COUNT)
        val waveform = FloatArray(WAVE_SIZE)
        var level = 0f

        if (wave != null && wave.isNotEmpty()) {
            val count = wave.size
            var sumSq = 0.0
            for (b in wave) {
                val s = ((b.toInt() and 0xFF) - 128) / 128f
                sumSq += (s * s).toDouble()
            }
            val rms = sqrt(sumSq / count).toFloat()
            level = (rms * 1.6f).coerceIn(0f, 1f)
            // Downsample to WAVE_SIZE points for drawing.
            for (i in 0 until WAVE_SIZE) {
                val idx = ((i.toLong() * count) / WAVE_SIZE).toInt().coerceIn(0, count - 1)
                waveform[i] = (((wave[idx].toInt() and 0xFF) - 128) / 128f).coerceIn(-1f, 1f)
            }
        }

        if (fft != null && fft.size >= 32) {
            val n = fft.size
            val half = n / 2
            // Visualizer docs advertise milliHertz, while some platform
            // versions pass plain Hz to the listener. Accept both.
            val sr = when {
                samplingRateMilliHertz > 1_000_000 -> samplingRateMilliHertz / 1000.0
                samplingRateMilliHertz > 4_000 -> samplingRateMilliHertz.toDouble()
                else -> 48_000.0
            }
            val binHz = sr.coerceAtLeast(1.0) / n.coerceAtLeast(1)
            val mag = FloatArray(half)
            // Layout: [0]=DC, [1]=Nyquist, then real/imag pairs for k=1..n/2-1.
            for (k in 1 until half) {
                val r = fft[2 * k].toInt()
                val im = fft[2 * k + 1].toInt()
                mag[k] = (hypot(r.toDouble(), im.toDouble()) / 181.0).toFloat()
            }
            val fMin = 40.0
            val fMax = 16_000.0
            val ratio = fMax / fMin
            for (i in 0 until BAND_COUNT) {
                val f0 = fMin * ratio.pow(i.toDouble() / BAND_COUNT)
                val f1 = fMin * ratio.pow((i + 1).toDouble() / BAND_COUNT)
                val k0 = ceil(f0 / binHz).toInt().coerceIn(1, half - 1)
                val k1 = floor(f1 / binHz).toInt().coerceIn(k0, half - 1)
                var peak = 0f
                var sum = 0f
                for (k in k0..k1) {
                    val m = mag[k]
                    if (m > peak) peak = m
                    sum += m
                }
                val avg = sum / (k1 - k0 + 1)
                val m = max(peak, avg)
                val db = 20.0 * log10(m.toDouble() + 1e-4)
                val norm = ((db + 54.0) / 54.0).coerceIn(0.0, 1.0).toFloat()
                // Fast attack / gentle release smoothing.
                val prev = previousBands[i] * 0.82f
                bands[i] = max(norm, prev).coerceIn(0f, 1f)
            }
            if (wave == null || wave.isEmpty()) {
                val avg = bands.average().toFloat()
                level = (avg * 1.1f).coerceIn(0f, 1f)
            }
        }

        val smoothedLevel = max(level, previousLevel * 0.78f).coerceIn(0f, 1f)
        previousLevel = smoothedLevel
        previousBands = bands.copyOf()
        val bass = bands.copyOfRange(0, 8).average().toFloat()
        val mid = bands.copyOfRange(8, 20).average().toFloat()
        val treble = bands.copyOfRange(20, BAND_COUNT).average().toFloat()
        _frame.value = AudioFrame(
            level = smoothedLevel,
            bands = bands,
            waveform = waveform,
            bass = bass,
            mid = mid,
            treble = treble,
            active = true,
        )
    }
}
