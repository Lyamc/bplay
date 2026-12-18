package app.bplay.player

import android.content.Context
import android.net.Uri
import java.io.BufferedReader
import java.io.File
import java.io.FileInputStream
import java.io.IOException
import java.io.InputStreamReader
import java.io.OutputStream
import java.net.Inet4Address
import java.net.InetAddress
import java.net.NetworkInterface
import java.net.ServerSocket
import java.net.Socket
import java.util.Collections
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.TimeUnit

/**
 * Tiny temporary LAN HTTP server used only to hand local files/content or a
 * native stream token (`bpsmb://`, `bpftp://`, `bpdav://`) to a DLNA/UPnP
 * renderer. It binds an ephemeral port and serves a random, unguessable path;
 * credentials never appear in the URL. Stopped when casting stops or the app
 * closes it, and stopping closes active client sockets and the request pool.
 */
class LocalCastServer(private val context: Context) {

    private val lifecycleLock = Any()
    private val activeClients: MutableSet<Socket> =
        Collections.newSetFromMap(ConcurrentHashMap<Socket, Boolean>())
    @Volatile
    private var running = false
    private var server: ServerSocket? = null
    private var worker: Thread? = null
    private var clients: ExecutorService? = null
    @Volatile
    private var token: String = ""
    @Volatile
    private var sourceUri: String = ""
    @Volatile
    private var sourceName: String = ""

    /** Start serving [uri] and return the URL a renderer can fetch, or null.
     *  [bindHost] defaults to the device's LAN IPv4; pass 127.0.0.1 for an
     *  in-process metadata reader that should not expose the port on the LAN. */
    fun start(uri: String, name: String? = null, bindHost: String? = null): String? {
        stop()
        val ip = bindHost ?: localIpv4() ?: return null
        val socket = try {
            if (bindHost != null) {
                ServerSocket(0, 16, InetAddress.getByName(bindHost))
            } else {
                ServerSocket(0)
            }
        } catch (_: IOException) {
            return null
        }
        val newToken = UUID.randomUUID().toString().replace("-", "")
        val newName = name?.takeIf { it.isNotBlank() } ?: displayName(uri).ifBlank { "media" }
        val pool = Executors.newFixedThreadPool(MAX_CLIENTS) { runnable ->
            Thread(runnable, "bplay-cast-client").apply { isDaemon = true }
        }
        val thread = Thread({ acceptLoop(socket, newToken) }, "bplay-cast-server").apply {
            isDaemon = true
        }
        synchronized(lifecycleLock) {
            server = socket
            token = newToken
            sourceUri = uri
            sourceName = newName
            clients = pool
            worker = thread
            running = true
        }
        val encoded = Uri.encode(newName)
        val port = socket.localPort
        val url = "http://$ip:$port/cast/$newToken/$encoded"
        thread.start()
        return url
    }

    fun stop() {
        val oldServer: ServerSocket?
        val oldClients: ExecutorService?
        val oldWorker: Thread?
        synchronized(lifecycleLock) {
            running = false
            oldServer = server
            oldClients = clients
            oldWorker = worker
            server = null
            clients = null
            worker = null
            token = ""
            sourceUri = ""
            sourceName = ""
        }
        runCatching { oldServer?.close() }
        activeClients.toList().forEach { runCatching { it.close() } }
        activeClients.clear()
        oldClients?.shutdownNow()
        if (oldWorker != null && oldWorker !== Thread.currentThread()) {
            runCatching { oldWorker.join(STOP_JOIN_MS) }
            // If a handler is stuck in a slow network read, interrupt the pool
            // threads once more; they are daemon threads and close their source
            // in their finally block when the read returns.
            runCatching { oldClients?.awaitTermination(50, TimeUnit.MILLISECONDS) }
        }
    }

    private fun acceptLoop(socket: ServerSocket, activeToken: String) {
        while (running && !socket.isClosed) {
            val client = try {
                socket.accept()
            } catch (_: IOException) {
                break
            }
            if (!running) {
                runCatching { client.close() }
                break
            }
            val pool = synchronized(lifecycleLock) { clients }
            if (pool == null || pool.isShutdown) {
                runCatching { client.close() }
                break
            }
            try {
                pool.execute { handleTrackedClient(client, activeToken) }
            } catch (_: RejectedExecutionException) {
                runCatching { client.close() }
            }
        }
    }

    private fun handleTrackedClient(client: Socket, activeToken: String) {
        if (!running) {
            runCatching { client.close() }
            return
        }
        activeClients.add(client)
        try {
            handleClient(client, activeToken)
        } catch (_: Exception) {
            // Renderer disconnects, stop(), or a network error; socket cleanup
            // happens below and source.use closes the native/file handle.
        } finally {
            activeClients.remove(client)
            runCatching { client.close() }
        }
    }

    private fun handleClient(client: Socket, activeToken: String) {
        client.soTimeout = 15_000
        val reader = BufferedReader(InputStreamReader(client.getInputStream(), Charsets.US_ASCII))
        val requestLine = reader.readLine() ?: return
        val parts = requestLine.split(' ')
        if (parts.size < 2) return
        val method = parts[0].uppercase()
        val target = parts[1]
        var rangeHeader: String? = null
        while (true) {
            val line = reader.readLine() ?: break
            if (line.isEmpty()) break
            val colon = line.indexOf(':')
            if (colon > 0 && line.substring(0, colon).trim().equals("Range", ignoreCase = true)) {
                rangeHeader = line.substring(colon + 1).trim()
            }
        }
        val requestPath = if (target.startsWith("http://") || target.startsWith("https://")) {
            val slash = target.indexOf("//").let { target.indexOf('/', it + 2) }
            if (slash >= 0) target.substring(slash) else "/"
        } else target
        val prefix = "/cast/$activeToken/"
        if (!requestPath.startsWith(prefix) || sourceUri.isEmpty()) {
            respondText(client.getOutputStream(), 404, "Not found")
            return
        }
        if (method != "GET" && method != "HEAD") {
            respondText(client.getOutputStream(), 405, "Method not allowed")
            return
        }
        val source = openSource() ?: run {
            respondText(client.getOutputStream(), 404, "Source unavailable")
            return
        }
        source.use { src ->
            val size = src.size
            val range = if (size >= 0) parseRange(rangeHeader, size) else null
            if (range == INVALID_RANGE) {
                respondRangeNotSatisfiable(client.getOutputStream(), size)
                return
            }
            val start: Long
            val end: Long
            val status: Int
            if (range != null) {
                start = range.first
                end = range.second
                status = 206
            } else {
                start = 0L
                end = if (size >= 0) size - 1 else -1L
                status = 200
            }
            val out = client.getOutputStream()
            val headers = StringBuilder()
            headers.append("HTTP/1.1 $status ${if (status == 206) "Partial Content" else "OK"}\r\n")
            headers.append("Content-Type: ${mimeType(sourceName)}\r\n")
            headers.append("Accept-Ranges: bytes\r\n")
            if (status == 206) {
                headers.append("Content-Range: bytes $start-$end/$size\r\n")
            }
            val length = if (end >= start) end - start + 1 else 0L
            if (size >= 0) headers.append("Content-Length: $length\r\n")
            headers.append("Connection: close\r\n\r\n")
            out.write(headers.toString().toByteArray(Charsets.US_ASCII))
            if (method == "HEAD") {
                out.flush()
                return
            }
            src.seek(start)
            var remaining = if (size >= 0) length else -1L
            val buf = ByteArray(64 * 1024)
            while (remaining != 0L && running) {
                val want = if (remaining < 0) buf.size else minOf(buf.size.toLong(), remaining).toInt()
                val n = src.read(buf, 0, want)
                if (n <= 0) break
                out.write(buf, 0, n)
                if (remaining > 0) remaining -= n
            }
            out.flush()
        }
    }

    private class Source(
        val size: Long,
        private val seekFn: (Long) -> Unit,
        private val readFn: (ByteArray, Int, Int) -> Int,
        private val closeFn: () -> Unit,
    ) : AutoCloseable {
        fun seek(pos: Long) = seekFn(pos)
        fun read(buf: ByteArray, off: Int, len: Int): Int = readFn(buf, off, len)
        override fun close() = closeFn()
    }

    private fun openSource(): Source? = try {
        val uri = sourceUri
        when {
            uri.startsWith("bpsmb://") || uri.startsWith("bpftp://") || uri.startsWith("bpdav://") -> {
                val handle = NativeSmbStream.openStream(uri)
                if (handle == 0L) null else {
                    val size = NativeSmbStream.streamSize(handle)
                    Source(
                        size = size,
                        seekFn = { pos -> NativeSmbStream.streamSeek(handle, pos) },
                        readFn = { buf, off, len -> NativeSmbStream.streamRead(handle, buf, off, len) },
                        closeFn = { NativeSmbStream.streamClose(handle) },
                    )
                }
            }
            uri.startsWith("content://") -> {
                val parsed = Uri.parse(uri)
                val pfd = context.contentResolver.openFileDescriptor(parsed, "r")
                val afd = runCatching {
                    context.contentResolver.openAssetFileDescriptor(parsed, "r")
                }.getOrNull()
                val length = when {
                    pfd != null && pfd.statSize >= 0 -> pfd.statSize
                    afd != null && afd.length >= 0 -> afd.length
                    else -> -1L
                }
                runCatching { afd?.close() }
                if (pfd == null) null else {
                    val stream = FileInputStream(pfd.fileDescriptor)
                    val channel = stream.channel
                    Source(
                        size = length,
                        seekFn = { pos -> channel.position(pos) },
                        readFn = { buf, off, len ->
                            channel.read(java.nio.ByteBuffer.wrap(buf, off, len))
                        },
                        closeFn = {
                            runCatching { channel.close() }
                            runCatching { stream.close() }
                            runCatching { pfd.close() }
                        },
                    )
                }
            }
            else -> {
                val path = if (uri.startsWith("file://")) Uri.parse(uri).path.orEmpty() else uri
                val file = File(path)
                if (!file.isFile) null else {
                    val stream = FileInputStream(file)
                    val channel = stream.channel
                    Source(
                        size = file.length(),
                        seekFn = { pos -> channel.position(pos) },
                        readFn = { buf, off, len ->
                            channel.read(java.nio.ByteBuffer.wrap(buf, off, len))
                        },
                        closeFn = {
                            runCatching { channel.close() }
                            runCatching { stream.close() }
                        },
                    )
                }
            }
        }
    } catch (_: Exception) {
        null
    }

    private fun displayName(uri: String): String = when {
        uri.startsWith("content://") -> runCatching {
            context.contentResolver.query(
                Uri.parse(uri),
                arrayOf(android.provider.OpenableColumns.DISPLAY_NAME),
                null, null, null,
            )?.use { c -> if (c.moveToFirst()) c.getString(0) else null }
        }.getOrNull().orEmpty().ifBlank { uri.substringAfterLast('/') }
        else -> Uri.parse(uri).lastPathSegment ?: uri.substringAfterLast('/')
    }

    private fun parseRange(header: String?, size: Long): Pair<Long, Long>? {
        if (header.isNullOrBlank()) return null
        if (!header.startsWith("bytes=", ignoreCase = true)) return INVALID_RANGE
        val spec = header.substring(6).substringBefore(',').trim()
        val dash = spec.indexOf('-')
        if (dash < 0) return INVALID_RANGE
        val a = spec.substring(0, dash).trim()
        val b = spec.substring(dash + 1).trim()
        if (size <= 0) return null
        return try {
            if (a.isEmpty()) {
                val suffix = b.toLong()
                if (suffix <= 0) return INVALID_RANGE
                val start = (size - suffix).coerceAtLeast(0)
                start to size - 1
            } else {
                val start = a.toLong()
                if (start < 0 || start >= size) return INVALID_RANGE
                val end = if (b.isEmpty()) size - 1 else b.toLong().coerceAtMost(size - 1)
                if (end < start) return INVALID_RANGE
                start to end
            }
        } catch (_: NumberFormatException) {
            INVALID_RANGE
        }
    }

    private fun respondRangeNotSatisfiable(out: OutputStream, size: Long) {
        val body = "Range not satisfiable".toByteArray(Charsets.UTF_8)
        val range = if (size >= 0) "Content-Range: bytes */$size\r\n" else ""
        val head = "HTTP/1.1 416 Range Not Satisfiable\r\nContent-Type: text/plain\r\n" +
            range + "Content-Length: ${body.size}\r\nConnection: close\r\n\r\n"
        out.write(head.toByteArray(Charsets.US_ASCII))
        out.write(body)
        out.flush()
    }

    private fun respondText(out: OutputStream, status: Int, message: String) {
        val body = message.toByteArray(Charsets.UTF_8)
        val reason = when (status) {
            404 -> "Not Found"
            405 -> "Method Not Allowed"
            416 -> "Range Not Satisfiable"
            else -> "Error"
        }
        val head = "HTTP/1.1 $status $reason\r\nContent-Type: text/plain\r\n" +
            "Content-Length: ${body.size}\r\nConnection: close\r\n\r\n"
        out.write(head.toByteArray(Charsets.US_ASCII))
        out.write(body)
        out.flush()
    }

    private fun localIpv4(): String? {
        val interfaces = runCatching { NetworkInterface.getNetworkInterfaces() }.getOrNull() ?: return null
        var fallback: String? = null
        for (ni in java.util.Collections.list(interfaces)) {
            if (!ni.isUp || ni.isLoopback) continue
            for (addr in java.util.Collections.list(ni.inetAddresses)) {
                if (addr is Inet4Address && !addr.isLoopbackAddress && !addr.isLinkLocalAddress) {
                    val host = addr.hostAddress ?: continue
                    if (addr.isSiteLocalAddress) return host
                    if (fallback == null) fallback = host
                }
            }
        }
        return fallback
    }

    private fun mimeType(name: String): String = when (name.substringAfterLast('.', "").lowercase()) {
        "mp4", "m4v" -> "video/mp4"
        "mkv" -> "video/x-matroska"
        "webm" -> "video/webm"
        "ts" -> "video/mp2t"
        "mov" -> "video/quicktime"
        "avi" -> "video/x-msvideo"
        "mp3" -> "audio/mpeg"
        "m4a" -> "audio/mp4"
        "aac" -> "audio/aac"
        "wav" -> "audio/wav"
        "flac" -> "audio/flac"
        "ogg", "oga" -> "audio/ogg"
        "opus" -> "audio/opus"
        "jpg", "jpeg" -> "image/jpeg"
        "png" -> "image/png"
        "gif" -> "image/gif"
        else -> "application/octet-stream"
    }

    companion object {
        private val INVALID_RANGE = -1L to -1L
        private const val MAX_CLIENTS = 4
        private const val STOP_JOIN_MS = 750L
    }
}
