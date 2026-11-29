package app.bplay.player

import android.content.Context
import app.bplay.data.AppPrefs

/**
 * Process-wide holder so the foreground playback service and the activity
 * share the same libmpv instance.
 */
object PlayerHolder {
    @Volatile
    private var instance: MpvController? = null

    /** True while an AppViewModel (and therefore an activity) is alive. */
    @Volatile
    var sessionActive: Boolean = false

    /** Queue navigation callbacks wired by the view model for the service. */
    @Volatile
    var onNext: (() -> Unit)? = null
    @Volatile
    var onPrev: (() -> Unit)? = null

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

    fun release() {
        synchronized(this) {
            instance?.release()
            instance = null
        }
    }
}
