package app.bplay.player

import kotlin.math.abs
import kotlin.math.floor

/**
 * Names a picture's display ratio and the player override cycle.
 * An override is shown as "4:3->16:9". The source ratio alone means mpv is
 * keeping the video's own shape.
 */
object AspectRatio {
    /** Tap order. "fit" clears video-aspect-override. */
    val cycle: List<String> = listOf("fit", "4:3", "16:9", "21:9", "1:1")

    private val named = listOf(
        1.0 to "1:1",
        5.0 / 4.0 to "5:4",
        4.0 / 3.0 to "4:3",
        3.0 / 2.0 to "3:2",
        16.0 / 10.0 to "16:10",
        16.0 / 9.0 to "16:9",
        1.85 to "1.85:1",
        2.0 to "2:1",
        2.2 to "2.2:1",
        21.0 / 9.0 to "21:9",
        2.35 to "2.35:1",
        2.39 to "2.39:1",
        2.4 to "2.4:1",
        32.0 / 9.0 to "32:9",
    )

    data class Chip(val label: String, val override: Boolean)

    fun chip(state: PlayerUiState): Chip? {
        if (state.audioOnly) return null
        val source = sourceLabel(state)
        if (source.isEmpty()) return null
        val mode = state.aspect
        if (!mode.contains(":") || mode == source) return Chip(source, override = false)
        return Chip("$source->$mode", override = true)
    }

    /** Next ratio after [current]. Skips a preset that matches the source. */
    fun next(current: String, source: String): String {
        val start = cycle.indexOf(current)
        if (start < 0) {
            return cycle.first { it != "fit" && it != source }
        }
        for (step in 1..cycle.size) {
            val mode = cycle[(start + step) % cycle.size]
            if (mode == "fit" || mode != source) return mode
        }
        return "fit"
    }

    fun sourceLabel(state: PlayerUiState): String {
        val ratio = sourceRatio(state)
        if (ratio <= 0.05 || !ratio.isFinite()) return ""
        return labelFor(ratio)
    }

    fun sourceRatio(state: PlayerUiState): Double {
        if (state.videoWidth > 0 && state.videoHeight > 0) {
            return state.videoWidth.toDouble() / state.videoHeight.toDouble()
        }
        return 0.0
    }

    fun labelFor(ratio: Double): String {
        val best = named.minBy { abs(it.first - ratio) }
        val tolerance = maxOf(0.02, ratio * 0.02)
        if (abs(best.first - ratio) <= tolerance) return best.second
        val (num, den) = rational(ratio, 32)
        if (den == 0) return ""
        return "$num:$den"
    }

    /** Continued-fraction approximation, denominator capped. */
    private fun rational(value: Double, maxDen: Int): Pair<Int, Int> {
        if (value <= 0.0) return 0 to 1
        var a = 0
        var b = 1
        var c = 1
        var d = 0
        var x = value
        repeat(16) {
            val whole = floor(x).toInt().coerceAtLeast(0)
            val nextN = whole.toLong() * c + a
            val nextD = whole.toLong() * d + b
            if (nextD > maxDen || nextN > 999) {
                return if (d == 0) a to b.coerceAtLeast(1) else c to d
            }
            a = c
            b = d
            c = nextN.toInt()
            d = nextD.toInt()
            val frac = x - whole
            if (frac < 1e-4) return c to d
            x = 1.0 / frac
        }
        return if (d == 0) 0 to 1 else c to d
    }
}
