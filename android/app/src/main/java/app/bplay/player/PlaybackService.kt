package app.bplay.player

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.SystemClock
import app.bplay.MainActivity
import app.bplay.R
import app.bplay.data.AppPrefs
import app.bplay.data.DisplayNames
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * Foreground media-playback service with a real Android [MediaSession] and
 * [Notification.MediaStyle] so active playback appears inside Android's system
 * Media Controls tray with:
 * - Smart Back/Previous (seeks to 0:00 if >3s in; tap again for previous item)
 * - Play / Pause + live scrubbable seek bar
 * - Next media
 * - Open app (tap notification body)
 * - Pop-out Picture-in-Picture player
 * - Close file (stops playback & clears Now Playing)
 */
class PlaybackService : Service() {

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var watchJob: Job? = null
    private var mediaSession: MediaSession? = null
    private var lastTitle = ""
    private var lastPaused: Boolean? = null
    private var lastDurationMs = -1L
    private var lastPrevTapMs = 0L

    override fun onCreate() {
        super.onCreate()
        active = true
        createChannel()
        initMediaSession()
    }

    private fun initMediaSession() {
        val session = MediaSession(this, "bplay_media_session")
        session.setCallback(object : MediaSession.Callback() {
            override fun onPlay() {
                PlayerHolder.peek()?.setPaused(false)
                syncNotificationNow()
            }

            override fun onPause() {
                PlayerHolder.peek()?.setPaused(true)
                syncNotificationNow()
            }

            override fun onSkipToNext() {
                triggerNext()
            }

            override fun onSkipToPrevious() {
                triggerSmartPrevious()
            }

            override fun onSeekTo(pos: Long) {
                PlayerHolder.peek()?.seekTo(pos / 1000.0)
                syncNotificationNow()
            }

            override fun onStop() {
                triggerCloseFile()
            }

            override fun onCustomAction(action: String, extras: Bundle?) {
                when (action) {
                    CUSTOM_PIP -> triggerPopOutPip()
                    CUSTOM_CLOSE -> triggerCloseFile()
                }
            }
        })
        session.isActive = true
        mediaSession = session
    }

    private fun triggerSmartPrevious() {
        val c = PlayerHolder.peek()
        val pos = c?.state?.value?.position ?: 0.0
        val now = SystemClock.elapsedRealtime()
        // First tap when >3s into a file restarts from 0:00; second tap within
        // 3.5s (or when already near the start) skips to the previous media.
        if (c != null && pos > 3.0 && (now - lastPrevTapMs) > 3_500L) {
            lastPrevTapMs = now
            c.seekTo(0.0)
            syncNotificationNow()
            return
        }
        lastPrevTapMs = 0L
        val prev = PlayerHolder.onPrev
        if (prev != null) prev() else sendBroadcast(Intent(ACTION_UI_PREV).setPackage(packageName))
    }

    private fun triggerNext() {
        val next = PlayerHolder.onNext
        if (next != null) next() else sendBroadcast(Intent(ACTION_UI_NEXT).setPackage(packageName))
    }

    private fun triggerPopOutPip() {
        val intent = Intent(this, PipLaunchActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION
        }
        runCatching { startActivity(intent) }
    }

    private fun triggerCloseFile() {
        val closeCb = PlayerHolder.onClose
        if (closeCb != null) {
            closeCb()
        } else {
            PlayerHolder.peek()?.stop()
            PlayerHolder.revokeTokens()
            sendBroadcast(Intent(ACTION_UI_CLOSE).setPackage(packageName))
        }
        stopSelf()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val controller = PlayerHolder.peek()
            ?: if (intent?.action == ACTION_START) {
                PlayerHolder.get(applicationContext, AppPrefs(applicationContext))
            } else {
                null
            }
        when (intent?.action) {
            ACTION_PLAY_PAUSE -> controller?.togglePause()
            ACTION_NEXT -> triggerNext()
            ACTION_PREV -> triggerSmartPrevious()
            ACTION_PIP -> triggerPopOutPip()
            ACTION_STOP -> {
                triggerCloseFile()
                return START_NOT_STICKY
            }
            else -> Unit
        }

        val state = controller?.state?.value
        updateMediaSession(state)
        startForegroundCompat(buildNotification(state))

        if (watchJob == null) {
            watchJob = scope.launch {
                while (true) {
                    val c = PlayerHolder.peek()
                    val s = c?.state?.value
                    if (s != null) {
                        val durMs = ((if (s.durationFix > 0.0) s.durationFix else s.duration) * 1000.0).toLong()
                        updateMediaSession(s)
                        if (s.title != lastTitle || s.paused != lastPaused || durMs != lastDurationMs) {
                            lastTitle = s.title
                            lastPaused = s.paused
                            lastDurationMs = durMs
                            notify(buildNotification(s))
                        }
                        if (s.ended && c.keepSessionOnEnd() != true) {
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

    private fun syncNotificationNow() {
        val s = PlayerHolder.peek()?.state?.value
        updateMediaSession(s)
        notify(buildNotification(s))
    }

    private fun updateMediaSession(state: PlayerUiState?) {
        val session = mediaSession ?: return
        val title = state?.title?.let { DisplayNames.humanize(it) }?.ifBlank { "BPlay" } ?: "BPlay"
        val subtitle = when {
            state == null -> "Preparing playback…"
            state.audioOnly || !state.hasVideo -> "BPlay · Audio"
            else -> "BPlay · Video"
        }
        val durSec = if (state != null) {
            if (state.durationFix > 0.0) state.durationFix else state.duration
        } else 0.0
        val durMs = (durSec * 1000.0).toLong().coerceAtLeast(0L)
        val posMs = ((state?.position ?: 0.0) * 1000.0).toLong().coerceAtLeast(0L)

        session.setMetadata(
            MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, title)
                .putString(MediaMetadata.METADATA_KEY_ARTIST, subtitle)
                .putLong(MediaMetadata.METADATA_KEY_DURATION, durMs)
                .build(),
        )

        val pbState = when {
            state == null -> PlaybackState.STATE_BUFFERING
            state.buffering -> PlaybackState.STATE_BUFFERING
            state.paused -> PlaybackState.STATE_PAUSED
            state.playing -> PlaybackState.STATE_PLAYING
            else -> PlaybackState.STATE_STOPPED
        }
        val speed = if (state?.paused == false) {
            val s = state.speed.toFloat().coerceAtLeast(0.25f)
            if (state.playBackward) -s else s
        } else 0f

        val actions = PlaybackState.ACTION_PLAY or
            PlaybackState.ACTION_PAUSE or
            PlaybackState.ACTION_PLAY_PAUSE or
            PlaybackState.ACTION_SKIP_TO_PREVIOUS or
            PlaybackState.ACTION_SKIP_TO_NEXT or
            PlaybackState.ACTION_SEEK_TO or
            PlaybackState.ACTION_STOP

        val stateBuilder = PlaybackState.Builder()
            .setActions(actions)
            .setState(pbState, posMs, speed)
            .addCustomAction(
                PlaybackState.CustomAction.Builder(
                    CUSTOM_PIP,
                    "Pop-out",
                    android.R.drawable.ic_menu_crop,
                ).build(),
            )
            .addCustomAction(
                PlaybackState.CustomAction.Builder(
                    CUSTOM_CLOSE,
                    "Close",
                    android.R.drawable.ic_menu_close_clear_cancel,
                ).build(),
            )
        session.setPlaybackState(stateBuilder.build())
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
        val targetClass = PlayerHolder.notificationTarget
        val openIntent = PendingIntent.getActivity(
            this, 0,
            Intent(this, targetClass).apply {
                action = MainActivity.ACTION_SHOW_PLAYER
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        fun serviceAction(action: String, iconRes: Int, title: String): Notification.Action {
            val pi = PendingIntent.getService(
                this, action.hashCode(),
                Intent(this, PlaybackService::class.java).setAction(action),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            return Notification.Action.Builder(Icon.createWithResource(this, iconRes), title, pi).build()
        }

        val pipIntent = PendingIntent.getActivity(
            this, ACTION_PIP.hashCode(),
            Intent(this, PipLaunchActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val pipAction = Notification.Action.Builder(
            Icon.createWithResource(this, android.R.drawable.ic_menu_crop),
            "Pop-out",
            pipIntent,
        ).build()

        val style = Notification.MediaStyle()
            .setShowActionsInCompactView(0, 1, 2)
        mediaSession?.sessionToken?.let { style.setMediaSession(it) }

        val title = state?.title?.let { DisplayNames.humanize(it) }?.ifBlank { "BPlay" } ?: "BPlay"
        val text = when {
            state == null -> "Preparing playback…"
            state.audioOnly || !state.hasVideo -> "Playing audio"
            else -> "Playing video"
        }

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        return builder
            .setSmallIcon(R.drawable.ic_stat_play)
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(openIntent)
            .setOngoing(state?.playing == true && state.paused == false)
            .setOnlyAlertOnce(true)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setStyle(style)
            .addAction(serviceAction(ACTION_PREV, android.R.drawable.ic_media_previous, "Previous"))
            .addAction(
                if (state?.paused == false)
                    serviceAction(ACTION_PLAY_PAUSE, android.R.drawable.ic_media_pause, "Pause")
                else
                    serviceAction(ACTION_PLAY_PAUSE, android.R.drawable.ic_media_play, "Play"),
            )
            .addAction(serviceAction(ACTION_NEXT, android.R.drawable.ic_media_next, "Next"))
            .addAction(pipAction)
            .addAction(serviceAction(ACTION_STOP, android.R.drawable.ic_menu_close_clear_cancel, "Close"))
            .build()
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
                description = "Media playback controls"
            }
            manager.createNotificationChannel(channel)
        }
    }

    override fun onDestroy() {
        active = false
        watchJob = null
        scope.cancel()
        mediaSession?.let {
            it.isActive = false
            it.release()
        }
        mediaSession = null
        if (!MainActivity.activityStarted && !PlayerHolder.hasActiveUi) {
            PlayerHolder.release()
        }
        super.onDestroy()
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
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
        const val ACTION_PIP = "app.bplay.PLAYBACK_PIP"
        const val ACTION_STOP = "app.bplay.PLAYBACK_STOP"
        const val ACTION_UI_NEXT = "app.bplay.UI_NEXT"
        const val ACTION_UI_PREV = "app.bplay.UI_PREV"
        const val ACTION_UI_CLOSE = "app.bplay.UI_CLOSE"
        private const val CUSTOM_PIP = "app.bplay.CUSTOM_PIP"
        private const val CUSTOM_CLOSE = "app.bplay.CUSTOM_CLOSE"
        private const val CHANNEL_ID = "playback"
        private const val NOTIFICATION_ID = 1001

        @Volatile
        var active: Boolean = false
            private set

        fun start(context: Context) {
            try {
                val intent = Intent(context.applicationContext, PlaybackService::class.java)
                    .setAction(ACTION_START)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.applicationContext.startForegroundService(intent)
                } else {
                    context.applicationContext.startService(intent)
                }
            } catch (_: Exception) {
            }
        }

        fun stop(context: Context) {
            try {
                context.applicationContext.stopService(
                    Intent(context.applicationContext, PlaybackService::class.java),
                )
            } catch (_: Exception) {
            }
        }
    }
}
