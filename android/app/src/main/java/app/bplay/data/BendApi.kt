package app.bplay.data

import android.content.Context
import android.util.Log
import app.bplay.BuildConfig
import app.bplay.engine.BPlayEngine
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.net.Inet4Address
import java.net.InetAddress

class CoreException(message: String) : IOException(message)

/** Result of a lightweight preflight/diagnostic probe used to explain a failed load. */
data class StreamProbe(val code: Int, val message: String) {
    val ok: Boolean get() = code in 200..299

    val isAuth: Boolean get() = code == 401 || code == 403 ||
        message.contains("auth", true) || message.contains("access denied", true) ||
        message.contains("credentials", true) || message.contains("log in", true) ||
        message.contains("session setup", true) ||
        message.contains("smb1 server closed", true)

    val isTimeout: Boolean get() = code == 408 || code == 504 ||
        message.contains("timeout", true) || message.contains("timed out", true) ||
        message.contains("no route", true) || message.contains("unreachable", true)
}

/**
 * In-process Bend engine facade (`BPlayEngine.call`).
 *
 * Replaces the legacy `CoreProcess` + loopback HTTP `CoreApi`. Every storage,
 * browse, subtitle, share-test, discovery, and credential-resolution call runs
 * directly on the in-process Bend engine thread with zero child process and
 * zero loopback sockets.
 */
data class CruiseStep(val pace: Int, val integral: Int)

object BendApi {

    /** Top of the engine's 15-bit pace field (unthrottled). */
    const val CRUISE_FULL = 32767

    @Volatile
    private var started = false

    @Volatile
    private var available = false

    /** Commands currently in flight; hot-path helpers skip the engine when busy. */
    private val busy = java.util.concurrent.atomic.AtomicInteger(0)

    /** Small LRU of engine-computed display names (Compose calls this often). */
    private val displayCache = object : LinkedHashMap<String, String>(256, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, String>): Boolean =
            size > 256
    }

    private val displayCalls = java.util.concurrent.atomic.AtomicInteger(0)
    private val displayNanos = java.util.concurrent.atomic.AtomicLong(0)

    /** Cache of engine-computed thumbnail file names. */
    private val thumbCache = object : LinkedHashMap<String, Pair<String, String>>(256, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, Pair<String, String>>): Boolean =
            size > 256
    }

    private val logs = ArrayDeque<String>()
    private val logLock = Any()

    val logText: String
        get() = synchronized(logLock) { logs.joinToString("\n") }

    private fun log(line: String) {
        synchronized(logLock) {
            logs.addLast(line)
            while (logs.size > 200) logs.removeFirst()
        }
    }

    fun start(
        context: Context,
        allowNtlmv1: Boolean = false,
    ): Boolean {
        if (started && available) return true
        started = true
        val ok = runCatching {
            val data = File(context.filesDir, "core").apply { mkdirs() }.absolutePath
            BPlayEngine.setEnv("BPLAY_ALLOW_NTLMV1", if (allowNtlmv1) "1" else "0")
            val rc = BPlayEngine.start(data, context.cacheDir.absolutePath)
            log("engine: start rc=$rc data=$data")
            rc == 0
        }.onFailure {
            log("engine: start failed: ${it.message}")
        }.getOrDefault(false)
        available = ok
        return ok
    }

    fun shutdown() {
        if (!available) return
        runCatching { BPlayEngine.shutdown() }
        available = false
        started = false
        log("engine: stopped")
    }

    fun isAvailable(): Boolean = available

    fun isReady(): Boolean = available

    private fun clean(s: String): String = s.replace('\t', ' ').replace('\n', ' ').replace('\r', ' ')

    private fun request(cmd: String, timeoutMs: Int = 20_000): JSONObject {
        if (!available) throw CoreException("engine offline")
        busy.incrementAndGet()
        val startedNs = System.nanoTime()
        try {
            val raw = runCatching { BPlayEngine.call(cmd, timeoutMs) }.getOrNull()
                ?: throw CoreException("engine call timed out")
            if (BuildConfig.DEBUG) {
                val ms = (System.nanoTime() - startedNs) / 1_000_000L
                if (ms >= 200) {
                    Log.d("BPlayPerf", "engine ${cmd.substringBefore('\t').take(32)} ${ms}ms")
                }
            }
            val obj = try {
                JSONObject(raw)
            } catch (_: Exception) {
                throw CoreException("invalid response from engine")
            }
            if (!obj.optBoolean("ok", false)) {
                throw CoreException(obj.optString("error").ifBlank { "engine error" })
            }
            return obj
        } finally {
            busy.decrementAndGet()
        }
    }

    private suspend fun resolveHost(rawHost: String): Pair<String, String> = withContext(Dispatchers.IO) {
        val raw = rawHost.trim()
        val isIp = looksLikeIpv4(raw)
        val resolved = if (isIp || raw.isEmpty()) raw else try {
            val addrs = InetAddress.getAllByName(raw)
            (addrs.firstOrNull { it is Inet4Address } ?: addrs.firstOrNull())?.hostAddress ?: raw
        } catch (_: Exception) {
            raw
        }
        resolved to raw
    }

    suspend fun ping(): CoreInfo? = withContext(Dispatchers.IO) {
        runCatching {
            val o = request("ping", 4_000)
            CoreInfo(
                name = o.optString("name", "bplay-engine"),
                version = o.optString("version", "0.3.0"),
                proto = o.optInt("proto", 2),
            )
        }.getOrNull()
    }

    suspend fun browse(uri: String): BrowseResponse = withContext(Dispatchers.IO) {
        val startedNs = System.nanoTime()
        val o = request("browse\t${clean(uri)}", 25_000)
        val arr = o.optJSONArray("entries") ?: JSONArray()
        val entries = (0 until arr.length()).mapNotNull { i ->
            val j = arr.optJSONObject(i) ?: return@mapNotNull null
            Entry(
                name = j.optString("name"),
                uri = j.optString("uri"),
                dir = j.optBoolean("dir", false),
                size = j.optString("size", "0").toLongOrNull() ?: j.optLong("size", 0L),
                kind = j.optString("kind", "other"),
                mtime = j.optLong("mtime", 0L),
            )
        }
        if (BuildConfig.DEBUG) {
            Log.d("BPlayPerf", "browse entries=${entries.size} ms=${(System.nanoTime() - startedNs) / 1_000_000L} $uri")
        }
        BrowseResponse(o.optString("uri", uri), entries)
    }

    /**
     * Browse multiple folders belonging to the SAME network share over ONE
     * engine connection (`browse.batch` in `core/engine_browse.bend`).
     */
    suspend fun browseBatch(uris: List<String>): Map<String, List<Entry>> = withContext(Dispatchers.IO) {
        val cleanUris = uris.map { it.trim() }.filter { it.isNotEmpty() }.distinct()
        if (cleanUris.isEmpty()) return@withContext emptyMap()
        if (cleanUris.size == 1) {
            val single = browse(cleanUris[0])
            return@withContext mapOf(cleanUris[0] to single.entries)
        }
        val startedNs = System.nanoTime()
        val args = cleanUris.joinToString("\t", transform = ::clean)
        val o = request("browse.batch\t$args", 35_000)
        val results = o.optJSONArray("results") ?: JSONArray()
        val out = LinkedHashMap<String, List<Entry>>(results.length())
        for (i in 0 until results.length()) {
            val r = results.optJSONObject(i) ?: continue
            if (!r.optBoolean("ok", false)) continue
            val rUri = r.optString("uri")
            val arr = r.optJSONArray("entries") ?: JSONArray()
            val list = (0 until arr.length()).mapNotNull { j ->
                val e = arr.optJSONObject(j) ?: return@mapNotNull null
                Entry(
                    name = e.optString("name"),
                    uri = e.optString("uri"),
                    dir = e.optBoolean("dir", false),
                    size = e.optString("size", "0").toLongOrNull() ?: e.optLong("size", 0L),
                    kind = e.optString("kind", "other"),
                    mtime = e.optLong("mtime", 0L),
                )
            }
            if (rUri.isNotBlank()) out[rUri] = list
        }
        if (BuildConfig.DEBUG) {
            Log.d(
                "BPlayPerf",
                "browse.batch folders=${cleanUris.size} ok=${out.size} ms=${(System.nanoTime() - startedNs) / 1_000_000L}",
            )
        }
        out
    }

    /**
     * Browse a list of library folders grouped by network share so all folders
     * within a single share reuse ONE network connection.
     */
    suspend fun browseGrouped(groups: List<LibraryConnectionGroup>): Map<String, List<Entry>> =
        withContext(Dispatchers.IO) {
            val merged = LinkedHashMap<String, List<Entry>>()
            for (g in groups) {
                if (g.isLocal || g.folders.isEmpty()) continue
                runCatching { browseBatch(g.folders.map { it.uri }) }
                    .getOrNull()
                    ?.let { merged.putAll(it) }
            }
            merged
        }

    /**
     * Sort and filter a browse listing through pure Bend (`core/browse.bend`).
     *
     * The engine returns the ordered names; the caller's entries are then
     * permuted. Falls back to the same policy in Kotlin when the engine is
     * offline or busy.
     */
    suspend fun orderBrowse(entries: List<Entry>, mode: String, query: String): List<Entry> =
        withContext(Dispatchers.IO) {
            if (entries.isEmpty()) return@withContext entries
            if (!available || busy.get() > 0) return@withContext orderBrowseLocal(entries, mode, query)
            runCatching {
                val fields = ArrayList<String>(2 + entries.size * 5)
                fields += clean(mode)
                fields += clean(query)
                entries.forEach {
                    fields += clean(it.name)
                    fields += clean(it.kind)
                    fields += it.size.coerceAtLeast(0L).toString()
                    fields += it.mtime.coerceAtLeast(0L).toString()
                    fields += if (it.dir) "1" else "0"
                }
                val o = request("browse.order\t" + fields.joinToString("\t"), 8_000)
                val names = o.optString("names").split('\t').filter { it.isNotEmpty() }
                if (names.isEmpty()) return@runCatching orderBrowseLocal(entries, mode, query)
                val byName = entries.groupBy { it.name }
                names.flatMap { byName[it].orEmpty() }
            }.getOrElse { orderBrowseLocal(entries, mode, query) }
        }

    /** Local mirror of `core/browse.bend` for the engine-offline path. */
    fun orderBrowseLocal(entries: List<Entry>, mode: String, query: String): List<Entry> {
        val q = query.trim().lowercase(java.util.Locale.US)
        val list = if (q.isEmpty()) entries
        else entries.filter { it.name.lowercase(java.util.Locale.US).contains(q) }
        return when (mode) {
            "size" -> list.sortedWith(
                compareBy<Entry>({ !it.dir }, { if (it.dir) 0L else -it.size }, { it.name.lowercase(java.util.Locale.US) }),
            )
            "date" -> list.sortedWith(
                compareBy<Entry>({ !it.dir }, { -(if (it.dir) 0L else it.mtime) }, { it.name.lowercase(java.util.Locale.US) }),
            )
            else -> list.sortedWith(
                compareBy<Entry>({ !it.dir }, { it.name.lowercase(java.util.Locale.US) }),
            )
        }
    }

    suspend fun subtitles(uri: String): List<SubtitleRef> = withContext(Dispatchers.IO) {
        val o = request("subtitles\t${clean(uri)}", 20_000)
        val arr = o.optJSONArray("subs") ?: JSONArray()
        (0 until arr.length()).mapNotNull { i ->
            val j = arr.optJSONObject(i) ?: return@mapNotNull null
            SubtitleRef(j.optString("name"), j.optString("uri"))
        }
    }

    suspend fun smbInfo(uri: String): SmbInfo = withContext(Dispatchers.IO) {
        val o = request("smbinfo\t${clean(uri)}", 8_000)
        SmbInfo(
            scheme = o.optString("scheme", "smb"),
            host = o.optString("host"),
            share = o.optString("share"),
            path = o.optString("path"),
            user = o.str("user").orEmpty(),
            pass = o.str("pass").orEmpty(),
            domain = o.str("domain").orEmpty(),
        )
    }

    suspend fun shares(): List<Share> = withContext(Dispatchers.IO) {
        val o = request("shares.list", 8_000)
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
                user = j.str("user"),
                domain = j.str("domain"),
                hasPass = j.optBoolean("hasPass", false),
            )
        }
    }

    suspend fun addShare(draft: ShareDraft, id: String? = null): String = withContext(Dispatchers.IO) {
        val (resolved, hostName) = resolveHost(draft.host)
        val host = if (draft.port.isBlank()) resolved else "$resolved:${draft.port.trim()}"
        val fields = listOf(
            id.orEmpty(), draft.name, draft.scheme, host, draft.share, draft.path,
            draft.user, draft.pass, draft.domain, hostName,
        ).map(::clean)
        val o = request("shares.add\t" + fields.joinToString("\t"), 8_000)
        o.optString("id")
    }

    suspend fun deleteShare(id: String) = withContext(Dispatchers.IO) {
        request("shares.delete\t${clean(id)}", 8_000)
        Unit
    }

    suspend fun testShare(draft: ShareDraft): TestResult = withContext(Dispatchers.IO) {
        try {
            val (resolved, _) = resolveHost(draft.host)
            val host = if (draft.port.isBlank()) resolved else "$resolved:${draft.port.trim()}"
            val fields = listOf(
                draft.scheme, host, draft.share, draft.path,
                draft.user, draft.pass, draft.domain,
            ).map(::clean)
            val o = request("shares.test\t" + fields.joinToString("\t"), 20_000)
            TestResult(true, o.optString("detail", "connected"))
        } catch (e: Exception) {
            TestResult(false, e.message ?: "failed")
        }
    }

    suspend fun discoverHosts(): List<DiscoverHost> = withContext(Dispatchers.IO) {
        val o = request("discover", 15_000)
        val arr = o.optJSONArray("hosts") ?: JSONArray()
        val hosts = (0 until arr.length()).mapNotNull { i ->
            val j = arr.optJSONObject(i) ?: return@mapNotNull null
            val addr = j.optString("ip").ifBlank { j.optString("addr") }
            if (addr.isBlank()) return@mapNotNull null
            DiscoverHost(
                name = j.optString("name", addr),
                addr = addr,
                kind = j.optString("kind", "smb"),
            )
        }
        hosts.distinctBy { it.addr }
    }

    suspend fun readText(uri: String): String? = withContext(Dispatchers.IO) {
        runCatching {
            request("read.text\t${clean(uri)}", 10_000).optString("text")
        }.getOrNull()
    }

    suspend fun probeStream(uri: String): StreamProbe = withContext(Dispatchers.IO) {
        try {
            val o = request("probe\t${clean(uri)}", 12_000)
            StreamProbe(200, o.optString("detail", "reachable"))
        } catch (e: CoreException) {
            val msg = e.message.orEmpty()
            val code = when {
                msg.contains("auth", true) || msg.contains("denied", true) ||
                    msg.contains("credentials", true) || msg.contains("session setup", true) -> 401
                msg.contains("timeout", true) || msg.contains("timed out", true) -> 504
                msg.contains("unknown share", true) -> 404
                else -> 502
            }
            StreamProbe(code, msg.ifBlank { "Connection failed" })
        } catch (e: Exception) {
            StreamProbe(0, e.message ?: "Connection failed")
        }
    }

    suspend fun history(limit: Int = 50): List<HistoryItem> = withContext(Dispatchers.IO) {
        val o = request("history.list", 8_000)
        val arr = o.optJSONArray("items") ?: JSONArray()
        (0 until arr.length()).take(limit).mapNotNull { i ->
            val j = arr.optJSONObject(i) ?: return@mapNotNull null
            HistoryItem(
                uri = j.optString("uri"),
                title = j.optString("title"),
                pos = j.optString("pos").toDoubleOrNull() ?: j.optDouble("pos", 0.0),
                dur = j.optString("dur").toDoubleOrNull() ?: j.optDouble("dur", 0.0),
                at = j.optString("at").toLongOrNull() ?: j.optLong("at", 0L),
            )
        }
    }

    suspend fun putHistory(uri: String, title: String, pos: Double, dur: Double) =
        withContext(Dispatchers.IO) {
            val p = String.format(java.util.Locale.US, "%.2f", pos)
            val d = String.format(java.util.Locale.US, "%.2f", dur)
            request("history.put\t${clean(uri)}\t${clean(title)}\t$p\t$d", 8_000)
            Unit
        }

    suspend fun deleteHistory(uri: String, title: String) = withContext(Dispatchers.IO) {
        request("history.delete\t${clean(uri)}\t${clean(title)}", 8_000)
        Unit
    }

    suspend fun clearHistory() = withContext(Dispatchers.IO) {
        request("history.clear", 8_000)
        Unit
    }

    suspend fun playlist(): List<PlaylistEntry> = withContext(Dispatchers.IO) {
        val o = request("playlist.list", 8_000)
        val arr = o.optJSONArray("items") ?: JSONArray()
        (0 until arr.length()).mapNotNull { i ->
            val j = arr.optJSONObject(i) ?: return@mapNotNull null
            PlaylistEntry(
                uri = j.optString("uri"),
                title = j.optString("title"),
                duration = j.optString("duration").toDoubleOrNull() ?: j.optDouble("duration", 0.0),
            )
        }
    }

    suspend fun playlistAdd(item: MediaItem) = withContext(Dispatchers.IO) {
        request("playlist.add\t${clean(item.uri)}\t${clean(item.title)}\t0", 8_000)
        Unit
    }

    suspend fun playlistClear() = withContext(Dispatchers.IO) {
        request("playlist.clear", 8_000)
        Unit
    }

    suspend fun config(): Map<String, String> = withContext(Dispatchers.IO) {
        val o = request("config.get", 8_000)
        val c = o.optJSONObject("config") ?: return@withContext emptyMap()
        val out = mutableMapOf<String, String>()
        for (key in c.keys()) out[key] = c.optString(key)
        out
    }

    suspend fun setConfig(key: String, value: String) = withContext(Dispatchers.IO) {
        request("config.set\t${clean(key)}\t${clean(value)}", 8_000)
        Unit
    }

    private fun pctEncode(raw: String): String {
        val bytes = raw.toByteArray(Charsets.UTF_8)
        val sb = StringBuilder(bytes.size * 2)
        for (b in bytes) {
            val c = b.toInt() and 0xFF
            val safe = (c in 'a'.code..'z'.code) || (c in 'A'.code..'Z'.code) ||
                (c in '0'.code..'9'.code) || c == '-'.code || c == '_'.code || c == '.'.code || c == '~'.code
            if (safe) sb.append(c.toChar())
            else sb.append(String.format(java.util.Locale.US, "%%%02X", c))
        }
        return sb.toString()
    }

    /**
     * Display name for a URI or file name through pure Bend (`core/display.bend`).
     *
     * Returns null when the engine is offline or busy with a long command; the
     * caller then uses its local fallback. Results are cached because Compose
     * asks for the same names on every recomposition.
     */
    fun displayName(raw: String): String? {
        if (!available || raw.isEmpty()) return null
        synchronized(displayCache) { displayCache[raw]?.let { return it } }
        if (busy.get() > 0) return null
        val startedNs = System.nanoTime()
        return runCatching {
            val o = request("display.name\t${pctEncode(raw)}", 3_000)
            val name = o.optString("name", raw)
            if (name.isBlank()) null else {
                synchronized(displayCache) { displayCache[raw] = name }
                if (BuildConfig.DEBUG) {
                    val calls = displayCalls.incrementAndGet()
                    val total = displayNanos.addAndGet(System.nanoTime() - startedNs)
                    if (calls % 64 == 0) {
                        Log.d("BPlayPerf", "displayName calls=$calls avgMs=${total / calls / 1_000_000.0}")
                    }
                }
                name
            }
        }.getOrNull()
    }

    /**
     * Thumbnail file names (primary + re-share alias) through pure Bend
     * (`core/thumbs.bend`). Returns null when the engine is offline or busy.
     */
    fun thumbNames(uri: String, title: String): Pair<String, String>? {
        val key = "$uri|$title"
        synchronized(thumbCache) { thumbCache[key]?.let { return it } }
        if (!available || busy.get() > 0) return null
        return runCatching {
            val o = request("thumb.names\t${clean(uri)}\t${clean(title)}", 3_000)
            val primary = o.optString("primary")
            if (primary.isBlank()) null else {
                val names = primary to o.optString("alias")
                synchronized(thumbCache) { thumbCache[key] = names }
                names
            }
        }.getOrNull()
    }

    /** One point in the bounded network telemetry ring (`core/telemetry.bend`). */
    data class NetPoint(
        val bandwidthKbps: Int,
        val latencyMs: Int,
        val cacheSeconds: Int,
        val bufferingPct: Int,
    )

    private fun netPoints(o: JSONObject): List<NetPoint> {
        val arr = o.optJSONArray("samples") ?: JSONArray()
        return (0 until arr.length()).mapNotNull { i ->
            val j = arr.optJSONObject(i) ?: return@mapNotNull null
            NetPoint(
                j.optInt("bw", 0),
                j.optInt("lat", 0),
                j.optInt("cache", 0),
                j.optInt("buff", 0),
            )
        }
    }

    /** Append one sample; the engine clamps values and keeps the last 60. */
    suspend fun telemetryPush(
        bandwidthKbps: Int,
        latencyMs: Int,
        cacheSeconds: Int,
        bufferingPct: Int,
    ): List<NetPoint>? = withContext(Dispatchers.IO) {
        if (!available || busy.get() > 0) return@withContext null
        runCatching {
            netPoints(
                request(
                    "telemetry.push\t$bandwidthKbps\t$latencyMs\t$cacheSeconds\t$bufferingPct",
                    4_000,
                ),
            )
        }.getOrNull()
    }

    suspend fun telemetryRead(): List<NetPoint>? = withContext(Dispatchers.IO) {
        if (!available) return@withContext null
        runCatching { netPoints(request("telemetry.read", 4_000)) }.getOrNull()
    }

    suspend fun telemetryClear() = withContext(Dispatchers.IO) {
        if (!available) return@withContext
        runCatching { request("telemetry.clear", 2_000) }
        Unit
    }

    /** Synthetic visualizer level (0..255) through pure Bend (`core/viz.bend`). */
    suspend fun vizPulse(tick: Int): Int? = withContext(Dispatchers.IO) {
        if (!available || busy.get() > 0) return@withContext null
        runCatching {
            request("viz.pulse\t${tick.coerceAtLeast(0)}", 2_000).optInt("level", -1)
        }.getOrNull()?.takeIf { it in 0..255 }
    }

    /** Parse .lrc lyrics through pure Bend (`core/lrc.bend`). */
    suspend fun parseLrc(text: String): List<LyricLine> = withContext(Dispatchers.IO) {
        if (text.isBlank() || !available) return@withContext emptyList()
        runCatching {
            val o = request("lrc.parse\t${pctEncode(text)}", 8_000)
            val arr = o.optJSONArray("lines") ?: JSONArray()
            (0 until arr.length()).mapNotNull { i ->
                val j = arr.optJSONObject(i) ?: return@mapNotNull null
                LyricLine(j.optLong("ms", 0L) / 1000.0, j.optString("text"))
            }
        }.getOrDefault(emptyList())
    }

    /** Buffer cruise PI step through pure Bend (`core/cruise.bend`). */
    suspend fun cruiseStep(bufferMs: Int, targetMs: Int, consumeKbps: Int, integral: Int): CruiseStep =
        withContext(Dispatchers.IO) {
            runCatching {
                val o = request(
                    "cruise.step\t${bufferMs.coerceAtLeast(0)}\t${targetMs.coerceAtLeast(500)}\t${consumeKbps.coerceAtLeast(0)}\t${integral.coerceAtLeast(0)}",
                    4_000,
                )
                CruiseStep(
                    pace = o.optInt("pace", CRUISE_FULL),
                    integral = o.optInt("integral", 0),
                )
            }.getOrDefault(CruiseStep(CRUISE_FULL, 0))
        }

    /** SSRF / URL safety policy check through pure Bend (`core/metadata.bend`). */
    fun checkUrlSync(url: String, resolvedIp: String, allowLan: Boolean, allowLoopback: Boolean): Pair<Boolean, String> {
        if (!available) return false to "engine offline"
        return runCatching {
            val o = request(
                "url.check\t${clean(url)}\t${clean(resolvedIp)}\t${if (allowLan) "1" else "0"}\t${if (allowLoopback) "1" else "0"}",
                4_000,
            )
            o.optBoolean("allowed", false) to o.optString("reason", "URL not allowed")
        }.getOrElse { false to (it.message ?: "URL check failed") }
    }

    /** Rank & pick best matching external subtitle through pure Bend (`core/subs.bend`). */
    suspend fun pickSubtitle(lang: String, names: List<String>): String? = withContext(Dispatchers.IO) {
        if (lang.isBlank() || names.isEmpty() || !available) return@withContext null
        runCatching {
            val args = (listOf(lang) + names).joinToString("\t", transform = ::clean)
            val o = request("subs.pick\t$args", 4_000)
            o.optString("name").takeIf { it.isNotBlank() }
        }.getOrNull()
    }

    /** End-of-file queue policy through pure Bend (`core/queue.bend`). */
    suspend fun queueEndAction(mode: String, atLast: Boolean): String = withContext(Dispatchers.IO) {
        runCatching {
            val o = request("queue.end\t${clean(mode)}\t${if (atLast) "1" else "0"}", 4_000)
            o.optString("action", "stop")
        }.getOrDefault("stop")
    }

    /** Unified Bend WAL backup export (`core/backup.bend`, passwords redacted). */
    suspend fun backupExport(): String = withContext(Dispatchers.IO) {
        val o = request("backup.export", 12_000)
        o.optJSONArray("records")?.toString() ?: "[]"
    }

    /** Unified Bend WAL backup import (`core/backup.bend`). */
    suspend fun backupImport(recordsJson: String) = withContext(Dispatchers.IO) {
        request("backup.import\t${pctEncode(recordsJson)}", 12_000)
        Unit
    }
}

private fun JSONObject.str(key: String): String? =
    if (isNull(key)) null else optString(key).takeIf { it.isNotEmpty() }
