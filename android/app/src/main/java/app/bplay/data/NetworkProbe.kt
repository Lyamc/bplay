package app.bplay.data

import android.os.SystemClock
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.net.InetSocketAddress
import java.net.Socket
import java.util.Locale

/**
 * Protocol grouping & real TCP connect latency measurement (run AFTER
 * discovery or share listing, never timing the discovery scan itself).
 */
object NetworkProbe {

    val FILTER_TYPES = listOf("All", "SMB", "WebDAV", "FTP")

    fun protocolGroup(schemeOrKind: String): String = when (schemeOrKind.lowercase(Locale.US).trim()) {
        "smb", "samba", "cifs" -> "SMB"
        "http", "https", "webdav", "dav", "davs" -> "WebDAV"
        "ftp", "ftps" -> "FTP"
        else -> "Other"
    }

    fun protocolOrder(group: String): Int = when (group) {
        "SMB" -> 0
        "WebDAV" -> 1
        "FTP" -> 2
        else -> 3
    }

    fun defaultPort(schemeOrKind: String): Int = when (schemeOrKind.lowercase(Locale.US).trim()) {
        "smb", "samba", "cifs" -> 445
        "https", "davs" -> 443
        "http", "webdav", "dav" -> 80
        "ftp", "ftps" -> 21
        else -> 445
    }

    /**
     * Measure TCP connect round-trip response time in milliseconds to [hostOrHostPort].
     * Returns null when unreachable or timed out.
     */
    suspend fun measureLatencyMs(
        hostOrHostPort: String,
        schemeOrKind: String,
        timeoutMs: Int = 1_500,
    ): Long? = withContext(Dispatchers.IO) {
        val raw = hostOrHostPort.trim()
        if (raw.isEmpty()) return@withContext null
        val (host, portStr) = ShareDraft.splitHostPort(raw)
        if (host.isBlank()) return@withContext null
        val port = portStr.toIntOrNull()?.takeIf { it in 1..65535 } ?: defaultPort(schemeOrKind)
        val t0 = SystemClock.elapsedRealtimeNanos()
        try {
            Socket().use { sock ->
                sock.connect(InetSocketAddress(host, port), timeoutMs)
            }
            val elapsedMs = ((SystemClock.elapsedRealtimeNanos() - t0) / 1_000_000L).coerceAtLeast(1L)
            elapsedMs
        } catch (_: Exception) {
            null
        }
    }

    fun formatLatency(ms: Long?): String = when {
        ms == null -> ""
        ms < 0L -> "offline"
        else -> "${ms}ms"
    }
}
