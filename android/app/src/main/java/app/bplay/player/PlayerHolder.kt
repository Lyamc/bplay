package app.bplay.player

import android.content.Context
import app.bplay.MainActivity
import app.bplay.data.AppPrefs
import app.bplay.data.BendApi
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.util.Collections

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

    private val tokens = TokenLedger { token ->
        runCatching { NativeSmbStream.revokeToken(token) }
    }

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
     * `https://`) into an opaque native stream token (`bpsmb://`, `bpftp://`,
     * `bpdav://`).
     *
     * The engine's share credentials are resolved and registered inside the
     * native library; this method only receives the token URL. Ownership is
     * tracked per [TokenScope] so playback switches revoke only playback and
     * subtitle tokens, leaving cast/export/cover-art tokens alive until their
     * owner releases them.
     */
    suspend fun resolveNativeStreamUrl(
        uri: String,
        scope: TokenScope,
    ): String? = withContext(Dispatchers.IO) {
        if (!BendApi.isReady()) return@withContext null
        val url = try {
            NativeSmbStream.resolveShareToken(uri)
        } catch (e: Exception) {
            android.util.Log.w("PlayerHolder", "resolveNativeStreamUrl failed: ${e.javaClass.simpleName}")
            null
        } ?: return@withContext null
        val token = url.substringAfter("://", "")
        if (token.isBlank()) return@withContext null
        tokens.record(token, scope)
        url
    }

    /** Revoke active playback and its subtitle streams. Ephemeral tokens owned
     *  by cast/export/cover-art work are intentionally untouched. */
    fun revokeTokens() {
        tokens.revokePlayback()
    }

    /** Drop one token regardless of owner. Safe when already revoked. */
    fun releaseToken(token: String) {
        tokens.release(token)
    }

    /** Revoke every outstanding token; used when the player itself is released. */
    fun revokeAllTokens() {
        tokens.revokeAll()
    }

    fun release() {
        synchronized(this) {
            tokens.revokeAll()
            currentSourceUri = ""
            instance?.release()
            instance = null
        }
    }
}
