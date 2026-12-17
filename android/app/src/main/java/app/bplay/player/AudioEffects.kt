package app.bplay.player

import android.content.Context
import android.media.AudioManager
import android.media.audiofx.DynamicsProcessing
import android.media.audiofx.Equalizer
import android.media.audiofx.Virtualizer
import android.util.Log
import app.bplay.data.Settings
import kotlin.math.log10

/**
 * Android platform audio effects attached to BPlay's own mpv AudioTrack
 * session (the same session id used by [AudioTap]).
 *
 * The bundled libmpv has libavfilter filters disabled, so the old
 * `lavfi=[equalizer|acompressor|...]` chain could never work. Android's
 * session-scoped AudioEffect framework is available on every supported device
 * and processes the actual AudioTrack output:
 *
 * - Equalizer: 3-band bass/mid/treble shelf interpolated to the device bands
 * - DynamicsProcessing: single-band multi-band compressor stage
 * - Virtualizer: stereo widening / headphone spatialization
 *
 * Effects are best-effort: unsupported effect engines are logged and skipped
 * without affecting playback.
 */
object AudioEffects {
    private const val TAG = "BPlayAudioFx"

    private val lock = Any()
    private var session = 0
    private var equalizer: Equalizer? = null
    private var dynamics: DynamicsProcessing? = null
    private var virtualizer: Virtualizer? = null
    fun apply(context: Context, s: Settings) {
        val sid = AudioTap.sessionId(context)
        synchronized(lock) {
            if (session != sid) {
                releaseLocked()
                session = sid
            }
            applyEqualizer(s)
            applyDynamics(s)
            applyVirtualizer(context, s)
        }
    }

    fun release() {
        synchronized(lock) { releaseLocked() }
    }

    private fun releaseLocked() {
        equalizer?.let { e -> runCatching { e.enabled = false }; runCatching { e.release() } }
        dynamics?.let { d -> runCatching { d.enabled = false }; runCatching { d.release() } }
        virtualizer?.let { v -> runCatching { v.enabled = false }; runCatching { v.release() } }
        equalizer = null
        dynamics = null
        virtualizer = null
        session = 0
    }

    private fun ensureEqualizer(): Equalizer? {
        equalizer?.let { return it }
        return try {
            Equalizer(0, session).also { equalizer = it }
        } catch (t: Throwable) {
            Log.w(TAG, "Equalizer unavailable: ${t.message}")
            null
        }
    }

    private fun applyEqualizer(s: Settings) {
        if (!s.eqEnabled) {
            equalizer?.let { runCatching { it.enabled = false } }
            return
        }
        val eq = ensureEqualizer() ?: return
        try {
            val range = eq.bandLevelRange
            val min = range[0].toInt()
            val max = range[1].toInt()
            val bands = eq.numberOfBands.toInt()
            for (i in 0 until bands) {
                val band = eq.getBand(i)
                val freqHz = eq.getCenterFreq(band) / 1000f
                val db = eqGainDb(freqHz, s.eqBass, s.eqMid, s.eqTreble)
                val mb = (db * 100f).toInt().coerceIn(min, max).toShort()
                eq.setBandLevel(band, mb)
            }
            eq.enabled = true
        } catch (t: Throwable) {
            Log.w(TAG, "Equalizer apply failed: ${t.message}")
        }
    }

    /** Log-frequency interpolation through the three user EQ control points. */
    private fun eqGainDb(freqHz: Float, bass: Float, mid: Float, treble: Float): Float {
        val f = freqHz.coerceAtLeast(20f)
        return when {
            f <= 100f -> bass
            f <= 1000f -> {
                val t = (log10(f / 100f) / log10(10f)).toFloat().coerceIn(0f, 1f)
                bass + (mid - bass) * t
            }
            f <= 8000f -> {
                val t = (log10(f / 1000f) / log10(8f)).toFloat().coerceIn(0f, 1f)
                mid + (treble - mid) * t
            }
            else -> treble
        }
    }

    private fun ensureDynamics(): DynamicsProcessing? {
        dynamics?.let { return it }
        return try {
            val mbc = DynamicsProcessing.Mbc(true, false, 1)
            mbc.setBand(
                0,
                DynamicsProcessing.MbcBand(
                    true, 20_000f, 5f, 150f, 4f, -24f, 6f, -90f, 1f, 0f, 0f,
                ),
            )
            val cfg = DynamicsProcessing.Config.Builder(
                DynamicsProcessing.VARIANT_FAVOR_FREQUENCY_RESOLUTION,
                2,
                false, 0,
                true, 1,
                false, 0,
                false,
            ).setMbcAllChannelsTo(mbc).build()
            DynamicsProcessing(0, session, cfg).also {
                dynamics = it
                it.enabled = false
            }
        } catch (t: Throwable) {
            Log.w(TAG, "DynamicsProcessing unavailable: ${t.message}")
            null
        }
    }

    private fun applyDynamics(s: Settings) {
        val mode = s.audioCompression
        if (mode == "off") {
            dynamics?.let { runCatching { it.enabled = false } }
            return
        }
        val dp = ensureDynamics() ?: return
        try {
            // Map the option to a practical compressor curve.
            val ratio = when (mode) {
                "acontrast" -> 2f
                "adrc" -> 3f
                else -> 4f
            }
            val threshold = when (mode) {
                "acontrast" -> -30f
                "adrc" -> -28f
                else -> -24f
            }
            val knee = when (mode) {
                "acontrast" -> 10f
                "adrc" -> 8f
                else -> 6f
            }
            val attack = if (mode == "adrc") 8f else 5f
            val release = if (mode == "adrc") 180f else 150f
            val mbc = DynamicsProcessing.Mbc(true, true, 1)
            mbc.setBand(
                0,
                DynamicsProcessing.MbcBand(
                    true, 20_000f, attack, release, ratio, threshold, knee, -90f, 1f, 0f, 0f,
                ),
            )
            val channels = dp.channelCount.coerceAtLeast(1)
            for (ch in 0 until channels) dp.setMbcByChannelIndex(ch, mbc)
            dp.enabled = true
        } catch (t: Throwable) {
            Log.w(TAG, "DynamicsProcessing apply failed: ${t.message}")
        }
    }

    @Suppress("DEPRECATION")
    private fun ensureVirtualizer(): Virtualizer? {
        virtualizer?.let { return it }
        return try {
            Virtualizer(0, session).also { virtualizer = it }
        } catch (t: Throwable) {
            Log.w(TAG, "Virtualizer unavailable: ${t.message}")
            null
        }
    }

    @Suppress("DEPRECATION")
    private fun applyVirtualizer(context: Context, s: Settings) {
        val strength = when {
            s.binaural && s.stereoWiden > 0f -> maxOf(s.stereoWiden, 0.7f)
            s.binaural -> 0.7f
            else -> s.stereoWiden
        }.coerceIn(0f, 1f)
        if (strength <= 0f) {
            virtualizer?.let { runCatching { it.enabled = false } }
            return
        }
        val v = ensureVirtualizer() ?: return
        try {
            if (v.strengthSupported) {
                v.setStrength((strength * 1000f).toInt().coerceIn(0, 1000).toShort())
            }
            if (s.binaural) {
                val am = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                if (am != null) {
                    val mode = Virtualizer.VIRTUALIZATION_MODE_BINAURAL
                    val can = runCatching {
                        v.canVirtualize(AudioManager.STREAM_MUSIC, mode)
                    }.getOrDefault(false)
                    if (can) runCatching { v.forceVirtualizationMode(mode) }
                }
            }
            v.enabled = true
        } catch (t: Throwable) {
            Log.w(TAG, "Virtualizer apply failed: ${t.message}")
        }
    }
}
