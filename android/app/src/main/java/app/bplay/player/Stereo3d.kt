package app.bplay.player

import android.content.Context
import app.bplay.data.Settings
import java.io.File
import java.net.URLDecoder
import java.util.Locale

/**
 * Best-effort 3D layout detection and conversion.
 *
 * This libmpv build has no stereo3d filter. Conversions are an OUTPUT hook
 * shader: sample the two eyes and pack them into the requested layout.
 * Alternate-frame sources only have one eye in the current frame, so those
 * conversions repeat that frame.
 */
object Stereo3d {
    const val AUTO = "auto"
    const val SBS = "sbs"
    const val TAB = "tab"
    const val AFR = "afr"
    const val A3D = "a3d"
    const val OUT_2D = "2d"

    private val FORMATS = listOf(SBS, TAB, AFR, A3D)

    data class Info(
        val layout: String,
        val half: Boolean,
        val swap: Boolean,
    ) {
        val is3d: Boolean get() = layout in FORMATS
    }

    private enum class Pack { UNKNOWN, HALF, FULL }

    private data class Hit(val layout: String, val pack: Pack, val swap: Boolean)

    /** What the player chips should say for this file and these settings. */
    data class Chrome(
        val visible: Boolean,
        val conversion: String,
        val conversionOn: Boolean,
        val format: String,
        val formatOn: Boolean,
    )

    fun detect(state: PlayerUiState, s: Settings): Info {
        val forced = s.stereoLayout.lowercase(Locale.US)
        val meta = parseStereoIn(state.stereoIn)
        val named = parseName(state.title, state.mediaUrl)
        val layout = when {
            forced in FORMATS -> forced
            meta != null -> meta.layout
            named != null -> named.layout
            else -> return Info("", half = true, swap = false)
        }
        val base = when {
            meta != null && meta.layout == layout -> meta
            named != null && named.layout == layout -> named
            else -> null
        }
        val swap = (base?.swap == true) xor userSwap(layout, s)
        val half = resolveHalf(layout, base?.pack ?: Pack.UNKNOWN, state.videoWidth, state.videoHeight, s)
        return Info(layout, half, swap)
    }

    fun outputOf(s: Settings, info: Info): String {
        if (!info.is3d) return ""
        if (s.stereoPlayAs2d) return OUT_2D
        val chosen = s.stereoOutput.lowercase(Locale.US)
        return if (chosen in FORMATS) chosen else info.layout
    }

    fun chrome(state: PlayerUiState, s: Settings): Chrome {
        val info = detect(state, s)
        if (!info.is3d) return Chrome(false, "", false, "", false)
        val output = outputOf(s, info)
        val flattening = output == OUT_2D || output.isEmpty()
        val same = output == info.layout
        // The first chip is only the 2D choice: "3D->2D" or "3D".
        // The second chip names the kind of 3D (SBS, TAB, AFR, A3D), and
        // grows an arrow only when that kind is being repacked.
        val format = when {
            flattening || same -> short(info.layout)
            else -> "${short(info.layout)}->${short(output)}"
        }
        return Chrome(
            visible = true,
            conversion = if (flattening) "3D->2D" else "3D",
            conversionOn = flattening,
            format = format,
            formatOn = !flattening,
        )
    }

    fun conversionLabel(info: Info, output: String): String {
        if (!info.is3d) return ""
        if (output == OUT_2D || output.isEmpty()) return "3D->2D"
        if (output == info.layout) return "3D"
        return "${short(info.layout)}->${short(output)}"
    }

    fun activeFormat(info: Info, output: String): String =
        if (output == OUT_2D || output.isEmpty()) info.layout else output

    fun nextFormat(current: String): String {
        val i = FORMATS.indexOf(current)
        return FORMATS[if (i < 0) 0 else (i + 1) % FORMATS.size]
    }

    fun short(layout: String): String = when (layout) {
        SBS -> "SBS"
        TAB -> "TAB"
        AFR -> "AFR"
        A3D -> "A3D"
        else -> "3D"
    }

    /**
     * Write the hook for the current file. Returns its path, or null when the
     * frame should be shown unchanged. An empty file is removed.
     */
    fun installHook(context: Context, s: Settings, state: PlayerUiState): String? {
        val text = hookSource(s, state)
        val file = File(context.filesDir, "stereo3d.hook")
        if (text == null) {
            if (file.exists()) file.delete()
            return null
        }
        if (!file.isFile || file.readText() != text) file.writeText(text)
        return file.absolutePath
    }

    fun hookKey(s: Settings, state: PlayerUiState): String = hookSource(s, state).orEmpty()

    private fun hookSource(s: Settings, state: PlayerUiState): String? {
        val info = detect(state, s)
        val output = outputOf(s, info)
        if (!needsHook(info, output)) return null
        val scale = scales(info, output)
        val srcSwap = info.swap && (info.layout == SBS || info.layout == TAB)
        val afrFlip = when {
            output != AFR -> false
            info.layout == AFR -> info.swap
            else -> s.stereoAfrSwap
        }
        val ana = anaMode(s.stereoAnaglyph)
        val mono = if (s.stereoMonoEye == "right") 1 else 0
        val header = buildString {
            appendLine("//!HOOK OUTPUT")
            appendLine("//!BIND HOOKED")
            appendLine("//!DESC bplay-stereo3d")
            directive("WIDTH", "w", scale.wMul, scale.wDiv)?.let { appendLine(it) }
            directive("HEIGHT", "h", scale.hMul, scale.hDiv)?.let { appendLine(it) }
        }
        return header + """
            vec3 readEye(int eye, vec2 uv) {
            ${readEyeBody(info.layout, srcSwap, ana)}
            }

            vec4 hook() {
            ${hookBody(output, afrFlip, ana, mono)}
            }
        """.trimIndent() + "\n"
    }

    private fun needsHook(info: Info, output: String): Boolean {
        if (!info.is3d || output.isEmpty()) return false
        if (output == info.layout) {
            // Swapping alternate frames does not change the picture, and an
            // anaglyph file is already packed.
            if (output == AFR || output == A3D) return false
            return info.swap
        }
        // Alternate-frame to one eye has nothing to drop inside a shader.
        if (output == OUT_2D && info.layout == AFR) return false
        return true
    }

    private data class Scale(val wMul: Int, val wDiv: Int, val hMul: Int, val hDiv: Int)

    /** Output size relative to the source frame. Half-packed eyes are stretched. */
    private fun scales(info: Info, output: String): Scale {
        if (output == info.layout) return Scale(1, 1, 1, 1)
        var wDiv = 1
        var hDiv = 1
        if (info.layout == SBS && !info.half) wDiv = 2
        if (info.layout == TAB && !info.half) hDiv = 2
        val wMul = if (output == SBS) 2 else 1
        val hMul = if (output == TAB) 2 else 1
        return Scale(wMul, wDiv, hMul, hDiv)
    }

    private fun directive(name: String, axis: String, mul: Int, div: Int): String? {
        if (mul == div) return null
        val expr = buildString {
            append("HOOKED.$axis")
            if (mul != 1) append(" $mul *")
            if (div != 1) append(" $div /")
        }
        return "//!$name $expr"
    }

    private fun readEyeBody(layout: String, swap: Boolean, ana: Int): String = when (layout) {
        SBS -> {
            val first = if (swap) "0.5" else "0.0"
            val second = if (swap) "0.0" else "0.5"
            """
                float x0 = $first;
                if (eye == 1) x0 = $second;
                return HOOKED_tex(vec2(x0 + uv.x * 0.5, uv.y)).rgb;
            """.trimIndent()
        }
        TAB -> {
            val first = if (swap) "0.5" else "0.0"
            val second = if (swap) "0.0" else "0.5"
            """
                float y0 = $first;
                if (eye == 1) y0 = $second;
                return HOOKED_tex(vec2(uv.x, y0 + uv.y * 0.5)).rgb;
            """.trimIndent()
        }
        AFR -> "return HOOKED_tex(uv + vec2(float(eye) * 0.0, 0.0)).rgb;"
        else -> """
            vec4 c = HOOKED_tex(uv);
            ${anaSplit(ana)}
            float y = l;
            if (eye == 1) y = rgt;
            return vec3(y);
        """.trimIndent()
    }

    private fun hookBody(output: String, afrFlip: Boolean, ana: Int, mono: Int): String = when (output) {
        SBS -> """
            int eye = 0;
            vec2 uv = vec2(HOOKED_pos.x * 2.0, HOOKED_pos.y);
            if (HOOKED_pos.x >= 0.5) {
                eye = 1;
                uv.x = (HOOKED_pos.x - 0.5) * 2.0;
            }
            return vec4(readEye(eye, uv), 1.0);
        """.trimIndent()
        TAB -> """
            int eye = 0;
            vec2 uv = vec2(HOOKED_pos.x, HOOKED_pos.y * 2.0);
            if (HOOKED_pos.y >= 0.5) {
                eye = 1;
                uv.y = (HOOKED_pos.y - 0.5) * 2.0;
            }
            return vec4(readEye(eye, uv), 1.0);
        """.trimIndent()
        AFR -> """
            int eye = int(mod(float(frame), 2.0));
            if (${if (afrFlip) "true" else "false"}) eye = 1 - eye;
            return vec4(readEye(eye, HOOKED_pos), 1.0);
        """.trimIndent()
        A3D -> """
            vec3 l = readEye(0, HOOKED_pos);
            vec3 r = readEye(1, HOOKED_pos);
            return vec4(${anaPack(ana)}, 1.0);
        """.trimIndent()
        else -> "return vec4(readEye($mono, HOOKED_pos), 1.0);"
    }

    private fun anaMode(name: String): Int = when (name.lowercase(Locale.US)) {
        "green-magenta" -> 1
        "red-blue" -> 2
        "red-green" -> 3
        else -> 0
    }

    private fun anaSplit(mode: Int): String = when (mode) {
        1 -> "float l = c.g;\nfloat rgt = (c.r + c.b) * 0.5;"
        2 -> "float l = c.r;\nfloat rgt = c.b;"
        3 -> "float l = c.r;\nfloat rgt = c.g;"
        else -> "float l = c.r;\nfloat rgt = (c.g + c.b) * 0.5;"
    }

    private fun anaPack(mode: Int): String = when (mode) {
        1 -> "vec3(r.r, l.g, r.b)"
        2 -> "vec3(l.r, 0.0, r.b)"
        3 -> "vec3(l.r, r.g, 0.0)"
        else -> "vec3(l.r, r.g, r.b)"
    }

    private fun userSwap(layout: String, s: Settings): Boolean = when (layout) {
        SBS -> s.stereoSbsSwap
        TAB -> s.stereoTabSwap
        AFR -> s.stereoAfrSwap
        else -> false
    }

    private fun resolveHalf(layout: String, pack: Pack, width: Int, height: Int, s: Settings): Boolean {
        if (layout != SBS && layout != TAB) return true
        val pref = if (layout == SBS) s.stereoSbsWidth else s.stereoTabHeight
        when (pref.lowercase(Locale.US)) {
            "half" -> return true
            "full" -> return false
        }
        if (pack == Pack.HALF) return true
        if (pack == Pack.FULL) return false
        if (width > 0 && height > 0) {
            if (layout == SBS && width.toFloat() / height >= 2.5f) return false
            if (layout == TAB && height.toFloat() / width >= 1.2f) return false
        }
        return true
    }

    private fun parseStereoIn(value: String): Hit? = when (value.lowercase(Locale.US).trim()) {
        "sbs2l" -> Hit(SBS, Pack.HALF, false)
        "sbs2r" -> Hit(SBS, Pack.HALF, true)
        "ab2l" -> Hit(TAB, Pack.HALF, false)
        "ab2r" -> Hit(TAB, Pack.HALF, true)
        else -> null
    }

    private fun parseName(title: String, url: String): Hit? {
        // Browse stores each path segment percent-encoded, and the stream URL
        // encodes that again. One pass leaves "%203d", which is not the token
        // "3d", so a folder such as "Movies - 3D" never counted as 3D.
        val hay = decodePercents("$title $url").lowercase(Locale.US).replace('_', ' ')
        if (token(hay, "anaglyph") || token(hay, "red-cyan") || token(hay, "red cyan") ||
            token(hay, "redcyan")
        ) {
            return Hit(A3D, Pack.UNKNOWN, false)
        }
        if (token(hay, "hsbs") || token(hay, "half-sbs") || token(hay, "half sbs") ||
            token(hay, "halfsbs")
        ) {
            return Hit(SBS, Pack.HALF, false)
        }
        if (token(hay, "fsbs") || token(hay, "full-sbs") || token(hay, "full sbs") ||
            token(hay, "fullsbs")
        ) {
            return Hit(SBS, Pack.FULL, false)
        }
        if (token(hay, "htab") || token(hay, "half-tab") || token(hay, "over-under") ||
            token(hay, "over under") || token(hay, "overunder") || token(hay, "top-bottom") ||
            token(hay, "top bottom") || token(hay, "top-and-bottom") || token(hay, "top and bottom")
        ) {
            return Hit(TAB, Pack.HALF, false)
        }
        if (token(hay, "full-tab") || token(hay, "full tab") || token(hay, "ftab")) {
            return Hit(TAB, Pack.FULL, false)
        }
        if (token(hay, "frame-sequential") || token(hay, "frame sequential") ||
            token(hay, "framesequential") || token(hay, "alternate-frame") ||
            token(hay, "alternate frame") || token(hay, "afr")
        ) {
            return Hit(AFR, Pack.UNKNOWN, false)
        }
        if (token(hay, "sbs") || token(hay, "side-by-side") || token(hay, "side by side") ||
            token(hay, "sidebyside")
        ) {
            return Hit(SBS, Pack.HALF, false)
        }
        // A bare "3d" token (not s03d) is enough to show the controls.
        // Half versus full is left to the frame size, same as picking SBS.
        if (token(hay, "3d")) return Hit(SBS, Pack.UNKNOWN, false)
        return null
    }

    /** Percent-decode until the text is stable. Stops after a few passes. */
    private fun decodePercents(raw: String): String {
        var cur = raw
        repeat(3) {
            if (!cur.contains('%')) return cur
            val next = try {
                URLDecoder.decode(cur, "UTF-8")
            } catch (_: Exception) {
                return cur
            }
            if (next == cur) return cur
            cur = next
        }
        return cur
    }

    private fun token(hay: String, phrase: String): Boolean {
        val re = Regex("(?<![a-z0-9])${Regex.escape(phrase)}(?![a-z0-9])")
        return re.containsMatchIn(hay)
    }
}
