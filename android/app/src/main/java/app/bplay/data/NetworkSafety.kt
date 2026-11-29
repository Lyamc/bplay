package app.bplay.data

import java.net.InetAddress
import java.net.URI
import java.net.URL
import java.net.HttpURLConnection

/**
 * Helpers to keep outbound HTTP requests from being used as an SSRF pivot.
 *
 * All app-originated fetches (user-configured metadata server, shader URL,
 * DLNA control points) go through [openSafe] with an explicit policy, and
 * URLs that arrive from a remote response (e.g. artwork links in metadata)
 * are restricted to public addresses via [isSafeRemoteArtwork].
 */
object NetworkSafety {

    /** Result of validating a URL before opening a connection. */
    sealed class Check {
        data class Ok(val connection: HttpURLConnection) : Check()
        data class Rejected(val reason: String) : Check()
    }

    private fun parse(url: String): Pair<URI, InetAddress>? {
        val uri = try {
            URI.create(url)
        } catch (_: Exception) {
            return null
        }
        val scheme = uri.scheme?.lowercase()
        if (scheme != "http" && scheme != "https") return null
        val host = uri.host ?: return null
        val addr = try {
            InetAddress.getByName(host)
        } catch (_: Exception) {
            return null
        }
        return uri to addr
    }

    /** True for loopback addresses (the local core). */
    fun isLoopback(addr: InetAddress): Boolean =
        addr.isLoopbackAddress || addr.hostAddress?.startsWith("127.") == true

    /** True for private/LAN addresses. */
    fun isLan(addr: InetAddress): Boolean =
        addr.isSiteLocalAddress || addr.isLinkLocalAddress

    /** Public internet address only — used for URLs supplied by a remote server. */
    fun isSafeRemoteArtwork(url: String): Boolean {
        val parsed = parse(url) ?: return false
        val addr = parsed.second
        return !isLoopback(addr) && !isLan(addr) && !addr.isAnyLocalAddress &&
            !addr.isMulticastAddress
    }

    /**
     * Open [url] under an explicit policy. Redirects are disabled: a redirect
     * target would otherwise bypass the checks above. Callers must handle 3xx
     * themselves by re-validating the Location header through this method.
     */
    fun openSafe(
        url: String,
        allowLoopback: Boolean = false,
        allowLan: Boolean = true,
        connectTimeout: Int = 6_000,
        readTimeout: Int = 6_000,
    ): Check {
        val parsed = parse(url)
            ?: return Check.Rejected("Only http(s) URLs with a valid host are allowed")
        val addr = parsed.second
        when {
            isLoopback(addr) && !allowLoopback ->
                return Check.Rejected("Loopback addresses are not allowed for this request")
            isLan(addr) && !allowLan ->
                return Check.Rejected("Private network addresses are not allowed for this request")
            !isLoopback(addr) && !isLan(addr) && addr.isAnyLocalAddress ->
                return Check.Rejected("Invalid destination address")
        }
        return try {
            val conn = URL(url).openConnection() as HttpURLConnection
            conn.instanceFollowRedirects = false
            conn.connectTimeout = connectTimeout
            conn.readTimeout = readTimeout
            Check.Ok(conn)
        } catch (e: Exception) {
            Check.Rejected(e.message ?: "Could not open connection")
        }
    }

    /** Read at most [limit] bytes from a connection, returning null if exceeded. */
    fun readCapped(conn: HttpURLConnection, limit: Int = 8 * 1024 * 1024): String? {
        val stream = conn.inputStream ?: return null
        val out = java.io.ByteArrayOutputStream()
        val buf = ByteArray(8192)
        var total = 0
        while (true) {
            val n = stream.read(buf)
            if (n < 0) break
            total += n
            if (total > limit) return null
            out.write(buf, 0, n)
        }
        return out.toString("UTF-8")
    }
}
