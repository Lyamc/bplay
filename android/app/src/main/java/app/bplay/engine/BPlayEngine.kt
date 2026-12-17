package app.bplay.engine

import android.view.Surface
import androidx.annotation.Keep

/**
 * In-process Bend engine bridge (`core/effs/host_abi.c` + `engine_jni.c`).
 *
 * Call [start] once with the app data/cache directories, then send commands
 * through [dispatch]. The engine delivers one coalesced snapshot at a time via
 * [onSnapshot] and sparse events via [onEvent]. No child process, no loopback
 * socket.
 */
object BPlayEngine {

    @Volatile
    var lastSnapshot: String? = null
        private set

    var onSnapshot: ((String) -> Unit)? = null
    var onEvent: ((String) -> Unit)? = null

    init {
        System.loadLibrary("bplay_engine")
    }

    fun start(dataDir: String, cacheDir: String): Int = nativeInit(dataDir, cacheDir)

    /** Set an environment flag read by the Bend engine (e.g. protocol policy). */
    fun setEnv(name: String, value: String) = nativeSetEnv(name, value)

    fun dispatch(cmdJson: String): Int = nativeDispatch(cmdJson)

    /** Synchronous storage command (`history.list`, `shares.list`, ...). */
    fun call(cmd: String, timeoutMs: Int = 5000): String? =
        nativeCall(cmd, timeoutMs)

    fun attachSurface(surface: Surface?): Int =
        if (surface == null) nativeDetachSurface() else nativeAttachSurface(surface)

    fun detachSurface(): Int = nativeDetachSurface()

    fun openFd(fd: Int, displayName: String, kind: String): Int =
        nativeOpenFd(fd, displayName, kind)

    fun tokenSmb(
        token: String,
        host: String,
        port: Int,
        share: String,
        path: String,
        user: String,
        pass: String,
        domain: String,
    ): Int = nativeTokenSmb(token, host, port, share, path, user, pass, domain)

    fun shutdown() = nativeShutdown()

    @Keep
    @JvmStatic
    fun onSnapshot(json: String) {
        lastSnapshot = json
        onSnapshot?.invoke(json)
    }

    @Keep
    @JvmStatic
    fun onEvent(json: String) {
        onEvent?.invoke(json)
    }

    private external fun nativeInit(dataDir: String, cacheDir: String): Int
    private external fun nativeSetEnv(name: String, value: String)
    private external fun nativeDispatch(cmdJson: String): Int
    private external fun nativeCall(cmd: String, timeoutMs: Int): String?
    private external fun nativeAttachSurface(surface: Surface): Int
    private external fun nativeDetachSurface(): Int
    private external fun nativeOpenFd(fd: Int, displayName: String, kind: String): Int
    private external fun nativeTokenSmb(
        token: String, host: String, port: Int, share: String, path: String,
        user: String, pass: String, domain: String,
    ): Int
    private external fun nativeShutdown()
}
