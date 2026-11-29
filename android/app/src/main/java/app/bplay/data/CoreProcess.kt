package app.bplay.data

import android.content.Context
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.withContext
import java.io.File
import java.io.IOException
import java.net.Inet4Address
import java.net.HttpURLConnection
import java.net.NetworkInterface
import java.net.ServerSocket
import java.net.URL
import java.util.concurrent.TimeUnit

/**
 * Runs the Bend core binary as a child process.
 *
 * The core is shipped as `libbpcore.so` inside jniLibs so that the Android
 * package manager extracts it into the app's native library directory. It is a
 * PIE executable, not a JNI library, and is launched with ProcessBuilder.
 */
class CoreProcess(private val context: Context) {

    private var process: Process? = null

    @Volatile
    var port: Int = 0
        private set

    private val logs = ArrayDeque<String>()
    private val logLock = Any()

    private val _running = MutableStateFlow(false)
    val running: StateFlow<Boolean> = _running

    val binary: File
        get() = File(context.applicationInfo.nativeLibraryDir, "libbpcore.so")

    val isAvailable: Boolean get() = binary.exists()

    /**
     * Per-install bearer token. Generated once, stored owner-only in the core
     * data dir, passed to the core via BPLAY_TOKEN. LAN clients must present
     * it (header or query) to reach any API endpoint.
     */
    val token: String by lazy { loadOrCreateToken(File(context.filesDir, "core")) }

    private fun loadOrCreateToken(dataDir: File): String {
        dataDir.mkdirs()
        val f = File(dataDir, "media_token")
        if (f.exists()) {
            val existing = f.readText().trim()
            if (existing.length >= 32) return existing
        }
        val bytes = ByteArray(32)
        java.security.SecureRandom().nextBytes(bytes)
        val value = bytes.joinToString("") { "%02x".format(it) }
        f.writeText(value)
        f.setReadable(true, true)
        f.setWritable(true, true)
        return value
    }

    val logText: String
        get() = synchronized(logLock) { logs.joinToString("\n") }

    private fun log(line: String) {
        synchronized(logLock) {
            logs.addLast(line)
            while (logs.size > 200) logs.removeFirst()
        }
    }

    private fun writableCopy(): File {
        val dir = File(context.filesDir, "bin").apply { mkdirs() }
        val dest = File(dir, "bpcore")
        binary.copyTo(dest, overwrite = true)
        // Owner-only permissions: other apps on this device must not be able
        // to read or execute the core binary.
        dest.setReadable(true, true)
        dest.setExecutable(true, true)
        return dest
    }

    fun localIpAddress(): String? = runCatching {
        NetworkInterface.getNetworkInterfaces()?.toList()
            ?.flatMap { it.inetAddresses.toList() }
            ?.firstOrNull { it is Inet4Address && !it.isLoopbackAddress && it.isSiteLocalAddress }
            ?.hostAddress
    }.getOrNull()

    private fun launch(exec: File, port: Int, dataDir: File): Process {
        val builder = ProcessBuilder(
            exec.absolutePath,
            "--port=$port",
            "--data=${dataDir.absolutePath}",
        )
        // The core's NetBIOS discovery needs our subnet; a child process has a
        // restricted environment, so pass the address explicitly.
        localIpAddress()?.let { builder.environment()["BPLAY_LOCAL_IP"] = it }
        builder.environment()["BPLAY_TOKEN"] = token
        val prefs = context.getSharedPreferences("bplay_prefs", Context.MODE_PRIVATE)
        builder.environment()["BPLAY_ALLOW_SMB1"] =
            if (prefs.getBoolean("allowSmb1", false)) "1" else "0"
        builder.environment()["BPLAY_ALLOW_NTLMV1"] =
            if (prefs.getBoolean("allowNtlmv1", false)) "1" else "0"
        builder.directory(dataDir)
        return builder.redirectErrorStream(true).start()
    }

    /** Starts the core and waits (up to ~8s) for /api/ping to answer. */
    suspend fun start(): Boolean = withContext(Dispatchers.IO) {
        if (_running.value && process?.isAlive == true) return@withContext true

        if (!binary.exists()) {
            log("core: binary missing (${binary.absolutePath})")
            return@withContext false
        }

        stopInternal()

        val freePort = try {
            ServerSocket(0).use { it.localPort }
        } catch (e: Exception) {
            log("core: unable to allocate port: ${e.message}")
            return@withContext false
        }

        val dataDir = File(context.filesDir, "core").apply { mkdirs() }
        var exec = binary
        if (!exec.canExecute()) {
            exec = try {
                writableCopy()
            } catch (e: Exception) {
                log("core: cannot prepare executable: ${e.message}")
                return@withContext false
            }
        }

        val p = try {
            launch(exec, freePort, dataDir)
        } catch (e: IOException) {
            // The native-library directory may be mounted noexec; retry from filesDir.
            log("core: direct launch failed (${e.message}), retrying from filesDir")
            try {
                val copied = writableCopy()
                launch(copied, freePort, dataDir)
            } catch (e2: Exception) {
                log("core: launch failed: ${e2.message}")
                return@withContext false
            }
        }

        process = p
        port = freePort
        _running.value = true
        log("core: started port=$freePort")

        Thread {
            try {
                p.inputStream.bufferedReader().useLines { lines ->
                    lines.forEach { log("core| $it") }
                }
            } catch (_: Exception) {
                // stream closed
            }
            log("core: exited code=${runCatching { p.exitValue() }.getOrDefault(-1)}")
            if (process === p) {
                _running.value = false
                port = 0
            }
        }.apply { isDaemon = true; name = "bpcore-output" }.start()

        val deadline = System.currentTimeMillis() + 8_000
        while (System.currentTimeMillis() < deadline) {
            if (ping(freePort)) {
                log("core: ready on 127.0.0.1:$freePort")
                return@withContext true
            }
            if (process?.isAlive != true) {
                log("core: process exited before becoming ready")
                break
            }
            delay(250)
        }

        log("core: ping timed out")
        _running.value = false
        stopInternal()
        return@withContext false
    }

    fun isReady(): Boolean = _running.value && port > 0

    fun stop() {
        stopInternal()
        _running.value = false
    }

    private fun stopInternal() {
        val p = process ?: return
        process = null
        port = 0
        log("core: stopping")
        p.destroy()
        try {
            if (!p.waitFor(1200, TimeUnit.MILLISECONDS)) p.destroyForcibly()
        } catch (_: Exception) {
            p.destroyForcibly()
        }
    }

    private fun ping(p: Int): Boolean {
        val conn = try {
            URL("http://127.0.0.1:$p/api/ping").openConnection() as HttpURLConnection
        } catch (_: Exception) {
            return false
        }
        return try {
            conn.connectTimeout = 400
            conn.readTimeout = 800
            conn.requestMethod = "GET"
            if (conn.responseCode != 200) return false
            val body = conn.inputStream.bufferedReader().use { it.readText() }
            body.contains("\"ok\"") && body.contains("true")
        } catch (_: Exception) {
            false
        } finally {
            conn.disconnect()
        }
    }
}
