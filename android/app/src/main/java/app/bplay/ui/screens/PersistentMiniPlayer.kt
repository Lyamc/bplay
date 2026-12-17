package app.bplay.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.MusicNote
import androidx.compose.material.icons.filled.OpenInFull
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.VisibilityOff
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.bplay.AppViewModel
import app.bplay.data.DisplayNames
import app.bplay.ui.components.formatTime

/**
 * Optional persistent now-playing bar shown on non-player screens.
 *
 * The shared playback SurfaceView is moved into the small preview hole, so
 * opening Settings or the browser never tears down mpv's video output. The
 * close action stops playback and clears the queue; hide keeps audio/video
 * running in the background without occupying the screen.
 */
@Composable
fun PersistentMiniPlayer(
    vm: AppViewModel,
    modifier: Modifier = Modifier,
    onClose: () -> Unit,
    onHide: () -> Unit,
    onOpen: () -> Unit,
) {
    val player by vm.controller.state.collectAsStateWithLifecycle()
    val queue by vm.queue.collectAsStateWithLifecycle()
    val current = queue.current
    val loaded = player.mediaUrl.isNotBlank() || current != null
    if (!loaded) return

    val title = DisplayNames.humanize(player.title.ifBlank { current?.title.orEmpty() })
        .ifBlank { "Now playing" }
    val playing = player.playing && !player.paused
    val duration = maxOf(player.duration, player.position)
    val hasVideo = player.hasVideo && !player.audioOnly

    Surface(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 8.dp, vertical = 4.dp),
        shape = RoundedCornerShape(14.dp),
        color = MaterialTheme.colorScheme.surface,
        tonalElevation = 6.dp,
        shadowElevation = 10.dp,
    ) {
        BoxWithConstraints {
            // Four actions plus a preview do not fit beside the title on narrow
            // windows, so the actions drop to their own row there.
            val wide = maxWidth >= 360.dp
            val previewWidth = if (wide) 104.dp else 84.dp
            val previewHeight = if (wide) 58.dp else 47.dp
            val button = if (wide) 40.dp else 38.dp

            @Composable
            fun Preview() {
                Box(
                    Modifier
                        .width(previewWidth)
                        .height(previewHeight)
                        .clip(RoundedCornerShape(9.dp))
                        .background(Color.Black)
                        .clickable(onClick = onOpen),
                    contentAlignment = Alignment.Center,
                ) {
                    if (hasVideo) {
                        LivePlayerPreview(
                            onResume = onOpen,
                            modifier = Modifier.matchParentSize(),
                            showResumeButton = false,
                        )
                    } else {
                        Icon(
                            Icons.Filled.MusicNote,
                            contentDescription = null,
                            tint = MaterialTheme.colorScheme.primary,
                            modifier = Modifier.size(26.dp),
                        )
                    }
                }
            }

            @Composable
            fun TitleBlock(modifier: Modifier) {
                Column(
                    modifier.clickable(onClick = onOpen),
                ) {
                    Text(
                        title,
                        style = MaterialTheme.typography.bodyLarge,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Text(
                        "${formatTime(player.position)} / ${formatTime(duration)}" +
                            if (player.paused) "  ·  paused" else "",
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                    )
                }
            }

            @Composable
            fun ActionButton(
                icon: androidx.compose.ui.graphics.vector.ImageVector,
                label: String,
                onClick: () -> Unit,
            ) {
                IconButton(onClick = onClick, modifier = Modifier.size(button)) {
                    Icon(icon, contentDescription = label, modifier = Modifier.size(if (wide) 22.dp else 19.dp))
                }
            }

            Column(Modifier.padding(horizontal = 8.dp, vertical = 6.dp)) {
                Row(
                    Modifier
                        .fillMaxWidth()
                        .height(previewHeight),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Preview()
                    Spacer(Modifier.width(10.dp))
                    TitleBlock(Modifier.weight(1f))
                    if (wide) {
                        ActionButton(
                            if (playing) Icons.Filled.Pause else Icons.Filled.PlayArrow,
                            if (playing) "Pause" else "Play",
                        ) { vm.controller.togglePause() }
                        ActionButton(Icons.Filled.VisibilityOff, "Hide mini player", onHide)
                        ActionButton(Icons.Filled.Close, "Close playback", onClose)
                        ActionButton(Icons.Filled.OpenInFull, "Open full player", onOpen)
                    }
                }
                if (!wide) {
                    Row(
                        Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.End,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        ActionButton(
                            if (playing) Icons.Filled.Pause else Icons.Filled.PlayArrow,
                            if (playing) "Pause" else "Play",
                        ) { vm.controller.togglePause() }
                        ActionButton(Icons.Filled.VisibilityOff, "Hide mini player", onHide)
                        ActionButton(Icons.Filled.Close, "Close playback", onClose)
                        ActionButton(Icons.Filled.OpenInFull, "Open full player", onOpen)
                    }
                }
            }
        }
    }
}
