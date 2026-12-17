package app.bplay.ui

import android.view.SurfaceHolder
import android.view.SurfaceView
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.viewinterop.AndroidView
import app.bplay.data.Screen
import app.bplay.player.MpvController
import kotlin.math.roundToInt

/**
 * The playback SurfaceView is composed once, behind the screens, and only
 * moved. Slots punch a transparent rect so the surface shows through without
 * being detached. Detach is what rebuilt the VO and caused the pause.
 */
internal class PlayerHole {
    var placement by mutableStateOf<Placement?>(null)
        private set

    private var owner: Any? = null

    fun report(token: Any, screen: Screen, x: Int, y: Int, w: Int, h: Int) {
        if (w <= 1 || h <= 1) return
        owner = token
        val cur = placement
        if (cur != null && cur.screen == screen && cur.x == x && cur.y == y && cur.w == w && cur.h == h) return
        placement = Placement(screen, x, y, w, h)
    }

    fun release(token: Any) {
        if (owner === token) owner = null
    }

    data class Placement(val screen: Screen, val x: Int, val y: Int, val w: Int, val h: Int)
}

private val LocalPlayerHole = compositionLocalOf<PlayerHole?> { null }
private val LocalPlayerScreen = compositionLocalOf<Screen> { Screen.Home }

@Composable
internal fun PlayerSurfaceOwner(
    controller: MpvController,
    screen: Screen,
    content: @Composable () -> Unit,
) {
    val hole = remember { PlayerHole() }
    val placement = hole.placement
    val here = placement?.takeIf { it.screen == screen }
    // Keep the last rectangle until the next hole reports, so a screen change
    // does not reallocate the buffer. The new screen is opaque except for its slot.
    val w = here?.w ?: placement?.w ?: 2
    val h = here?.h ?: placement?.h ?: 2
    val x = here?.x ?: placement?.x ?: -w - 32
    val y = here?.y ?: placement?.y ?: -h - 32
    androidx.compose.runtime.CompositionLocalProvider(
        LocalPlayerHole provides hole,
        LocalPlayerScreen provides screen,
    ) {
        Box {
            PlaybackSurface(
                controller = controller,
                awake = here != null,
                modifier = Modifier.placePx(x, y, w, h),
            )
            content()
        }
    }
}

/** Transparent window in the UI. The shared surface is moved over this rect. */
@Composable
internal fun PlayerSurfaceSlot(modifier: Modifier = Modifier) {
    val hole = LocalPlayerHole.current ?: return
    val holder = remember { ScreenHolder() }
    holder.screen = LocalPlayerScreen.current
    val token = remember { Any() }
    Box(
        modifier
            .onGloballyPositioned { coords ->
                if (!coords.isAttached) return@onGloballyPositioned
                val pos = coords.positionInRoot()
                hole.report(
                    token,
                    holder.screen,
                    pos.x.roundToInt(),
                    pos.y.roundToInt(),
                    coords.size.width,
                    coords.size.height,
                )
            }
            .drawClearHole(),
    )
    DisposableEffect(token) {
        onDispose { hole.release(token) }
    }
}

private class ScreenHolder {
    var screen: Screen = Screen.Home
}

/** Erase this rect in the window so the surface behind it is visible. */
private fun Modifier.drawClearHole(): Modifier = drawWithContent {
    drawContent()
    drawRect(Color.Transparent, blendMode = BlendMode.Clear)
}

@Composable
private fun PlaybackSurface(controller: MpvController, awake: Boolean, modifier: Modifier) {
    AndroidView(
        factory = { ctx ->
            SurfaceView(ctx).apply {
                isClickable = false
                isFocusable = false
                holder.addCallback(object : SurfaceHolder.Callback {
                    override fun surfaceCreated(holder: SurfaceHolder) {
                        controller.onSurfaceCreated(holder.surface)
                    }

                    override fun surfaceChanged(
                        holder: SurfaceHolder,
                        format: Int,
                        width: Int,
                        height: Int,
                    ) {
                        controller.onSurfaceChanged(width, height)
                    }

                    override fun surfaceDestroyed(holder: SurfaceHolder) {
                        controller.onSurfaceDestroyed(holder.surface)
                    }
                })
            }
        },
        update = { view -> view.keepScreenOn = awake },
        modifier = modifier,
    )
}

private fun Modifier.placePx(x: Int, y: Int, w: Int, h: Int): Modifier = layout { measurable, _ ->
    val child = measurable.measure(
        Constraints.fixed(w.coerceAtLeast(1), h.coerceAtLeast(1)),
    )
    layout(child.width, child.height) {
        child.place(x, y)
    }
}

