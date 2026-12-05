package app.bplay.player

import java.net.InetSocketAddress
import javax.net.ssl.SNIHostName
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLSocket

/**
 * Platform TLS connector for `bpdav://` (HTTPS WebDAV).
 *
 * The native DAV effect calls [connect] through JNI, then uses the returned
 * SSLSocket's streams directly. Android's default SSLContext provides the
 * system trust store, and endpoint identification is set to "HTTPS" so the
 * certificate is checked against the host name. This keeps the C effect free
 * of a hard OpenSSL/BoringSSL dependency.
 */
object TlsBridge {
    @JvmStatic
    fun connect(host: String, port: Int, sni: String): SSLSocket? {
        return try {
            val ctx = SSLContext.getDefault()
            val socket = ctx.socketFactory.createSocket() as SSLSocket
            socket.connect(InetSocketAddress(host, port), 15000)
            val params = socket.sslParameters
            params.endpointIdentificationAlgorithm = "HTTPS"
            if (sni.isNotBlank()) {
                runCatching { params.serverNames = listOf(SNIHostName(sni)) }
            }
            socket.sslParameters = params
            socket.soTimeout = 15000
            socket.startHandshake()
            socket
        } catch (_: Throwable) {
            null
        }
    }
}
