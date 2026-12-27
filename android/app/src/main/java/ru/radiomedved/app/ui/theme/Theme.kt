package ru.radiomedved.app.ui.theme

import androidx.compose.ui.text.ExperimentalTextApi

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontVariation
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import ru.radiomedved.app.R

val RmBg = Color(0xFF121212)
val RmBgElev = Color(0xFF181818)
val RmBgElev2 = Color(0xFF282828)
val RmBgHighlight = Color(0xFF1A1A1A)
val RmOrange = Color(0xFFFF8A00)
val RmOrangeLight = Color(0xFFFFA12E)
val RmOrangeSoft = Color(0xFFFF8A00)
val RmLive = Color(0xFFFF2D55)
val RmGreen = Color(0xFF00D97A)
val RmText = Color(0xFFFFFFFF)
val RmTextSub = Color(0xFFB3B3B3)
val RmTextMuted = Color(0xFF6A6A6A)
val RmBorder = Color(0x14FFFFFF)
val RmSurfaceGlass = Color(0xFF181818)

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

private val RmColors = darkColorScheme(
    primary = RmOrange,
    onPrimary = Color.Black,
    primaryContainer = RmOrange,
    onPrimaryContainer = Color.Black,
    secondary = RmOrangeLight,
    onSecondary = Color.Black,
    background = RmBg,
    onBackground = RmText,
    surface = RmBgElev,
    onSurface = RmText,
    surfaceVariant = RmBgElev2,
    onSurfaceVariant = RmTextSub,
    outline = Color(0x33FFFFFF),
    error = RmLive,
    onError = Color.White,
)

private val RmTypography = androidx.compose.material3.Typography(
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
    labelSmall = TextStyle(fontFamily = Figtree, fontWeight = FontWeight.Bold, fontSize = 10.sp, lineHeight = 12.sp, letterSpacing = 0.6.sp),
)

@Composable
fun RadioMedvedTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = RmColors,
        typography = RmTypography,
        content = content,
    )
}
