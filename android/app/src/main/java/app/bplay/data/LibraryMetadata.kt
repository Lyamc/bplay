package app.bplay.data

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder

/**
 * Looks up library metadata from a user-configured internal provider, or from
 * a public internet source when explicitly allowed. Nothing is fetched unless
 * the user enables metadata in settings. Results and artwork are cached in
 * memory for the lifetime of the app process.
 */
class LibraryMetadata {
    private val metaCache = mutableMapOf<String, MediaMetadata?>()
    private val artCache = mutableMapOf<String, ImageBitmap?>()

    private val _enabled = MutableStateFlow(false)
    val enabled: StateFlow<Boolean> = _enabled

    fun configure(internet: Boolean, server: String, apiKey: String) {
        val trimmed = server.trim().trimEnd('/')
        // Validate the user-configured provider now so a bad URL cannot be
        // used later as an SSRF pivot. Loopback is allowed for an on-device
        // provider; other addresses must be http(s).
        val safeServer = if (trimmed.isEmpty()) "" else {
            when (val check = NetworkSafety.openSafe(trimmed, allowLoopback = true, allowLan = true)) {
                is NetworkSafety.Check.Ok -> {
                    check.connection.disconnect()
                    trimmed
                }
                is NetworkSafety.Check.Rejected -> ""
            }
        }
        val on = internet || safeServer.isNotEmpty()
        _enabled.value = on
        this.internet = internet
        this.server = safeServer
        this.apiKey = apiKey.trim()
    }

    @Volatile
    private var internet: Boolean = false
    @Volatile
    private var server: String = ""
    @Volatile
    private var apiKey: String = ""

    /** Look up metadata for a title. Cheap no-op when metadata is disabled. */
    suspend fun lookup(title: String, kind: String): MediaMetadata? = withContext(Dispatchers.IO) {
        if (!internet && server.isEmpty()) return@withContext null
        val key = "$kind|$title"
        metaCache[key]?.let { return@withContext it }
        val result = when {
            server.isNotEmpty() -> queryServer(title, kind)
            internet -> queryInternet(title, kind)
            else -> null
        }
        metaCache[key] = result
        result
    }

    /** Fetch (and cache) poster artwork for a metadata record. */
    suspend fun artwork(url: String): ImageBitmap? = withContext(Dispatchers.IO) {
        if (url.isBlank()) return@withContext null
        artCache[url]?.let { return@withContext it }
        if (!NetworkSafety.isSafeRemoteArtwork(url)) return@withContext null
        val bitmap = runCatching {
            when (val check = NetworkSafety.openSafe(url, allowLoopback = false, allowLan = false)) {
                is NetworkSafety.Check.Ok -> {
                    val conn = check.connection
                    conn.setRequestProperty("User-Agent", "bplay/0.1")
                    // Decode with bounds checking: first read dimensions, then
                    // sample down so a hostile image cannot exhaust memory.
                    val bytes = ByteArray(8 * 1024 * 1024)
                    val out = java.io.ByteArrayOutputStream()
                    conn.inputStream.use { input ->
                        val buf = ByteArray(8192)
                        var total = 0
                        while (true) {
                            val n = input.read(buf)
                            if (n < 0) break
                            total += n
                            if (total > bytes.size) throw java.io.IOException("artwork too large")
                            out.write(buf, 0, n)
                        }
                    }
                    val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                    BitmapFactory.decodeByteArray(out.toByteArray(), 0, out.size(), opts)
                    val maxDim = 1024
                    val scale = maxOf(1, (maxOf(opts.outWidth, opts.outHeight) + maxDim - 1) / maxDim)
                    BitmapFactory.decodeByteArray(
                        out.toByteArray(), 0, out.size(),
                        BitmapFactory.Options().apply { inSampleSize = scale },
                    )
                }
                is NetworkSafety.Check.Rejected -> null
            }
        }.getOrNull()
        artCache[url] = bitmap?.asImageBitmap()
        bitmap?.asImageBitmap()
    }

    private fun queryServer(title: String, kind: String): MediaMetadata? {
        val base = server.ifEmpty { return null }
        val q = URLEncoder.encode(title, "UTF-8")
        val url = "$base/api/search?q=$q&kind=${URLEncoder.encode(kind, "UTF-8")}"
        val headers = if (apiKey.isNotEmpty()) mapOf("X-Api-Key" to apiKey) else emptyMap()
        val text = get(url, headers) ?: return null
        return runCatching {
            val root = JSONObject(text)
            val arr = when {
                root.has("results") -> root.getJSONArray("results")
                root.has("items") -> root.getJSONArray("items")
                root.has("data") -> root.getJSONArray("data")
                else -> JSONArray().put(root)
            }
            if (arr.length() == 0) null else parse(arr.getJSONObject(0))
        }.getOrNull()
    }

    private fun queryInternet(title: String, kind: String): MediaMetadata? {
        val media = if (kind == "audio") "music" else "movie"
        val q = URLEncoder.encode(title, "UTF-8")
        val text = get("https://itunes.apple.com/search?term=$q&media=$media&limit=3") ?: return null
        return runCatching {
            val arr = JSONObject(text).getJSONArray("results")
            if (arr.length() == 0) null else parse(arr.getJSONObject(0))
        }.getOrNull()
    }

    private fun parse(o: JSONObject): MediaMetadata {
        val title = o.optString("title")
            .ifBlank { o.optString("trackName") }
            .ifBlank { o.optString("collectionName") }
            .ifBlank { o.optString("name") }
        val rawDate = o.optString("releaseDate").ifBlank { o.optString("year") }
        val year = rawDate.take(4).ifBlank { o.optString("firstReleaseDate").take(4) }
        val poster = o.optString("poster")
            .ifBlank { o.optString("posterUrl") }
            .ifBlank { o.optString("thumbnail") }
            .ifBlank { o.optString("artworkUrl100") }
            .ifBlank { o.optString("artworkUrl512") }
            .ifBlank { o.optString("artworkUrl600") }
        return MediaMetadata(
            title = title,
            year = year,
            overview = o.optString("overview").ifBlank { o.optString("description") },
            posterUrl = poster.replace("\\/", "/"),
            rating = runCatching {
                val r = o.optDouble("rating", Double.NaN)
                if (r.isNaN()) o.optString("voteAverage") else r.toString()
            }.getOrDefault(""),
        )
    }

    private fun get(url: String, headers: Map<String, String> = emptyMap()): String? = runCatching {
        when (val check = NetworkSafety.openSafe(
            url,
            allowLoopback = url.startsWith(server) && server.isNotEmpty(),
            allowLan = true,
        )) {
            is NetworkSafety.Check.Ok -> {
                val conn = check.connection
                conn.setRequestProperty("User-Agent", "bplay/0.1")
                headers.forEach { (k, v) -> conn.setRequestProperty(k, v) }
                NetworkSafety.readCapped(conn) ?: throw java.io.IOException("response too large")
            }
            is NetworkSafety.Check.Rejected -> null
        }
    }.getOrNull()
}
