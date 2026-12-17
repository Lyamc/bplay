package app.bplay.player

import android.content.Context
import app.bplay.MainActivity
import app.bplay.data.AppPrefs
import app.bplay.data.BendApi
import app.bplay.data.SmbInfo
import java.util.Collections
import java.util.Locale

/**
 * Process-wide playback owner shared by [PlaybackService] and both UI shells
 * (Compose [MainActivity] and SDF [app.bplay.sdf.SdfActivity]).
 *
 * Keeping the single [MpvController] and its native stream token table here
 * allows playback and its video surface to survive shell transitions,
 * background audio, and configuration changes without creating a second
 * libmpv instance or leaking credentials into URLs.
 */
object PlayerHolder {
    @Volatile
    private var instance: MpvController? = null

    /** Legacy flag kept in sync with AppViewModel lifecycle. */
    @Volatile
    var sessionActive: Boolean = false

    /** Active UI shells (e.g. "compose", "sdf") currently holding the player. */
    private val activeShells: MutableSet<String> = Collections.synchronizedSet(mutableSetOf())

    /** Activity opened when tapping the foreground playback notification. */
    @Volatile
    var notificationTarget: Class<*> = MainActivity::class.java

    /** Logical media URI (e.g. smb://share/path) for the currently loaded item. */
    @Volatile
    var currentSourceUri: String = ""

    /** Queue navigation & lifecycle callbacks wired by the active shell for the service. */
    @Volatile
    var onNext: (() -> Unit)? = null
    @Volatile
    var onPrev: (() -> Unit)? = null
    @Volatile
    var onClose: (() -> Unit)? = null
    @Volatile
    var onPip: (() -> Unit)? = null

    private val tokenLock = Any()
    private var activeToken: String? = null
    private val subtitleTokens = mutableListOf<String>()

    fun registerShell(name: String, targetActivity: Class<*>? = null) {
        activeShells.add(name)
        if (targetActivity != null) notificationTarget = targetActivity
    }

    fun unregisterShell(name: String) {
        activeShells.remove(name)
    }

    val hasActiveUi: Boolean
        get() = sessionActive || activeShells.isNotEmpty()

    fun hasOtherShell(self: String): Boolean = synchronized(activeShells) {
        activeShells.any { it != self }
    }

    fun get(context: Context, prefs: AppPrefs): MpvController {
        instance?.let { return it }
        synchronized(this) {
            instance?.let { return it }
            val created = MpvController(context.applicationContext, prefs)
            instance = created
            return created
        }
    }

    fun peek(): MpvController? = instance

    /**
     * Resolve a share-backed URI (`smb://`, `ftp://`, `ftps://`, `http://`,
     * `https://`) into an opaque native libmpv stream token (`bpsmb://`,
     * `bpftp://`, `bpdav://`). Credentials stay inside the native token table
     * and never appear in any URL.
     */
    suspend fun resolveNativeStreamUrl(uri: String, replaceActive: Boolean): String? {
        if (!BendApi.isReady()) return null
        val scheme = uri.substringBefore("://", "").lowercase(Locale.US)
        return try {
            val info = BendApi.smbInfo(uri)
            when (scheme) {
                "smb", "smbs" -> {
                    val (host, port) = splitHostPort(info.host, 445)
                    val token = "smb" + System.nanoTime().toString(36)
                    val rc = NativeSmbStream.addToken(
                        token, host, port, info.share, info.path,
                        info.user, info.pass, info.domain,
                    )
                    if (rc != 0) error("native token registration failed: $rc")
                    recordToken(token, replaceActive)
                    "bpsmb://$token"
                }

                "ftp", "ftps" -> {
                    val (host, port) = splitHostPort(info.host, if (scheme == "ftps") 990 else 21)
                    val token = "ftp" + System.nanoTime().toString(36)
                    val rc = NativeSmbStream.addFtpToken(
                        token, host, port, nativePath(info),
                        info.user, info.pass, scheme == "ftps" || info.scheme == "ftps",
                    )
                    if (rc != 0) error("native FTP token registration failed: $rc")
                    recordToken(token, replaceActive)
                    "bpftp://$token"
                }

                "http", "https" -> {
                    val (host, port) = splitHostPort(info.host, if (scheme == "https") 443 else 80)
                    val token = "dav" + System.nanoTime().toString(36)
                    val rc = NativeSmbStream.addDavToken(
                        token, host, port, nativePath(info),
                        info.user, info.pass, scheme == "https",
                    )
                    if (rc != 0) error("native WebDAV token registration failed: $rc")
                    recordToken(token, replaceActive)
                    "bpdav://$token"
                }

                else -> null
            }
        } catch (e: Exception) {
            android.util.Log.w("PlayerHolder", "resolveNativeStreamUrl failed: ${e.message}", e)
            null
        }
    }

    private fun recordToken(token: String, replaceActive: Boolean) {
        synchronized(tokenLock) {
            if (replaceActive) {
                revokeTokensLocked()
                activeToken = token
            } else {
                subtitleTokens.add(token)
            }
        }
    }

    fun revokeTokens() {
        synchronized(tokenLock) {
            revokeTokensLocked()
        }
    }

    /** Drop one ephemeral token (cover-art reader/cast bridge) without
     *  touching the active playback stream. */
    fun releaseToken(token: String) {
        if (token.isBlank()) return
        synchronized(tokenLock) {
            var found = false
            if (activeToken == token) {
                activeToken = null
                found = true
            }
            if (subtitleTokens.remove(token)) found = true
            if (found) runCatching { NativeSmbStream.revokeToken(token) }
        }
    }

    private fun revokeTokensLocked() {
        activeToken?.let { runCatching { NativeSmbStream.revokeToken(it) } }
        activeToken = null
        subtitleTokens.forEach { runCatching { NativeSmbStream.revokeToken(it) } }
        subtitleTokens.clear()
    }

    internal fun nativePath(info: SmbInfo): String {
        val base = info.path.trimStart('/')
        return if (info.share.isBlank()) "/" + base else "/" + info.share + "/" + base
    }

    private fun splitHostPort(raw: String, defaultPort: Int): Pair<String, Int> {
        val cut = raw.lastIndexOf(':')
        if (cut > 0) {
            val port = raw.substring(cut + 1).toIntOrNull()
            if (port != null && port in 1..65535) return raw.substring(0, cut) to port
        }
        return raw to defaultPort
    }

    fun release() {
        synchronized(this) {
            revokeTokens()
            currentSourceUri = ""
            instance?.release()
            instance = null
        }
    }
}
