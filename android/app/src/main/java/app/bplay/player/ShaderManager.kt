package app.bplay.player

import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import app.bplay.data.AppPrefs
import app.bplay.data.BuiltInShader
import app.bplay.data.NetworkSafety
import app.bplay.data.Shader
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.IOException
import java.util.UUID

/**
 * Owns the on-disk shader store and preference mutations for both the mpv
 * playback shader chain (`shaders`) and the music visualizer shaders
 * (`visualizerShaders`). Extracted from AppViewModel so shader import/network
 * policy is independent of the ViewModel's playback state.
 */
class ShaderManager(
    private val context: Context,
    private val prefs: AppPrefs,
    private val scope: CoroutineScope,
    private val applySettings: () -> Unit,
    private val notify: (String) -> Unit,
) {
    private val shaderDir: File
        get() = File(context.filesDir, "shaders").apply { mkdirs() }

    fun addVisualizerShader(name: String, source: String) {
        val shader = Shader(
            id = "viz-" + UUID.randomUUID().toString().take(8),
            name = name, source = source, path = source,
            enabled = true, builtIn = false,
        )
        prefs.update {
            it.copy(
                visualizerShaders = it.visualizerShaders + shader,
                musicShaderId = shader.id,
                musicVisualizer = "shader",
            )
        }
        notify("Added visualizer shader: $name")
    }

    fun removeVisualizerShader(shader: Shader) {
        prefs.update {
            it.copy(visualizerShaders = it.visualizerShaders.filterNot { s -> s.id == shader.id })
        }
    }

    /** Copy a bundled shader in and add it to the chain. */
    fun addBuiltInShader(preset: BuiltInShader) {
        val existing = prefs.settings.value.shaders.firstOrNull { it.id == preset.id }
        if (existing != null) {
            if (!existing.enabled) setShaderEnabled(existing, true)
            return
        }
        scope.launch {
            try {
                val file = withContext(Dispatchers.IO) {
                    val out = File(shaderDir, preset.asset.substringAfterLast('/'))
                    context.assets.open(preset.asset).use { input ->
                        out.outputStream().use { output -> input.copyTo(output) }
                    }
                    out
                }
                val shader = Shader(
                    id = preset.id,
                    name = preset.name,
                    source = "asset://${preset.asset}",
                    path = file.absolutePath,
                    enabled = true,
                    builtIn = true,
                )
                prefs.update { it.copy(shaders = it.shaders + shader) }
                applySettings()
                notify("Added ${preset.name}")
            } catch (e: Exception) {
                notify("Could not add ${preset.name}: ${e.message}")
            }
        }
    }

    fun addShaderFromUrl(rawUrl: String) {
        val url = rawUrl.trim()
        if (!url.startsWith("http://") && !url.startsWith("https://")) {
            notify("Enter an http(s) shader URL")
            return
        }
        // Reject SSRF targets (loopback, private/LAN, link-local) before any
        // connection is made. A shader URL comes from the user, not a remote
        // response, so public http(s) is allowed.
        when (val check = NetworkSafety.openSafe(url, allowLoopback = false, allowLan = false)) {
            is NetworkSafety.Check.Ok -> check.connection.disconnect()
            is NetworkSafety.Check.Rejected -> {
                notify("Shader URL not allowed: ${check.reason}")
                return
            }
        }
        scope.launch {
            try {
                val (name, file) = withContext(Dispatchers.IO) { downloadShader(url) }
                addShaderEntry(name, url, file)
            } catch (e: Exception) {
                notify("Shader download failed: ${e.message}")
            }
        }
    }

    fun addShaderFromUri(uri: Uri) {
        scope.launch {
            try {
                val (name, file) = withContext(Dispatchers.IO) { copyShader(uri) }
                addShaderEntry(name, uri.toString(), file)
            } catch (e: Exception) {
                notify("Could not add shader: ${e.message}")
            }
        }
    }

    private fun addShaderEntry(name: String, source: String, file: File) {
        val shader = Shader(
            id = UUID.randomUUID().toString().take(8),
            name = name,
            source = source,
            path = file.absolutePath,
            enabled = true,
        )
        prefs.update { it.copy(shaders = it.shaders + shader) }
        applySettings()
        notify("Added shader $name")
    }

    fun setShaderEnabled(shader: Shader, enabled: Boolean) {
        prefs.update { s ->
            s.copy(shaders = s.shaders.map { if (it.id == shader.id) it.copy(enabled = enabled) else it })
        }
        applySettings()
    }

    fun removeShader(shader: Shader) {
        prefs.update { s -> s.copy(shaders = s.shaders.filterNot { it.id == shader.id }) }
        if (!shader.builtIn) {
            // Only delete files inside our shader directory with a plain name.
            runCatching {
                val f = File(shader.path)
                val canonical = f.canonicalPath
                val root = shaderDir.canonicalPath
                if (canonical.startsWith(root + File.separator) &&
                    f.name.matches(Regex("[A-Za-z0-9._-]+"))
                ) f.delete()
            }
        }
        applySettings()
    }

    private fun downloadShader(url: String): Pair<String, File> {
        val conn = when (val check = NetworkSafety.openSafe(
            url, allowLoopback = false, allowLan = false,
            connectTimeout = 15_000, readTimeout = 30_000,
        )) {
            is NetworkSafety.Check.Ok -> check.connection
            is NetworkSafety.Check.Rejected -> throw IOException(check.reason)
        }
        try {
            val code = conn.responseCode
            if (code !in 200..299) throw IOException("HTTP $code")
            val base = url.substringBefore('?').substringAfterLast('/')
                .ifBlank { "shader.glsl" }
                .replace(Regex("[^A-Za-z0-9._-]"), "_")
                .let { if (it.endsWith(".glsl") || it.endsWith(".hook")) it else "$it.glsl" }
            val file = File(shaderDir, "${UUID.randomUUID().toString().take(8)}-$base")
            try {
                val maxBytes = 2 * 1024 * 1024
                conn.inputStream.use { input ->
                    file.outputStream().use { output ->
                        val buf = ByteArray(8192)
                        var total = 0
                        while (true) {
                            val n = input.read(buf)
                            if (n < 0) break
                            total += n
                            if (total > maxBytes) throw IOException("shader too large")
                            output.write(buf, 0, n)
                        }
                    }
                }
                if (file.length() == 0L) throw IOException("empty shader")
                return base to file
            } catch (e: Exception) {
                runCatching { file.delete() }
                throw e
            }
        } finally {
            conn.disconnect()
        }
    }

    private fun copyShader(uri: Uri): Pair<String, File> {
        val display = queryDisplayName(uri)?.takeIf { it.isNotBlank() } ?: "shader.glsl"
        val clean = display.replace(Regex("[^A-Za-z0-9._-]"), "_")
        val file = File(shaderDir, "${UUID.randomUUID().toString().take(8)}-$clean")
        context.contentResolver.openInputStream(uri)?.use { input ->
            file.outputStream().use { output -> input.copyTo(output) }
        } ?: throw IOException("could not open shader file")
        if (file.length() == 0L) {
            file.delete()
            throw IOException("empty shader")
        }
        return display to file
    }

    private fun queryDisplayName(uri: Uri): String? = runCatching {
        context.contentResolver
            .query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { c -> if (c.moveToFirst()) c.getString(0) else null }
    }.getOrNull()
}
