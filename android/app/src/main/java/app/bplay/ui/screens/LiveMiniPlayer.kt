package app.bplay.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import app.bplay.AppViewModel
import app.bplay.data.DisplayNames
import app.bplay.player.PreviewZoom

/**
 * Persistent pop-out player shown at the top of Settings while media is
 * loaded. The SurfaceView stays mounted on the activity, so opening Settings
 * does not tear down mpv's video output. The title row is a sibling of the
 * video well: the well's hole punch clears its own layer, and a shared card
 * layer would erase this row.
 */
@Composable
fun LiveMiniPlayer(
    vm: AppViewModel,
    title: String,
    playing: Boolean,
    previewZoom: PreviewZoom = PreviewZoom.Scaled,
    onPreviewZoom: (PreviewZoom) -> Unit = {},
    onResume: () -> Unit,
    onTogglePause: () -> Unit,
) {
    // A full-width 16:9 well is taller than this landscape screen and covers
    // the tabs. A short full-width well is the wrong shape, so mediacodec
    // crops the frame. Size the well as 16:9 from a height that fits.
    // The title and zoom row are drawn after the well: the hole punch erases
    // earlier pixels in a shared layer, so siblings must land on top of that.
    Column(Modifier.fillMaxWidth()) {
        Box(Modifier.fillMaxWidth()) {
            Column(Modifier.fillMaxWidth()) {
                Spacer(Modifier.height(56.dp))
                Box(
                    Modifier
                        .height(150.dp)
                        .aspectRatio(16f / 9f, matchHeightConstraintsFirst = true)
                        .background(Color.Black, RoundedCornerShape(10.dp))
                        .clickable(onClick = onResume),
                ) {
                    LivePlayerPreview(
                        onResume = onResume,
                        modifier = Modifier.matchParentSize(),
                        showResumeButton = false,
                    )
                }
            }
            Row(
                Modifier.height(56.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(Modifier.weight(1f)) {
                    Text(
                        "POP-OUT PLAYER",
                        style = MaterialTheme.typography.labelMedium,
                        color = MaterialTheme.colorScheme.primary,
                    )
                    Text(
                        DisplayNames.humanize(title),
                        style = MaterialTheme.typography.bodyLarge,
                        maxLines = 1,
                    )
                }
                IconButton(onClick = onTogglePause) {
                    Icon(
                        if (playing) Icons.Filled.Pause else Icons.Filled.PlayArrow,
                        contentDescription = if (playing) "Pause" else "Play",
                    )
                }
                TextButton(onClick = onResume) { Text("Full screen") }
            }
        }
        Spacer(Modifier.height(6.dp))
        Row(
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            PreviewZoom.entries.forEach { mode ->
                FilterChip(
                    selected = previewZoom == mode,
                    onClick = { onPreviewZoom(mode) },
                    label = { Text(mode.label) },
                )
            }
        }
    }
}
