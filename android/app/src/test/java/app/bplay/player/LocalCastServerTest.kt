package app.bplay.player

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.io.File
import java.net.InetSocketAddress
import java.net.Socket
import java.net.URL
import java.util.Arrays

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class LocalCastServerTest {
    private val context: Context = ApplicationProvider.getApplicationContext()

    @Test
    fun rangeRequestAndHttp416() {
        val file = File(context.cacheDir, "cast_range_test.bin")
        val data = ByteArray(4096) { (it % 251).toByte() }
        file.writeBytes(data)
        val server = LocalCastServer(context)
        val url = server.start(file.absolutePath, "clip.bin", bindHost = "127.0.0.1")
            ?: error("server did not start")
        val parsed = URL(url)
        try {
            val (headers, body) = request(
                parsed.port,
                "GET ${parsed.path} HTTP/1.1\r\nHost: localhost\r\nRange: bytes=10-19\r\n\r\n",
                readBody = true,
            )
            assertTrue(headers, headers.startsWith("HTTP/1.1 206 Partial Content"))
            assertTrue(headers, headers.contains("Content-Range: bytes 10-19/4096"))
            assertArrayEquals(Arrays.copyOfRange(data, 10, 20), body)

            val (badHeaders, _) = request(
                parsed.port,
                "GET ${parsed.path} HTTP/1.1\r\nHost: localhost\r\nRange: bytes=99999-\r\n\r\n",
                readBody = false,
            )
            assertTrue(badHeaders, badHeaders.startsWith("HTTP/1.1 416"))
            assertTrue(badHeaders, badHeaders.contains("Content-Range: bytes */4096"))
        } finally {
            server.stop()
            file.delete()
        }
    }

    @Test
    fun stopClosesActiveTransferAndListener() {
        val file = File(context.cacheDir, "cast_stop_test.bin")
        file.writeBytes(ByteArray(2 * 1024 * 1024) { (it % 127).toByte() })
        val server = LocalCastServer(context)
        val url = server.start(file.absolutePath, "large.bin", bindHost = "127.0.0.1")
            ?: error("server did not start")
        val parsed = URL(url)
        val client = Socket()
        client.connect(InetSocketAddress("127.0.0.1", parsed.port), 2000)
        try {
            client.soTimeout = 4000
            val out = client.getOutputStream()
            out.write("GET ${parsed.path} HTTP/1.1\r\nHost: localhost\r\n\r\n".toByteArray())
            out.flush()
            val input = client.getInputStream()
            // Read only part of the response, leaving the server mid-transfer.
            val prefix = ByteArray(256)
            var got = 0
            while (got < prefix.size) {
                val n = input.read(prefix, got, prefix.size - got)
                if (n < 0) break
                got += n
            }
            assertTrue("server sent headers/body", got > 0)

            server.stop()

            // The tracked active socket is closed by stop(), so the client can
            // no longer drain the two-megabyte body indefinitely.
            val closed = runCatching {
                val sink = ByteArray(8192)
                var drained = 0
                val deadline = System.currentTimeMillis() + 3000
                while (System.currentTimeMillis() < deadline && drained < 1024 * 1024) {
                    val n = input.read(sink)
                    if (n < 0) break
                    drained += n
                }
                drained < 1024 * 1024
            }.getOrDefault(true)
            assertTrue("active transfer must end when server stops", closed)

            var refused = false
            runCatching {
                Socket().use { probe ->
                    probe.connect(InetSocketAddress("127.0.0.1", parsed.port), 500)
                }
            }.onFailure { refused = true }
            assertTrue("listener port must be closed after stop", refused)
        } finally {
            runCatching { client.close() }
            server.stop()
            file.delete()
        }
    }

    private fun request(port: Int, raw: String, readBody: Boolean): Pair<String, ByteArray> {
        Socket("127.0.0.1", port).use { socket ->
            socket.soTimeout = 4000
            socket.getOutputStream().write(raw.toByteArray(Charsets.US_ASCII))
            socket.getOutputStream().flush()
            val input = socket.getInputStream()
            val headerBytes = ArrayList<Byte>()
            var state = 0
            while (true) {
                val b = input.read()
                if (b < 0) break
                headerBytes += b.toByte()
                state = when {
                    (state == 0 || state == 2) && b == '\r'.code -> state + 1
                    (state == 1 || state == 3) && b == '\n'.code -> state + 1
                    else -> if (b == '\r'.code) 1 else 0
                }
                if (state == 4) break
            }
            val headers = String(headerBytes.toByteArray(), Charsets.US_ASCII)
            if (!readBody) return headers to ByteArray(0)
            val body = input.readBytes()
            return headers to body
        }
    }
}
