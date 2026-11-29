package app.bplay.player

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import app.bplay.MainActivity
import app.bplay.data.DisplayNames
import app.bplay.R
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * Foreground media-playback service. It keeps the process (and therefore the
 * libmpv instance) alive while the app is backgrounded with audio-only
 * playback or picture-in-picture, and exposes transport controls in the
 * notification.
 */
class PlaybackService : Service() {

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var watchJob: Job? = null
    private var lastTitle = ""
    private var lastPaused = false

    override fun onCreate() {
        super.onCreate()
        active = true
        createChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val controller = PlayerHolder.peek()
        when (intent?.action) {
            ACTION_PLAY_PAUSE -> controller?.togglePause()
            ACTION_NEXT -> {
                val next = PlayerHolder.onNext
                if (next != null) next() else sendBroadcast(Intent(ACTION_UI_NEXT).setPackage(packageName))
            }
            ACTION_PREV -> {
                val prev = PlayerHolder.onPrev
                if (prev != null) prev() else sendBroadcast(Intent(ACTION_UI_PREV).setPackage(packageName))
            }
            ACTION_STOP -> {
                controller?.stop()
                stopSelf()
                return START_NOT_STICKY
            }
            else -> Unit
        }

        startForegroundCompat(buildNotification(controller?.state?.value))

        if (watchJob == null) {
            watchJob = scope.launch {
                while (true) {
                    val c = PlayerHolder.peek()
                    val s = c?.state?.value
                    if (s != null) {
                        val paused = s.paused
                        if (s.title != lastTitle || paused != lastPaused) {
                            lastTitle = s.title
                            lastPaused = paused
                            notify(buildNotification(s))
                        }
                        if (s.ended && c?.keepSessionOnEnd() != true) {
                            notify(buildNotification(s.copy(playing = false)))
                            stopSelf()
                            break
                        }
                    }
                    if (c == null) break
                    delay(1000)
                }
            }
        }
        return START_NOT_STICKY
    }

    private fun startForegroundCompat(n: Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                n,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
            )
        } else {
            startForeground(NOTIFICATION_ID, n)
        }
    }

    private fun notify(n: Notification) {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.notify(NOTIFICATION_ID, n)
    }

    private fun buildNotification(state: PlayerUiState?): Notification {
        val openIntent = PendingIntent.getActivity(
            this, 0,
            Intent(this, MainActivity::class.java).apply {
                action = MainActivity.ACTION_SHOW_PLAYER
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        fun action(action: String, icon: Int, title: String): NotificationCompat.Action {
            val pi = PendingIntent.getService(
                this, action.hashCode(),
                Intent(this, PlaybackService::class.java).setAction(action),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            return NotificationCompat.Action(icon, title, pi)
        }

        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_play)
            .setContentTitle(state?.title?.let { DisplayNames.humanize(it) }?.ifBlank { "bplay" } ?: "bplay")
            .setContentText(
                if (state == null) "Preparing playback…"
                else if (state.audioOnly) "Playing audio" else "Playing video",
            )
            .setContentIntent(openIntent)
            .setOngoing(state?.playing == true)
            .setOnlyAlertOnce(true)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .addAction(action(ACTION_PREV, android.R.drawable.ic_media_previous, "Previous"))
            .addAction(
                if (state?.paused == false)
                    action(ACTION_PLAY_PAUSE, android.R.drawable.ic_media_pause, "Pause")
                else
                    action(ACTION_PLAY_PAUSE, android.R.drawable.ic_media_play, "Play"),
            )
            .addAction(action(ACTION_NEXT, android.R.drawable.ic_media_next, "Next"))
            .addAction(action(ACTION_STOP, android.R.drawable.ic_menu_close_clear_cancel, "Stop"))

        return builder.build()
    }

    private fun createChannel() {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (manager.getNotificationChannel(CHANNEL_ID) == null) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                getString(R.string.channel_playback),
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                setShowBadge(false)
                description = "Playback controls"
            }
            manager.createNotificationChannel(channel)
        }
    }

    override fun onDestroy() {
        active = false
        watchJob = null
        scope.cancel()
        if (!MainActivity.activityStarted && !PlayerHolder.sessionActive) {
            PlayerHolder.release()
        }
        super.onDestroy()
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // The user swiped the app away from Recents — stop playback for good.
        PlayerHolder.peek()?.stop()
        PlayerHolder.sessionActive = false
        PlayerHolder.release()
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    override fun onBind(intent: Intent?): IBinder? = null

    companion object {
        const val ACTION_START = "app.bplay.PLAYBACK_START"
        const val ACTION_PLAY_PAUSE = "app.bplay.PLAYBACK_PLAY_PAUSE"
        const val ACTION_NEXT = "app.bplay.PLAYBACK_NEXT"
        const val ACTION_PREV = "app.bplay.PLAYBACK_PREV"
        const val ACTION_STOP = "app.bplay.PLAYBACK_STOP"
        const val ACTION_UI_NEXT = "app.bplay.UI_NEXT"
        const val ACTION_UI_PREV = "app.bplay.UI_PREV"
        private const val CHANNEL_ID = "playback"
        private const val NOTIFICATION_ID = 1001

        @Volatile
        var active: Boolean = false
            private set
    }
}
