package ru.radiomedved.app.ui

import android.content.res.Configuration
import androidx.compose.foundation.border
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import ru.radiomedved.app.ui.theme.RmText

/** Layout families supported by Radio Medved: phones, tablets/foldables and Android TV. */
enum class RmDeviceMode { PHONE, TABLET, TV }

@Immutable
data class RmWindowInfo(
    val mode: RmDeviceMode,
    val widthDp: Int,
    val heightDp: Int,
    val fontScale: Float,
) {
    val isTv: Boolean get() = mode == RmDeviceMode.TV
    val isTablet: Boolean get() = mode == RmDeviceMode.TABLET
    val isWide: Boolean get() = mode != RmDeviceMode.PHONE
}

/** Pure classification helper so the adaptive breakpoints are covered by JVM tests. */
fun rmDeviceModeFor(
    widthDp: Int,
    heightDp: Int,
    smallestWidthDp: Int,
    isTelevision: Boolean,
): RmDeviceMode = when {
    isTelevision -> RmDeviceMode.TV
    smallestWidthDp >= 600 || (widthDp >= 720 && heightDp >= 600) -> RmDeviceMode.TABLET
    else -> RmDeviceMode.PHONE
}

fun adjustEqualizerValue(current: Float, delta: Float, min: Float, max: Float): Float =
    (current + delta).coerceIn(min, max)

@Composable
fun rememberRmWindowInfo(): RmWindowInfo {
    val config = LocalConfiguration.current
    val density = LocalDensity.current
    val isTelevision = (config.uiMode and Configuration.UI_MODE_TYPE_MASK) == Configuration.UI_MODE_TYPE_TELEVISION
    val mode = rmDeviceModeFor(
        widthDp = config.screenWidthDp,
        heightDp = config.screenHeightDp,
        smallestWidthDp = config.smallestScreenWidthDp,
        isTelevision = isTelevision,
    )
    return remember(mode, config.screenWidthDp, config.screenHeightDp, density.fontScale) {
        RmWindowInfo(
            mode = mode,
            widthDp = config.screenWidthDp,
            heightDp = config.screenHeightDp,
            fontScale = density.fontScale,
        )
    }
}

val LocalRmWindowInfo = staticCompositionLocalOf {
    RmWindowInfo(
        mode = RmDeviceMode.PHONE,
        widthDp = 390,
        heightDp = 844,
        fontScale = 1f,
    )
}

/**
 * Android TV remote (D-pad) focus indicator. On phones and tablets this is a
 * no-op; on TV it adds a crisp high-contrast outline around the focused item.
 */
@Composable
fun Modifier.rmFocusRing(
    shape: Shape = RoundedCornerShape(14.dp),
    color: Color = Color.Unspecified,
    width: Dp = 3.dp,
): Modifier {
    if (!LocalRmWindowInfo.current.isTv) return this
    var focused by remember { mutableStateOf(false) }
    val ringColor = if (color == Color.Unspecified) RmText else color
    return this
        .onFocusChanged { focused = it.isFocused || it.hasFocus }
        .border(width, if (focused) ringColor else Color.Transparent, shape)
}

/** Lets the Android TV remote change a Material 3 Slider with left/right/up/down. */
@Composable
fun Modifier.rmSliderKeys(
    value: Float,
    range: ClosedFloatingPointRange<Float>,
    step: Float,
    onChange: (Float) -> Unit,
): Modifier {
    if (!LocalRmWindowInfo.current.isTv) return this
    val currentValue by rememberUpdatedState(value)
    val currentRange by rememberUpdatedState(range)
    val currentOnChange by rememberUpdatedState(onChange)
    return onPreviewKeyEvent { event ->
        if (event.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
        val delta = when (event.key) {
            Key.DirectionRight, Key.DirectionUp -> step
            Key.DirectionLeft, Key.DirectionDown -> -step
            else -> return@onPreviewKeyEvent false
        }
        val next = (currentValue + delta).coerceIn(currentRange.start, currentRange.endInclusive)
        if (next != currentValue) currentOnChange(next)
        true
    }
}
