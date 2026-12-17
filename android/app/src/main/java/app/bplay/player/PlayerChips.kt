package app.bplay.player

import app.bplay.data.Settings
import org.json.JSONArray
import org.json.JSONObject

/**
 * A player-chip choice that differs from the saved default.
 * Null fields mean "use the default".
 */
data class ChipOverride(
    val hwdec: String? = null,
    val toneMapHdr: Boolean? = null,
    val inverseToneMap: Boolean? = null,
    val stereoPlayAs2d: Boolean? = null,
    val stereoOutput: String? = null,
    val aspect: String? = null,
) {
    fun isEmpty(): Boolean =
        hwdec == null && toneMapHdr == null && inverseToneMap == null &&
            stereoPlayAs2d == null && stereoOutput == null && aspect == null
}

/**
 * How long a player-chip change lasts.
 * session: until the player is closed. file: that video only.
 * permanent: the change becomes the default, so the chip stays plain.
 */
object PlayerChips {
    const val FILE = "file"
    const val SESSION = "session"
    const val PERMANENT = "permanent"

    private const val MAX_FILES = 200

    fun mode(settings: Settings): String = when (settings.chipPersist) {
        FILE, PERMANENT -> settings.chipPersist
        else -> SESSION
    }

    fun overlay(settings: Settings, session: ChipOverride, uri: String?): ChipOverride {
        return when (mode(settings)) {
            PERMANENT -> ChipOverride()
            FILE -> if (uri.isNullOrBlank()) ChipOverride() else parse(settings.chipFiles)[uri] ?: ChipOverride()
            else -> session
        }
    }

    fun merge(settings: Settings, overlay: ChipOverride): Settings = settings.copy(
        hwdec = overlay.hwdec ?: settings.hwdec,
        toneMapHdr = overlay.toneMapHdr ?: settings.toneMapHdr,
        inverseToneMap = overlay.inverseToneMap ?: settings.inverseToneMap,
        stereoPlayAs2d = overlay.stereoPlayAs2d ?: settings.stereoPlayAs2d,
        stereoOutput = overlay.stereoOutput ?: settings.stereoOutput,
    )

    fun aspect(settings: Settings, session: ChipOverride, uri: String?): String =
        overlay(settings, session, uri).aspect ?: settings.chipAspect

    /** Drop fields that match the default so a chip goes back to plain white. */
    fun normalize(raw: ChipOverride, defaults: Settings): ChipOverride = ChipOverride(
        hwdec = raw.hwdec?.takeIf { (it == "off") != (defaults.hwdec == "off") },
        toneMapHdr = raw.toneMapHdr?.takeIf { it != defaults.toneMapHdr },
        inverseToneMap = raw.inverseToneMap?.takeIf { it != defaults.inverseToneMap },
        stereoPlayAs2d = raw.stereoPlayAs2d?.takeIf { it != defaults.stereoPlayAs2d },
        stereoOutput = raw.stereoOutput?.takeIf { it != defaults.stereoOutput },
        aspect = raw.aspect?.takeIf { it != defaults.chipAspect },
    )

    fun parse(json: String): LinkedHashMap<String, ChipOverride> {
        val out = LinkedHashMap<String, ChipOverride>()
        val array = runCatching { JSONArray(json) }.getOrNull() ?: return out
        for (i in 0 until array.length()) {
            val obj = array.optJSONObject(i) ?: continue
            val uri = obj.optString("uri")
            if (uri.isBlank()) continue
            out[uri] = ChipOverride(
                hwdec = obj.optString("hwdec").takeIf { obj.has("hwdec") && it.isNotBlank() },
                toneMapHdr = if (obj.has("toneMapHdr")) obj.optBoolean("toneMapHdr") else null,
                inverseToneMap = if (obj.has("inverseToneMap")) obj.optBoolean("inverseToneMap") else null,
                stereoPlayAs2d = if (obj.has("stereoPlayAs2d")) obj.optBoolean("stereoPlayAs2d") else null,
                stereoOutput = obj.optString("stereoOutput").takeIf { obj.has("stereoOutput") && it.isNotBlank() },
                aspect = obj.optString("aspect").takeIf { obj.has("aspect") && it.isNotBlank() },
            )
        }
        return out
    }

    fun encode(map: Map<String, ChipOverride>): String {
        val array = JSONArray()
        map.forEach { (uri, chip) ->
            if (chip.isEmpty()) return@forEach
            val obj = JSONObject()
            obj.put("uri", uri)
            chip.hwdec?.let { obj.put("hwdec", it) }
            chip.toneMapHdr?.let { obj.put("toneMapHdr", it) }
            chip.inverseToneMap?.let { obj.put("inverseToneMap", it) }
            chip.stereoPlayAs2d?.let { obj.put("stereoPlayAs2d", it) }
            chip.stereoOutput?.let { obj.put("stereoOutput", it) }
            chip.aspect?.let { obj.put("aspect", it) }
            array.put(obj)
        }
        return array.toString()
    }

    fun trim(map: LinkedHashMap<String, ChipOverride>): LinkedHashMap<String, ChipOverride> {
        while (map.size > MAX_FILES) {
            val first = map.keys.firstOrNull() ?: break
            map.remove(first)
        }
        return map
    }
}
