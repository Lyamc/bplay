package app.bplay.data

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

/** A quality preset, either built-in or user-created. */
data class QualityPreset(
    val id: String,
    val name: String,
    val isUser: Boolean,
    val values: QualityValues,
)

/** Persists user-created profiles. */
class ProfileStore(context: Context) {
    private val legacy = context.getSharedPreferences("bplay_profiles", Context.MODE_PRIVATE)
    private val sp = BendPrefs(context, "profiles").also { it.migrateFrom(legacy) }

    fun all(): List<QualityPreset> {
        val builtIn = QualityProfile.entries.map { p ->
            QualityPreset(p.name, p.label, false, QualityPresets.values(p))
        }
        val raw = sp.getString("profiles", null) ?: return builtIn
        return try {
            val arr = JSONArray(raw)
            val user = (0 until arr.length()).mapNotNull { i ->
                val o = arr.optJSONObject(i) ?: return@mapNotNull null
                val id = o.optString("id")
                if (id.isBlank()) return@mapNotNull null
                val v = o.optJSONObject("values") ?: return@mapNotNull null
                QualityPreset(
                    id = id,
                    name = o.optString("name", id),
                    isUser = true,
                    values = QualityValues(
                        hwdec = v.optString("hwdec", "auto-safe"),
                        cacheMb = v.optInt("cacheMb", 64),
                        upscaler = v.optString("upscaler", "ewa_lanczos"),
                        chromaUpscaler = v.optString("chromaUpscaler", "spline36"),
                        downscaler = v.optString("downscaler", "spline36"),
                        dither = when (val d = v.optString("dither", "fruit")) { "yes", "random" -> "fruit"; else -> d },
                        deband = v.optBoolean("deband", false),
                        interpolation = v.optBoolean("interpolation", false),
                        tscale = v.optString("tscale", "mitchell"),
                        videoSync = v.optString("videoSync", "audio"),
                        skipLoopFilter = v.optString("skipLoopFilter", "default"),
                        frameDrop = v.optString("frameDrop", "vo"),
                        lavcFast = v.optBoolean("lavcFast", false),
                        skipFrame = v.optString("skipFrame", "default"),
                        vdThreads = v.optInt("vdThreads", 0),
                        shaderIds = (v.optJSONArray("shaderIds") ?: JSONArray()).let { a ->
                            (0 until a.length()).map { a.optString(it) }.toSet()
                        },
                    ),
                )
            }
            builtIn + user
        } catch (_: Exception) {
            builtIn
        }
    }

    /** Raw JSON for settings backup/export. */
    fun raw(): String? = sp.getString("profiles", null)

    fun restoreRaw(raw: String?) {
        sp.edit().putString("profiles", raw).apply()
    }

    fun find(id: String): QualityPreset? = all().firstOrNull { it.id == id }

    fun save(preset: QualityPreset) {
        val userProfiles = all().filter { it.isUser }.toMutableList()
        val idx = userProfiles.indexOfFirst { it.id == preset.id }
        if (idx >= 0) userProfiles[idx] = preset else userProfiles.add(preset)
        persist(userProfiles)
    }

    fun delete(id: String) {
        persist(all().filter { it.isUser && it.id != id })
    }

    private fun persist(list: List<QualityPreset>) {
        val arr = JSONArray()
        list.forEach { p ->
            val v = JSONObject().apply {
                put("hwdec", p.values.hwdec); put("cacheMb", p.values.cacheMb)
                put("upscaler", p.values.upscaler); put("chromaUpscaler", p.values.chromaUpscaler)
                put("downscaler", p.values.downscaler); put("dither", p.values.dither)
                put("deband", p.values.deband); put("interpolation", p.values.interpolation)
                put("tscale", p.values.tscale); put("videoSync", p.values.videoSync)
                put("skipLoopFilter", p.values.skipLoopFilter); put("frameDrop", p.values.frameDrop)
                put("lavcFast", p.values.lavcFast); put("skipFrame", p.values.skipFrame)
                put("vdThreads", p.values.vdThreads)
                put("shaderIds", JSONArray(p.values.shaderIds.toList()))
            }
            arr.put(JSONObject().apply {
                put("id", p.id); put("name", p.name); put("values", v)
            })
        }
        sp.edit().putString("profiles", arr.toString()).apply()
    }
}
