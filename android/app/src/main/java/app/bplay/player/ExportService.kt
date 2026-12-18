package app.bplay.player

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.Uri
import android.os.Build
import android.os.IBinder
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import app.bplay.MainActivity
import app.bplay.R
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

/**
 * Foreground service that runs clip exports independently of the Activity and
 * ViewModel lifecycle. Progress is published through [progress]; completion
 * messages are emitted through [events] for the active ViewModel to surface.
 */
class ExportService : Service() {

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var worker: ExportWorker? = null
    private var job: Job? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        active = this
        createChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_CANCEL -> {
                worker?.release()
                _progress.value = "Cancelling…"
                return START_NOT_STICKY
            }
            ACTION_START -> {
                val opts = optionsFrom(intent) ?: run {
                    Log.w(TAG, "export start ignored: malformed options")
                    stopSelf()
                    return START_NOT_STICKY
                }
                job?.cancel()
                worker?.release()
                startForegroundCompat(buildNotification("Preparing source"))
                _progress.value = "Preparing source"
                val exportWorker = ExportWorker(applicationContext)
                worker = exportWorker
                job = scope.launch {
                    var lastStatus = "Preparing source"
                    val result = exportWorker.export(opts) { status ->
                        lastStatus = status
                        _progress.value = status
                        runCatching { notify(buildNotification(status)) }
                    }
                    _progress.value = null
                    val message = result.fold(
                        onSuccess = {
                            Log.i(TAG, "export completed")
                            "Export saved"
                        },
                        onFailure = { error ->
                            val reason = error.message.orEmpty()
                            if (reason.equals("Export cancelled", ignoreCase = true)) {
                                Log.i(TAG, "export cancelled at $lastStatus")
                                "Export cancelled"
                            } else {
                                Log.w(TAG, "export failed at $lastStatus: $reason")
                                "Export failed: $reason"
                            }
                        },
                    )
                    if (worker === exportWorker) worker = null
                    _events.tryEmit(message)
                    runCatching {
                        ServiceCompat.stopForeground(this@ExportService, ServiceCompat.STOP_FOREGROUND_REMOVE)
                    }
                    stopSelf()
                }
                return START_NOT_STICKY
            }
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        job?.cancel()
        worker?.release()
        worker = null
        scope.cancel()
        if (active === this) active = null
        super.onDestroy()
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, "Export", NotificationManager.IMPORTANCE_LOW).apply {
                description = "Clip export progress"
                setShowBadge(false)
            },
        )
    }

    private fun startForegroundCompat(notification: android.app.Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun notify(notification: android.app.Notification) {
        val manager = getSystemService(NotificationManager::class.java) ?: return
        manager.notify(NOTIFICATION_ID, notification)
    }

    private fun buildNotification(status: String): android.app.Notification {
        val pct = Regex("(\\d{1,3})%").find(status)?.groupValues?.get(1)?.toIntOrNull()
        val open = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val cancel = PendingIntent.getService(
            this,
            1,
            Intent(this, ExportService::class.java).setAction(ACTION_CANCEL),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle("BPlay export")
            .setContentText(status)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setContentIntent(open)
            .addAction(android.R.drawable.ic_menu_close_clear_cancel, "Cancel", cancel)
        if (pct != null) {
            builder.setProgress(100, pct.coerceIn(0, 100), false)
        } else {
            builder.setProgress(0, 0, true)
        }
        return builder.build()
    }

    private fun optionsFrom(intent: Intent): ExportOptions? {
        val source = intent.getStringExtra(EXTRA_SOURCE)?.trim() ?: return null
        if (source.isEmpty()) return null
        val outputPath = intent.getStringExtra(EXTRA_OUTPUT_PATH).orEmpty()
        val outputUri = intent.getStringExtra(EXTRA_OUTPUT_URI)?.takeIf { it.isNotBlank() }?.let(Uri::parse)
        if (outputPath.isBlank() && outputUri == null) return null
        val crop = if (intent.getBooleanExtra(EXTRA_HAS_CROP, false)) {
            CropRegion(
                x = intent.getIntExtra(EXTRA_CROP_X, 0),
                y = intent.getIntExtra(EXTRA_CROP_Y, 0),
                width = intent.getIntExtra(EXTRA_CROP_W, 0),
                height = intent.getIntExtra(EXTRA_CROP_H, 0),
            )
        } else {
            null
        }
        return ExportOptions(
            sourceUrl = source,
            outputPath = outputPath,
            outputUri = outputUri,
            start = if (intent.getBooleanExtra(EXTRA_HAS_START, false)) intent.getDoubleExtra(EXTRA_START, 0.0) else null,
            end = if (intent.getBooleanExtra(EXTRA_HAS_END, false)) intent.getDoubleExtra(EXTRA_END, 0.0) else null,
            reencode = intent.getBooleanExtra(EXTRA_REENCODE, false),
            crop = crop,
            videoBitrateKbps = if (intent.hasExtra(EXTRA_VIDEO_BITRATE)) intent.getIntExtra(EXTRA_VIDEO_BITRATE, 0) else null,
            audioBitrateKbps = intent.getIntExtra(EXTRA_AUDIO_BITRATE, 128),
            preferredVideoEncoder = intent.getStringExtra(EXTRA_PREFERRED_ENCODER),
        )
    }

    companion object {
        private const val TAG = "BPlayExport"
        private const val CHANNEL_ID = "bplay_export"
        private const val NOTIFICATION_ID = 0xE401
        private const val ACTION_START = "app.bplay.export.START"
        private const val ACTION_CANCEL = "app.bplay.export.CANCEL"
        private const val EXTRA_SOURCE = "source"
        private const val EXTRA_OUTPUT_PATH = "output_path"
        private const val EXTRA_OUTPUT_URI = "output_uri"
        private const val EXTRA_HAS_START = "has_start"
        private const val EXTRA_START = "start"
        private const val EXTRA_HAS_END = "has_end"
        private const val EXTRA_END = "end"
        private const val EXTRA_REENCODE = "reencode"
        private const val EXTRA_HAS_CROP = "has_crop"
        private const val EXTRA_CROP_X = "crop_x"
        private const val EXTRA_CROP_Y = "crop_y"
        private const val EXTRA_CROP_W = "crop_w"
        private const val EXTRA_CROP_H = "crop_h"
        private const val EXTRA_VIDEO_BITRATE = "video_bitrate"
        private const val EXTRA_AUDIO_BITRATE = "audio_bitrate"
        private const val EXTRA_PREFERRED_ENCODER = "preferred_encoder"

        @Volatile
        private var active: ExportService? = null

        private val _progress = MutableStateFlow<String?>(null)
        val progress: StateFlow<String?> = _progress.asStateFlow()

        private val _events = MutableSharedFlow<String>(extraBufferCapacity = 4)
        val events: SharedFlow<String> = _events.asSharedFlow()

        private fun Intent.putOptions(opts: ExportOptions): Intent {
            putExtra(EXTRA_SOURCE, opts.sourceUrl)
            putExtra(EXTRA_OUTPUT_PATH, opts.outputPath)
            opts.outputUri?.let { putExtra(EXTRA_OUTPUT_URI, it.toString()) }
            opts.start?.let { putExtra(EXTRA_HAS_START, true); putExtra(EXTRA_START, it) }
            opts.end?.let { putExtra(EXTRA_HAS_END, true); putExtra(EXTRA_END, it) }
            putExtra(EXTRA_REENCODE, opts.reencode)
            opts.crop?.let {
                putExtra(EXTRA_HAS_CROP, true)
                putExtra(EXTRA_CROP_X, it.x)
                putExtra(EXTRA_CROP_Y, it.y)
                putExtra(EXTRA_CROP_W, it.width)
                putExtra(EXTRA_CROP_H, it.height)
            }
            opts.videoBitrateKbps?.let { putExtra(EXTRA_VIDEO_BITRATE, it) }
            putExtra(EXTRA_AUDIO_BITRATE, opts.audioBitrateKbps)
            opts.preferredVideoEncoder?.let { putExtra(EXTRA_PREFERRED_ENCODER, it) }
            return this
        }

        fun start(context: Context, opts: ExportOptions, preferredEncoder: String? = null) {
            val intent = Intent(context, ExportService::class.java)
                .setAction(ACTION_START)
                .putOptions(
                    if (preferredEncoder == null) opts else opts.copy(preferredVideoEncoder = preferredEncoder)
                )
            ContextCompat.startForegroundService(context, intent)
        }

        fun cancel(context: Context) {
            val service = active
            if (service != null) {
                service.worker?.release()
                _progress.value = "Cancelling…"
            } else {
                runCatching {
                    context.startService(Intent(context, ExportService::class.java).setAction(ACTION_CANCEL))
                }
            }
        }
    }
}
