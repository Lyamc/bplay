package app.bplay

import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * JVM/CI smoke coverage for every Settings tab (including Export, which once
 * crashed on composition because of a nested vertical scroll container).
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], qualifiers = "w360dp-h800dp")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class SettingsSmokeTest {
    @get:Rule
    val rule = createAndroidComposeRule<MainActivity>()

    @Test
    fun everySettingsTabOpensWithoutCrashing() {
        rule.onNodeWithContentDescription("Settings").performClick()
        rule.waitForIdle()

        for (i in 0..8) {
            rule.onNodeWithTag("settings_tab_$i").performScrollTo().performClick()
            rule.waitForIdle()
            rule.onNodeWithTag("settings_tab_$i").assertIsSelected()
        }

        // Regression assertion for the Export tab that previously crashed.
        rule.onNodeWithTag("settings_tab_6").performScrollTo().performClick()
        rule.waitForIdle()
        assertTrue(
            rule.onAllNodesWithText("Re-encode H.264 + AAC").fetchSemanticsNodes().isNotEmpty(),
        )
    }
}
