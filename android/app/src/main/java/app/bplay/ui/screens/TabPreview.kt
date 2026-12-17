package app.bplay.ui.screens

import androidx.compose.runtime.Composable
import app.bplay.AppViewModel
import app.bplay.data.CoreUiState
import app.bplay.data.Settings
import app.bplay.player.PreviewPlayer
import app.bplay.player.PreviewStats

/** Renders the preview card for the active tab. Used in the pinned slot. */
@Composable
fun TabPreview(
    tab: Int,
    vm: AppViewModel,
    settings: Settings,
    core: CoreUiState,
    previewStats: app.bplay.player.PreviewStats,
    playerState: app.bplay.player.PlayerUiState? = null,
    coreStateProvider: (() -> app.bplay.data.CoreUiState)? = null,
    playerStateProvider: (() -> app.bplay.player.PlayerUiState)? = null,
    lyrics: List<app.bplay.data.LyricLine> = emptyList(),
    expanded: Boolean,
    onToggle: (Boolean) -> Unit,
    pinned: Boolean,
    onTogglePin: () -> Unit,
    preview: PreviewPlayer,
    paused: Boolean,
    onTogglePause: () -> Unit,
    loopCurrent: Boolean,
    onLoopCurrent: (Boolean) -> Unit,
    liveVideo: Boolean = false,
    onResumeVideo: () -> Unit = {},
    videoPreview: @Composable () -> Unit = {},
) {
    val common: @Composable (String, String, @Composable () -> Unit) -> Unit =
        { title, desc, content ->
            ExpandablePreview(
                title = title, description = desc, expanded = expanded,
                onToggle = onToggle, pinned = pinned, onTogglePin = onTogglePin,
            ) { content() }
        }
    when (tab) {
        0 -> common("App sample", "See text size and accent colour as you change them.") {
            AppSample(settings)
        }
        1 -> common("General sample", "Watch seek steps animate along a timeline.") {
            GeneralSample(settings)
        }
        2 -> ExpandablePreview(
            title = "Live video preview",
            description = "Render a sample clip with these settings.",
            expanded = expanded, onToggle = onToggle,
            pinned = pinned, onTogglePin = onTogglePin,
        ) {
            VideoPreviewBody(vm, preview, previewStats, liveVideo, onResumeVideo, paused, onTogglePause, loopCurrent, onLoopCurrent)
        }
        3 -> common("Audio sample", "An animated level meter for the audio output.") {
            AudioPreview(settings, vm, lyrics)
        }
        4 -> common("Subtitle sample", "Preview how captions look with these settings.") {
            SubtitleSample(settings, previewStats.subText)
        }
        5 -> common("Connection sample", "Live core status and activity indicator.") {
            NetworkSample(
                core = core,
                player = playerState,
                coreState = coreStateProvider,
                playerState = playerStateProvider,
            )
        }
    }
}
