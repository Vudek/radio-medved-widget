package ru.radiomedved.app.ui

import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.runtime.remember
import androidx.compose.runtime.getValue
import androidx.compose.foundation.Image
import androidx.compose.animation.core.tween
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.LinearEasing
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Radio
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Stop
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import coil.request.ImageRequest
import ru.radiomedved.app.R
import ru.radiomedved.app.playback.PlaybackController
import ru.radiomedved.app.playback.PlaybackKind
import ru.radiomedved.app.playback.PlayerUiState
import ru.radiomedved.app.ui.theme.Figtree
import ru.radiomedved.app.ui.theme.RmBg
import ru.radiomedved.app.ui.theme.RmBgElev
import ru.radiomedved.app.ui.theme.RmBorder
import ru.radiomedved.app.ui.theme.RmFillMedium
import ru.radiomedved.app.ui.theme.RmFillStrong
import ru.radiomedved.app.ui.theme.RmFillSubtle
import ru.radiomedved.app.ui.theme.RmGlow
import ru.radiomedved.app.ui.theme.RmLive
import ru.radiomedved.app.ui.theme.RmLogoBg
import ru.radiomedved.app.ui.theme.RmOnOrange
import ru.radiomedved.app.ui.theme.RmOrange
import ru.radiomedved.app.ui.theme.RmGreen
import ru.radiomedved.app.ui.theme.RmInputBg
import ru.radiomedved.app.ui.theme.RmText
import ru.radiomedved.app.ui.theme.RmTextLive
import ru.radiomedved.app.ui.theme.RmTextMuted
import ru.radiomedved.app.ui.theme.RmTextSub
import ru.radiomedved.app.ui.theme.isNewYearEvent
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

fun openUrl(context: Context, url: String?) {
    val value = url?.takeIf { it.isNotBlank() } ?: return
    runCatching {
        context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(value)))
    }
}

/** Icon button with a visible D-pad focus ring on Android TV. */
@Composable
fun RmIconButton(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    content: @Composable () -> Unit,
) {
    val isTv = LocalRmWindowInfo.current.isTv
    IconButton(
        onClick = onClick,
        modifier = modifier
            .size(if (isTv) 56.dp else 48.dp)
            .rmFocusRing(CircleShape),
        enabled = enabled,
        content = content,
    )
}

fun relativeDayLabel(date: LocalDate): String {
    val today = LocalDate.now(ZoneId.of("Europe/Moscow"))
    return when (date) {
        today -> "Сегодня"
        today.minusDays(1) -> "Вчера"
        else -> date.format(DateTimeFormatter.ofPattern("dd.MM.yyyy", Locale("ru")))
    }
}

fun formatTime(iso: String?): String {
    if (iso.isNullOrBlank()) return ""
    return runCatching {
        val instant = Instant.parse(iso)
        DateTimeFormatter.ofPattern("HH:mm", Locale("ru"))
            .withZone(ZoneId.systemDefault())
            .format(instant)
    }.getOrDefault("")
}

fun formatDateTime(iso: String?): String {
    if (iso.isNullOrBlank()) return ""
    return runCatching {
        val instant = Instant.parse(iso)
        DateTimeFormatter.ofPattern("dd.MM.yyyy HH:mm", Locale("ru"))
            .withZone(ZoneId.systemDefault())
            .format(instant)
    }.getOrDefault(iso)
}

fun formatDurationMs(ms: Long): String {
    val totalSeconds = (ms / 1000).coerceAtLeast(0)
    val minutes = totalSeconds / 60
    val seconds = totalSeconds % 60
    return "%d:%02d".format(minutes, seconds)
}

fun formatCount(value: Int): String = when {
    value >= 1_000_000 -> "%.1fM".format(Locale.US, value / 1_000_000f)
    value >= 1_000 -> "%.1fK".format(Locale.US, value / 1_000f)
    else -> value.toString()
}

fun pluralRu(count: Int, one: String, few: String, many: String): String {
    val mod10 = count % 10
    val mod100 = count % 100
    val word = when {
        mod10 == 1 && mod100 != 11 -> one
        mod10 in 2..4 && mod100 !in 12..14 -> few
        else -> many
    }
    return "$count $word"
}

fun formatCooldown(totalSeconds: Int): String {
    val seconds = totalSeconds.coerceAtLeast(0)
    val minutes = seconds / 60
    val rest = seconds % 60
    return if (minutes > 0) {
        "Повторно через %d:%02d".format(minutes, rest)
    } else {
        "Повторно через $rest сек."
    }
}

@Composable
fun RmRootBackground(content: @Composable () -> Unit) {
    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(RmBg)
            .background(
                Brush.radialGradient(
                    colors = listOf(RmGlow, Color.Transparent),
                    center = Offset(540f, -160f),
                    radius = 900f,
                ),
            ),
    ) {
        content()
    }
}

@Composable
fun RmCard(
    modifier: Modifier = Modifier,
    onClick: (() -> Unit)? = null,
    shape: RoundedCornerShape = RoundedCornerShape(20.dp),
    contentPadding: Dp = 16.dp,
    content: @Composable () -> Unit,
) {
    var cardModifier = modifier
        .clip(shape)
        .background(RmBgElev)
        .border(1.dp, RmBorder, shape)
    if (onClick != null) {
        cardModifier = cardModifier
            .rmFocusRing(shape)
            .clickable(role = Role.Button, onClick = onClick)
    }
    Box(modifier = cardModifier.padding(contentPadding)) {
        content()
    }
}

@Composable
fun PrimaryPillButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    loading: Boolean = false,
    icon: ImageVector? = null,
) {
    Button(
        onClick = onClick,
        enabled = enabled && !loading,
        modifier = modifier
            .height(if (LocalRmWindowInfo.current.isTv) 54.dp else 48.dp)
            .rmFocusRing(CircleShape),
        shape = CircleShape,
        colors = ButtonDefaults.buttonColors(
            containerColor = RmOrange,
            contentColor = RmOnOrange,
            disabledContainerColor = RmFillSubtle,
            disabledContentColor = RmTextMuted,
        ),
    ) {
        if (loading) {
            CircularProgressIndicator(
                modifier = Modifier.size(18.dp),
                color = RmOnOrange,
                strokeWidth = 2.dp,
            )
        } else if (icon != null) {
            Icon(icon, contentDescription = null, modifier = Modifier.size(18.dp))
        }
        if (loading || icon != null) Spacer(Modifier.width(8.dp))
        Text(text, fontWeight = FontWeight.ExtraBold, fontSize = 14.sp)
    }
}

@Composable
fun SecondaryPillButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    loading: Boolean = false,
    icon: ImageVector? = null,
) {
    Button(
        onClick = onClick,
        enabled = enabled && !loading,
        modifier = modifier
            .height(if (LocalRmWindowInfo.current.isTv) 54.dp else 48.dp)
            .rmFocusRing(CircleShape),
        shape = CircleShape,
        colors = ButtonDefaults.buttonColors(
            containerColor = RmFillMedium,
            contentColor = RmText,
            disabledContainerColor = RmFillSubtle,
            disabledContentColor = RmTextMuted,
        ),
    ) {
        if (loading) {
            CircularProgressIndicator(
                modifier = Modifier.size(16.dp),
                color = RmText,
                strokeWidth = 2.dp,
            )
            Spacer(Modifier.width(6.dp))
        } else if (icon != null) {
            Icon(icon, contentDescription = null, modifier = Modifier.size(16.dp))
            Spacer(Modifier.width(6.dp))
        }
        Text(text, fontWeight = FontWeight.Bold, fontSize = 13.sp)
    }
}

@Composable
fun CirclePlayButton(
    isPlaying: Boolean,
    isBuffering: Boolean,
    onClick: () -> Unit,
    label: String,
    modifier: Modifier = Modifier,
    visualSize: Dp = 54.dp,
    iconSize: Dp = 30.dp,
    enabled: Boolean = true,
) {
    val isTv = LocalRmWindowInfo.current.isTv
    val effectiveVisualSize = if (isTv) maxOf(visualSize, 62.dp) else visualSize
    val effectiveIconSize = if (isTv) maxOf(iconSize, 34.dp) else iconSize
    val touchSize = maxOf(effectiveVisualSize, 48.dp)
    Box(
        modifier = modifier
            .size(touchSize)
            .clip(CircleShape)
            .rmFocusRing(CircleShape)
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .semantics {
                contentDescription = label
                role = Role.Button
            },
        contentAlignment = Alignment.Center,
    ) {
        Box(
            modifier = Modifier
                .size(effectiveVisualSize)
                .clip(CircleShape)
                .background(RmOrange),
            contentAlignment = Alignment.Center,
        ) {
            if (isBuffering) {
                CircularProgressIndicator(
                    color = RmOnOrange,
                    strokeWidth = 2.dp,
                    modifier = Modifier.size(effectiveIconSize * 0.75f),
                )
            } else {
                Icon(
                    imageVector = if (isPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow,
                    contentDescription = null,
                    tint = RmOnOrange,
                    modifier = Modifier.size(effectiveIconSize),
                )
            }
        }
    }
}

@Composable
fun ChannelCover(
    logoUrl: String?,
    channelId: String,
    modifier: Modifier = Modifier,
    size: Dp = 44.dp,
    contentDescription: String? = null,
) {
    val newYear = channelId == "medved" && isNewYearEvent()
    val fallback = when {
        newYear -> R.drawable.channel_medved_newyear
        channelId == "zoomer" -> R.drawable.channel_zoomer
        else -> R.drawable.channel_medved
    }
    val model = if (newYear) fallback else logoUrl?.takeIf { it.isNotBlank() } ?: fallback
    AsyncImage(
        model = ImageRequest.Builder(LocalContext.current)
            .data(model)
            .crossfade(true)
            .build(),
        contentDescription = contentDescription,
        contentScale = ContentScale.Crop,
        placeholder = painterResource(fallback),
        error = painterResource(fallback),
        fallback = painterResource(fallback),
        modifier = modifier
            .size(size)
            .clip(RoundedCornerShape(12.dp))
            .background(RmLogoBg),
    )
}

@Composable
fun CoverArt(
    url: String?,
    modifier: Modifier = Modifier,
    shape: RoundedCornerShape = RoundedCornerShape(12.dp),
    contentDescription: String? = null,
) {
    AsyncImage(
        model = ImageRequest.Builder(LocalContext.current)
            .data(url?.takeIf { it.isNotBlank() } ?: R.drawable.radio_logo)
            .crossfade(true)
            .build(),
        contentDescription = contentDescription,
        contentScale = ContentScale.Crop,
        placeholder = painterResource(R.drawable.radio_logo),
        error = painterResource(R.drawable.radio_logo),
        fallback = painterResource(R.drawable.radio_logo),
        modifier = modifier
            .clip(shape)
            .background(RmFillSubtle),
    )
}

@Composable
fun RmProgressBar(progress: Float, modifier: Modifier = Modifier) {
    val value = progress.coerceIn(0f, 1f)
    Box(
        modifier = modifier
            .height(3.dp)
            .clip(CircleShape)
            .background(RmFillStrong)
            .semantics {
                progressBarRangeInfo = ProgressBarRangeInfo(value, 0f..1f)
            },
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth(value)
                .fillMaxHeight()
                .background(RmOrange),
        )
    }
}

@Composable
fun ScreenHeader(
    title: String,
    subtitle: String? = null,
    onBack: (() -> Unit)? = null,
    actions: @Composable () -> Unit = {},
) {
    val window = LocalRmWindowInfo.current
    val hPad = if (window.isWide) 24.dp else 16.dp
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .then(if (window.mode == RmDeviceMode.PHONE) Modifier.statusBarsPadding() else Modifier)
            .padding(horizontal = hPad, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (onBack != null) {
            RmIconButton(onClick = onBack) {
                Icon(Icons.AutoMirrored.Rounded.ArrowBack, contentDescription = "Назад", tint = RmText)
            }
            Spacer(Modifier.width(4.dp))
        }
        Column(modifier = Modifier.weight(1f)) {
            if (subtitle != null) {
                Text(
                    text = subtitle.uppercase(Locale("ru")),
                    color = RmOrange,
                    fontFamily = Figtree,
                    fontWeight = FontWeight.Bold,
                    fontSize = 11.sp,
                    letterSpacing = 1.1.sp,
                )
            }
            Text(
                text = title,
                color = RmText,
                fontFamily = Figtree,
                fontWeight = FontWeight.ExtraBold,
                fontSize = 28.sp,
                lineHeight = 32.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.semantics { heading() },
            )
        }
        actions()
    }
}

@Composable
fun SectionTitle(
    title: String,
    modifier: Modifier = Modifier,
    actionText: String? = null,
    onAction: (() -> Unit)? = null,
) {
    Row(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Text(
            text = title,
            color = RmText,
            fontFamily = Figtree,
            fontWeight = FontWeight.ExtraBold,
            fontSize = 20.sp,
            letterSpacing = (-0.3).sp,
            modifier = Modifier.semantics { heading() },
        )
        if (actionText != null && onAction != null) {
            Box(
                modifier = Modifier
                    .minimumInteractiveComponentSize()
                    .clip(CircleShape)
                    .rmFocusRing(CircleShape)
                    .clickable(role = Role.Button, onClick = onAction)
                    .padding(horizontal = 10.dp, vertical = 6.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = actionText,
                    color = RmOrange,
                    fontFamily = Figtree,
                    fontWeight = FontWeight.Bold,
                    fontSize = 13.sp,
                )
            }
        }
    }
}

/** Every tenth loading screen shows the spinning Radio Medved cat as a small easter egg. */
object LoadingEasterEgg {
    private var count = 0

    fun shouldShowCat(): Boolean {
        count += 1
        return count % 10 == 0
    }

    internal fun resetForTest() {
        count = 0
    }
}

@Composable
fun LoadingState(text: String = "Загрузка...") {
    val showCat = remember { LoadingEasterEgg.shouldShowCat() }
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = 36.dp)
            .semantics { liveRegion = LiveRegionMode.Polite },
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        if (showCat) {
            val transition = rememberInfiniteTransition(label = "loading-cat")
            val rotation by transition.animateFloat(
                initialValue = 0f,
                targetValue = 360f,
                animationSpec = infiniteRepeatable(
                    animation = tween(durationMillis = 1000, easing = LinearEasing),
                ),
                label = "loading-cat-rotation",
            )
            Box(
                modifier = Modifier
                    .size(60.dp)
                    .border(2.dp, RmOrange, CircleShape)
                    .padding(2.dp),
                contentAlignment = Alignment.Center,
            ) {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .clip(CircleShape)
                        .graphicsLayer { rotationZ = rotation },
                ) {
                    Image(
                        painter = painterResource(R.drawable.loading_cat),
                        contentDescription = null,
                        contentScale = ContentScale.Crop,
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }
        } else {
            CircularProgressIndicator(color = RmOrange, strokeWidth = 2.5.dp, modifier = Modifier.size(28.dp))
        }
        Spacer(Modifier.height(12.dp))
        Text(text, color = RmTextSub, fontSize = 13.sp)
    }
}

@Composable
fun EmptyState(
    title: String,
    subtitle: String? = null,
    icon: ImageVector = Icons.Rounded.Radio,
) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 24.dp, vertical = 40.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Box(
            modifier = Modifier
                .size(64.dp)
                .clip(RoundedCornerShape(20.dp))
                .background(RmBgElev)
                .border(1.dp, RmBorder, RoundedCornerShape(20.dp)),
            contentAlignment = Alignment.Center,
        ) {
            Icon(icon, contentDescription = null, tint = RmTextMuted, modifier = Modifier.size(28.dp))
        }
        Spacer(Modifier.height(14.dp))
        Text(title, color = RmText, fontWeight = FontWeight.Bold, fontSize = 16.sp, textAlign = TextAlign.Center)
        if (subtitle != null) {
            Spacer(Modifier.height(6.dp))
            Text(subtitle, color = RmTextSub, fontSize = 13.sp, lineHeight = 19.sp, textAlign = TextAlign.Center)
        }
    }
}

@Composable
fun ErrorBanner(
    message: String?,
    modifier: Modifier = Modifier,
    onRetry: (() -> Unit)? = null,
) {
    if (message.isNullOrBlank()) return
    Row(
        modifier = modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .background(RmTextLive.copy(alpha = 0.10f))
            .border(1.dp, RmTextLive.copy(alpha = 0.25f), RoundedCornerShape(14.dp))
            .padding(start = 14.dp, end = if (onRetry != null) 4.dp else 14.dp, top = 10.dp, bottom = 10.dp)
            .semantics { liveRegion = LiveRegionMode.Polite },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            text = message,
            color = RmTextLive,
            fontSize = 12.sp,
            lineHeight = 17.sp,
            fontWeight = FontWeight.SemiBold,
            modifier = Modifier.weight(1f),
        )
        if (onRetry != null) {
            RmIconButton(onClick = onRetry) {
                Icon(Icons.Rounded.Refresh, contentDescription = "Повторить", tint = RmTextLive, modifier = Modifier.size(20.dp))
            }
        }
    }
}

@Composable
fun SuccessBanner(message: String?, modifier: Modifier = Modifier) {
    if (message.isNullOrBlank()) return
    Text(
        text = message,
        color = RmGreen,
        fontSize = 12.sp,
        lineHeight = 17.sp,
        fontWeight = FontWeight.SemiBold,
        modifier = modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .background(RmGreen.copy(alpha = 0.10f))
            .border(1.dp, RmGreen.copy(alpha = 0.25f), RoundedCornerShape(14.dp))
            .padding(horizontal = 14.dp, vertical = 11.dp)
            .semantics { liveRegion = LiveRegionMode.Polite },
    )
}

@Composable
fun ChipButton(
    text: String,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val shape = CircleShape
    val isTv = LocalRmWindowInfo.current.isTv
    Box(
        modifier = modifier
            .minimumInteractiveComponentSize()
            .clip(shape)
            .rmFocusRing(shape, color = if (selected) RmText else RmOrange)
            .selectable(selected = selected, role = Role.RadioButton, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Box(
            modifier = Modifier
                .clip(shape)
                .background(if (selected) RmOrange else RmFillSubtle)
                .border(1.dp, if (selected) RmOrange else RmFillStrong, shape)
                .padding(horizontal = if (isTv) 16.dp else 14.dp, vertical = if (isTv) 10.dp else 8.dp),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = text,
                color = if (selected) RmOnOrange else RmTextSub,
                fontWeight = FontWeight.Bold,
                fontSize = if (isTv) 14.sp else 13.sp,
                maxLines = 1,
            )
        }
    }
}

@Composable
fun MediaRow(
    title: String,
    subtitle: String,
    coverUrl: String?,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    leading: (@Composable () -> Unit)? = null,
    trailing: (@Composable () -> Unit)? = null,
) {
    val window = LocalRmWindowInfo.current
    val coverSize = if (window.isTv) 60.dp else 52.dp
    Row(
        modifier = modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .rmFocusRing(RoundedCornerShape(14.dp))
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = if (window.isTv) 12.dp else 8.dp, vertical = if (window.isTv) 10.dp else 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (leading != null) {
            Box(modifier = Modifier.width(if (window.isTv) 44.dp else 34.dp), contentAlignment = Alignment.Center) { leading() }
        }
        CoverArt(url = coverUrl, modifier = Modifier.size(coverSize))
        Spacer(Modifier.width(12.dp))
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = title.ifBlank { "Без названия" },
                color = RmText,
                fontWeight = FontWeight.SemiBold,
                fontSize = if (window.isTv) 16.sp else 14.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Spacer(Modifier.height(2.dp))
            Text(
                text = subtitle,
                color = RmTextSub,
                fontSize = if (window.isTv) 13.sp else 12.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        if (trailing != null) {
            Spacer(Modifier.width(4.dp))
            trailing()
        }
    }
}

@Composable
fun MiniPlayerBar(
    state: PlayerUiState,
    controller: PlaybackController,
    onOpen: () -> Unit,
    modifier: Modifier = Modifier,
) {
    if (state.mediaId == null) return
    val isLive = state.kind == PlaybackKind.LIVE
    val cover = when {
        state.kind == PlaybackKind.LIVE && state.channelId != null -> null
        else -> state.artworkUrl
    }
    val window = LocalRmWindowInfo.current
    val coverSize = if (window.mode == RmDeviceMode.PHONE) 42.dp else 50.dp
    val barShape = RoundedCornerShape(if (window.isTv) 18.dp else 0.dp)
    Column(
        modifier = modifier
            .fillMaxWidth()
            .background(RmBgElev, barShape)
            .border(1.dp, RmBorder, barShape)
            .rmFocusRing(barShape)
            .clickable(onClickLabel = "Открыть плеер", role = Role.Button, onClick = onOpen)
            .padding(horizontal = if (window.mode == RmDeviceMode.PHONE) 12.dp else 18.dp, vertical = if (window.mode == RmDeviceMode.PHONE) 6.dp else 10.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            if (isLive && state.channelId != null) {
                ChannelCover(logoUrl = null, channelId = state.channelId, size = coverSize)
            } else {
                CoverArt(url = cover, modifier = Modifier.size(coverSize))
            }
            Spacer(Modifier.width(10.dp))
            Column(modifier = Modifier.weight(1f)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    if (isLive) {
                        Box(
                            modifier = Modifier
                                .size(7.dp)
                                .clip(CircleShape)
                                .background(RmLive),
                        )
                        Spacer(Modifier.width(6.dp))
                    }
                    Text(
                        text = state.title.ifBlank { if (isLive) "Прямой эфир" else "Сейчас играет" },
                        color = RmText,
                        fontWeight = FontWeight.SemiBold,
                        fontSize = if (window.isTv) 15.sp else 13.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                Text(
                    text = state.artist.ifBlank { if (isLive) "Radio Medved" else "" },
                    color = RmTextSub,
                    fontSize = if (window.isTv) 13.sp else 12.sp,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            if (state.isBuffering) {
                Box(modifier = Modifier.size(48.dp), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator(
                        modifier = Modifier.size(20.dp),
                        color = RmOrange,
                        strokeWidth = 2.dp,
                    )
                }
            } else {
                RmIconButton(onClick = { controller.togglePlayPause() }) {
                    Icon(
                        imageVector = if (state.isPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow,
                        contentDescription = if (state.isPlaying) "Пауза" else "Воспроизвести",
                        tint = RmOrange,
                        modifier = Modifier.size(26.dp),
                    )
                }
            }
            RmIconButton(onClick = { controller.stop() }) {
                Icon(Icons.Rounded.Stop, contentDescription = "Остановить", tint = RmTextSub, modifier = Modifier.size(20.dp))
            }
        }
        if (!isLive && state.durationMs > 0L) {
            Spacer(Modifier.height(4.dp))
            RmProgressBar(
                progress = state.positionMs.toFloat() / state.durationMs.toFloat(),
                modifier = Modifier.fillMaxWidth(),
            )
        }
    }
}

@Composable
fun RmTextField(
    value: String,
    onValueChange: (String) -> Unit,
    placeholder: String,
    modifier: Modifier = Modifier,
    singleLine: Boolean = true,
    leadingIcon: ImageVector? = null,
    trailingIcon: (@Composable () -> Unit)? = null,
    visualTransformation: VisualTransformation = VisualTransformation.None,
    keyboardOptions: KeyboardOptions = KeyboardOptions.Default,
    keyboardActions: KeyboardActions = KeyboardActions.Default,
    minLines: Int = 1,
) {
    OutlinedTextField(
        value = value,
        onValueChange = onValueChange,
        placeholder = { Text(placeholder, color = RmTextMuted, fontSize = 14.sp) },
        modifier = modifier,
        singleLine = singleLine,
        minLines = minLines,
        shape = RoundedCornerShape(14.dp),
        textStyle = androidx.compose.ui.text.TextStyle(
            color = RmText,
            fontFamily = Figtree,
            fontSize = 15.sp,
        ),
        leadingIcon = leadingIcon?.let { icon ->
            { Icon(icon, contentDescription = null, tint = RmTextSub, modifier = Modifier.size(19.dp)) }
        },
        trailingIcon = trailingIcon,
        visualTransformation = visualTransformation,
        keyboardOptions = keyboardOptions,
        keyboardActions = keyboardActions,
        colors = OutlinedTextFieldDefaults.colors(
            focusedBorderColor = RmOrange,
            unfocusedBorderColor = RmBorder,
            focusedContainerColor = RmInputBg,
            unfocusedContainerColor = RmInputBg,
            cursorColor = RmOrange,
        ),
    )
}
