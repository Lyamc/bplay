package app.bplay.player

import app.bplay.data.AppPrefs
import app.bplay.data.MediaItem
import app.bplay.data.QualityPresets
import app.bplay.data.QualityProfile
import app.bplay.data.Screen
import app.bplay.data.Settings
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * Session/per-file/permanent player preference toggles and settings-tab state.
 *
 * Extracted from AppViewModel so the chip-persistence rules and the settings
 * navigation state are independent of playback/browse state. The public API
 * stays on AppViewModel through thin delegates.
 */
class PlayerSettingsController(
    private val prefs: AppPrefs,
    private val controller: () -> MpvController,
    private val navigate: (Screen) -> Unit,
    private val currentItem: () -> MediaItem?,
    private val applySettings: () -> Unit,
    private val notify: (String) -> Unit,
    private val resolveUrl: (MediaItem) -> String?,
) {
    private val _settingsInitialTab = MutableStateFlow(1)
    val settingsInitialTab: StateFlow<Int> = _settingsInitialTab.asStateFlow()

    private val _settingsFromPlayer = MutableStateFlow(false)
    val settingsFromPlayer: StateFlow<Boolean> = _settingsFromPlayer.asStateFlow()

    private val _sessionChips = MutableStateFlow(ChipOverride())
    val sessionChips: StateFlow<ChipOverride> = _sessionChips.asStateFlow()

    fun openSettings(tab: Int) {
        _settingsInitialTab.value = tab
        navigate(Screen.Settings)
    }

    /** Open Settings from the player without stopping playback. */
    fun openSettingsFromPlayer() {
        val st = PlayerHolder.peek()?.state?.value
        val isAudioNow = st != null && (st.audioOnly || !st.hasVideo)
        _settingsInitialTab.value = if (isAudioNow) 3 else 2
        _settingsFromPlayer.value = true
        navigate(Screen.Settings)
    }

    fun consumeSettingsFromPlayer() {
        _settingsFromPlayer.value = false
    }

    /** Saved defaults, plus a file or session override when one is active. */
    fun effectiveSettings(uri: String? = currentItem()?.uri): Settings {
        val defaults = prefs.settings.value
        return PlayerChips.merge(defaults, PlayerChips.overlay(defaults, _sessionChips.value, uri))
    }

    fun setChipPersist(mode: String) {
        prefs.update { it.copy(chipPersist = mode) }
        _sessionChips.value = ChipOverride()
        applySettings()
        applyRememberedAspect()
    }

    /** Drop session chip changes when the player is closed. */
    fun endChipSession() {
        if (PlayerChips.mode(prefs.settings.value) != PlayerChips.SESSION) return
        if (_sessionChips.value.isEmpty()) return
        _sessionChips.value = ChipOverride()
        applySettings()
        applyRememberedAspect()
    }

    fun applyRememberedAspect(uri: String? = currentItem()?.uri) {
        val mode = PlayerChips.aspect(prefs.settings.value, _sessionChips.value, uri)
        if (controller().state.value.aspect != mode) controller().setAspect(mode)
    }

    private fun persistChip(transform: (ChipOverride) -> ChipOverride) {
        val defaults = prefs.settings.value
        val uri = currentItem()?.uri
        val base = PlayerChips.overlay(defaults, _sessionChips.value, uri)
        val next = PlayerChips.normalize(transform(base), defaults)
        when (PlayerChips.mode(defaults)) {
            PlayerChips.FILE -> {
                if (uri.isNullOrBlank()) return
                val map = PlayerChips.parse(defaults.chipFiles)
                if (next.isEmpty()) map.remove(uri) else {
                    map.remove(uri)
                    map[uri] = next
                }
                prefs.update { it.copy(chipFiles = PlayerChips.encode(PlayerChips.trim(map))) }
            }
            PlayerChips.PERMANENT -> Unit
            else -> _sessionChips.value = next
        }
    }

    /** Player toggle. On uses the safe hardware path; off is software decode. */
    fun setHardwareDecoding(enabled: Boolean) {
        val chosen = if (enabled) "auto-safe" else "off"
        if (PlayerChips.mode(prefs.settings.value) == PlayerChips.PERMANENT) {
            prefs.update { it.copy(hwdec = chosen) }
        } else {
            persistChip { it.copy(hwdec = chosen) }
        }
        applySettings()
        notify(if (enabled) "Hardware decoding on" else "Software decoding")
    }

    /** Compress HDR video onto an SDR screen. Off clips highlights instead. */
    fun setToneMappingEnabled(enabled: Boolean) {
        if (PlayerChips.mode(prefs.settings.value) == PlayerChips.PERMANENT) {
            prefs.update { it.copy(toneMapHdr = enabled) }
        } else {
            persistChip { it.copy(toneMapHdr = enabled) }
        }
        applySettings()
        notify(if (enabled) "Tone mapping on" else "Tone mapping off")
    }

    /** Expand SDR video onto an HDR screen. Off leaves it in SDR. */
    fun setInverseToneMappingEnabled(enabled: Boolean) {
        if (PlayerChips.mode(prefs.settings.value) == PlayerChips.PERMANENT) {
            prefs.update { it.copy(inverseToneMap = enabled) }
        } else {
            persistChip { it.copy(inverseToneMap = enabled) }
        }
        applySettings()
        notify(if (enabled) "Inverse tone mapping on" else "Inverse tone mapping off")
    }

    /** Flatten a 3D video to one eye, or show the source layout unchanged. */
    fun toggleStereoFlatten() {
        val live = effectiveSettings()
        val info = Stereo3d.detect(controller().state.value, live)
        if (!info.is3d) return
        val flatten = live.stereoPlayAs2d
        if (PlayerChips.mode(prefs.settings.value) == PlayerChips.PERMANENT) {
            if (flatten) prefs.update { it.copy(stereoPlayAs2d = false, stereoOutput = info.layout) }
            else prefs.update { it.copy(stereoPlayAs2d = true) }
        } else if (flatten) {
            persistChip { it.copy(stereoPlayAs2d = false, stereoOutput = info.layout) }
        } else {
            persistChip { it.copy(stereoPlayAs2d = true) }
        }
        applySettings()
        notify(if (flatten) "3D" else "3D->2D")
    }

    /** Advance SBS, TAB, AFR, A3D and pack the frame into that layout. */
    fun cycleStereoFormat() {
        val live = effectiveSettings()
        val info = Stereo3d.detect(controller().state.value, live)
        if (!info.is3d) return
        val output = Stereo3d.outputOf(live, info)
        val shown = Stereo3d.activeFormat(info, output)
        val next = Stereo3d.nextFormat(shown)
        if (PlayerChips.mode(prefs.settings.value) == PlayerChips.PERMANENT) {
            prefs.update { it.copy(stereoPlayAs2d = false, stereoOutput = next) }
        } else {
            persistChip { it.copy(stereoPlayAs2d = false, stereoOutput = next) }
        }
        applySettings()
        notify(Stereo3d.conversionLabel(info, next))
    }

    /** Aspect chip and the aspect menu. Follows the player-toggle persistence. */
    fun setPlayerAspect(mode: String) {
        if (PlayerChips.mode(prefs.settings.value) == PlayerChips.PERMANENT) {
            prefs.update { it.copy(chipAspect = mode) }
        } else {
            persistChip { it.copy(aspect = mode) }
        }
        controller().setAspect(mode)
    }

    /** Apply a quality preset, keeping personal fields (language, seek, accent, sort). */
    fun applyQualityProfile(profile: QualityProfile) {
        prefs.update { QualityPresets.apply(it, profile) }
        applySettings()
        notify("Applied ${profile.label}")
    }

    /** The current media, windowed to three seconds around its position. */
    fun currentPreview(): PreviewSource? {
        val item = currentItem() ?: return null
        val url = resolveUrl(item) ?: return null
        val pos = controller().state.value.position
        return PreviewSource(url, (pos - 1.5).coerceAtLeast(0.0), pos + 1.5)
    }
}
