package app.bplay.player

import android.content.Context
import android.hardware.display.DisplayManager
import android.os.Build
import android.view.Display
import app.bplay.data.Settings
import dev.jdtech.mpv.MPVLib
import java.util.Locale

/**
 * How an HDR or SDR picture meets this display.
 *
 * Tone mapping compresses HDR into an SDR screen. Inverse tone mapping expands
 * SDR onto an HDR screen. Each can be turned off in video preferences.
 */
object HdrMapping {
    fun isHdrTransfer(gamma: String?): Boolean {
        return when (gamma?.lowercase(Locale.US)) {
            "pq", "hlg", "smpte2084", "st2084", "arib-std-b67" -> true
            else -> false
        }
    }

    fun screenIsHdr(context: Context): Boolean = supportedTypes(context).isNotEmpty()

    /** Panel peak in nits, or the SDR reference when the screen is not HDR. */
    fun screenPeakNits(context: Context): Double {
        val caps = capabilities(context) ?: return SDR_PEAK_NITS
        val reported = caps.desiredMaxLuminance.toDouble()
        return if (reported >= 50.0) reported else 1000.0
    }

    fun label(videoHdr: Boolean, screenHdr: Boolean): String = when {
        videoHdr && !screenHdr -> "HDR->SDR"
        !videoHdr && screenHdr -> "SDR->HDR"
        videoHdr -> "HDR"
        else -> "SDR"
    }

    /** True when this picture/screen pair has a conversion the user can toggle. */
    fun hasConversion(videoHdr: Boolean, screenHdr: Boolean): Boolean =
        videoHdr != screenHdr

    /** The conversion for this pair is the one the user left enabled. */
    fun conversionEnabled(s: Settings, videoHdr: Boolean, screenHdr: Boolean): Boolean = when {
        videoHdr && !screenHdr -> s.toneMapHdr
        !videoHdr && screenHdr -> s.inverseToneMap
        else -> false
    }

    fun screenSummary(context: Context): String {
        val caps = capabilities(context)
        val types = supportedTypes(context).toList()
        if (types.isEmpty()) return "This screen reports SDR."
        val names = types.mapNotNull { hdrTypeName(it) }.distinct()
        val peak = screenPeakNits(context).toInt()
        val kind = if (names.isEmpty()) "HDR" else names.joinToString(", ")
        return "This screen reports HDR ($kind), peak $peak nits."
    }

    fun apply(lib: MPVLib, context: Context, s: Settings, videoHdr: Boolean) {
        applyCommon(
            context, s, videoHdr,
            { n, v -> lib.setOptionString(n, v) },
            { n, v -> lib.setPropertyString(n, v) },
            { n, v -> lib.setPropertyDouble(n, v) },
        )
    }

    fun apply(lib: MpvNative, context: Context, s: Settings, videoHdr: Boolean) {
        applyCommon(
            context, s, videoHdr,
            { n, v -> lib.setOptionString(n, v) },
            { n, v -> lib.setPropertyString(n, v) },
            { n, v -> lib.setPropertyDouble(n, v) },
        )
    }

    private fun applyCommon(
        context: Context,
        s: Settings,
        videoHdr: Boolean,
        setOption: (String, String) -> Unit,
        setString: (String, String) -> Unit,
        setDouble: (String, Double) -> Unit,
    ) {
        val screenHdr = screenIsHdr(context)
        val algo = if (s.toneMapHdr) s.toneMapping else "clip"
        runCatching { setOption("tone-mapping", algo) }
        runCatching { setString("tone-mapping", algo) }

        // Inverse mapping only expands SDR into a screen that can show HDR.
        val inverse = s.inverseToneMap && screenHdr && !videoHdr
        val inverseName = if (inverse) "yes" else "no"
        runCatching { setOption("inverse-tone-mapping", inverseName) }
        runCatching { setString("inverse-tone-mapping", inverseName) }

        if (inverse) {
            val trc = targetTrc(context)
            val peak = screenPeakNits(context)
            runCatching { setOption("target-trc", trc) }
            runCatching { setString("target-trc", trc) }
            runCatching { setOption("target-prim", "bt.2020") }
            runCatching { setString("target-prim", "bt.2020") }
            runCatching { setOption("target-peak", peak.toString()) }
            runCatching { setDouble("target-peak", peak) }
        } else {
            runCatching { setOption("target-trc", "auto") }
            runCatching { setString("target-trc", "auto") }
            runCatching { setOption("target-prim", "auto") }
            runCatching { setString("target-prim", "auto") }
            runCatching { setOption("target-peak", "auto") }
            runCatching { setString("target-peak", "auto") }
        }
    }

    private fun display(context: Context): Display? =
        context.getSystemService(DisplayManager::class.java)?.getDisplay(Display.DEFAULT_DISPLAY)

    private fun capabilities(context: Context): Display.HdrCapabilities? = display(context)?.hdrCapabilities

    private fun supportedTypes(context: Context): IntArray {
        val display = display(context) ?: return IntArray(0)
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            display.mode?.supportedHdrTypes ?: IntArray(0)
        } else {
            @Suppress("DEPRECATION")
            display.hdrCapabilities?.supportedHdrTypes ?: IntArray(0)
        }
    }

    private fun targetTrc(context: Context): String {
        val types = supportedTypes(context).toSet()
        val hdr10 = Display.HdrCapabilities.HDR_TYPE_HDR10
        val hdr10Plus = Display.HdrCapabilities.HDR_TYPE_HDR10_PLUS
        val hlg = Display.HdrCapabilities.HDR_TYPE_HLG
        return if (hlg in types && hdr10 !in types && hdr10Plus !in types) "hlg" else "pq"
    }

    private fun hdrTypeName(type: Int): String? = when (type) {
        Display.HdrCapabilities.HDR_TYPE_DOLBY_VISION -> "Dolby Vision"
        Display.HdrCapabilities.HDR_TYPE_HDR10 -> "HDR10"
        Display.HdrCapabilities.HDR_TYPE_HLG -> "HLG"
        Display.HdrCapabilities.HDR_TYPE_HDR10_PLUS -> "HDR10+"
        else -> null
    }

    private const val SDR_PEAK_NITS = 203.0
}
