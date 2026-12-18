package app.bplay.player

import android.content.Context
import android.view.Surface
import androidx.annotation.Keep
import java.util.concurrent.CopyOnWriteArrayList

/**
 * Direct libmpv host, backed by `core/effs/mpv_host.c` + `mpv_jni.c`.
 *
 * This deliberately has no `dev.jdtech.mpv.MPVLib` dependency and no Java
 * reflection: `nativeCreate` owns the `mpv_handle*`, `attachSurface` passes the
 * Surface's `ANativeWindow` straight through, and all property access is the
 * libmpv C API. The class keeps the small API surface `MpvController` needs.
 */
class MpvNative private constructor(context: Context) {

    interface EventObserver {
        fun eventProperty(property: String) {}
        fun eventProperty(property: String, value: Long) {}
        fun eventProperty(property: String, value: Double) {}
        fun eventProperty(property: String, value: Boolean) {}
        fun eventProperty(property: String, value: String) {}
        fun event(eventId: Int) {}
    }

    interface LogObserver {
        fun logMessage(prefix: String, level: Int, text: String)
    }

    object MpvEvent {
        const val MPV_EVENT_NONE = 0
        const val MPV_EVENT_SHUTDOWN = 1
        const val MPV_EVENT_LOG_MESSAGE = 2
        const val MPV_EVENT_GET_PROPERTY_REPLY = 3
        const val MPV_EVENT_SET_PROPERTY_REPLY = 4
        const val MPV_EVENT_COMMAND_REPLY = 5
        const val MPV_EVENT_START_FILE = 6
        const val MPV_EVENT_END_FILE = 7
        const val MPV_EVENT_FILE_LOADED = 8
        const val MPV_EVENT_IDLE = 11
        const val MPV_EVENT_TICK = 14
        const val MPV_EVENT_CLIENT_MESSAGE = 16
        const val MPV_EVENT_VIDEO_RECONFIG = 17
        const val MPV_EVENT_AUDIO_RECONFIG = 18
        const val MPV_EVENT_SEEK = 20
        const val MPV_EVENT_PLAYBACK_RESTART = 21
        const val MPV_EVENT_PROPERTY_CHANGE = 22
        const val MPV_EVENT_QUEUE_OVERFLOW = 24
        const val MPV_EVENT_HOOK = 25
    }

    object MpvFormat {
        const val MPV_FORMAT_NONE = 0
        const val MPV_FORMAT_STRING = 1
        const val MPV_FORMAT_OSD_STRING = 2
        const val MPV_FORMAT_FLAG = 3
        const val MPV_FORMAT_INT64 = 4
        const val MPV_FORMAT_DOUBLE = 5
        const val MPV_FORMAT_NODE = 6
        const val MPV_FORMAT_NODE_ARRAY = 7
        const val MPV_FORMAT_NODE_MAP = 8
        const val MPV_FORMAT_BYTE_ARRAY = 9
    }

    private var handle: Long = nativeCreate(context)
    private val observers = CopyOnWriteArrayList<EventObserver>()
    private val logObservers = CopyOnWriteArrayList<LogObserver>()

    val isCreated: Boolean get() = handle != 0L

    fun init() {
        if (handle != 0L) nativeInit(handle)
    }

    fun destroy() {
        if (handle != 0L) {
            nativeDestroy(handle)
            handle = 0L
        }
    }

    fun attachSurface(surface: Surface) {
        if (handle != 0L) nativeAttachSurface(handle, surface)
    }

    fun detachSurface() {
        if (handle != 0L) nativeDetachSurface(handle)
    }

    fun command(cmd: Array<String>) {
        if (handle != 0L) nativeCommand(handle, cmd)
    }

    fun setOptionString(name: String, value: String): Int =
        if (handle != 0L) nativeSetOptionString(handle, name, value) else -1

    fun getPropertyInt(property: String): Int? =
        if (handle != 0L) nativeGetPropertyInt(handle, property) else null

    fun setPropertyInt(property: String, value: Int) {
        if (handle != 0L) nativeSetPropertyInt(handle, property, value)
    }

    fun getPropertyDouble(property: String): Double? =
        if (handle != 0L) nativeGetPropertyDouble(handle, property) else null

    fun setPropertyDouble(property: String, value: Double) {
        if (handle != 0L) nativeSetPropertyDouble(handle, property, value)
    }

    fun getPropertyBoolean(property: String): Boolean? =
        if (handle != 0L) nativeGetPropertyBoolean(handle, property) else null

    fun setPropertyBoolean(property: String, value: Boolean) {
        if (handle != 0L) nativeSetPropertyBoolean(handle, property, value)
    }

    fun getPropertyString(property: String): String? =
        if (handle != 0L) nativeGetPropertyString(handle, property) else null

    fun setPropertyString(property: String, value: String) {
        if (handle != 0L) nativeSetPropertyString(handle, property, value)
    }

    fun observeProperty(name: String, format: Int) {
        if (handle != 0L) nativeObserveProperty(handle, name, format)
    }

    fun addObserver(observer: EventObserver) {
        if (!observers.contains(observer)) observers.add(observer)
    }

    fun removeObserver(observer: EventObserver) {
        observers.remove(observer)
    }

    fun addLogObserver(observer: LogObserver) {
        if (!logObservers.contains(observer)) logObservers.add(observer)
    }

    fun removeLogObserver(observer: LogObserver) {
        logObservers.remove(observer)
    }

    @Keep
    fun onNativeEvent(eventId: Int) {
        observers.forEach { it.event(eventId) }
    }

    @Keep
    fun onNativeProperty(
        name: String?,
        format: Int,
        dbl: Double,
        i64: Long,
        flag: Boolean,
        str: String?,
    ) {
        if (name == null) return
        when (format) {
            MpvFormat.MPV_FORMAT_DOUBLE -> observers.forEach { it.eventProperty(name, dbl) }
            MpvFormat.MPV_FORMAT_INT64 -> observers.forEach { it.eventProperty(name, i64) }
            MpvFormat.MPV_FORMAT_FLAG -> observers.forEach { it.eventProperty(name, flag) }
            MpvFormat.MPV_FORMAT_STRING -> observers.forEach { it.eventProperty(name, str ?: "") }
            else -> observers.forEach { it.eventProperty(name) }
        }
    }

    @Keep
    fun onNativeLog(prefix: String?, level: Int, text: String?) {
        if (text == null) return
        logObservers.forEach { it.logMessage(prefix ?: "", level, text) }
    }

    companion object {
        private val nativeLoaded: Boolean =
            runCatching { System.loadLibrary("bplay_engine") }.isSuccess

        fun create(context: Context): MpvNative {
            if (!nativeLoaded) throw IllegalStateException("bplay_engine native library is unavailable")
            val lib = MpvNative(context.applicationContext)
            if (!lib.isCreated) throw IllegalStateException("mpv_create failed")
            return lib
        }
    }

    private external fun nativeCreate(context: Context): Long
    private external fun nativeInit(handle: Long)
    private external fun nativeDestroy(handle: Long)
    private external fun nativeAttachSurface(handle: Long, surface: Surface)
    private external fun nativeDetachSurface(handle: Long)
    private external fun nativeCommand(handle: Long, cmd: Array<String>)
    private external fun nativeSetOptionString(handle: Long, name: String, value: String): Int
    private external fun nativeGetPropertyInt(handle: Long, name: String): Int?
    private external fun nativeSetPropertyInt(handle: Long, name: String, value: Int): Int
    private external fun nativeGetPropertyDouble(handle: Long, name: String): Double?
    private external fun nativeSetPropertyDouble(handle: Long, name: String, value: Double): Int
    private external fun nativeGetPropertyBoolean(handle: Long, name: String): Boolean?
    private external fun nativeSetPropertyBoolean(handle: Long, name: String, value: Boolean): Int
    private external fun nativeGetPropertyString(handle: Long, name: String): String?
    private external fun nativeSetPropertyString(handle: Long, name: String, value: String): Int
    private external fun nativeObserveProperty(handle: Long, name: String, format: Int): Int
}
