package app.bplay.data

import app.bplay.engine.BPlayEngine
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * JSON facade over the in-process engine (`BPlayEngine.call`).
 *
 * Each method returns null when the engine is not running or the command fails,
 * so callers can fall back to the legacy HTTP core. The engine is started once
 * with the same data dir the core process used (`filesDir/core`).
 */
object BendApi {

    @Volatile
    private var started = false
    @Volatile
    private var available = false

    fun start(context: android.content.Context) {
        if (started) return
        started = true
        available = runCatching {
            val data = File(context.filesDir, "core").apply { mkdirs() }.absolutePath
            BPlayEngine.start(data, context.cacheDir.absolutePath) == 0
        }.getOrDefault(false)
    }

    fun isAvailable(): Boolean = available

    private fun call(cmd: String): String? {
        if (!available) return null
        return runCatching { BPlayEngine.call(cmd, 8000) }.getOrNull()
    }

    private fun obj(cmd: String): JSONObject? {
        val text = call(cmd) ?: return null
        val o = runCatching { JSONObject(text) }.getOrNull() ?: return null
        return if (o.optBoolean("ok", false)) o else null
    }

    suspend fun browse(uri: String): BrowseResponse? = withContext(Dispatchers.IO) {
        val o = obj("browse\t$uri") ?: return@withContext null
        val arr = o.optJSONArray("entries") ?: JSONArray()
        val entries = (0 until arr.length()).mapNotNull { i ->
            val j = arr.optJSONObject(i) ?: return@mapNotNull null
            Entry(
                name = j.optString("name"),
                uri = j.optString("uri"),
                dir = j.optBoolean("dir", false),
                size = j.optString("size", "0").toLongOrNull() ?: 0L,
                kind = j.optString("kind", "other"),
                mtime = j.optLong("mtime", 0L),
            )
        }
        BrowseResponse(o.optString("uri", uri), entries)
    }

    suspend fun shares(): List<Share>? = withContext(Dispatchers.IO) {
        val o = obj("shares.list") ?: return@withContext null
        val arr = o.optJSONArray("shares") ?: JSONArray()
        (0 until arr.length()).mapNotNull { i ->
            val j = arr.optJSONObject(i) ?: return@mapNotNull null
            Share(
                id = j.optString("id"),
                name = j.optString("name"),
                scheme = j.optString("scheme", "smb"),
                host = j.optString("host"),
                hostName = j.optString("hostName"),
                share = j.optString("share"),
                path = j.optString("path"),
                user = j.optString("user").takeIf { it.isNotEmpty() },
                domain = j.optString("domain").takeIf { it.isNotEmpty() },
                hasPass = j.optBoolean("hasPass", false),
            )
        }
    }

    suspend fun addShare(draft: ShareDraft, id: String = ""): String? = withContext(Dispatchers.IO) {
        val host = if (draft.port.isBlank()) draft.host else "${draft.host}:${draft.port}"
        val fields = listOf(
            id, draft.name, draft.scheme, host, draft.share, draft.path,
            draft.user, draft.pass, draft.domain, "",
        )
        val o = obj("shares.add\t" + fields.joinToString("\t")) ?: return@withContext null
        o.optString("id").takeIf { it.isNotEmpty() }
    }

    suspend fun deleteShare(id: String): Boolean = withContext(Dispatchers.IO) {
        obj("shares.delete\t$id") != null
    }

    suspend fun history(limit: Int = 50): List<HistoryItem>? = withContext(Dispatchers.IO) {
        val o = obj("history.list") ?: return@withContext null
        val arr = o.optJSONArray("items") ?: JSONArray()
        (0 until arr.length()).take(limit).mapNotNull { i ->
            val j = arr.optJSONObject(i) ?: return@mapNotNull null
            HistoryItem(
                uri = j.optString("uri"),
                title = j.optString("title"),
                pos = j.optString("pos").toDoubleOrNull() ?: 0.0,
                dur = j.optString("dur").toDoubleOrNull() ?: 0.0,
                at = j.optString("at").toLongOrNull() ?: 0L,
            )
        }
    }

    suspend fun putHistory(uri: String, title: String, pos: Double, dur: Double): Boolean =
        withContext(Dispatchers.IO) {
            obj("history.put\t$uri\t$title\t$pos\t$dur") != null
        }

    suspend fun deleteHistory(uri: String, title: String): Boolean = withContext(Dispatchers.IO) {
        obj("history.delete\t$uri\t$title") != null
    }

    suspend fun clearHistory(): Boolean = withContext(Dispatchers.IO) {
        obj("history.clear") != null
    }

    suspend fun playlist(): List<PlaylistEntry>? = withContext(Dispatchers.IO) {
        val o = obj("playlist.list") ?: return@withContext null
        val arr = o.optJSONArray("items") ?: JSONArray()
        (0 until arr.length()).mapNotNull { i ->
            val j = arr.optJSONObject(i) ?: return@mapNotNull null
            PlaylistEntry(
                uri = j.optString("uri"),
                title = j.optString("title"),
                duration = j.optString("duration").toDoubleOrNull() ?: 0.0,
            )
        }
    }

    suspend fun playlistAdd(item: MediaItem): Boolean = withContext(Dispatchers.IO) {
        obj("playlist.add\t${item.uri}\t${item.title}\t0") != null
    }

    suspend fun playlistClear(): Boolean = withContext(Dispatchers.IO) {
        obj("playlist.clear") != null
    }
}
