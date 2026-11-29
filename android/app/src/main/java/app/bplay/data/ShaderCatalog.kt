package app.bplay.data

/** A shader shipped in the APK and offered in Settings. */
data class BuiltInShader(
    val id: String,
    val name: String,
    val asset: String,
    val description: String,
    val tags: List<String> = emptyList(),
)

/**
 * Ordered as a sensible chain: pick one luma upscaler, then optional
 * sharpeners and chroma shaders. The UI says this explicitly.
 */
val BUILT_IN_SHADERS = listOf(
    BuiltInShader(
        id = "builtin-fsr",
        name = "FSR (FidelityFX Super Resolution)",
        asset = "shaders/FSR.glsl",
        description = "AMD FidelityFX upscaler. Reconstructs edges while upscaling; good for 720p to 1080p/1440p.",
        tags = listOf("general", "upscaler", "sharp"),
    ),
    BuiltInShader(
        id = "builtin-anime4k",
        name = "Anime4K Upscale CNN x2 M",
        asset = "shaders/Anime4K_Upscale_CNN_x2_M.glsl",
        description = "Line reconstruction and 2x upscaling for anime and animation.",
        tags = listOf("animation", "upscaler", "2x"),
    ),
    BuiltInShader(
        id = "builtin-ravu",
        name = "RAVU Lite AR R4",
        asset = "shaders/ravu-lite-ar-r4.hook",
        description = "Neural upscaler with anti-ringing. Balanced for mixed content; heavier GPU load.",
        tags = listOf("general", "upscaler", "anti-ringing", "high gpu"),
    ),
    BuiltInShader(
        id = "builtin-fsrcnnx",
        name = "FSRCNNX x2 16-0-4-1",
        asset = "shaders/FSRCNNX_x2_16-0-4-1.glsl",
        description = "CNN reconstruction for live action. Sharp and detailed; high GPU load.",
        tags = listOf("live action", "upscaler", "high gpu"),
    ),
    BuiltInShader(
        id = "builtin-ssimsuperres",
        name = "SSimSuperRes",
        asset = "shaders/SSimSuperRes.glsl",
        description = "Accurate sharpener with anti-ringing. Pairs well with FSRCNNX for realistic content.",
        tags = listOf("sharpener", "live action"),
    ),
    BuiltInShader(
        id = "builtin-krigbilateral",
        name = "KrigBilateral",
        asset = "shaders/KrigBilateral.glsl",
        description = "Luma-guided chroma upscaler. Smooth colour edges without halos.",
        tags = listOf("chroma", "upscaler"),
    ),
    BuiltInShader(
        id = "builtin-cfl",
        name = "CfL (Chroma from Luma)",
        asset = "shaders/CfL_Prediction.glsl",
        description = "Predicts chroma from luma. Restores colour detail on subsampled video.",
        tags = listOf("chroma", "colour"),
    ),
    BuiltInShader(
        id = "builtin-adaptive-sharpen",
        name = "Adaptive Sharpen",
        asset = "shaders/adaptive-sharpen.glsl",
        description = "Lightweight edge-aware sharpening; low performance cost.",
        tags = listOf("sharpener", "fast"),
    ),
)
