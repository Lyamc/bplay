package app.bplay.player

import android.app.Activity
import android.content.Intent
import android.os.Build
import android.os.Bundle
import app.bplay.MainActivity

/**
 * Ephemeral translucent trampoline launched from the media notification's
 * Pop-out action. Starting a fresh task/activity causes Android SystemUI
 * (including One UI on Android 12+) to collapse the notification shade, after
 * which we immediately hand off [MainActivity.ACTION_ENTER_PIP] to the active
 * player activity and finish.
 */
class PipLaunchActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            @Suppress("DEPRECATION")
            runCatching { sendBroadcast(Intent(Intent.ACTION_CLOSE_SYSTEM_DIALOGS)) }
        }
        val targetClass = PlayerHolder.notificationTarget
        val pipIntent = Intent(this, targetClass).apply {
            action = MainActivity.ACTION_ENTER_PIP
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_REORDER_TO_FRONT
        }
        runCatching { startActivity(pipIntent) }
        overridePendingTransition(0, 0)
        finish()
    }
}
