package app.bplay.player

import android.util.Xml
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.withContext
import org.xmlpull.v1.XmlPullParser
import java.io.BufferedReader
import java.net.DatagramPacket
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.MulticastSocket
import java.net.URL
import java.util.UUID

/** A discovered DLNA/UPnP Media Renderer. */
data class CastDevice(
    val udn: String,
    val name: String,
    val avTransportUrl: String,
    val renderingControlUrl: String,
    val location: String,
)

/**
 * Minimal DLNA/UPnP control point: discovers Media Renderers via SSDP and
 * drives playback with AVTransport SOAP actions. No external dependencies.
 * All network work runs on [Dispatchers.IO]; discovery is explicit (the user
 * taps "scan") so we never send multicast in the background by default.
 */
class CastController {

    private val _devices = MutableStateFlow<List<CastDevice>>(emptyList())
    val devices: StateFlow<List<CastDevice>> = _devices

    private val _selected = MutableStateFlow<CastDevice?>(null)
    val selected: StateFlow<CastDevice?> = _selected

    private val _casting = MutableStateFlow(false)
    val casting: StateFlow<Boolean> = _casting

    private val _paused = MutableStateFlow(false)
    val paused: StateFlow<Boolean> = _paused

    private val _status = MutableStateFlow<String?>(null)
    val status: StateFlow<String?> = _status

    private val _busy = MutableStateFlow(false)
    val busy: StateFlow<Boolean> = _busy

    fun select(device: CastDevice?) {
        _selected.value = device
    }

    fun selectByUdn(udn: String) {
        _selected.value = _devices.value.firstOrNull { it.udn == udn }
    }

    /** Send an SSDP M-SEARCH and parse the device descriptions of responders. */
    suspend fun discover(timeoutMs: Int = 2_500) = withContext(Dispatchers.IO) {
        _busy.value = true
        _status.value = "Searching for devices…"
        val found = LinkedHashMap<String, CastDevice>()
        val socket = runCatching { MulticastSocket().apply { soTimeout = 800 } }.getOrNull()
        if (socket == null) {
            _busy.value = false
            _status.value = "Could not open discovery socket"
            return@withContext
        }
        try {
            val group = InetAddress.getByName("239.255.255.250")
            val request = (
                "M-SEARCH * HTTP/1.1\r\n" +
                    "HOST: 239.255.255.250:1900\r\n" +
                    "MAN: \"ssdp:discover\"\r\n" +
                    "MX: 2\r\n" +
                    "ST: urn:schemas-upnp-org:device:MediaRenderer:1\r\n" +
                    "\r\n"
                ).toByteArray(Charsets.US_ASCII)
            val packet = DatagramPacket(request, request.size, group, 1900)
            runCatching { socket.send(packet) }

            val deadline = System.currentTimeMillis() + timeoutMs
            while (System.currentTimeMillis() < deadline) {
                val buf = ByteArray(4096)
                val reply = DatagramPacket(buf, buf.size)
                try {
                    socket.receive(reply)
                } catch (_: java.net.SocketTimeoutException) {
                    continue
                }
                val text = String(reply.data, 0, reply.length, Charsets.UTF_8)
                if (!text.startsWith("HTTP/1.", ignoreCase = true)) continue
                val location = header(text, "LOCATION") ?: continue
                val st = header(text, "ST") ?: ""
                if (!st.contains("MediaRenderer", ignoreCase = true) &&
                    !st.contains("upnp:rootdevice", ignoreCase = true)
                ) continue
                val device = parseDescription(location) ?: continue
                found[device.udn] = device
            }
            _devices.value = found.values.toList()
            _selected.value = _selected.value?.let { prev -> found[prev.udn] }
                ?: found.values.firstOrNull()
            _status.value = if (found.isEmpty()) "No renderers found" else "${found.size} renderer(s) found"
        } finally {
            socket.close()
            _busy.value = false
        }
    }

    private fun header(message: String, name: String): String? =
        message.lineSequence()
            .firstOrNull { it.startsWith("$name:", ignoreCase = true) }
            ?.substringAfter(':')
            ?.trim()

    private fun parseDescription(location: String): CastDevice? = runCatching {
        // SSDP replies are untrusted: only fetch descriptions from LAN hosts,
        // never file:// or public/internal services.
        val conn = when (val check = app.bplay.data.NetworkSafety.openSafe(
            location, allowLoopback = false, allowLan = true,
            connectTimeout = 3_000, readTimeout = 3_000,
        )) {
            is app.bplay.data.NetworkSafety.Check.Ok -> check.connection
            is app.bplay.data.NetworkSafety.Check.Rejected -> return@runCatching null
        }
        val xml = app.bplay.data.NetworkSafety.readCapped(conn, 256 * 1024) ?: return@runCatching null
        val parser = Xml.newPullParser()
        parser.setInput(xml.reader())
        var event = parser.eventType
        var deviceType = ""
        var name = ""
        var udn = ""
        var avControl = ""
        var rcControl = ""
        var serviceType = ""
        var inDevice = false
        var inService = false
        while (event != XmlPullParser.END_DOCUMENT) {
            when (event) {
                XmlPullParser.START_TAG -> when (parser.name) {
                    "device" -> inDevice = true
                    "service" -> { inService = true; serviceType = "" }
                    "deviceType" -> if (inDevice) deviceType = parser.nextText().trim()
                    "friendlyName" -> if (inDevice) name = parser.nextText().trim()
                    "UDN" -> if (inDevice) udn = parser.nextText().trim()
                    "serviceType" -> if (inService) serviceType = parser.nextText().trim()
                    "controlURL" -> if (inService) {
                        val url = parser.nextText().trim()
                        if (serviceType.contains("AVTransport", ignoreCase = true)) avControl = url
                        if (serviceType.contains("RenderingControl", ignoreCase = true)) rcControl = url
                    }
                }
                XmlPullParser.END_TAG -> when (parser.name) {
                    "device" -> inDevice = false
                    "service" -> inService = false
                }
            }
            event = parser.next()
        }
        if (!deviceType.contains("MediaRenderer", ignoreCase = true) || avControl.isBlank()) return@runCatching null
        if (udn.isBlank()) udn = UUID.randomUUID().toString()
        if (name.isBlank()) name = "Media Renderer"
        CastDevice(
            udn = udn,
            name = name,
            avTransportUrl = resolve(location, avControl),
            renderingControlUrl = resolve(location, rcControl),
            location = location,
        )
    }.getOrNull()

    private fun resolve(base: String, path: String): String {
        if (path.startsWith("http://") || path.startsWith("https://")) return path
        val u = URL(base)
        val root = base.substring(0, base.length - u.path.length)
        return if (path.startsWith("/")) root + path else root + "/" + path
    }

    /** Push a media URL to the renderer and start playback. */
    suspend fun play(url: String, title: String, audio: Boolean = false) = withContext(Dispatchers.IO) {
        val d = _selected.value ?: run {
            _status.value = "No cast device selected"
            return@withContext
        }
        _status.value = "Casting to ${d.name}…"
        val upnpClass = if (audio) "object.item.audioItem.musicTrack" else "object.item.videoItem"
        val metadata = """<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/"><item id="0" parentID="-1" restricted="1"><dc:title>${escape(title)}</dc:title><upnp:class>$upnpClass</upnp:class><res>${escape(url)}</res></item></DIDL-Lite>"""
        val setOk = soap(
            d.avTransportUrl,
            "AVTransport:1",
            "SetAVTransportURI",
            "<InstanceID>0</InstanceID><CurrentURI>${escape(url)}</CurrentURI><CurrentURIMetaData>${escape(metadata)}</CurrentURIMetaData>",
        )
        if (!setOk) {
            _status.value = "Could not set the cast URL"
            return@withContext
        }
        val playOk = soap(
            d.avTransportUrl,
            "AVTransport:1",
            "Play",
            "<InstanceID>0</InstanceID><Speed>1</Speed>",
        )
        _casting.value = playOk
        _paused.value = false
        _status.value = if (playOk) "Casting to ${d.name}" else "Renderer refused Play"
    }

    suspend fun pause() {
        if (transport("Pause", "<InstanceID>0</InstanceID>")) _paused.value = true
    }

    suspend fun resume() {
        if (transport("Play", "<InstanceID>0</InstanceID><Speed>1</Speed>")) {
            _paused.value = false
        }
    }

    suspend fun stop() = withContext(Dispatchers.IO) {
        val d = _selected.value ?: return@withContext
        soap(d.avTransportUrl, "AVTransport:1", "Stop", "<InstanceID>0</InstanceID>")
        _casting.value = false
        _paused.value = false
        _status.value = "Cast stopped"
    }

    suspend fun seek(seconds: Double) = transport(
        "Seek",
        "<InstanceID>0</InstanceID><Unit>REL_TIME</Unit><Target>${fmt(seconds)}</Target>",
    )

    suspend fun setVolume(percent: Int) = withContext(Dispatchers.IO) {
        val d = _selected.value ?: return@withContext
        soap(
            d.renderingControlUrl, "RenderingControl:1", "SetVolume",
            "<InstanceID>0</InstanceID><Channel>Master</Channel><DesiredVolume>$percent</DesiredVolume>",
        )
    }

    private suspend fun transport(action: String, body: String): Boolean = withContext(Dispatchers.IO) {
        val d = _selected.value ?: return@withContext false
        soap(d.avTransportUrl, "AVTransport:1", action, body)
    }

    private fun soap(controlUrl: String, service: String, action: String, body: String): Boolean = runCatching {
        val xml = "<?xml version=\"1.0\"?>" +
            "<s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" " +
            "s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\">" +
            "<s:Body><u:$action xmlns:u=\"urn:schemas-upnp-org:service:$service\">" +
            body + "</u:$action></s:Body></s:Envelope>"
        val conn = when (val check = app.bplay.data.NetworkSafety.openSafe(
            controlUrl, allowLoopback = false, allowLan = true,
            connectTimeout = 5_000, readTimeout = 5_000,
        )) {
            is app.bplay.data.NetworkSafety.Check.Ok -> check.connection
            is app.bplay.data.NetworkSafety.Check.Rejected -> return@runCatching false
        }
        conn.requestMethod = "POST"
        conn.setRequestProperty("Content-Type", "text/xml; charset=utf-8")
        conn.setRequestProperty("SOAPACTION", "\"urn:schemas-upnp-org:service:$service#$action\"")
        conn.doOutput = true
        conn.outputStream.use { it.write(xml.toByteArray(Charsets.UTF_8)) }
        val code = conn.responseCode
        conn.inputStream?.close()
        code in 200..299
    }.getOrDefault(false)

    private fun escape(s: String) = s
        .replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
        .replace("\"", "&quot;").replace("'", "&apos;")

    private fun fmt(seconds: Double): String {
        val total = seconds.coerceAtLeast(0.0).toLong()
        return "%02d:%02d:%02d".format(total / 3600, (total % 3600) / 60, total % 60)
    }
}
