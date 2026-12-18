package app.bplay.data

import android.content.Context
import android.content.SharedPreferences
import java.io.File
import java.util.concurrent.ConcurrentHashMap

/**
 * SharedPreferences-shaped settings store backed by the same `bplay.wal` bdb
 * file as the Bend core. Reads are served from an in-memory map; writes append
 * one WAL record through `core/effs/bend_store.c`.
 *
 * A one-time [migrateFrom] import moves legacy `bplay_prefs` / `bplay_profiles`
 * values into the WAL and leaves the old file untouched.
 */
class BendPrefs(context: Context, private val table: String) {

    private val path: String = File(context.filesDir, "core/bplay.wal").also {
        it.parentFile?.mkdirs()
    }.absolutePath
    private val map = ConcurrentHashMap<String, Any>()
    private val lock = Any()

    init {
        load()
    }

    private fun load() {
        map.clear()
        if (!nativeAvailable) return
        val pairs = runCatching { nativeLoad(path, table) }.getOrNull() ?: return
        var i = 0
        while (i + 1 < pairs.size) {
            val k = pairs[i] ?: ""
            val raw = pairs[i + 1] ?: ""
            if (k.isNotEmpty()) map[k] = decode(raw)
            i += 2
        }
    }

    private fun decode(raw: String): Any = when {
        raw.startsWith("b:") -> raw.substring(2) == "1"
        raw.startsWith("i:") -> raw.substring(2).toIntOrNull() ?: 0
        raw.startsWith("f:") -> raw.substring(2).toFloatOrNull() ?: 0f
        else -> raw
    }

    private fun encode(value: Any): String = when (value) {
        is Boolean -> if (value) "b:1" else "b:0"
        is Int -> "i:$value"
        is Long -> "i:$value"
        is Float -> "f:$value"
        is Double -> "f:$value"
        else -> value.toString()
    }

    fun getString(key: String, def: String?): String? = when (val v = map[key]) {
        is String -> v
        null -> def
        else -> def
    }

    fun getBoolean(key: String, def: Boolean): Boolean = when (val v = map[key]) {
        is Boolean -> v
        is String -> v.toBoolean()
        is Number -> v.toInt() != 0
        else -> def
    }

    fun getInt(key: String, def: Int): Int = when (val v = map[key]) {
        is Number -> v.toInt()
        is String -> v.toIntOrNull() ?: def
        else -> def
    }

    fun getFloat(key: String, def: Float): Float = when (val v = map[key]) {
        is Number -> v.toFloat()
        is String -> v.toFloatOrNull() ?: def
        else -> def
    }

    /** Re-read the WAL (another activity/process may have appended records). */
    fun reload() = synchronized(lock) { load() }

    fun contains(key: String): Boolean = map.containsKey(key)

    val all: Map<String, Any>
        get() = HashMap(map)

    fun edit(): Editor = Editor()

    inner class Editor {
        private val pending = LinkedHashMap<String, Any?>()

        fun putString(key: String, value: String?) = apply { pending[key] = value }
        fun putBoolean(key: String, value: Boolean) = apply { pending[key] = value }
        fun putInt(key: String, value: Int) = apply { pending[key] = value }
        fun putFloat(key: String, value: Float) = apply { pending[key] = value }
        fun putLong(key: String, value: Long) = apply { pending[key] = value }
        fun putStringSet(key: String, value: Set<String>?) = apply {
            pending[key] = value?.let { org.json.JSONArray(it.toList()).toString() }
        }
        fun remove(key: String) = apply { pending[key] = null }
        fun clear() = apply { pending.keys.forEach { pending[it] = null } }

        fun apply() = commit()

        fun commit(): Boolean {
            synchronized(lock) {
                for ((k, v) in pending) {
                    if (v == null) {
                        if (nativeAvailable) runCatching { nativeRemove(path, table, k) }
                        map.remove(k)
                    } else {
                        if (nativeAvailable) runCatching { nativePut(path, table, k, encode(v)) }
                        map[k] = v
                    }
                }
                pending.clear()
            }
            return true
        }
    }

    /** Copy legacy values once, then mark the migration complete. */
    fun migrateFrom(legacy: SharedPreferences) {
        if (contains("bend_migrated")) return
        val entries = legacy.all
        if (entries.isNotEmpty()) {
            val e = edit()
            for ((k, v) in entries) {
                when (v) {
                    is Boolean -> e.putBoolean(k, v)
                    is Int -> e.putInt(k, v)
                    is Long -> e.putLong(k, v)
                    is Float -> e.putFloat(k, v)
                    is String -> e.putString(k, v)
                }
            }
            e.putBoolean("bend_migrated", true)
            e.commit()
        } else {
            edit().putBoolean("bend_migrated", true).commit()
        }
    }

    private external fun nativeLoad(path: String, table: String): Array<String>?
    private external fun nativePut(path: String, table: String, key: String, value: String)
    private external fun nativeRemove(path: String, table: String, key: String)
    private external fun nativeClear(path: String, table: String)

    companion object {
        @Volatile
        private var nativeAvailable: Boolean = true

        init {
            nativeAvailable = runCatching { System.loadLibrary("bplay_engine") }.isSuccess
        }
    }
}
