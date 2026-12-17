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

private val SPEEDS = listOf(0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0)
private val ASPECTS = listOf(
    "fit" to "Fit screen",
    "fill" to "Fill (crop)",
    "4:3" to "4:3",
    "16:9" to "16:9",
    "21:9" to "21:9",
    "1:1" to "1:1",
    "stretch" to "Stretch",
)
private val SLEEP_OPTIONS = listOf(0, 15, 30, 45, 60, 90)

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

    // Auto-hide controls
    LaunchedEffect(controlsVisible, state.paused, locked) {
        if (controlsVisible && !state.paused && !locked) {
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
                    coverUrl = null,
                    lyrics = vm.lyrics.collectAsStateWithLifecycle().value,
                    position = { controller.state.value.position },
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
        if (!inPip && state.available) {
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

@Composable
private fun PlayerDelaySlider(label: String, value: Float, onChange: (Float) -> Unit) {
    Row {
        Text(label, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.weight(1f))
        Text(String.format(Locale.US, "%+.2fs", value), style = MaterialTheme.typography.labelMedium)
    }
    Slider(
        value = value,
        onValueChange = { raw -> onChange(if (abs(raw) < 0.025f) 0f else raw) },
        valueRange = -5f..5f,
        steps = 199,
    )
}

private fun currentChapter(chapters: List<ChapterMark>, position: Double): ChapterMark? =
    chapters.lastOrNull { it.time <= position + 0.01 }

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun PlayerControls(
    vm: AppViewModel,
    castEnabled: Boolean,
    state: PlayerUiState,
    chapter: ChapterMark?,
    hasNext: Boolean,
    hasPrev: Boolean,
    onBack: () -> Unit,
    onOpenDirectory: () -> Unit,
    onToggleVisible: () -> Unit,
    onLock: () -> Unit,
    onEnterPip: () -> Unit,
    scrubPreview: Double?,
    sleepLabel: String,
    videoMenuOpen: Boolean,
    setVideoMenu: (Boolean) -> Unit,
    subMenuOpen: Boolean,
    setSubMenu: (Boolean) -> Unit,
    audioMenuOpen: Boolean,
    setAudioMenu: (Boolean) -> Unit,
    onShowTrackHint: (String) -> Unit,
    speedMenuOpen: Boolean,
    setSpeedMenu: (Boolean) -> Unit,
    aspectMenuOpen: Boolean,
    setAspectMenu: (Boolean) -> Unit,
    moreMenuOpen: Boolean,
    setMoreMenu: (Boolean) -> Unit,
    quickMenuOpen: Boolean,
    setQuickMenu: (Boolean) -> Unit,
    profiles: List<app.bplay.data.QualityPreset>,
    activeProfile: String,
    onApplyProfile: (String) -> Unit,
    onOpenSettings: () -> Unit,
    abCompare: Boolean,
    onToggleAb: () -> Unit,
    sleepMenuOpen: Boolean,
    setSleepMenu: (Boolean) -> Unit,
    abMenuOpen: Boolean,
    setAbMenu: (Boolean) -> Unit,
    subtitles: List<app.bplay.data.SubtitleRef>,
    onPickExternalSub: () -> Unit,
    onScreenshot: () -> Unit,
    onOpenUrl: () -> Unit,
    onOpenDelays: () -> Unit,
    onOpenSpeedPitch: () -> Unit,
    onSleepSelected: (Int) -> Unit,
) {
    val controller = vm.controller
    val queue by vm.queue.collectAsStateWithLifecycle()
    val settings by vm.prefs.settings.collectAsStateWithLifecycle()
    val sessionChips by vm.sessionChips.collectAsStateWithLifecycle()
    val mediaUri = queue.current?.uri
    val live = PlayerChips.merge(
        settings,
        PlayerChips.overlay(settings, sessionChips, mediaUri),
    )
    val hwOn = live.hwdec != "off"
    val hwChanged = hwOn != (settings.hwdec != "off")
    val screenHdr = HdrMapping.screenIsHdr(LocalContext.current)
    val hdrLabel = HdrMapping.label(state.videoHdr, screenHdr)
    val hdrChanged = when {
        state.videoHdr && !screenHdr -> live.toneMapHdr != settings.toneMapHdr
        !state.videoHdr && screenHdr -> live.inverseToneMap != settings.inverseToneMap
        else -> false
    }
    val stereo = Stereo3d.chrome(state, live)
    val defaultStereo = Stereo3d.chrome(state, settings)
    val flattenChanged = stereo.conversion != defaultStereo.conversion
    val formatChanged = stereo.format != defaultStereo.format
    val aspectChip = AspectRatio.chip(state)
    val aspectChanged = state.aspect != settings.chipAspect
    var showQueueEditor by remember { mutableStateOf(false) }
    var timeScaleActive by remember { mutableStateOf(false) }
    var timeScaleRate by remember { mutableStateOf(1.0) }
    val density = androidx.compose.ui.platform.LocalDensity.current.density

    fun computeTimeScaleRate(dxPx: Float): Double {
        val dxDp = (dxPx / density) * settings.timeScaleSensitivity
        val allowRev = settings.timeScaleAllowReverse
        val maxSpd = settings.timeScaleMaxSpeed.toDouble().coerceIn(2.0, 8.0)
        if (abs(dxDp) < 18f) return 1.0
        if (dxDp < 0f) {
            return when {
                dxDp > -46f -> 0.75
                dxDp > -74f -> 0.5
                dxDp > -102f -> 0.25
                !allowRev -> 0.25
                dxDp > -132f -> -0.5
                dxDp > -162f -> -1.0
                dxDp > -192f -> -1.5
                else -> -2.0
            }
        }
        val fwd = when {
            dxDp < 46f -> 1.25
            dxDp < 74f -> 1.5
            dxDp < 102f -> 2.0
            dxDp < 130f -> 2.5
            dxDp < 158f -> 3.0
            dxDp < 188f -> 4.0
            dxDp < 218f -> 6.0
            else -> 8.0
        }
        return minOf(maxSpd, fwd)
    }

    Column(modifier = Modifier.fillMaxSize()) {
        // Top scrim
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .background(
                    Brush.verticalGradient(
                        listOf(Color.Black.copy(alpha = 0.72f), Color.Transparent),
                    ),
                ),
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    // Always reserve the status-bar slot, so revealing it does
                    // not push the title row.
                    .windowInsetsPadding(
                        stableSystemBars.only(
                            WindowInsetsSides.Top + WindowInsetsSides.Horizontal,
                        ),
                    )
                    .padding(8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                IconButton(onClick = onBack) {
                    Icon(
                        Icons.Filled.ArrowBack,
                        contentDescription = "Navigate back",
                        tint = Color.White,
                    )
                }
                IconButton(onClick = { vm.goHomeFromPlayer() }) {
                    Icon(
                        Icons.Filled.Home,
                        contentDescription = "Go to Home",
                        tint = Color.White,
                    )
                }
                Column(Modifier.weight(1f)) {
                    Text(
                        text = DisplayNames.humanize(
                            queue.current?.title?.ifBlank { state.title } ?: state.title,
                        ),
                        color = Color.White,
                        style = MaterialTheme.typography.titleMedium,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    val sub = buildString {
                        chapter?.title?.takeIf { it.isNotBlank() }?.let { append(it) }
                        if (state.hwdec.isNotBlank() && state.hwdec != "no") {
                            if (isNotEmpty()) append(" · ")
                            append(state.hwdec)
                        }
                        if (sleepLabel.isNotEmpty()) {
                            if (isNotEmpty()) append(" · ")
                            append("sleep $sleepLabel")
                        }
                    }
                    if (sub.isNotEmpty()) {
                        Text(
                            sub,
                            color = Color.White.copy(alpha = 0.7f),
                            style = MaterialTheme.typography.labelMedium,
                            maxLines = 1,
                        )
                    }
                }
                queue.current?.let { cur ->
                    IconButton(onClick = {
                        vm.toggleFavourite(cur.uri, cur.title, false, cur.kind)
                    }) {
                        Icon(
                            if (vm.isFavourite(cur.uri, cur.title)) Icons.Filled.Star
                            else Icons.Outlined.Star,
                            contentDescription = "Favourite",
                            tint = Color.White,
                        )
                    }
                }
                IconButton(onClick = { showQueueEditor = true }) {
                    Icon(
                        Icons.Filled.QueueMusic,
                        contentDescription = "Edit queue",
                        tint = Color.White,
                    )
                }
                IconButton(onClick = onOpenDirectory) {
                    Icon(
                        Icons.Filled.Folder,
                        contentDescription = "Open media directory",
                        tint = Color.White,
                    )
                }
                if (castEnabled) {
                    CastButton(vm)
                }
                IconButton(onClick = onOpenSettings) {
                    Icon(
                        Icons.Filled.Settings,
                        contentDescription = "Settings",
                        tint = Color.White,
                    )
                }
                IconButton(onClick = onEnterPip) {
                    Icon(
                        Icons.Filled.PictureInPictureAlt,
                        contentDescription = "Picture in picture",
                        tint = Color.White,
                    )
                }
                IconButton(onClick = onLock) {
                    Icon(Icons.Filled.LockOpen, contentDescription = "Lock controls", tint = Color.White)
                }
            }
        }

        Spacer(Modifier.weight(1f))

        if (timeScaleActive) {
            val rateLabel = if (timeScaleRate < 0.0) {
                "◀◀ REV  %.2gx".format(Locale.US, abs(timeScaleRate))
            } else {
                "%.2gx".format(Locale.US, timeScaleRate)
            }
            Surface(
                color = Color(0xEC0D131C),
                shape = RoundedCornerShape(16.dp),
                modifier = Modifier
                    .align(Alignment.CenterHorizontally)
                    .padding(bottom = 12.dp),
            ) {
                Column(
                    modifier = Modifier.padding(horizontal = 20.dp, vertical = 10.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Text(
                        text = rateLabel,
                        color = if (timeScaleRate < 0.0) Color(0xFFFF8F9B) else MaterialTheme.colorScheme.primary,
                        style = MaterialTheme.typography.titleMedium,
                        fontWeight = FontWeight.Bold,
                    )
                    Text(
                        text = if (settings.timeScaleAllowReverse) "Slide left: slow / reverse · Slide right: fast"
                        else "Slide left: slow · Slide right: fast",
                        color = Color.White.copy(alpha = 0.72f),
                        style = MaterialTheme.typography.labelSmall,
                    )
                }
            }
        }

        // Bottom controls
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .background(
                    Brush.verticalGradient(
                        listOf(Color.Transparent, Color.Black.copy(alpha = 0.82f)),
                    ),
                )
                .windowInsetsPadding(
                    stableSystemBars.only(
                        WindowInsetsSides.Bottom + WindowInsetsSides.Horizontal,
                    ),
                )
                .padding(horizontal = 14.dp, vertical = 8.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    formatTime(scrubPreview ?: state.position),
                    color = Color.White,
                    style = MaterialTheme.typography.labelMedium,
                )
                if (settings.showPlayerChips) {
                Row(
                    modifier = Modifier
                        .weight(1f)
                        .horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.Center,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    if (!state.audioOnly && stereo.visible) {
                        TextButton(
                            onClick = { vm.toggleStereoFlatten() },
                            contentPadding = PaddingValues(horizontal = 4.dp, vertical = 4.dp),
                        ) {
                            Text(
                                stereo.conversion,
                                color = if (flattenChanged) MaterialTheme.colorScheme.primary else Color.White,
                                fontWeight = FontWeight.Bold,
                                style = MaterialTheme.typography.labelLarge,
                            )
                        }
                        TextButton(
                            onClick = { vm.cycleStereoFormat() },
                            contentPadding = PaddingValues(horizontal = 4.dp, vertical = 4.dp),
                        ) {
                            Text(
                                stereo.format,
                                color = if (formatChanged) MaterialTheme.colorScheme.primary else Color.White,
                                fontWeight = FontWeight.Bold,
                                style = MaterialTheme.typography.labelLarge,
                            )
                        }
                    }
                    if (aspectChip != null) {
                        TextButton(
                            onClick = {
                                vm.setPlayerAspect(
                                    AspectRatio.next(state.aspect, AspectRatio.sourceLabel(state)),
                                )
                            },
                            contentPadding = PaddingValues(horizontal = 4.dp, vertical = 4.dp),
                        ) {
                            Text(
                                aspectChip.label,
                                color = if (aspectChanged) MaterialTheme.colorScheme.primary else Color.White,
                                fontWeight = FontWeight.Bold,
                                style = MaterialTheme.typography.labelLarge,
                            )
                        }
                    }
                    if (!state.audioOnly) {
                        TextButton(
                            onClick = {
                                when {
                                    state.videoHdr && !screenHdr ->
                                        vm.setToneMappingEnabled(!live.toneMapHdr)
                                    !state.videoHdr && screenHdr ->
                                        vm.setInverseToneMappingEnabled(!live.inverseToneMap)
                                }
                            },
                            contentPadding = PaddingValues(horizontal = 4.dp, vertical = 4.dp),
                        ) {
                            Text(
                                hdrLabel,
                                color = if (hdrChanged) MaterialTheme.colorScheme.primary else Color.White,
                                fontWeight = FontWeight.Bold,
                                style = MaterialTheme.typography.labelLarge,
                            )
                        }
                    }
                    TextButton(
                        onClick = { vm.setHardwareDecoding(!hwOn) },
                        contentPadding = PaddingValues(horizontal = 4.dp, vertical = 4.dp),
                    ) {
                        Text(
                            if (hwOn) "HW" else "SW",
                            color = if (hwChanged) MaterialTheme.colorScheme.primary else Color.White,
                            fontWeight = FontWeight.Bold,
                        )
                    }
                }
                } else {
                    Spacer(Modifier.weight(1f))
                }
                Text(
                    // A stale/failed duration fix must never show a total
                    // smaller than where the playhead already is.
                    formatTime(maxOf(state.duration, state.position)),
                    color = Color.White.copy(alpha = 0.72f),
                    style = MaterialTheme.typography.labelMedium,
                )
            }
            SeekBar(
                position = state.position,
                duration = maxOf(state.duration, state.position),
                buffered = state.buffered,
                chapters = state.chapters,
                onSeek = { controller.seekTo(it) },
            )
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.Center,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                IconButton(onClick = { vm.prev() }, enabled = hasPrev || state.position > 5.0) {
                    Icon(
                        Icons.Filled.SkipPrevious,
                        contentDescription = "Previous",
                        tint = Color.White.copy(alpha = if (hasPrev) 1f else 0.4f),
                        modifier = Modifier.size(34.dp),
                    )
                }
                Spacer(Modifier.width(18.dp))
                Box(
                    modifier = Modifier
                        .size(58.dp)
                        .pointerInput(
                            settings.playHoldTimeScale,
                            settings.timeScaleAllowReverse,
                            settings.timeScaleSticky,
                            settings.timeScaleMaxSpeed,
                            settings.timeScaleSensitivity,
                        ) {
                            awaitEachGesture {
                                val down = awaitFirstDown(requireUnconsumed = false)
                                val startX = down.position.x
                                if (!settings.playHoldTimeScale) {
                                    // Wait for up -> toggle pause
                                    while (true) {
                                        val ev = awaitPointerEvent()
                                        if (ev.changes.none { it.pressed }) {
                                            controller.togglePause()
                                            break
                                        }
                                    }
                                    return@awaitEachGesture
                                }
                                var engaged = false
                                var savedSpeed = state.speed.takeIf { it > 0.05 } ?: 1.0
                                var savedPaused = state.paused
                                val downTime = SystemClock.uptimeMillis()
                                var upBeforeHold = false
                                while (!engaged) {
                                    val elapsed = SystemClock.uptimeMillis() - downTime
                                    val remain = (260L - elapsed).coerceAtLeast(1L)
                                    val ev = withTimeoutOrNull(remain) { awaitPointerEvent() }
                                    if (ev == null) {
                                        engaged = true
                                        savedSpeed = controller.state.value.speed.takeIf { it > 0.05 } ?: 1.0
                                        savedPaused = controller.state.value.paused
                                        timeScaleActive = true
                                        timeScaleRate = 1.0
                                        controller.setTimeScale(1.0)
                                    } else {
                                        val change = ev.changes.firstOrNull { it.id == down.id }
                                        if (change == null || !change.pressed) {
                                            upBeforeHold = true
                                            break
                                        }
                                    }
                                }
                                if (upBeforeHold) {
                                    controller.togglePause()
                                } else {
                                    var lastRate = 1.0
                                    while (true) {
                                        val ev = awaitPointerEvent()
                                        val change = ev.changes.firstOrNull { it.id == down.id }
                                        if (change == null || !change.pressed) {
                                            timeScaleActive = false
                                            if (!settings.timeScaleSticky) {
                                                controller.endTimeScale(savedSpeed, savedPaused)
                                            }
                                            break
                                        }
                                        change.consume()
                                        val r = computeTimeScaleRate(change.position.x - startX)
                                        if (abs(r - lastRate) > 0.001) {
                                            lastRate = r
                                            timeScaleRate = r
                                            controller.setTimeScale(r)
                                        }
                                    }
                                }
                            }
                        },
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        if (state.paused) Icons.Filled.PlayArrow else Icons.Filled.Pause,
                        contentDescription = if (state.paused) "Play (hold for time-scale)" else "Pause (hold for time-scale)",
                        tint = if (timeScaleActive) MaterialTheme.colorScheme.primary else Color.White,
                        modifier = Modifier.size(46.dp),
                    )
                }
                Spacer(Modifier.width(18.dp))
                IconButton(onClick = { vm.next() }, enabled = hasNext) {
                    Icon(
                        Icons.Filled.SkipNext,
                        contentDescription = "Next",
                        tint = Color.White.copy(alpha = if (hasNext) 1f else 0.4f),
                        modifier = Modifier.size(34.dp),
                    )
                }
            }

            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.SpaceEvenly,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                // Video track (tap cycles 1 -> 2 -> ... -> Off -> 1; long-press opens menu)
                Box {
                    val vidSelected = state.videoTracks.indexOfFirst { it.selected }
                    Row(
                        modifier = Modifier
                            .combinedClickable(
                                onClick = {
                                    val res = controller.cycleVideoTrack()
                                    onShowTrackHint(res.describe("Video"))
                                },
                                onLongClick = { setVideoMenu(true) },
                            )
                            .padding(horizontal = 8.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(3.dp),
                    ) {
                        Icon(
                            Icons.Filled.Movie,
                            contentDescription = "Cycle video track",
                            tint = if (vidSelected >= 0) MaterialTheme.colorScheme.primary else Color.White.copy(alpha = 0.7f),
                            modifier = Modifier.size(20.dp),
                        )
                        Text(
                            text = when {
                                state.videoTracks.isEmpty() -> "—"
                                vidSelected < 0 -> "Off"
                                else -> "${vidSelected + 1}"
                            },
                            color = Color.White,
                            style = MaterialTheme.typography.labelSmall,
                        )
                    }
                    DropdownMenu(expanded = videoMenuOpen, onDismissRequest = { setVideoMenu(false) }) {
                        DropdownMenuItem(
                            text = { Text((if (state.videoTracks.none { it.selected }) "✓ " else "") + "Off") },
                            onClick = {
                                controller.setVideoTrack(null)
                                setVideoMenu(false)
                            },
                        )
                        state.videoTracks.forEach { track ->
                            DropdownMenuItem(
                                text = { Text((if (track.selected) "✓ " else "") + track.label()) },
                                onClick = {
                                    controller.setVideoTrack(track.id)
                                    setVideoMenu(false)
                                },
                            )
                        }
                        if (state.videoTracks.isEmpty()) {
                            DropdownMenuItem(text = { Text("No video tracks") }, onClick = {}, enabled = false)
                        }
                    }
                }

                // Subtitles (tap cycles 1 -> 2 -> ... -> Off -> 1; long-press opens menu)
                Box {
                    val subSelected = state.subTracks.indexOfFirst { it.selected }
                    Row(
                        modifier = Modifier
                            .combinedClickable(
                                onClick = {
                                    val res = controller.cycleSubtitleTrack()
                                    vm.rememberTrack(queue.current?.uri.orEmpty(), "sub", res.track?.id)
                                    onShowTrackHint(res.describe("Subtitles"))
                                },
                                onLongClick = { setSubMenu(true) },
                            )
                            .padding(horizontal = 8.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(3.dp),
                    ) {
                        Icon(
                            Icons.Filled.Subtitles,
                            contentDescription = "Cycle subtitle track",
                            tint = if (subSelected >= 0) MaterialTheme.colorScheme.primary else Color.White.copy(alpha = 0.7f),
                            modifier = Modifier.size(20.dp),
                        )
                        Text(
                            text = when {
                                state.subTracks.isEmpty() -> "—"
                                subSelected < 0 -> "Off"
                                else -> "${subSelected + 1}"
                            },
                            color = Color.White,
                            style = MaterialTheme.typography.labelSmall,
                        )
                    }
                    DropdownMenu(expanded = subMenuOpen, onDismissRequest = { setSubMenu(false) }) {
                        DropdownMenuItem(
                            text = { Text((if (state.subTracks.none { it.selected }) "✓ " else "") + "Off") },
                            onClick = {
                                controller.setSubtitleTrack(null)
                                vm.rememberTrack(queue.current?.uri.orEmpty(), "sub", null)
                                setSubMenu(false)
                            },
                        )
                        state.subTracks.forEach { track ->
                            DropdownMenuItem(
                                text = { Text((if (track.selected) "✓ " else "") + track.label()) },
                                onClick = {
                                    controller.setSubtitleTrack(track.id)
                                    vm.rememberTrack(queue.current?.uri.orEmpty(), "sub", track.id)
                                    setSubMenu(false)
                                },
                            )
                        }
                        if (subtitles.isNotEmpty()) {
                            DropdownMenuItem(
                                text = { Text("External subtitles") },
                                onClick = {},
                                enabled = false,
                            )
                            subtitles.forEach { sub ->
                                DropdownMenuItem(
                                    text = { Text(DisplayNames.humanize(sub.name)) },
                                    onClick = {
                                        vm.addExternalSubtitle(sub)
                                        setSubMenu(false)
                                    },
                                )
                            }
                        }
                        DropdownMenuItem(
                            text = { Text("Open subtitle file…") },
                            onClick = {
                                setSubMenu(false)
                                onPickExternalSub()
                            },
                        )
                    }
                }

                // Audio (tap cycles 1 -> 2 -> ... -> Off -> 1; long-press opens menu)
                Box {
                    val audSelected = state.audioTracks.indexOfFirst { it.selected }
                    Row(
                        modifier = Modifier
                            .combinedClickable(
                                onClick = {
                                    val res = controller.cycleAudioTrack()
                                    vm.rememberTrack(queue.current?.uri.orEmpty(), "audio", res.track?.id)
                                    onShowTrackHint(res.describe("Audio"))
                                },
                                onLongClick = { setAudioMenu(true) },
                            )
                            .padding(horizontal = 8.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(3.dp),
                    ) {
                        Icon(
                            Icons.Filled.Audiotrack,
                            contentDescription = "Cycle audio track",
                            tint = if (audSelected >= 0) MaterialTheme.colorScheme.primary else Color.White.copy(alpha = 0.7f),
                            modifier = Modifier.size(20.dp),
                        )
                        Text(
                            text = when {
                                state.audioTracks.isEmpty() -> "—"
                                audSelected < 0 -> "Off"
                                else -> "${audSelected + 1}"
                            },
                            color = Color.White,
                            style = MaterialTheme.typography.labelSmall,
                        )
                    }
                    DropdownMenu(expanded = audioMenuOpen, onDismissRequest = { setAudioMenu(false) }) {
                        DropdownMenuItem(
                            text = { Text((if (state.audioTracks.none { it.selected }) "✓ " else "") + "Off") },
                            onClick = {
                                controller.setAudioTrack(null)
                                vm.rememberTrack(queue.current?.uri.orEmpty(), "audio", null)
                                setAudioMenu(false)
                            },
                        )
                        state.audioTracks.forEach { track ->
                            DropdownMenuItem(
                                text = { Text((if (track.selected) "✓ " else "") + track.label()) },
                                onClick = {
                                    controller.setAudioTrack(track.id)
                                    vm.rememberTrack(queue.current?.uri.orEmpty(), "audio", track.id)
                                    setAudioMenu(false)
                                },
                            )
                        }
                        if (state.audioTracks.isEmpty()) {
                            DropdownMenuItem(text = { Text("No audio tracks") }, onClick = {}, enabled = false)
                        }
                    }
                }

                // Speed
                Box {
                    IconButton(onClick = { setSpeedMenu(true) }) {
                        Icon(Icons.Filled.Speed, contentDescription = "Speed", tint = Color.White)
                    }
                    DropdownMenu(expanded = speedMenuOpen, onDismissRequest = { setSpeedMenu(false) }) {
                        SPEEDS.forEach { speed ->
                            DropdownMenuItem(
                                text = {
                                    Text(
                                        (if (abs(state.speed - speed) < 0.01) "✓ " else "") +
                                            "${speed}x",
                                    )
                                },
                                onClick = {
                                    controller.setSpeed(speed)
                                    setSpeedMenu(false)
                                },
                            )
                        }
                        DropdownMenuItem(
                            text = { Text("Fine speed / pitch…") },
                            onClick = {
                                setSpeedMenu(false)
                                onOpenSpeedPitch()
                            },
                        )
                    }
                }

                // Aspect / zoom
                Box {
                    IconButton(onClick = { setAspectMenu(true) }) {
                        Icon(Icons.Filled.AspectRatio, contentDescription = "Aspect", tint = Color.White)
                    }
                    DropdownMenu(expanded = aspectMenuOpen, onDismissRequest = { setAspectMenu(false) }) {
                        ASPECTS.forEach { (mode, label) ->
                            DropdownMenuItem(
                                text = { Text((if (state.aspect == mode) "✓ " else "") + label) },
                                onClick = {
                                    vm.setPlayerAspect(mode)
                                    setAspectMenu(false)
                                },
                            )
                        }
                        DropdownMenuItem(
                            text = { Text("Reset zoom") },
                            onClick = {
                                controller.setVideoZoom(0.0)
                                setAspectMenu(false)
                            },
                        )
                    }
                }

                // A-B loop
                Box {
                    IconButton(onClick = { setAbMenu(true) }) {
                        Icon(
                            Icons.Filled.Repeat,
                            contentDescription = "A-B loop",
                            tint = if (state.abA != null) MaterialTheme.colorScheme.primary else Color.White,
                        )
                    }
                    DropdownMenu(expanded = abMenuOpen, onDismissRequest = { setAbMenu(false) }) {
                        val label = when {
                            state.abA == null -> "Set loop point A"
                            state.abB == null -> "Set loop point B"
                            else -> "Clear A-B loop"
                        }
                        DropdownMenuItem(
                            text = { Text(label) },
                            onClick = {
                                controller.cycleAbLoop()
                                setAbMenu(false)
                            },
                        )
                        if (state.abA != null) {
                            DropdownMenuItem(
                                text = {
                                    Text(
                                        "A ${formatTime(state.abA ?: 0.0)}" +
                                            (state.abB?.let { " · B ${formatTime(it)}" } ?: ""),
                                    )
                                },
                                onClick = {},
                                enabled = false,
                            )
                        }
                    }
                }

                // Sleep timer
                Box {
                    IconButton(onClick = { setSleepMenu(true) }) {
                        Icon(
                            Icons.Filled.Timer,
                            contentDescription = "Sleep timer",
                            tint = if (sleepLabel.isNotEmpty()) MaterialTheme.colorScheme.primary
                            else Color.White,
                        )
                    }
                    DropdownMenu(expanded = sleepMenuOpen, onDismissRequest = { setSleepMenu(false) }) {
                        SLEEP_OPTIONS.forEach { minutes ->
                            DropdownMenuItem(
                                text = { Text(if (minutes == 0) "Off" else "$minutes min") },
                                onClick = {
                                    onSleepSelected(minutes)
                                    setSleepMenu(false)
                                },
                            )
                        }
                    }
                }

                IconButton(onClick = onScreenshot) {
                    Icon(Icons.Filled.PhotoCamera, contentDescription = "Screenshot", tint = Color.White)
                }

                // Quick settings
                Box {
                    IconButton(onClick = { setQuickMenu(true) }) {
                        Icon(
                            Icons.Filled.Tune,
                            contentDescription = "Quick settings",
                            tint = Color.White,
                        )
                    }
                    DropdownMenu(expanded = quickMenuOpen, onDismissRequest = { setQuickMenu(false) }) {
                        DropdownMenuItem(
                            text = { Text("Loop A–B section", color = if (state.abA != null) MaterialTheme.colorScheme.primary else Color.Unspecified) },
                            onClick = { controller.cycleAbLoop(); setQuickMenu(false) },
                        )
                        DropdownMenuItem(
                            text = { Text("A/B compare defaults", color = if (abCompare) MaterialTheme.colorScheme.primary else Color.Unspecified) },
                            onClick = { onToggleAb(); setQuickMenu(false) },
                        )
                        DropdownMenuItem(
                            text = { Text("Open settings") },
                            onClick = { setQuickMenu(false); onOpenSettings() },
                        )
                        DropdownMenuItem(
                            text = { Text("Profiles") },
                            onClick = {},
                            enabled = false,
                        )
                        profiles.forEach { p ->
                            DropdownMenuItem(
                                text = {
                                    Text(
                                        (if (p.id == activeProfile) "✓ " else "") +
                                            p.name + (if (p.isUser) " (custom)" else ""),
                                    )
                                },
                                onClick = { onApplyProfile(p.id); setQuickMenu(false) },
                            )
                        }
                    }
                }

                // More
                Box {
                    IconButton(onClick = { setMoreMenu(true) }) {
                        Icon(Icons.Filled.MoreVert, contentDescription = "More", tint = Color.White)
                    }
                    DropdownMenu(expanded = moreMenuOpen, onDismissRequest = { setMoreMenu(false) }) {
                        DropdownMenuItem(
                            text = { Text("Delays…") },
                            onClick = {
                                setMoreMenu(false)
                                onOpenDelays()
                            },
                        )
                        DropdownMenuItem(
                            text = { Text("Audio-only mode") },
                            onClick = { controller.setAudioOnly(!state.audioOnly) },
                        )
                        DropdownMenuItem(
                            text = { Text((if (state.deinterlace) "✓ " else "") + "Deinterlace") },
                            onClick = {
                                controller.setDeinterlace(!state.deinterlace)
                                setMoreMenu(false)
                            },
                        )
                        DropdownMenuItem(
                            text = { Text((if (state.loopFile) "✓ " else "") + "Loop file") },
                            onClick = { controller.setLoopFile(!state.loopFile) },
                        )
                        DropdownMenuItem(
                            text = { Text((if (state.loopPlaylist) "✓ " else "") + "Loop playlist") },
                            onClick = { controller.setLoopPlaylist(!state.loopPlaylist) },
                        )
                        DropdownMenuItem(
                            text = { Text("Open URL…") },
                            onClick = {
                                setMoreMenu(false)
                                onOpenUrl()
                            },
                        )
                        DropdownMenuItem(
                            text = { Text("Hide controls") },
                            onClick = {
                                setMoreMenu(false)
                                onToggleVisible()
                            },
                        )
                    }
                }
            }
            Spacer(Modifier.height(2.dp))
        }
    }
    if (showQueueEditor) {
        QueueEditorDialog(vm = vm, onDismiss = { showQueueEditor = false })
    }
}
