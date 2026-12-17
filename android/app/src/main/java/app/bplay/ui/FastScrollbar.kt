package app.bplay.ui

import android.os.SystemClock
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.FlingBehavior
import androidx.compose.foundation.gestures.ScrollScope
import androidx.compose.foundation.gestures.ScrollableDefaults
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlin.math.sign

/**
 * Weighted fling behavior with multi-fling velocity stacking when [enabled] is
 * true, or immediate stop-on-release (no coasting) when [enabled] is false.
 */
@Composable
fun rememberMomentumFlingBehavior(enabled: Boolean): FlingBehavior {
    val base = ScrollableDefaults.flingBehavior()
    return remember(enabled, base) {
        if (!enabled) {
            object : FlingBehavior {
                override suspend fun ScrollScope.performFling(initialVelocity: Float): Float = 0f
            }
        } else {
            object : FlingBehavior {
                private var lastFlingMs = 0L
                private var lastDir = 0f
                private var streak = 0

                override suspend fun ScrollScope.performFling(initialVelocity: Float): Float {
                    if (abs(initialVelocity) < 120f) {
                        streak = 0
                        return with(base) { performFling(initialVelocity) }
                    }
                    val now = SystemClock.elapsedRealtime()
                    val dir = sign(initialVelocity)
                    if (dir == lastDir && (now - lastFlingMs) < 750L) {
                        streak = (streak + 1).coerceAtMost(5)
                    } else {
                        streak = 0
                    }
                    lastDir = dir
                    lastFlingMs = now
                    val boost = 1.15f + 0.55f * streak
                    val boosted = (initialVelocity * boost).coerceIn(-36_000f, 36_000f)
                    return with(base) { performFling(boosted) }
                }
            }
        }
    }
}

/**
 * Right-hand draggable fast-scrollbar for [LazyListState]. Shows automatically
 * whenever content overflows the viewport; dragging or tapping anywhere along
 * the right rail jumps smoothly to that position with a live index bubble.
 */
@Composable
fun BoxScope.LazyListFastScrollbar(
    state: LazyListState,
    labelForIndex: ((Int) -> String)? = null,
) {
    val scope = rememberCoroutineScope()
    val metrics by remember(state) {
        derivedStateOf {
            val info = state.layoutInfo
            val total = info.totalItemsCount
            val visible = info.visibleItemsInfo.size
            if (total <= visible || visible == 0) {
                Triple(0f, 1f, 0)
            } else {
                val maxIdx = (total - visible).coerceAtLeast(1)
                val frac = (state.firstVisibleItemIndex.toFloat() / maxIdx.toFloat()).coerceIn(0f, 1f)
                val visFrac = (visible.toFloat() / total.toFloat()).coerceIn(0.08f, 0.75f)
                Triple(frac, visFrac, total)
            }
        }
    }
    val (fraction, visibleFrac, total) = metrics
    if (total == 0) return

    FastScrollbarRail(
        fraction = fraction,
        visibleFraction = visibleFrac,
        bubbleText = { f ->
            val maxIdx = (total - state.layoutInfo.visibleItemsInfo.size).coerceAtLeast(1)
            val idx = (f * maxIdx).roundToInt().coerceIn(0, (total - 1).coerceAtLeast(0))
            labelForIndex?.invoke(idx) ?: "${idx + 1} / $total"
        },
        onScrub = { f ->
            val maxIdx = (total - state.layoutInfo.visibleItemsInfo.size).coerceAtLeast(1)
            val target = (f * maxIdx).roundToInt().coerceIn(0, (total - 1).coerceAtLeast(0))
            scope.launch { state.scrollToItem(target) }
        },
    )
}

/** Right-hand draggable fast-scrollbar for [LazyGridState]. */
@Composable
fun BoxScope.LazyGridFastScrollbar(
    state: LazyGridState,
    labelForIndex: ((Int) -> String)? = null,
) {
    val scope = rememberCoroutineScope()
    val metrics by remember(state) {
        derivedStateOf {
            val info = state.layoutInfo
            val total = info.totalItemsCount
            val visible = info.visibleItemsInfo.size
            if (total <= visible || visible == 0) {
                Triple(0f, 1f, 0)
            } else {
                val maxIdx = (total - visible).coerceAtLeast(1)
                val frac = (state.firstVisibleItemIndex.toFloat() / maxIdx.toFloat()).coerceIn(0f, 1f)
                val visFrac = (visible.toFloat() / total.toFloat()).coerceIn(0.08f, 0.75f)
                Triple(frac, visFrac, total)
            }
        }
    }
    val (fraction, visibleFrac, total) = metrics
    if (total == 0) return

    FastScrollbarRail(
        fraction = fraction,
        visibleFraction = visibleFrac,
        bubbleText = { f ->
            val maxIdx = (total - state.layoutInfo.visibleItemsInfo.size).coerceAtLeast(1)
            val idx = (f * maxIdx).roundToInt().coerceIn(0, (total - 1).coerceAtLeast(0))
            labelForIndex?.invoke(idx) ?: "${idx + 1} / $total"
        },
        onScrub = { f ->
            val maxIdx = (total - state.layoutInfo.visibleItemsInfo.size).coerceAtLeast(1)
            val target = (f * maxIdx).roundToInt().coerceIn(0, (total - 1).coerceAtLeast(0))
            scope.launch { state.scrollToItem(target) }
        },
    )
}

/** Right-hand draggable fast-scrollbar for [ScrollState] (e.g. Settings). */
@Composable
fun BoxScope.ScrollStateFastScrollbar(state: ScrollState) {
    val scope = rememberCoroutineScope()
    val max = state.maxValue
    if (max <= 0 || max == Int.MAX_VALUE) return
    val viewport = state.viewportSize.coerceAtLeast(1)
    val frac = (state.value.toFloat() / max.toFloat()).coerceIn(0f, 1f)
    val visFrac = (viewport.toFloat() / (viewport + max).toFloat()).coerceIn(0.10f, 0.75f)

    FastScrollbarRail(
        fraction = frac,
        visibleFraction = visFrac,
        bubbleText = { f -> "${(f * 100f).roundToInt()}%" },
        onScrub = { f ->
            val target = (f * max).roundToInt().coerceIn(0, max)
            scope.launch { state.scrollTo(target) }
        },
    )
}

@Composable
private fun BoxScope.FastScrollbarRail(
    fraction: Float,
    visibleFraction: Float,
    bubbleText: (Float) -> String,
    onScrub: (Float) -> Unit,
) {
    val density = LocalDensity.current
    val accent = MaterialTheme.colorScheme.primary
    var trackHeightPx by remember { mutableFloatStateOf(0f) }
    var dragging by remember { mutableStateOf(false) }
    var dragFraction by remember { mutableFloatStateOf(fraction) }

    val activeFrac = if (dragging) dragFraction else fraction
    val minThumbPx = with(density) { 36.dp.toPx() }
    val thumbHeightPx = (trackHeightPx * visibleFraction).coerceIn(minThumbPx, (trackHeightPx * 0.75f).coerceAtLeast(minThumbPx))
    val travelPx = (trackHeightPx - thumbHeightPx).coerceAtLeast(1f)
    val thumbTopPx = (activeFrac * travelPx).coerceIn(0f, travelPx)

    fun fracForY(y: Float): Float = ((y - thumbHeightPx * 0.5f) / travelPx).coerceIn(0f, 1f)

    // Floating jump pill next to thumb while dragging
    if (dragging && trackHeightPx > 0f) {
        val label = bubbleText(activeFrac)
        val pillY = (thumbTopPx + thumbHeightPx * 0.5f - with(density) { 16.dp.toPx() })
            .coerceIn(0f, (trackHeightPx - with(density) { 32.dp.toPx() }).coerceAtLeast(0f))
        Box(
            modifier = Modifier
                .align(Alignment.TopEnd)
                .padding(end = 30.dp, top = 6.dp)
                .offset { IntOffset(0, pillY.roundToInt()) }
                .background(Color(0xEB101722), RoundedCornerShape(10.dp))
                .border(1.2.dp, accent, RoundedCornerShape(10.dp))
                .padding(horizontal = 10.dp, vertical = 5.dp),
        ) {
            Text(
                text = label,
                style = MaterialTheme.typography.labelMedium,
                color = Color(0xFFF4FAFF),
            )
        }
    }

    // Generous 28dp touch target pinned to the right edge
    Box(
        modifier = Modifier
            .align(Alignment.CenterEnd)
            .fillMaxHeight()
            .width(28.dp)
            .padding(vertical = 8.dp)
            .onSizeChanged { trackHeightPx = it.height.toFloat() }
            .pointerInput(Unit) {
                detectTapGestures { offset ->
                    val f = fracForY(offset.y)
                    dragFraction = f
                    onScrub(f)
                }
            }
            .pointerInput(Unit) {
                detectVerticalDragGestures(
                    onDragStart = { offset ->
                        dragging = true
                        val f = fracForY(offset.y)
                        dragFraction = f
                        onScrub(f)
                    },
                    onDragEnd = { dragging = false },
                    onDragCancel = { dragging = false },
                    onVerticalDrag = { change, _ ->
                        change.consume()
                        val f = fracForY(change.position.y)
                        dragFraction = f
                        onScrub(f)
                    },
                )
            },
    ) {
        // Subtle vertical track rail
        Box(
            modifier = Modifier
                .align(Alignment.CenterEnd)
                .padding(end = 4.dp)
                .fillMaxHeight()
                .width(4.dp)
                .background(Color(0x44304258), RoundedCornerShape(2.dp)),
        )
        // Draggable thumb
        if (trackHeightPx > 0f) {
            val thumbDp = with(density) { thumbHeightPx.toDp() }
            Box(
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .padding(end = if (dragging) 2.5.dp else 3.5.dp)
                    .offset { IntOffset(0, thumbTopPx.roundToInt()) }
                    .width(if (dragging) 7.dp else 5.dp)
                    .height(thumbDp)
                    .background(
                        if (dragging) accent else accent.copy(alpha = 0.78f),
                        RoundedCornerShape(4.dp),
                    ),
            )
        }
    }
}
