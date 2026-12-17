package app.bplay.ui.components

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.isSpecified
import app.bplay.data.DisplayNames
import kotlinx.coroutines.delay

/** Browser long-name modes. "scroll" is the original sliding window. */
const val NAME_SCROLL = "scroll"
const val NAME_WRAP = "wrap"
const val NAME_MIDDLE = "middle"
const val NAME_CYCLE = "cycle"

/** Characters that fit in [width] when both ends may need an ellipsis. */
private fun fittingChars(
    text: String,
    measurer: TextMeasurer,
    style: TextStyle,
    width: Int,
): Int {
    val ellipsis = measurer.measure(AnnotatedString("…"), style).size.width * 2
    var lo = 0
    var hi = text.length
    while (lo < hi) {
        val mid = (lo + hi + 1) / 2
        val w = measurer.measure(AnnotatedString(text.take(mid)), style).size.width + ellipsis
        if (w <= width) lo = mid else hi = mid - 1
    }
    return lo
}

/**
 * A fixed-width window over a long name. It rests on the beginning
 * ("some words that a…"), slides to the end ("…s that are too long"), rests
 * there, then slides back. No glyph ever leaves the column.
 */
@Composable
fun BounceMarqueeText(
    text: String,
    style: TextStyle,
    color: Color,
    modifier: Modifier = Modifier,
    animate: Boolean = true,
) {
    val measurer = rememberTextMeasurer()
    val progress = remember { Animatable(0f) }
    BoxWithConstraints(Modifier.fillMaxWidth().then(modifier)) {
        val width = constraints.maxWidth
        val fullWidth = remember(text, style) {
            measurer.measure(AnnotatedString(text), style).size.width
        }
        val chars = remember(text, style, width) {
            fittingChars(text, measurer, style, width)
        }
        val overflows = fullWidth > width && chars > 0

        LaunchedEffect(overflows, text, animate) {
            progress.snapTo(0f)
            if (!overflows || !animate) return@LaunchedEffect
            while (true) {
                delay(3_000)
                progress.animateTo(1f, tween(900, easing = FastOutSlowInEasing))
                delay(3_000)
                progress.animateTo(0f, tween(900, easing = FastOutSlowInEasing))
            }
        }

        // Build the visible window directly from the animation position. There
        // is no translated text object, so it can never be blank or run off.
        val shown = if (!overflows) {
            text
        } else {
            val span = text.length - chars
            val start = (progress.value * span).toInt().coerceIn(0, span)
            val window = text.substring(start, start + chars)
            val prefix = if (start > 0) "…" else ""
            val suffix = if (start + chars < text.length) "…" else ""
            prefix + window + suffix
        }

        Text(
            shown,
            style = style,
            color = color,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

/**
 * Long file name in the browser.
 * scroll keeps the sliding window. wrap shows every character.
 * middle keeps the two ends. cycle swaps the ends with the middle.
 */
@Composable
fun FileNameText(
    text: String,
    style: TextStyle,
    color: Color,
    mode: String,
    modifier: Modifier = Modifier,
    animate: Boolean = true,
) {
    val shown = DisplayNames.humanize(text)
    when (mode) {
        NAME_WRAP -> WrappedName(shown, style, color, modifier)
        NAME_MIDDLE -> MiddleName(shown, style, color, cycle = false, modifier, animate)
        NAME_CYCLE -> MiddleName(shown, style, color, cycle = true, modifier, animate)
        else -> BounceMarqueeText(shown, style, color, modifier, animate)
    }
}

@Composable
private fun WrappedName(
    text: String,
    style: TextStyle,
    color: Color,
    modifier: Modifier,
) {
    val measurer = rememberTextMeasurer()
    BoxWithConstraints(Modifier.fillMaxWidth().then(modifier)) {
        val width = constraints.maxWidth
        val fitted = remember(text, style, width) {
            var scale = 1f
            var lines = wrapLines(text, measurer, style, width, scale)
            var steps = 0
            while (lines.size > 8 && scale > 0.55f && steps < 8) {
                scale -= 0.06f
                lines = wrapLines(text, measurer, style, width, scale)
                steps++
            }
            scale to lines
        }
        Text(
            fitted.second.joinToString("\n"),
            style = style.scaled(fitted.first),
            color = color,
        )
    }
}

@Composable
private fun MiddleName(
    text: String,
    style: TextStyle,
    color: Color,
    cycle: Boolean,
    modifier: Modifier,
    animate: Boolean = true,
) {
    val measurer = rememberTextMeasurer()
    val fade = remember { Animatable(1f) }
    var showCenter by remember(text) { mutableStateOf(false) }
    BoxWithConstraints(Modifier.fillMaxWidth().then(modifier)) {
        val width = constraints.maxWidth
        val ends = remember(text, style, width) { cutMiddle(text, measurer, style, width) }
        val center = remember(text, style, width) { cutCenter(text, measurer, style, width) }
        val animating = cycle && animate && ends != text
        LaunchedEffect(animating, text) {
            showCenter = false
            fade.snapTo(1f)
            if (!animating) return@LaunchedEffect
            while (true) {
                delay(3_000)
                fade.animateTo(0f, tween(350, easing = FastOutSlowInEasing))
                showCenter = !showCenter
                fade.animateTo(1f, tween(350, easing = FastOutSlowInEasing))
            }
        }
        Text(
            if (showCenter) center else ends,
            style = style,
            color = color,
            maxLines = 1,
            softWrap = false,
            overflow = TextOverflow.Clip,
            modifier = Modifier.alpha(fade.value),
        )
    }
}

/** Whole name, broken onto extra lines. A word wider than the row breaks mid-word. */
private fun wrapLines(
    text: String,
    measurer: TextMeasurer,
    style: TextStyle,
    width: Int,
    scale: Float,
): List<String> {
    if (text.isEmpty()) return listOf("")
    if (width <= 0) return listOf(text)
    val sized = style.scaled(scale)
    val out = ArrayList<String>()
    var rest = text
    var guard = 0
    while (rest.isNotEmpty() && guard < 64) {
        guard++
        if (measurer.measure(AnnotatedString(rest), sized).size.width <= width) {
            out.add(rest)
            rest = ""
            break
        }
        var lo = 1
        var hi = rest.length - 1
        var fit = 1
        while (lo <= hi) {
            val mid = (lo + hi + 1) / 2
            val w = measurer.measure(AnnotatedString(rest.take(mid)), sized).size.width
            if (w <= width) {
                fit = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        val space = rest.lastIndexOf(' ', (fit - 1).coerceAtLeast(0))
        val breakAt = if (space > 0) space else fit.coerceAtLeast(1)
        out.add(rest.substring(0, breakAt).trimEnd())
        rest = rest.substring(breakAt).trimStart()
    }
    if (rest.isNotEmpty()) out.add(rest)
    return out
}

/** "something lon…episode 1.mkv" */
private fun cutMiddle(
    text: String,
    measurer: TextMeasurer,
    style: TextStyle,
    width: Int,
): String = cutEdges(text, measurer, style, width, center = false)

/** "…long for a show name…" */
private fun cutCenter(
    text: String,
    measurer: TextMeasurer,
    style: TextStyle,
    width: Int,
): String = cutEdges(text, measurer, style, width, center = true)

private fun cutEdges(
    text: String,
    measurer: TextMeasurer,
    style: TextStyle,
    width: Int,
    center: Boolean,
): String {
    if (text.isEmpty() || width <= 0) return text
    if (measurer.measure(AnnotatedString(text), style).size.width <= width) return text
    val ell = "…"
    val ellWidth = measurer.measure(AnnotatedString(ell), style).size.width
    val marks = if (center) ellWidth * 2 else ellWidth
    if (marks >= width) return ell
    var lo = 1
    var hi = text.length - 1
    var bestKeep = 1
    while (lo <= hi) {
        val keep = (lo + hi) / 2
        val candidate = edged(text, keep, center)
        val w = measurer.measure(AnnotatedString(candidate), style).size.width
        if (w <= width) {
            bestKeep = keep
            lo = keep + 1
        } else {
            hi = keep - 1
        }
    }
    return edged(text, bestKeep, center)
}

private fun edged(text: String, keep: Int, center: Boolean): String {
    val count = keep.coerceIn(1, text.length)
    if (count >= text.length) return text
    val ell = "…"
    if (center) {
        val start = (text.length - count) / 2
        return ell + text.substring(start, start + count) + ell
    }
    val head = count / 2
    val tail = count - head
    return text.take(head) + ell + text.takeLast(tail)
}

private fun TextStyle.scaled(scale: Float): TextStyle {
    if (scale >= 0.99f) return this
    return copy(
        fontSize = fontSize * scale,
        lineHeight = if (lineHeight.isSpecified) lineHeight * scale else TextUnit.Unspecified,
    )
}
