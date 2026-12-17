package app.bplay.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp

private fun accentColor(name: String): Color = when (name) {
    "amber" -> AccentAmber
    "violet" -> AccentViolet
    else -> PrimaryTeal
}

fun bplayColorScheme(accent: String = "teal") = darkColorScheme(
    primary = accentColor(accent),
    onPrimary = if (accent == "teal") OnPrimaryTeal else Color(0xFF12100A),
    primaryContainer = accentColor(accent).copy(alpha = 0.18f),
    onPrimaryContainer = accentColor(accent),
    secondary = TextSecondary,
    onSecondary = Bg,
    background = Bg,
    onBackground = TextPrimary,
    surface = SurfaceDark,
    onSurface = TextPrimary,
    surfaceVariant = SurfaceHigh,
    onSurfaceVariant = TextSecondary,
    outline = OutlineDark,
    outlineVariant = OutlineDark,
    error = ErrorRed,
    onError = Color.Black,
)

/** Scales every font size by [scale] so the App text-size setting takes effect. */
fun bplayTypography(scale: Float = 1f): Typography {
    fun scaled(sp: Float) = (sp * scale).sp
    return Typography(
        titleLarge = TextStyle(fontSize = scaled(22f), fontWeight = FontWeight.SemiBold),
        titleMedium = TextStyle(fontSize = scaled(17f), fontWeight = FontWeight.SemiBold),
        bodyLarge = TextStyle(fontSize = scaled(16f)),
        bodyMedium = TextStyle(fontSize = scaled(14f)),
        labelLarge = TextStyle(fontSize = scaled(14f), fontWeight = FontWeight.Medium),
        labelMedium = TextStyle(fontSize = scaled(12f)),
        labelSmall = TextStyle(fontSize = scaled(11f)),
    )
}

@Composable
fun BPlayTheme(accent: String = "teal", textScale: Float = 1f, content: @Composable () -> Unit) {
    // Dark-first by design; system light mode does not change the palette.
    @Suppress("UNUSED_EXPRESSION")
    isSystemInDarkTheme()
    MaterialTheme(
        colorScheme = bplayColorScheme(accent),
        typography = bplayTypography(textScale),
        content = content,
    )
}
