package ru.radiomedved.app.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.ExperimentalTextApi
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontVariation
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import ru.radiomedved.app.R

/**
 * Semantic colour palette for Radio Medved.
 *
 * Light and dark values are checked for WCAG 2.1 contrast: body text is at
 * least 4.5:1 on both background layers, and accent fills pair with their own
 * foreground colour. See `android/DESIGN.md` for the numbers.
 */
@Immutable
data class RmPalette(
    val dark: Boolean,
    val bg: Color,
    val bgElev: Color,
    val bgElev2: Color,
    val bgHighlight: Color,
    val orange: Color,
    val orangeLight: Color,
    val onOrange: Color,
    val live: Color,
    val liveText: Color,
    val green: Color,
    val text: Color,
    val textSub: Color,
    val textMuted: Color,
    val border: Color,
    val fillSubtle: Color,
    val fillMedium: Color,
    val fillStrong: Color,
    val inputBg: Color,
    val scrim: Color,
    val glow: Color,
)

internal val DarkRmPalette = RmPalette(
    dark = true,
    bg = Color(0xFF121212),
    bgElev = Color(0xFF1C1C1E),
    bgElev2 = Color(0xFF2C2C2E),
    bgHighlight = Color(0xFF1A1A1A),
    orange = Color(0xFFFF8A00),
    orangeLight = Color(0xFFFFB65C),
    onOrange = Color.Black,
    live = Color(0xFFE0244A),
    liveText = Color(0xFFFF6B7F),
    green = Color(0xFF3CD67C),
    text = Color(0xFFFFFFFF),
    textSub = Color(0xFFB8B8BF),
    textMuted = Color(0xFF9A9AA2),
    border = Color(0x24FFFFFF),
    fillSubtle = Color(0x0FFFFFFF),
    fillMedium = Color(0x17FFFFFF),
    fillStrong = Color(0x26FFFFFF),
    inputBg = Color(0xFF121212),
    scrim = Color(0xD9000000),
    glow = Color(0x29FF8A00),
)

internal val LightRmPalette = RmPalette(
    dark = false,
    bg = Color(0xFFF2F2F7),
    bgElev = Color(0xFFFFFFFF),
    bgElev2 = Color(0xFFE5E5EA),
    bgHighlight = Color(0xFFE9E9EE),
    orange = Color(0xFFA84200),
    orangeLight = Color(0xFFC25200),
    onOrange = Color.White,
    live = Color(0xFFC4002B),
    liveText = Color(0xFFB00026),
    green = Color(0xFF006B33),
    text = Color(0xFF000000),
    textSub = Color(0xFF595960),
    textMuted = Color(0xFF6B6B72),
    border = Color(0x1F000000),
    fillSubtle = Color(0x0D000000),
    fillMedium = Color(0x14000000),
    fillStrong = Color(0x22000000),
    inputBg = Color(0xFFF7F7FA),
    scrim = Color(0xB3000000),
    glow = Color(0x1AFF8A00),
)

internal val LocalRmPalette = staticCompositionLocalOf { DarkRmPalette }

val RmBg: Color
    @Composable @ReadOnlyComposable get() = LocalRmPalette.current.bg
val RmBgElev: Color
    @Composable @ReadOnlyComposable get() = LocalRmPalette.current.bgElev
val RmBgElev2: Color
    @Composable @ReadOnlyComposable get() = LocalRmPalette.current.bgElev2
val RmBgHighlight: Color
    @Composable @ReadOnlyComposable get() = LocalRmPalette.current.bgHighlight
val RmOrange: Color
    @Composable @ReadOnlyComposable get() = LocalRmPalette.current.orange
val RmOrangeLight: Color
    @Composable @ReadOnlyComposable get() = LocalRmPalette.current.orangeLight
val RmOnOrange: Color
    @Composable @ReadOnlyComposable get() = LocalRmPalette.current.onOrange
val RmLive: Color
    @Composable @ReadOnlyComposable get() = LocalRmPalette.current.live
val RmTextLive: Color
    @Composable @ReadOnlyComposable get() = LocalRmPalette.current.liveText
val RmGreen: Color
    @Composable @ReadOnlyComposable get() = LocalRmPalette.current.green
val RmText: Color
    @Composable @ReadOnlyComposable get() = LocalRmPalette.current.text
val RmTextSub: Color
    @Composable @ReadOnlyComposable get() = LocalRmPalette.current.textSub
val RmTextMuted: Color
    @Composable @ReadOnlyComposable get() = LocalRmPalette.current.textMuted
val RmBorder: Color
    @Composable @ReadOnlyComposable get() = LocalRmPalette.current.border
val RmFillSubtle: Color
    @Composable @ReadOnlyComposable get() = LocalRmPalette.current.fillSubtle
val RmFillMedium: Color
    @Composable @ReadOnlyComposable get() = LocalRmPalette.current.fillMedium
val RmFillStrong: Color
    @Composable @ReadOnlyComposable get() = LocalRmPalette.current.fillStrong
val RmInputBg: Color
    @Composable @ReadOnlyComposable get() = LocalRmPalette.current.inputBg
val RmScrim: Color
    @Composable @ReadOnlyComposable get() = LocalRmPalette.current.scrim
val RmLogoBg: Color
    @Composable @ReadOnlyComposable get() =
        if (LocalRmPalette.current.dark) Color.Transparent else Color(0xFF1C1C1E)
val RmGlow: Color
    @Composable @ReadOnlyComposable get() = LocalRmPalette.current.glow

@OptIn(ExperimentalTextApi::class)
private fun figtreeResource(
    resId: Int,
    weight: FontWeight,
    variationWeight: Int,
    style: FontStyle = FontStyle.Normal,
): Font = Font(
    resId = resId,
    weight = weight,
    style = style,
    variationSettings = FontVariation.Settings(FontVariation.weight(variationWeight)),
)

val Figtree = FontFamily(
    figtreeResource(R.font.figtree, FontWeight.Light, 300),
    figtreeResource(R.font.figtree, FontWeight.Normal, 400),
    figtreeResource(R.font.figtree, FontWeight.Medium, 500),
    figtreeResource(R.font.figtree, FontWeight.SemiBold, 600),
    figtreeResource(R.font.figtree, FontWeight.Bold, 700),
    figtreeResource(R.font.figtree, FontWeight.ExtraBold, 800),
    figtreeResource(R.font.figtree, FontWeight.Black, 900),
)

val FigtreeItalic = FontFamily(
    figtreeResource(R.font.figtree_italic, FontWeight.SemiBold, 600, FontStyle.Italic),
    figtreeResource(R.font.figtree_italic, FontWeight.Bold, 700, FontStyle.Italic),
    figtreeResource(R.font.figtree_italic, FontWeight.ExtraBold, 800, FontStyle.Italic),
    figtreeResource(R.font.figtree_italic, FontWeight.Black, 900, FontStyle.Italic),
)

private fun RmColorScheme(palette: RmPalette) = if (palette.dark) {
    darkColorScheme(
        primary = palette.orange,
        onPrimary = palette.onOrange,
        primaryContainer = palette.orange,
        onPrimaryContainer = palette.onOrange,
        secondary = palette.orangeLight,
        onSecondary = palette.onOrange,
        background = palette.bg,
        onBackground = palette.text,
        surface = palette.bgElev,
        onSurface = palette.text,
        surfaceVariant = palette.bgElev2,
        onSurfaceVariant = palette.textSub,
        outline = palette.border,
        error = palette.live,
        onError = Color.White,
        scrim = palette.scrim,
    )
} else {
    lightColorScheme(
        primary = palette.orange,
        onPrimary = palette.onOrange,
        primaryContainer = palette.orange,
        onPrimaryContainer = palette.onOrange,
        secondary = palette.orangeLight,
        onSecondary = palette.onOrange,
        background = palette.bg,
        onBackground = palette.text,
        surface = palette.bgElev,
        onSurface = palette.text,
        surfaceVariant = palette.bgElev2,
        onSurfaceVariant = palette.textSub,
        outline = palette.border,
        error = palette.live,
        onError = Color.White,
        scrim = palette.scrim,
    )
}

private val RmTypography = Typography(
    displayLarge = TextStyle(fontFamily = Figtree, fontWeight = FontWeight.ExtraBold, fontSize = 48.sp, lineHeight = 52.sp, letterSpacing = (-1.5).sp),
    displayMedium = TextStyle(fontFamily = Figtree, fontWeight = FontWeight.ExtraBold, fontSize = 40.sp, lineHeight = 44.sp, letterSpacing = (-1).sp),
    displaySmall = TextStyle(fontFamily = Figtree, fontWeight = FontWeight.ExtraBold, fontSize = 32.sp, lineHeight = 36.sp, letterSpacing = (-0.8).sp),
    headlineLarge = TextStyle(fontFamily = Figtree, fontWeight = FontWeight.ExtraBold, fontSize = 28.sp, lineHeight = 32.sp, letterSpacing = (-0.6).sp),
    headlineMedium = TextStyle(fontFamily = Figtree, fontWeight = FontWeight.ExtraBold, fontSize = 24.sp, lineHeight = 28.sp, letterSpacing = (-0.4).sp),
    headlineSmall = TextStyle(fontFamily = Figtree, fontWeight = FontWeight.Bold, fontSize = 20.sp, lineHeight = 24.sp),
    titleLarge = TextStyle(fontFamily = Figtree, fontWeight = FontWeight.Bold, fontSize = 18.sp, lineHeight = 22.sp),
    titleMedium = TextStyle(fontFamily = Figtree, fontWeight = FontWeight.SemiBold, fontSize = 16.sp, lineHeight = 20.sp),
    titleSmall = TextStyle(fontFamily = Figtree, fontWeight = FontWeight.SemiBold, fontSize = 14.sp, lineHeight = 18.sp),
    bodyLarge = TextStyle(fontFamily = Figtree, fontWeight = FontWeight.Normal, fontSize = 16.sp, lineHeight = 22.sp),
    bodyMedium = TextStyle(fontFamily = Figtree, fontWeight = FontWeight.Normal, fontSize = 14.sp, lineHeight = 20.sp),
    bodySmall = TextStyle(fontFamily = Figtree, fontWeight = FontWeight.Normal, fontSize = 12.sp, lineHeight = 16.sp),
    labelLarge = TextStyle(fontFamily = Figtree, fontWeight = FontWeight.Bold, fontSize = 14.sp, lineHeight = 18.sp),
    labelMedium = TextStyle(fontFamily = Figtree, fontWeight = FontWeight.SemiBold, fontSize = 12.sp, lineHeight = 16.sp),
    labelSmall = TextStyle(fontFamily = Figtree, fontWeight = FontWeight.Bold, fontSize = 11.sp, lineHeight = 14.sp, letterSpacing = 0.4.sp),
)

@Composable
fun RadioMedvedTheme(content: @Composable () -> Unit) {
    val palette = if (isSystemInDarkTheme()) DarkRmPalette else LightRmPalette
    CompositionLocalProvider(LocalRmPalette provides palette) {
        MaterialTheme(
            colorScheme = RmColorScheme(palette),
            typography = RmTypography,
            content = content,
        )
    }
}
