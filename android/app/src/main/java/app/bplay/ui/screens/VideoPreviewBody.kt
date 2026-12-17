package app.bplay.ui.screens

import android.view.SurfaceHolder
import android.view.SurfaceView
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.unit.dp
import app.bplay.AppViewModel
import app.bplay.player.PreviewPlayer
import app.bplay.player.PreviewStats

@Composable
fun VideoPreviewBody(
    vm: AppViewModel,
    preview: PreviewPlayer,
    stats: PreviewStats,
    live: Boolean = false,
    onResume: () -> Unit = {},
    paused: Boolean,
    onTogglePause: () -> Unit,
    loopCurrent: Boolean,
    onLoopCurrent: (Boolean) -> Unit,
) {
    Text("Live preview", style = MaterialTheme.typography.bodyLarge)
    Text(
        "A looping 3-second motion clip rendered with the settings below.",
        style = MaterialTheme.typography.labelMedium,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
    )
    Spacer(Modifier.height(8.dp))
    Box(
        modifier = Modifier.fillMaxWidth().aspectRatio(16f / 9f)
            .background(Color.Black, RoundedCornerShape(10.dp)),
    ) {
        if (live) {
            LivePlayerPreview(onResume = onResume, modifier = Modifier.fillMaxSize())
        } else {
        AndroidView(
            factory = { ctx ->
                SurfaceView(ctx).apply {
                    holder.addCallback(object : SurfaceHolder.Callback {
                        override fun surfaceCreated(h: SurfaceHolder) { preview.attach(h.surface) }
                        override fun surfaceChanged(h: SurfaceHolder, f: Int, w: Int, ht: Int) {}
                        override fun surfaceDestroyed(h: SurfaceHolder) { preview.detach() }
                    })
                }
            },
            modifier = Modifier.fillMaxSize(),
        )
        stats.error?.let {
            Text(
                it, color = Color.White, style = MaterialTheme.typography.labelMedium,
                modifier = Modifier.align(Alignment.Center).padding(8.dp),
            )
        }
        }
    }
    Spacer(Modifier.height(6.dp))
    Row(
        verticalAlignment = Alignment.CenterVertically,
    ) {
        StatChip("CPU ${stats.cpuPercent}%")
        Spacer(Modifier.padding(horizontal = 2.dp))
        StatChip("GPU ${stats.gpuPercent?.let { "$it%" } ?: "n/a"}")
        Spacer(Modifier.weight(1f))
        TextButton(onClick = onTogglePause) {
            Text(if (paused) "Play" else "Pause")
        }
    }
    val source = vm.currentPreview()
    Row(verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text("Loop current video", style = MaterialTheme.typography.bodyMedium)
            Text(
                if (source == null) "Open a video first."
                else "Repeats 3 seconds around the current position.",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        Switch(checked = loopCurrent, enabled = source != null, onCheckedChange = onLoopCurrent)
    }
}
