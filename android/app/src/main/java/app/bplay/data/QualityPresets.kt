package app.bplay.data

/**
 * A named bundle of playback settings. Applying a preset replaces all the
 * quality-related fields; personal fields (language, seek step, accent,
 * sort, local folder) are left alone.
 */
enum class QualityProfile(val label: String, val description: String) {
    VeryLow("Very Low", "Minimum CPU/GPU: hardware decode auto, skip deblocking, drop frames, nearest-neighbour scaling."),
    Low("Low", "Light load: hardware decode auto, fast scalers, no debanding or interpolation."),
    Medium("Medium (mpv defaults)", "mpv-style defaults: lanczos scaling, safe hardware decode, balanced."),
    High("High (default)", "Our default: hardware decode + ewa_lanczos, FSR-friendly, smooth."),
    VeryHigh("Very High", "Best quality: heavy scalers, frame interpolation, debanding, FSRCNNX."),
}

/** The quality-related fields a profile controls. */
data class QualityValues(
    val hwdec: String, val cacheMb: Int, val upscaler: String,
    val chromaUpscaler: String, val downscaler: String, val dither: String,
    val deband: Boolean, val interpolation: Boolean, val tscale: String,
    val videoSync: String, val skipLoopFilter: String, val frameDrop: String,
    val lavcFast: Boolean, val skipFrame: String, val vdThreads: Int,
    val shaderIds: Set<String>,
)

object QualityPresets {
    private const val BUILTIN_FSR = "builtin-fsr"
    private const val BUILTIN_FSRCNNX = "builtin-fsrcnnx"

    /** Canonical values for each profile. */
    fun values(profile: QualityProfile): QualityValues = values(profile.name)

    /** Built-in values by id (user profiles are resolved by ProfileStore). */
    fun values(profileId: String): QualityValues {
        val profile = QualityProfile.entries.firstOrNull { it.name == profileId }
            ?: return values(QualityProfile.High)
        val shaders = when (profile) {
            QualityProfile.VeryLow, QualityProfile.Low, QualityProfile.Medium -> emptySet()
            QualityProfile.High -> setOf(BUILTIN_FSR)
            QualityProfile.VeryHigh -> setOf(BUILTIN_FSRCNNX)
        }
        return when (profile) {
            QualityProfile.VeryLow -> QualityValues(
                "auto", 32, "nearest", "bilinear", "bilinear", "no",
                false, false, "oversample", "audio", "all", "decoder+vo",
                true, "all", 1, shaders,
            )
            QualityProfile.Low -> QualityValues(
                "auto", 32, "bilinear", "bilinear", "bilinear", "no",
                false, false, "linear", "audio", "nonref", "vo",
                false, "default", 2, shaders,
            )
            QualityProfile.Medium -> QualityValues(
                "auto-safe", 64, "lanczos", "bilinear", "bilinear", "fruit",
                false, false, "mitchell", "audio", "default", "vo",
                false, "default", 0, shaders,
            )
            QualityProfile.High -> QualityValues(
                "auto-safe", 64, "ewa_lanczos", "spline36", "spline36", "fruit",
                false, false, "mitchell", "audio", "default", "vo",
                false, "default", 0, shaders,
            )
            QualityProfile.VeryHigh -> QualityValues(
                "auto-safe", 128, "ewa_lanczossharp", "spline36", "spline36", "error-diffusion",
                true, true, "lanczos", "display-resample", "default", "no",
                false, "default", 0, shaders,
            )
        }
    }

    /** Builds the quality fields for a preset, keeping the user's personal fields. */
    fun apply(base: Settings, profile: QualityProfile, canonical: QualityValues = values(profile)): Settings {
        // Keep installed shaders; enable the ones this profile expects, disable
        // the ones it doesn't (so applying a preset visibly changes the chain).
        val merged = base.shaders.map { s ->
            s.copy(enabled = s.id in canonical.shaderIds)
        }
        return base.copy(
            profile = profile.name,
            hwdec = canonical.hwdec, cacheMb = canonical.cacheMb,
            upscaler = canonical.upscaler, chromaUpscaler = canonical.chromaUpscaler,
            downscaler = canonical.downscaler, dither = canonical.dither,
            deband = canonical.deband, interpolation = canonical.interpolation,
            tscale = canonical.tscale, videoSync = canonical.videoSync,
            skipLoopFilter = canonical.skipLoopFilter, frameDrop = canonical.frameDrop,
            lavcFast = canonical.lavcFast, skipFrame = canonical.skipFrame,
            vdThreads = canonical.vdThreads,
            shaders = merged,
        )
    }

    /** Capture the current quality values from Settings. */
    fun capture(s: Settings) = QualityValues(
        s.hwdec, s.cacheMb, s.upscaler, s.chromaUpscaler, s.downscaler, s.dither,
        s.deband, s.interpolation, s.tscale, s.videoSync, s.skipLoopFilter,
        s.frameDrop, s.lavcFast, s.skipFrame, s.vdThreads,
        s.shaders.filter { it.enabled }.map { it.id }.toSet(),
    )

    /** Apply arbitrary quality values to Settings (keeps personal fields). */
    fun applyValues(base: Settings, profileId: String, v: QualityValues): Settings {
        val merged = base.shaders.map { s -> s.copy(enabled = s.id in v.shaderIds) }
        return base.copy(
            profile = profileId,
            hwdec = v.hwdec, cacheMb = v.cacheMb, upscaler = v.upscaler,
            chromaUpscaler = v.chromaUpscaler, downscaler = v.downscaler,
            dither = v.dither, deband = v.deband, interpolation = v.interpolation,
            tscale = v.tscale, videoSync = v.videoSync, skipLoopFilter = v.skipLoopFilter,
            frameDrop = v.frameDrop, lavcFast = v.lavcFast, skipFrame = v.skipFrame,
            vdThreads = v.vdThreads, shaders = merged,
        )
    }

    /** The set of quality field names that differ from the active profile. */
    fun deviations(s: Settings): Set<String> {
        val profile = QualityProfile.entries.firstOrNull { it.name == s.profile }
            ?: return emptySet()
        val v = values(profile)
        val out = mutableSetOf<String>()
        fun add(name: String, diff: Boolean) { if (diff) out.add(name) }
        add("hwdec", s.hwdec != v.hwdec)
        add("cacheMb", s.cacheMb != v.cacheMb)
        add("upscaler", s.upscaler != v.upscaler)
        add("chromaUpscaler", s.chromaUpscaler != v.chromaUpscaler)
        add("downscaler", s.downscaler != v.downscaler)
        add("dither", s.dither != v.dither)
        add("deband", s.deband != v.deband)
        add("interpolation", s.interpolation != v.interpolation)
        add("tscale", s.tscale != v.tscale)
        add("videoSync", s.videoSync != v.videoSync)
        add("skipLoopFilter", s.skipLoopFilter != v.skipLoopFilter)
        add("frameDrop", s.frameDrop != v.frameDrop)
        add("lavcFast", s.lavcFast != v.lavcFast)
        add("skipFrame", s.skipFrame != v.skipFrame)
        add("vdThreads", s.vdThreads != v.vdThreads)
        // Only count installed shaders that should not be present, or enabled
        // shaders missing from the profile's shader set.
        add("shaders", s.shaders.any { it.enabled && it.id !in v.shaderIds })
        return out
    }
}
