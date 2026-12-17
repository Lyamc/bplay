package app.bplay.ui.screens

import android.app.Activity
import android.content.Context
import android.os.SystemClock
import android.view.WindowManager
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.windowInsetsPadding
import app.bplay.data.DisplayNames
import app.bplay.ui.PlayerSurfaceSlot
import app.bplay.player.HdrMapping
import app.bplay.player.PlayerChips
import app.bplay.player.Stereo3d
import app.bplay.ui.stableNavigationBars
import app.bplay.ui.stableSystemBars
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.AspectRatio
import androidx.compose.material.icons.filled.Audiotrack
import androidx.compose.material.icons.filled.Folder
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.LockOpen
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Movie
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PhotoCamera
import androidx.compose.material.icons.filled.PictureInPictureAlt
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.QueueMusic
import androidx.compose.material.icons.filled.Repeat
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.outlined.Star
import androidx.compose.material.icons.filled.SkipNext
import androidx.compose.material.icons.filled.SkipPrevious
import androidx.compose.material.icons.filled.Speed
import androidx.compose.material.icons.filled.Subtitles
import androidx.compose.material.icons.filled.Timer
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Slider
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.bplay.AppViewModel
import app.bplay.data.DelayScope
import app.bplay.data.Delays
import app.bplay.data.LocalMedia
import app.bplay.player.AspectRatio
import app.bplay.player.ChapterMark
import app.bplay.player.PlayerUiState
import app.bplay.ui.components.SeekBar
import app.bplay.ui.components.formatTime
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.util.Locale
import kotlin.math.abs
import kotlin.math.log2

@Composable
fun PlayerScreen(
    vm: AppViewModel,
    inPip: Boolean,
    onEnterPip: () -> Unit,
    onBack: () -> Unit,
) {
    val controller = vm.controller
    val state by controller.state.collectAsStateWithLifecycle()
    val queue by vm.queue.collectAsStateWithLifecycle()
    val subtitles by vm.subtitles.collectAsStateWithLifecycle()
    val resume by vm.resumePrompt.collectAsStateWithLifecycle()
    val settings by vm.prefs.settings.collectAsStateWithLifecycle()
    val abCompare by vm.abCompare.collectAsStateWithLifecycle()

    val context = LocalContext.current
    val activity = context as? Activity
    val scope = rememberCoroutineScope()

    var controlsVisible by remember { mutableStateOf(true) }
    var locked by remember { mutableStateOf(false) }
    var lockBadgeVisible by remember { mutableStateOf(false) }
    var hint by remember { mutableStateOf<String?>(null) }
    var hintOnLeft by remember { mutableStateOf(true) }
    var scrubPreview by remember { mutableStateOf<Double?>(null) }
    var brightness by remember { mutableStateOf(0.5f) }

    var videoMenu by remember { mutableStateOf(false) }
    var subMenu by remember { mutableStateOf(false) }
    var audioMenu by remember { mutableStateOf(false) }
    var speedMenu by remember { mutableStateOf(false) }
    var aspectMenu by remember { mutableStateOf(false) }
    var moreMenu by remember { mutableStateOf(false) }
    var quickMenu by remember { mutableStateOf(false) }
    var sleepMenu by remember { mutableStateOf(false) }
    var abMenu by remember { mutableStateOf(false) }
    var showUrlDialog by remember { mutableStateOf(false) }
    var urlInput by remember { mutableStateOf("") }
    var showDelayDialog by remember { mutableStateOf(false) }
    var showSpeedPitchDialog by remember { mutableStateOf(false) }
    var delayScope by remember { mutableStateOf(DelayScope.File) }
    val effectiveDelays = remember { mutableStateOf(vm.currentDelays()) }
    LaunchedEffect(showDelayDialog) { if (showDelayDialog) effectiveDelays.value = vm.currentDelays() }

    var sleepAt by remember { mutableStateOf(0L) }
    var sleepLabel by remember { mutableStateOf("") }

    var lastTap by remember { mutableStateOf(0L) }
    var lastTapX by remember { mutableStateOf(0f) }
    var pendingTap by remember { mutableStateOf(0L) }

    BackHandler {
        if (locked) {
            lockBadgeVisible = true
            hint = "Controls locked · tap Unlock"
            hintOnLeft = true
        } else {
            onBack()
        }
    }

    // Immersive playback surface
    DisposableEffect(Unit) {
        val window = activity?.window
        val insets = window?.let { WindowCompat.getInsetsController(it, it.decorView) }
        insets?.hide(WindowInsetsCompat.Type.systemBars())
        insets?.systemBarsBehavior =
            WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        val previousKeepOn = window?.attributes?.flags ?: 0
        window?.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        brightness = window?.attributes?.screenBrightness?.takeIf { it >= 0f } ?: 0.5f
        onDispose {
            insets?.show(WindowInsetsCompat.Type.systemBars())
            if (window != null && (previousKeepOn and WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) == 0) {
                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }
            val attrs = window?.attributes ?: return@onDispose
            attrs.screenBrightness = WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
            window.attributes = attrs
        }
    }

    // Auto-hide controls (keep them visible when gesture controls are disabled
    // so taps/swipes in the player do nothing unexpected).
    LaunchedEffect(controlsVisible, state.paused, locked, settings.gesturePlayerControls) {
        if (controlsVisible && !state.paused && !locked && settings.gesturePlayerControls) {
            delay(4200)
            controlsVisible = false
        }
    }

    // Auto-hide Jellyfin-style unlock pill when controls are locked
    LaunchedEffect(locked, lockBadgeVisible) {
        if (locked && lockBadgeVisible) {
            delay(2500)
            lockBadgeVisible = false
        }
    }

    // Progress persistence
    LaunchedEffect(state.playing, state.paused) {
        if (state.paused) vm.saveProgress()
        while (true) {
            delay(5000)
            val s = controller.state.value
            if (s.playing && !s.paused) vm.saveProgress()
        }
    }

    // Single tap: toggle controls after the double-tap window
    LaunchedEffect(pendingTap) {
        val token = pendingTap
        if (token != 0L) {
            delay(280)
            if (pendingTap == token) {
                controlsVisible = !controlsVisible
                pendingTap = 0L
            }
        }
    }

    // Hide the resume offer if it is left alone. Resume still applies when
    // tapped before the timeout.
    LaunchedEffect(resume) {
        if (resume != null) {
            delay(3_000)
            vm.dismissResume()
        }
    }

    LaunchedEffect(hint) {
        if (hint != null) {
            delay(900)
            hint = null
        }
    }

    LaunchedEffect(sleepAt) {
        if (sleepAt <= 0L) {
            sleepLabel = ""
            return@LaunchedEffect
        }
        while (true) {
            val left = sleepAt - SystemClock.elapsedRealtime()
            if (left <= 0) {
                controller.setPaused(true)
                sleepAt = 0
                sleepLabel = ""
                vm.message("Sleep timer: paused")
                break
            }
            val secs = (left / 1000).toInt()
            sleepLabel = String.format(Locale.US, "%d:%02d", secs / 60, secs % 60)
            delay(500)
        }
    }

    val extSubPicker = rememberLauncherForActivityResult(
        ActivityResultContracts.OpenDocument(),
    ) { uri ->
        if (uri != null) {
            scope.launch {
                val pfd = LocalMedia.openFd(context, uri)
                if (pfd != null) {
                    val name = LocalMedia.displayName(context, uri) ?: "subtitle"
                    val fd = pfd.detachFd()
                    controller.addSubtitle("bpfd://$fd", select = true)
                    vm.message("Subtitle added: $name")
                } else {
                    vm.message("Could not read subtitle")
                }
            }
        }
    }

    fun setBrightness(value: Float) {
        val act = activity ?: return
        val next = value.coerceIn(0.02f, 1f)
        brightness = next
        val attrs = act.window.attributes
        attrs.screenBrightness = next
        act.window.attributes = attrs
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black),
    ) {
        if (state.available) {
            PlayerSurfaceSlot(Modifier.fillMaxSize())
            // Cover the persistent SurfaceView until the new item actually renders
            // its first frame, preventing any flash of the previous show's last frame.
            if (!state.frameReady && !state.audioOnly && state.error == null) {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .background(Color.Black),
                    contentAlignment = Alignment.Center,
                ) {
                    CircularProgressIndicator(
                        modifier = Modifier.size(42.dp),
                        color = MaterialTheme.colorScheme.primary,
                    )
                }
            }
            if (state.audioOnly) {
                MusicDisplay(
                    settings = settings,
                    title = DisplayNames.humanize(
                        state.title.ifBlank { queue.current?.title ?: "" },
                    ),
                    coverUrl = queue.current?.uri,
                    coverFile = vm.nowPlayingThumbnail(),
                    lyrics = vm.lyrics.collectAsStateWithLifecycle().value,
                    position = { controller.state.value.position },
                    playing = state.playing && !state.paused,
                )
            }
        }

        if (!state.available) {
            Column(
                modifier = Modifier
                    .align(Alignment.Center)
                    .padding(32.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Text("Playback engine unavailable", style = MaterialTheme.typography.titleMedium)
                Spacer(Modifier.height(8.dp))
                Text(
                    state.error ?: "libmpv failed to initialise",
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                Spacer(Modifier.height(16.dp))
                TextButton(onClick = onBack) { Text("Go back") }
            }
        }

        // Gesture layer
        if (!inPip && state.available && settings.gesturePlayerControls) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .pointerInput(locked) {
                        awaitEachGesture {
                            // Ignore touches already consumed by child controls
                            // (notably the seek bar). Otherwise a scrub triggers
                            // two seeks: the SeekBar's exact one and this layer's
                            // relative one, whose stale start snaps to the end.
                            val down = awaitFirstDown(requireUnconsumed = true)
                            if (locked) {
                                // While locked, block all swipe/seek/volume/brightness gestures;
                                // a simple tap briefly reveals the Unlock pill.
                                val downAt = SystemClock.uptimeMillis()
                                var dragged = false
                                val slop = 18.dp.toPx()
                                while (true) {
                                    val ev = awaitPointerEvent()
                                    val pressed = ev.changes.filter { it.pressed }
                                    if (pressed.isEmpty()) break
                                    if ((pressed.first().position - down.position).getDistance() > slop) {
                                        dragged = true
                                    }
                                    ev.changes.forEach { it.consume() }
                                }
                                if (!dragged && SystemClock.uptimeMillis() - downAt < 360) {
                                    lockBadgeVisible = !lockBadgeVisible
                                }
                                return@awaitEachGesture
                            }
                            val start = down.position
                            // Don't hijack the Android gesture-navigation bar:
                            // swipes starting at the very bottom (or top) edge
                            // belong to the system (reveal nav buttons / status
                            // bar), not to volume/brightness/seek here.
                            val edge = 44.dp.toPx()
                            if (start.y > size.height - edge || start.y < edge) {
                                return@awaitEachGesture
                            }
                            val downAt = SystemClock.uptimeMillis()
                            var mode = 0 // 1 seek, 2 volume, 3 brightness, 4 zoom
                            var accX = 0f
                            var accY = 0f
                            var scrubStart = controller.state.value.position
                            var volStart = controller.state.value.volume
                            var brightStart = brightness
                            var zoomStart = controller.state.value.zoom
                            var pinchStart = 0f
                            var moved = false
                            val slop = 18.dp.toPx()

                            while (true) {
                                val event = awaitPointerEvent()
                                val pressed = event.changes.filter { it.pressed }
                                if (pressed.isEmpty()) break

                                if (event.changes.size >= 2) {
                                    val a = event.changes[0].position
                                    val b = event.changes[1].position
                                    val dist = (a - b).getDistance().coerceAtLeast(1f)
                                    if (pinchStart == 0f) {
                                        pinchStart = dist
                                        mode = 4
                                        zoomStart = controller.state.value.zoom
                                    }
                                    val factor = dist / pinchStart
                                    val target = (zoomStart + log2(factor)).coerceIn(-1.0, 3.0)
                                    controller.setVideoZoom(target)
                                    hint = "Zoom ${(Math.pow(2.0, target) * 100).toInt()}%"
                                    hintOnLeft = false
                                    moved = true
                                    event.changes.forEach { it.consume() }
                                    continue
                                }

                                val change = event.changes.first()
                                val dx = change.position.x - change.previousPosition.x
                                val dy = change.position.y - change.previousPosition.y
                                accX += dx
                                accY += dy

                                if (mode == 0 && (abs(accX) > slop || abs(accY) > slop)) {
                                    moved = true
                                    mode = when {
                                        abs(accX) > abs(accY) -> 1
                                        start.x < size.width / 2f -> 3
                                        else -> 2
                                    }
                                    scrubStart = controller.state.value.position
                                    volStart = controller.state.value.volume
                                    brightStart = brightness
                                }

                                when (mode) {
                                    1 -> {
                                        val dur = controller.state.value.duration
                                        if (dur > 0) {
                                            val target = (scrubStart + accX / size.width * dur)
                                                .coerceIn(0.0, dur)
                                            scrubPreview = target
                                            hint = formatTime(target)
                                            hintOnLeft = true
                                        }
                                    }
                                    2 -> {
                                        val v = (volStart - accY / size.height * 120)
                                            .coerceIn(0.0, 150.0)
                                        controller.setVolume(v)
                                        hint = "Volume ${v.toInt()}%"
                                        hintOnLeft = false
                                    }
                                    3 -> {
                                        val target = brightStart - accY / size.height * 1.2f
                                        setBrightness(target)
                                        hint = "Brightness ${(brightness * 100).toInt()}%"
                                        hintOnLeft = true
                                    }
                                }

                                if (change.pressed) {
                                    change.consume()
                                }
                            }

                            val upAt = SystemClock.uptimeMillis()
                            when (mode) {
                                1 -> {
                                    scrubPreview?.let { controller.seekTo(it) }
                                    scrubPreview = null
                                }
                                4 -> Unit
                                0 -> {
                                    if (!moved && upAt - downAt < 320) {
                                        val now = SystemClock.uptimeMillis()
                                        val step = settings.seekStep.toDouble()
                                        if (now - lastTap < 340 && abs(start.x - lastTapX) < size.width * 0.45f) {
                                            lastTap = 0
                                            pendingTap = 0
                                            val mode = settings.seekMode
                                            if (start.x < size.width / 2f) {
                                                if (mode == "chapter") {
                                                    if (!controller.seekChapter(-1)) controller.seekRelative(-step, "keyframe")
                                                } else controller.seekRelative(-step, mode)
                                                hint = if (mode == "chapter") "⟨ chapter" else "−${settings.seekStep}s"
                                                hintOnLeft = true
                                            } else {
                                                if (mode == "chapter") {
                                                    if (!controller.seekChapter(1)) controller.seekRelative(step, "keyframe")
                                                } else controller.seekRelative(step, mode)
                                                hint = if (mode == "chapter") "chapter ⟩" else "+${settings.seekStep}s"
                                                hintOnLeft = false
                                            }
                                        } else {
                                            lastTap = now
                                            lastTapX = start.x
                                            pendingTap = now
                                        }
                                    }
                                }
                            }
                            if (mode != 1) scrubPreview = null
                        }
                    },
            )
        }

        // Buffering
        if (state.buffering && state.playing) {
            CircularProgressIndicator(
                modifier = Modifier
                    .align(Alignment.Center)
                    .size(42.dp),
                color = MaterialTheme.colorScheme.primary,
            )
        }

        // Gesture hint
        AnimatedVisibility(
            visible = hint != null,
            enter = fadeIn(),
            exit = fadeOut(),
            modifier = Modifier
                .align(if (hintOnLeft) Alignment.CenterStart else Alignment.CenterEnd)
                .padding(horizontal = 28.dp),
        ) {
            Surface(
                color = Color.Black.copy(alpha = 0.62f),
                shape = RoundedCornerShape(12.dp),
            ) {
                Text(
                    text = hint.orEmpty(),
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 10.dp),
                    style = MaterialTheme.typography.titleMedium,
                    color = Color.White,
                )
            }
        }

        // Jellyfin-style floating Unlock pill (auto-hides after 2.5s; tap anywhere to reveal)
        AnimatedVisibility(
            visible = locked && lockBadgeVisible,
            enter = fadeIn(),
            exit = fadeOut(),
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .windowInsetsPadding(stableNavigationBars.only(WindowInsetsSides.Bottom))
                .padding(bottom = 22.dp),
        ) {
            Surface(
                onClick = {
                    locked = false
                    lockBadgeVisible = false
                    controlsVisible = true
                },
                color = Color.Black.copy(alpha = 0.78f),
                shape = RoundedCornerShape(24.dp),
            ) {
                Row(
                    modifier = Modifier.padding(horizontal = 18.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Icon(
                        Icons.Filled.Lock,
                        contentDescription = "Unlock controls",
                        tint = Color(0xFFFFC65C),
                        modifier = Modifier.size(18.dp),
                    )
                    Text(
                        "Unlock",
                        color = Color.White,
                        style = MaterialTheme.typography.labelLarge,
                    )
                }
            }
        }

        // Resume prompt. The close control stays in the row; the label and
        // actions wrap beside it so a long time cannot push the button off.
        if (!inPip && resume != null) {
            Surface(
                color = Color.Black.copy(alpha = 0.72f),
                shape = RoundedCornerShape(10.dp),
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .windowInsetsPadding(
                        stableSystemBars.only(
                            WindowInsetsSides.Horizontal + WindowInsetsSides.Bottom,
                        ),
                    )
                    .padding(
                        start = 12.dp,
                        end = 12.dp,
                        bottom = if (controlsVisible && !locked) 190.dp else 28.dp,
                    ),
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier.padding(start = 14.dp, top = 2.dp, bottom = 2.dp),
                ) {
                    Column(Modifier.weight(1f)) {
                        Text(
                            "Resume from ${formatTime(resume!!.position)}",
                            style = MaterialTheme.typography.bodyMedium,
                            color = Color.White,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            TextButton(onClick = { vm.applyResume() }) { Text("Resume") }
                            TextButton(onClick = { vm.dismissResume() }) { Text("Play from start") }
                        }
                    }
                    IconButton(onClick = { vm.dismissResume() }) {
                        Text("✕", color = Color.White)
                    }
                }
            }
        }

        // End-of-video decision buttons ("ask" mode)
        if (!inPip && state.ended && settings.endAction == "ask") {
            Surface(
                color = Color.Black.copy(alpha = 0.86f),
                shape = RoundedCornerShape(14.dp),
                modifier = Modifier
                    .align(Alignment.Center)
                    .padding(24.dp),
            ) {
                Column(
                    horizontalAlignment = Alignment.CenterHorizontally,
                    modifier = Modifier.padding(20.dp),
                ) {
                    Text("Video finished", style = MaterialTheme.typography.titleMedium,
                        color = Color.White)
                    Spacer(Modifier.height(4.dp))
                    Text(
                        DisplayNames.humanize(queue.current?.title.orEmpty()),
                        style = MaterialTheme.typography.bodySmall,
                        color = Color.White.copy(alpha = 0.7f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Spacer(Modifier.height(12.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        TextButton(onClick = { vm.replayCurrent() }) { Text("Replay") }
                        if (queue.hasNext) {
                            TextButton(onClick = { vm.next() }) { Text("Next") }
                        }
                        TextButton(onClick = {
                            controller.setLoopFile(true)
                            vm.replayCurrent()
                        }) { Text("Loop") }
                    }
                    TextButton(onClick = onBack) { Text("Done") }
                }
            }
        }

        if (controlsVisible && !locked && !inPip) {
            PlayerControls(
                vm = vm,
                castEnabled = settings.castEnabled,
                state = state,
                chapter = currentChapter(state.chapters, state.position),
                hasNext = queue.hasNext,
                hasPrev = queue.hasPrev,
                onBack = onBack,
                onOpenDirectory = { vm.openCurrentMediaDirectory() },
                onToggleVisible = { controlsVisible = !controlsVisible },
                onLock = {
                    locked = true
                    controlsVisible = false
                    lockBadgeVisible = true
                },
                onEnterPip = onEnterPip,
                scrubPreview = scrubPreview,
                sleepLabel = sleepLabel,
                videoMenuOpen = videoMenu,
                setVideoMenu = { videoMenu = it },
                subMenuOpen = subMenu,
                setSubMenu = { subMenu = it },
                audioMenuOpen = audioMenu,
                setAudioMenu = { audioMenu = it },
                onShowTrackHint = { msg ->
                    hint = msg
                    hintOnLeft = true
                },
                speedMenuOpen = speedMenu,
                setSpeedMenu = { speedMenu = it },
                aspectMenuOpen = aspectMenu,
                setAspectMenu = { aspectMenu = it },
                moreMenuOpen = moreMenu,
                setMoreMenu = { moreMenu = it },
                quickMenuOpen = quickMenu,
                setQuickMenu = { quickMenu = it },
                profiles = vm.profiles(),
                activeProfile = settings.profile,
                onApplyProfile = { vm.applyProfile(it) },
                onOpenSettings = { vm.openSettingsFromPlayer() },
                abCompare = abCompare,
                onToggleAb = { vm.toggleAbCompare() },
                sleepMenuOpen = sleepMenu,
                setSleepMenu = { sleepMenu = it },
                abMenuOpen = abMenu,
                setAbMenu = { abMenu = it },
                subtitles = subtitles,
                onPickExternalSub = { extSubPicker.launch(arrayOf("*/*")) },
                onScreenshot = {
                    scope.launch {
                        val file = controller.screenshot()
                        if (file == null) {
                            vm.message("Screenshot failed")
                        } else {
                            vm.message(LocalMedia.publishScreenshot(context, file) ?: "Screenshot failed")
                        }
                    }
                },
                onOpenUrl = { showUrlDialog = true },
                onOpenDelays = { showDelayDialog = true },
                onOpenSpeedPitch = { showSpeedPitchDialog = true },
                onSleepSelected = { minutes ->
                    sleepAt = if (minutes <= 0) 0L else SystemClock.elapsedRealtime() + minutes * 60_000L
                },
            )
        }
    }

    if (showUrlDialog) {
        AlertDialog(
            onDismissRequest = { showUrlDialog = false },
            title = { Text("Open URL") },
            text = {
                OutlinedTextField(
                    value = urlInput,
                    onValueChange = { urlInput = it },
                    label = { Text("http(s):// or file path") },
                    singleLine = true,
                )
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        showUrlDialog = false
                        if (urlInput.isNotBlank()) vm.openExternalUrl(urlInput.trim())
                    },
                ) { Text("Open") }
            },
            dismissButton = {
                TextButton(onClick = { showUrlDialog = false }) { Text("Cancel") }
            },
        )
    }

    if (showDelayDialog) {
        val d = effectiveDelays.value
        AlertDialog(
            onDismissRequest = { showDelayDialog = false },
            title = { Text("A/V delays") },
            text = {
                Column {
                    Text(
                        "Positive values shift the track later. Changes apply to playback immediately.",
                        style = MaterialTheme.typography.labelMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Spacer(Modifier.height(8.dp))
                    Text("Save to:")
                    DelayScope.entries.forEach { scope ->
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            androidx.compose.material3.RadioButton(
                                selected = delayScope == scope,
                                onClick = { delayScope = scope },
                            )
                            Text(scope.label)
                        }
                    }
                    Spacer(Modifier.height(8.dp))
                    PlayerDelaySlider("Video", d.video) { v ->
                        effectiveDelays.value = d.copy(video = v)
                        controller.setDelays(d.audio, d.sub, v)
                    }
                    PlayerDelaySlider("Audio", d.audio) { v ->
                        effectiveDelays.value = d.copy(audio = v)
                        controller.setDelays(v, d.sub, d.video)
                    }
                    PlayerDelaySlider("Subtitle", d.sub) { v ->
                        effectiveDelays.value = d.copy(sub = v)
                        controller.setDelays(d.audio, v, d.video)
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    vm.setDelays(delayScope, effectiveDelays.value)
                    showDelayDialog = false
                }) { Text("Apply") }
            },
            dismissButton = {
                Row {
                    TextButton(onClick = { vm.clearDelayScope(); showDelayDialog = false }) {
                        Text("Clear")
                    }
                    TextButton(onClick = { showDelayDialog = false }) { Text("Cancel") }
                }
            },
        )
    }

    if (showSpeedPitchDialog) {
        var speedDraft by remember { mutableStateOf(controller.state.value.speed) }
        var semiDraft by remember { mutableStateOf(0) }
        var correct by remember { mutableStateOf(settings.audioLipsync) }
        AlertDialog(
            onDismissRequest = { showSpeedPitchDialog = false },
            title = { Text("Speed & pitch") },
            text = {
                Column {
                    Text("Speed", style = MaterialTheme.typography.bodyLarge)
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(String.format(Locale.US, "%.2fx", speedDraft),
                            style = MaterialTheme.typography.labelMedium)
                    }
                    Slider(value = speedDraft.toFloat(),
                        onValueChange = { speedDraft = it.toDouble() },
                        valueRange = 0.25f..4f, steps = 100)
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        listOf(0.75, 1.0, 1.25, 1.5, 2.0).forEach { v ->
                            TextButton(onClick = { speedDraft = v }) {
                                Text(String.format(Locale.US, "%gx", v))
                            }
                        }
                    }
                    Spacer(Modifier.height(8.dp))
                    Text("Pitch: ${if (semiDraft > 0) "+" else ""}$semiDraft semitones",
                        style = MaterialTheme.typography.bodyLarge)
                    Slider(value = semiDraft.toFloat(),
                        onValueChange = { semiDraft = it.toInt() },
                        valueRange = -12f..12f, steps = 24)
                    Spacer(Modifier.height(6.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text("Correct pitch with speed", style = MaterialTheme.typography.bodyMedium)
                            Text("Keep the original pitch when speed changes.",
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                        Switch(checked = correct, onCheckedChange = { correct = it })
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    controller.setSpeed(speedDraft)
                    controller.setPitchCorrection(correct)
                    controller.setPitchSemitones(semiDraft)
                    showSpeedPitchDialog = false
                }) { Text("Apply") }
            },
            dismissButton = { TextButton(onClick = { showSpeedPitchDialog = false }) { Text("Cancel") } },
        )
    }
}

