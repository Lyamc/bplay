package app.bplay.ui.screens

import androidx.compose.ui.graphics.Color

/** Semantic colours for settings/shader tags. */
object TagColors {
    // Cost / problem tags — amber and red signal "watch out".
    private val Warning = Color(0xFFFFC107)      // amber
    private val Danger = Color(0xFFF44336)       // red
    // Positive / cheap tags.
    private val Good = Color(0xFF81C784)         // green
    // Neutral category tags.
    private val Category = Color(0xFF64B5F6)     // blue
    private val Default = Color(0xFF4DB6AC)      // teal

    fun colorFor(tag: String): Color = when (tag.lowercase()) {
        "heavy", "high gpu", "judder", "noisy", "audio-drop" -> Danger
        "modified", "ringing" -> Warning
        "fast", "efficient", "soft", "low", "android" -> Good
        "default" -> Default
        else -> Category
    }
}
