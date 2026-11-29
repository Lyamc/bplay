package app.bplay.data

/** One lyric line with its timestamp in seconds. */
data class LyricLine(val time: Double, val text: String)

/** Minimal LRC parser: [mm:ss.xx]text lines, sorted by time. */
object LrcParser {
    fun parse(text: String): List<LyricLine> {
        val out = mutableListOf<LyricLine>()
        val re = Regex("""\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\](.*)""")
        text.lineSequence().forEach { line ->
            re.matchEntire(line.trim())?.let { m ->
                val min = m.groupValues[1].toDouble()
                val sec = m.groupValues[2].toDouble()
                val fracRaw = m.groupValues[3]
                val frac = if (fracRaw.isBlank()) 0.0
                else fracRaw.toDouble() / Math.pow(10.0, fracRaw.length.toDouble())
                out.add(LyricLine(min * 60 + sec + frac, m.groupValues[4].trim()))
            }
        }
        return out.sortedBy { it.time }
    }

    fun current(lines: List<LyricLine>, pos: Double): String {
        if (lines.isEmpty()) return ""
        var result = ""
        for (l in lines) {
            if (l.time <= pos + 0.25) result = l.text else break
        }
        return result
    }
}
