package app.bplay

import android.Manifest
import android.app.PictureInPictureParams
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.Rational
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.windowInsetsPadding
import app.bplay.ui.stableNavigationBars
import app.bplay.ui.stableSystemBars
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.height
import androidx.compose.ui.unit.dp
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextOverflow
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.bplay.data.Screen
import app.bplay.player.PlaybackService
import app.bplay.player.PlayerHolder
import app.bplay.ui.PlayerSurfaceOwner
import app.bplay.ui.stableStatusBars
import app.bplay.ui.screens.BrowserScreen
import app.bplay.ui.screens.HomeScreen
import app.bplay.ui.screens.LibraryScreen
import app.bplay.ui.screens.PersistentMiniPlayer
import app.bplay.ui.screens.PlayerScreen
import app.bplay.ui.screens.SettingsScreen
import app.bplay.ui.screens.ShareDialog
import app.bplay.ui.screens.SharesScreen
import app.bplay.ui.theme.BPlayTheme
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map

class MainActivity : ComponentActivity() {

    private val vm: AppViewModel by viewModels()
    private var pipMode by mutableStateOf(false)

    private val notificationPermission = registerForActivityResult(
        ActivityResultContracts.RequestPermission(),
    ) { }

    private val transportReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            when (intent?.action) {
                PlaybackService.ACTION_UI_NEXT -> vm.next()
                PlaybackService.ACTION_UI_PREV -> vm.prev()
                PlaybackService.ACTION_UI_CLOSE -> vm.leavePlayer()
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        handleIntent(intent)
        askForNotifications()
        setContent {
            val screen by vm.screen.collectAsStateWithLifecycle()
            val settings by vm.prefs.settings.collectAsStateWithLifecycle()
            val authRequest by vm.authRequest.collectAsStateWithLifecycle()
            val loadError by vm.loadError.collectAsStateWithLifecycle()
            val shareFix by vm.shareFix.collectAsStateWithLifecycle()
            val allShares by vm.shares.collectAsStateWithLifecycle()
            val resolvedIps by vm.resolvedIps.collectAsStateWithLifecycle()
            val mediaFlow = remember(vm) {
                vm.controller.state.map { it.mediaUrl.isNotBlank() }.distinctUntilChanged()
            }
            val queueFlow = remember(vm) {
                vm.queue.map { it.current != null }.distinctUntilChanged()
            }
            val mediaLoaded by mediaFlow.collectAsStateWithLifecycle(initialValue = false)
            val queueLoaded by queueFlow.collectAsStateWithLifecycle(initialValue = false)
            val snackbar = remember { SnackbarHostState() }
            var miniHidden by remember { mutableStateOf(false) }
            LaunchedEffect(screen, mediaLoaded) {
                if (screen == Screen.Player) miniHidden = false
            }
            LaunchedEffect(settings.persistentMiniPlayer) {
                if (settings.persistentMiniPlayer) miniHidden = false
            }
            val miniLoaded = mediaLoaded || queueLoaded
            val showMini = screen != Screen.Player &&
                settings.persistentMiniPlayer && miniLoaded && !miniHidden
            val miniDock = settings.miniPlayerDock

            LaunchedEffect(Unit) {
                vm.messages.collect { snackbar.showSnackbar(it) }
            }

            BPlayTheme(accent = settings.accent, textScale = settings.appTextScale) {
                PlayerSurfaceOwner(controller = vm.controller, screen = screen) {
                Box(
                    Modifier
                        .fillMaxSize()
                        .background(MaterialTheme.colorScheme.background),
                ) {
                    // Keep every screen's chrome inside the status and navigation
                    // bars, using the bars' full size even while they are hidden.
                    // Revealing them then overlays this gap instead of pushing the UI.
                    // The player is full-bleed; its own controls reserve the same gap.
                    // The persistent bar is a sibling of the screen area, so it
                    // shrinks the content instead of covering it.
                    Column(Modifier.fillMaxSize()) {
                        if (showMini && miniDock == "top") {
                            PersistentMiniPlayer(
                                vm = vm,
                                modifier = Modifier.windowInsetsPadding(stableStatusBars),
                                onClose = {
                                    vm.closePlayback()
                                    miniHidden = true
                                },
                                onHide = { miniHidden = true },
                                onOpen = { vm.showPlayer() },
                            )
                        }
                        Box(
                            Modifier
                                .fillMaxWidth()
                                .weight(1f)
                                .then(
                                    if (screen == Screen.Player) Modifier
                                    else Modifier.windowInsetsPadding(stableSystemBars),
                                ),
                        ) {
                            when (screen) {
                                Screen.Home -> HomeScreen(vm)
                                Screen.Library -> LibraryScreen(vm)
                                Screen.Shares -> SharesScreen(vm)
                                is Screen.Browser -> BrowserScreen(vm)
                                Screen.Settings -> SettingsScreen(vm)
                                Screen.Player -> PlayerScreen(
                                    vm = vm,
                                    inPip = pipMode,
                                    onEnterPip = { enterPip() },
                                    onBack = { vm.backFromPlayer() },
                                )
                            }
                        }
                        if (showMini && miniDock != "top") {
                            PersistentMiniPlayer(
                                vm = vm,
                                modifier = Modifier.windowInsetsPadding(stableNavigationBars),
                                onClose = {
                                    vm.closePlayback()
                                    miniHidden = true
                                },
                                onHide = { miniHidden = true },
                                onOpen = { vm.showPlayer() },
                            )
                        }
                    }
                    shareFix?.let { fix ->
                        AlertDialog(
                            onDismissRequest = { vm.dismissShareFix() },
                            title = { Text("Share not found") },
                            text = {
                                Column {
                                    Text(
                                        "This item points at a share that is no longer configured (${fix.oldId}). " +
                                            "Choose a share below, or add it again."
                                    )
                                    Spacer(Modifier.height(8.dp))
                                    allShares.forEach { s ->
                                        Card(
                                            modifier = Modifier
                                                .fillMaxWidth()
                                                .clickable { vm.remapShare(fix.oldId, s.id) },
                                            colors = CardDefaults.cardColors(
                                                containerColor = MaterialTheme.colorScheme.surfaceVariant,
                                            ),
                                        ) {
                                            Row(
                                                Modifier.padding(12.dp),
                                                verticalAlignment = Alignment.CenterVertically,
                                            ) {
                                                Text(
                                                    s.id,
                                                    style = MaterialTheme.typography.labelSmall,
                                                    color = MaterialTheme.colorScheme.primary,
                                                    modifier = Modifier.width(96.dp),
                                                    maxLines = 1,
                                                    overflow = TextOverflow.Ellipsis,
                                                )
                                                Column(Modifier.weight(1f)) {
                                                    Text(
                                                        s.name,
                                                        style = MaterialTheme.typography.bodyLarge,
                                                    )
                                                    Text(
                                                        buildString {
                                                            append(s.scheme).append("://").append(s.displayHost)
                                                            if (s.share.isNotBlank()) append('/').append(s.share)
                                                        },
                                                        style = MaterialTheme.typography.labelMedium,
                                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                                        maxLines = 1,
                                                    )
                                                    val ip = resolvedIps[s.id] ?: s.resolvedHost
                                                    if (ip != null) {
                                                        Text(
                                                            "IP: $ip",
                                                            style = MaterialTheme.typography.labelSmall,
                                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                                        )
                                                    }
                                                    if (!s.user.isNullOrBlank()) {
                                                        Text(
                                                            "User: ${s.user}",
                                                            style = MaterialTheme.typography.labelSmall,
                                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                                        )
                                                    }
                                                }
                                            }
                                        }
                                        Spacer(Modifier.height(6.dp))
                                    }
                                    Card(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .clickable { vm.beginShareFixAdd(fix.oldId) },
                                        colors = CardDefaults.cardColors(
                                            containerColor = MaterialTheme.colorScheme.surfaceVariant,
                                        ),
                                    ) {
                                        Row(
                                            Modifier.padding(12.dp),
                                            verticalAlignment = Alignment.CenterVertically,
                                        ) {
                                            Text(
                                                "+ Add share (recreate ${fix.oldId})",
                                                style = MaterialTheme.typography.bodyLarge,
                                                color = MaterialTheme.colorScheme.primary,
                                            )
                                        }
                                    }
                                }
                            },
                            confirmButton = {
                                TextButton(onClick = { vm.dismissShareFix() }) { Text("Cancel") }
                            },
                        )
                    }
                    loadError?.let { err ->
                        AlertDialog(
                            onDismissRequest = { vm.dismissLoadError() },
                            title = { Text(err.title) },
                            text = { Text(err.message) },
                            confirmButton = {
                                TextButton(onClick = { vm.dismissLoadError() }) { Text("OK") }
                            },
                            dismissButton = {
                                Row {
                                    if (err.shareId != null) {
                                        TextButton(onClick = { vm.checkShareSettings(err) }) {
                                            Text("Check Settings")
                                        }
                                    }
                                    TextButton(onClick = { vm.goBackFromLoadError() }) {
                                        Text("Go Back")
                                    }
                                }
                            },
                        )
                    }
                    authRequest?.let { pending ->
                        ShareDialog(
                            initial = pending.draft,
                            title = "Sign in to ${pending.draft.host}",
                            onTest = { draft, cb -> vm.testShare(draft, cb) },
                            onSave = { draft ->
                                vm.submitShareCredentials(draft) { _, msg -> vm.message(msg) }
                            },
                            onDismiss = { vm.dismissAuthRequest() },
                        )
                    }
                    SnackbarHost(
                        hostState = snackbar,
                        modifier = Modifier
                            .align(Alignment.BottomCenter)
                            .windowInsetsPadding(stableNavigationBars),
                    )
                }
                }
            }
        }
    }

    override fun onStart() {
        super.onStart()
        activityStarted = true
        PlayerHolder.registerShell("compose", MainActivity::class.java)
        PlayerHolder.onClose = { runOnUiThread { vm.leavePlayer() } }
        PlayerHolder.onPip = { runOnUiThread { vm.showPlayer(); enterPip() } }
        val filter = IntentFilter().apply {
            addAction(PlaybackService.ACTION_UI_NEXT)
            addAction(PlaybackService.ACTION_UI_PREV)
            addAction(PlaybackService.ACTION_UI_CLOSE)
        }
        ContextCompat.registerReceiver(
            this, transportReceiver, filter, ContextCompat.RECEIVER_NOT_EXPORTED,
        )
    }

    override fun onStop() {
        super.onStop()
        activityStarted = false
        val state = PlayerHolder.peek()?.state?.value
        val playing = state?.playing == true
        val s = vm.prefs.settings.value
        if (playing && !isFinishing) {
            if (s.pauseOnBackground) {
                PlayerHolder.peek()?.setPaused(true)
            } else if (s.playInBackground || s.pipOnBackground) {
                vm.startPlaybackService()
            }
        }
        if (playing && (s.pipOnBackground || s.autoPip) && !isInPictureInPictureMode) {
            enterPip()
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent)
    }

    override fun onDestroy() {
        runCatching { unregisterReceiver(transportReceiver) }
        PlayerHolder.unregisterShell("compose")
        if (isFinishing && !PlayerHolder.hasOtherShell("compose")) {
            vm.closePlayback()
        }
        super.onDestroy()
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration,
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        pipMode = isInPictureInPictureMode
        if (isInPictureInPictureMode) vm.startPlaybackService()
    }

    private fun enterPip() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val state = PlayerHolder.peek()?.state?.value
        val width = state?.videoWidth?.takeIf { it > 0 } ?: 16
        val height = state?.videoHeight?.takeIf { it > 0 } ?: 9
        val ratio = try {
            Rational(width, height)
        } catch (_: IllegalArgumentException) {
            Rational(16, 9)
        }
        val params = PictureInPictureParams.Builder()
            .setAspectRatio(ratio)
            .build()
        runCatching { enterPictureInPictureMode(params) }
    }

    private fun handleIntent(intent: Intent?) {
        intent ?: return
        when (intent.action) {
            ACTION_SHOW_PLAYER -> vm.showPlayer()
            ACTION_ENTER_PIP -> {
                vm.showPlayer()
                window.decorView.postDelayed({ enterPip() }, 120L)
            }
            ACTION_PLAY_URI -> {
                val uri = intent.getStringExtra(EXTRA_URI)
                if (!uri.isNullOrBlank()) {
                    vm.playUri(
                        uri,
                        intent.getStringExtra(EXTRA_TITLE).orEmpty(),
                        intent.getStringExtra(EXTRA_KIND) ?: "video",
                    )
                }
            }
            Intent.ACTION_VIEW -> {
                intent.data?.let { vm.openIncoming(it) }
            }
            Intent.ACTION_SEND -> {
                @Suppress("DEPRECATION")
                val uri: Uri? = intent.getParcelableExtra(Intent.EXTRA_STREAM)
                uri?.let { vm.openIncoming(it) }
            }
        }
    }

    private fun askForNotifications() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = ContextCompat.checkSelfPermission(
                this, Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED
            if (!granted) notificationPermission.launch(Manifest.permission.POST_NOTIFICATIONS)
        }
    }

    companion object {
        const val ACTION_SHOW_PLAYER = "app.bplay.SHOW_PLAYER"
        const val ACTION_ENTER_PIP = "app.bplay.ENTER_PIP"
        const val ACTION_PLAY_URI = "app.bplay.PLAY_URI"
        const val EXTRA_URI = "app.bplay.uri"
        const val EXTRA_TITLE = "app.bplay.title"
        const val EXTRA_KIND = "app.bplay.kind"

        @Volatile
        var activityStarted: Boolean = false
            private set
    }
}
