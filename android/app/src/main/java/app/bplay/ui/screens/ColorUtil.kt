package app.bplay.ui.screens

import androidx.compose.ui.graphics.Color

/** Parse #RRGGBB or #AARRGGBB into a Compose Color. */
fun parseHexColor(value: String, default: Color = Color.White): Color {
    return try {
        val hex = value.trim().removePrefix("#")
        when (hex.length) {
            6 -> Color(0xFF000000L or hex.toLong(16))
            8 -> Color(hex.toLong(16))
            else -> default
        }
    } catch (_: Exception) {
        default
    }
}

/** Apply an opacity multiplier to a colour. */
fun Color.withOpacity(opacity: Float): Color = copy(alpha = (alpha * opacity.coerceIn(0f, 1f)))
