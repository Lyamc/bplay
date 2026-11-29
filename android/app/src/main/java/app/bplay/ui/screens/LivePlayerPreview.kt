package app.bplay.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import app.bplay.ui.PlayerSurfaceSlot

/** Hole for the shared playback surface. The SurfaceView itself lives for the
 *  whole activity, so this preview only moves that view into place. */
@Composable
fun LivePlayerPreview(
    onResume: () -> Unit,
    modifier: Modifier = Modifier,
    showResumeButton: Boolean = true,
) {
    Box(modifier.background(Color.Black)) {
        PlayerSurfaceSlot(Modifier.fillMaxSize())
        if (showResumeButton) {
            Button(
                onClick = onResume,
                modifier = Modifier.align(Alignment.BottomCenter).padding(8.dp),
            ) { Text("Resume video") }
        }
    }
}
