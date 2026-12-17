@file:OptIn(ExperimentalLayoutApi::class)

package app.bplay.ui

import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.navigationBarsIgnoringVisibility
import androidx.compose.foundation.layout.statusBarsIgnoringVisibility
import androidx.compose.foundation.layout.systemBarsIgnoringVisibility
import androidx.compose.runtime.Composable

/** Status and navigation bars at full size, whether or not they are showing. */
val stableSystemBars: WindowInsets
    @Composable get() = WindowInsets.systemBarsIgnoringVisibility

/** Navigation bar at full size, whether or not it is showing. */
val stableNavigationBars: WindowInsets
    @Composable get() = WindowInsets.navigationBarsIgnoringVisibility

/** Status bar at full size, whether or not it is showing. */
val stableStatusBars: WindowInsets
    @Composable get() = WindowInsets.statusBarsIgnoringVisibility
