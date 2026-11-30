package app.bplay.data

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.IOException
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.URL
import java.net.URLEncoder

class CoreException(message: String) : IOException(message)

/** Result of a lightweight preflight request used to explain a failed load. */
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
 * Tiny HTTP/JSON client for the local core. Uses HttpURLConnection so the app
 * needs no extra HTTP stack.
 */
class CoreApi(private val core: CoreProcess) {

    private fun baseUrl(): String {
        val p = core.port
        if (p <= 0) throw CoreException("core offline — network shares unavailable")
        return "http://127.0.0.1:$p"
    }

    fun streamUrl(uri: String): String = "${baseUrl()}/api/stream?uri=${enc(uri)}"

    fun rawUrl(uri: String): String = "${baseUrl()}/api/raw?uri=${enc(uri)}"

    /**
     * Resolve a media URI to the SMB connection parameters needed by the
     * native libsmb2 stream. Unlike [streamUrl], this is a one-shot metadata
     * call: the actual media bytes and all seeks bypass the HTTP proxy.
     */
    suspend fun smbInfo(uri: String): SmbInfo {
        val o = request("/api/smbinfo?uri=${enc(uri)}")
        return SmbInfo(
            scheme = o.optString("scheme", "smb"),
            host = o.optString("host"),
            share = o.optString("share"),
            path = o.optString("path"),
            user = o.str("user").orEmpty(),
            pass = o.str("pass").orEmpty(),
            domain = o.str("domain").orEmpty(),
        )
    }

    /** bpsmb:// URL consumed by the native mpv stream callback. */
    fun nativeSmbUrl(info: SmbInfo): String {
        val raw = listOf(info.host, info.share, info.path, info.user, info.pass, info.domain)
            .joinToString("\t")
        val b64 = android.util.Base64.encodeToString(
            raw.toByteArray(Charsets.UTF_8),
            android.util.Base64.URL_SAFE or android.util.Base64.NO_WRAP or
                android.util.Base64.NO_PADDING,
        )
        return "bpsmb://$b64"
    }

    /**
     * Stream URL reachable by another device on the LAN (e.g. a DLNA/UPnP
     * renderer). The core listens on 0.0.0.0; the app's own Wi-Fi address is
     * used instead of loopback. Returns null if no LAN address is available.
     */
    fun lanStreamUrl(uri: String): String? {
        val p = core.port
        if (p <= 0) return null
        val ip = core.localIpAddress() ?: return null
        return "http://$ip:$p/api/stream?uri=${enc(uri)}&token=${enc(core.token)}"
    }

    fun isOnline(): Boolean = core.isReady()

    private fun enc(value: String): String =
        URLEncoder.encode(value, "UTF-8").replace("+", "%20")

    private suspend fun request(
        path: String,
        method: String = "GET",
        fields: Map<String, String>? = null,
    ): JSONObject = withContext(Dispatchers.IO) {
        val conn = (URL(baseUrl() + path).openConnection() as HttpURLConnection)
        try {
            conn.requestMethod = method
            conn.connectTimeout = 4_000
            conn.readTimeout = 20_000
            conn.setRequestProperty("Accept", "application/json")
            conn.setRequestProperty("X-BPlay-Token", core.token)
            if (fields != null) {
                conn.doOutput = true
                conn.setRequestProperty("Content-Type", "application/x-www-form-urlencoded")
                val body = fields.entries.joinToString("&") { "${enc(it.key)}=${enc(it.value)}" }
                conn.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
            }
            val code = conn.responseCode
            val stream = if (code in 200..299) conn.inputStream else conn.errorStream
            val text = stream?.bufferedReader()?.use { it.readText() }.orEmpty()
            val obj = try {
                JSONObject(text)
            } catch (_: Exception) {
                throw CoreException("invalid response from core (HTTP $code)")
            }
            if (!obj.optBoolean("ok", false)) {
                throw CoreException(obj.optString("error").ifBlank { "core error (HTTP $code)" })
            }
            obj
        } catch (e: CoreException) {
            throw e
        } catch (e: Exception) {
            throw CoreException(e.message ?: "core request failed")
        } finally {
            conn.disconnect()
        }
    }

    suspend fun ping(): CoreInfo? {
        val o = request("/api/ping")
        return try {
            CoreInfo(
                name = o.optString("name", "bplay-core"),
                version = o.optString("version", "?"),
                proto = o.optInt("proto", 0),
            )
        } catch (_: Exception) {
            null
        }
    }

    suspend fun shares(): List<Share> {
        val o = request("/api/shares")
        return o.optJSONArray("shares").mapObjects { j ->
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

    /**
     * Bend's TCP.connect only accepts numeric IPv4 (it uses inet_pton), so a
     * hostname would answer EINVAL "Invalid argument". Resolve it here and hand
     * the core just the address. Keeps the user's typed name in `name`.
     */
    private suspend fun ShareDraft.fieldsForCore(): Map<String, String> =
        withContext(Dispatchers.IO) {
            val raw = host.trim()
            val isIp = looksLikeIpv4(raw)
            // The core's TCP.connect only accepts numeric IPv4, so a hostname
            // (or an IPv6 result) would answer EINVAL. Prefer an IPv4 address.
            val resolved = if (isIp) raw else try {
                val addrs = InetAddress.getAllByName(raw)
                (addrs.firstOrNull { it is java.net.Inet4Address } ?: addrs.firstOrNull())
                    ?.hostAddress ?: raw
            } catch (_: Exception) {
                raw
            }
            toFields() + mapOf("host" to resolved, "hostName" to raw)
        }

    suspend fun addShare(draft: ShareDraft, id: String? = null): String {
        val fields = draft.fieldsForCore() + if (id.isNullOrBlank()) emptyMap() else mapOf("id" to id)
        val o = request("/api/shares/add", "POST", fields)
        return o.optString("id")
    }

    suspend fun deleteShare(id: String) {
        request("/api/shares/delete", "POST", mapOf("id" to id))
    }

    suspend fun testShare(draft: ShareDraft): TestResult = try {
        val o = request("/api/shares/test", "POST", draft.fieldsForCore())
        TestResult(true, o.optString("detail", "connected"))
    } catch (e: Exception) {
        TestResult(false, e.message ?: "failed")
    }

    /** The Bend core can occasionally drop a request under load; retry once. */
    private suspend fun requestRetry(path: String, attempts: Int = 2): JSONObject {
        var last: CoreException? = null
        repeat(attempts) { i ->
            try {
                return request(path)
            } catch (e: CoreException) {
                last = e
                if (i < attempts - 1) delay(250)
            }
        }
        throw last!!
    }

    suspend fun browse(uri: String): BrowseResponse {
        val o = requestRetry("/api/browse?uri=${enc(uri)}")
        val entries = o.optJSONArray("entries").mapObjects { j ->
            Entry(
                name = j.optString("name"),
                uri = j.optString("uri"),
                dir = j.optBoolean("dir", false),
                size = j.optLong("size", 0L),
                kind = j.optString("kind", "other"),
                mtime = j.optLong("mtime", 0L),
            )
        }
        return BrowseResponse(o.optString("uri", uri), entries)
    }

    /**
     * Fetch one byte of a stream to find out why a load failed. The core
     * returns a JSON error body with HTTP 502 for SMB auth/network failures;
     * mpv itself only reports an opaque "loading failed".
     */
    suspend fun probeStream(uri: String): StreamProbe = withContext(Dispatchers.IO) {
        val conn = (URL(streamUrl(uri)).openConnection() as HttpURLConnection)
        try {
            conn.requestMethod = "GET"
            conn.setRequestProperty("Range", "bytes=0-0")
            conn.setRequestProperty("X-BPlay-Token", core.token)
            conn.connectTimeout = 3_000
            conn.readTimeout = 8_000
            val code = conn.responseCode
            // A successful status is all we need: never read the stream body.
            // The core closes each response, and HttpURLConnection enforces
            // Content-Length strictly, so reading even one byte can throw
            // EOFException and make a valid 206 look like a dead server.
            val msg = if (code in 200..299) {
                "HTTP $code"
            } else {
                val body = runCatching {
                    conn.errorStream?.use { it.readBytes().toString(Charsets.UTF_8) }
                }.getOrNull().orEmpty()
                runCatching {
                    JSONObject(body).optString("error", body)
                }.getOrDefault(body).trim().ifEmpty { "HTTP $code" }
            }
            StreamProbe(code, msg)
        } catch (e: java.net.SocketTimeoutException) {
            StreamProbe(0, "Connection timed out")
        } catch (e: Exception) {
            StreamProbe(0, e.message ?: "Connection failed")
        } finally {
            conn.disconnect()
        }
    }

    suspend fun subtitles(uri: String): List<SubtitleRef> {
        val o = requestRetry("/api/subtitles?uri=${enc(uri)}")
        return o.optJSONArray("subs").mapObjects { j ->
            SubtitleRef(j.optString("name"), j.optString("uri"))
        }
    }

    suspend fun discoverHosts(): List<DiscoverHost> {
        val o = request("/api/discover?what=hosts")
        val hosts = o.optJSONArray("hosts").mapObjects { j ->
            // The core emits "ip"; older builds used "addr". Accept both.
            val addr = j.optString("ip").ifBlank { j.optString("addr") }
            DiscoverHost(
                name = j.optString("name", addr),
                addr = addr,
                kind = j.optString("kind", "smb"),
            )
        }
        // A host can answer with both workstation and server names; show it once.
        return hosts.distinctBy { it.addr }
    }

    suspend fun playlist(): List<PlaylistEntry> {
        val o = request("/api/playlist")
        return o.optJSONArray("items").mapObjects { j ->
            PlaylistEntry(j.optString("uri"), j.optString("title"), j.optDouble("duration", 0.0))
        }
    }

    suspend fun playlistAdd(item: MediaItem) {
        request(
            "/api/playlist/add", "POST",
            mapOf("uri" to item.uri, "title" to item.title, "duration" to "0"),
        )
    }

    suspend fun playlistClear() {
        request("/api/playlist/clear", "POST", emptyMap())
    }

    suspend fun history(limit: Int = 50): List<HistoryItem> {
        val o = request("/api/history?limit=$limit")
        return o.optJSONArray("items").mapObjects { j ->
            HistoryItem(
                uri = j.optString("uri"),
                title = j.optString("title"),
                pos = j.optDouble("pos", 0.0),
                dur = j.optDouble("dur", 0.0),
                at = j.optLong("at", 0L),
            )
        }
    }

    suspend fun putHistory(uri: String, title: String, pos: Double, dur: Double) {
        request(
            "/api/history/put", "POST",
            mapOf(
                "uri" to uri,
                "title" to title,
                "pos" to String.format(java.util.Locale.US, "%.2f", pos),
                "dur" to String.format(java.util.Locale.US, "%.2f", dur),
            ),
        )
    }

    suspend fun deleteHistory(uri: String, title: String) {
        request("/api/history/delete", "POST", mapOf("uri" to uri, "title" to title))
    }

    suspend fun clearHistory() {
        request("/api/history/clear", "POST", emptyMap())
    }

    suspend fun config(): Map<String, String> {
        val o = request("/api/config")
        val c = o.optJSONObject("config") ?: return emptyMap()
        val out = mutableMapOf<String, String>()
        for (key in c.keys()) out[key] = c.optString(key)
        return out
    }

    suspend fun setConfig(key: String, value: String) {
        request("/api/config/set", "POST", mapOf("key" to key, "value" to value))
    }
}

private fun JSONObject.str(key: String): String? =
    if (isNull(key)) null else optString(key).takeIf { it.isNotEmpty() }

private fun <T> JSONArray?.mapObjects(block: (JSONObject) -> T): List<T> {
    if (this == null) return emptyList()
    val out = ArrayList<T>(length())
    for (i in 0 until length()) {
        val item = optJSONObject(i) ?: continue
        runCatching { block(item) }.getOrNull()?.let { out.add(it) }
    }
    return out
}
