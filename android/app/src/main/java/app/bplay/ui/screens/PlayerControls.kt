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
internal fun PlayerDelaySlider(label: String, value: Float, onChange: (Float) -> Unit) {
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

internal fun currentChapter(chapters: List<ChapterMark>, position: Double): ChapterMark? =
    chapters.lastOrNull { it.time <= position + 0.01 }

@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun PlayerControls(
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
