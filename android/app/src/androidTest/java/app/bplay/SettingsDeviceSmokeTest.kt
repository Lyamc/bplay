package app.bplay

import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** On-device smoke test for every Settings tab. */
@RunWith(AndroidJUnit4::class)
class SettingsDeviceSmokeTest {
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

        rule.onNodeWithTag("settings_tab_6").performScrollTo().performClick()
        rule.waitForIdle()
        assertTrue(
            rule.onAllNodesWithText("Re-encode H.264 + AAC").fetchSemanticsNodes().isNotEmpty(),
        )
    }
}
