package ru.radiomedved.app.ui

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.Headphones
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Replay10
import androidx.compose.material.icons.rounded.Forward10
import androidx.compose.material.icons.rounded.Stop
import androidx.compose.material.icons.rounded.VolumeOff
import androidx.compose.material.icons.rounded.VolumeUp
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import ru.radiomedved.app.AppContainer
import ru.radiomedved.app.data.Channel
import ru.radiomedved.app.playback.PlaybackKind
import ru.radiomedved.app.ui.theme.Figtree
import ru.radiomedved.app.ui.theme.RmBgElev
import ru.radiomedved.app.ui.theme.RmBorder
import ru.radiomedved.app.ui.theme.RmLive
import ru.radiomedved.app.ui.theme.RmOrange
import ru.radiomedved.app.ui.theme.RmText
import ru.radiomedved.app.ui.theme.RmTextSub

@Composable
fun PlayerScreen(container: AppContainer, navController: NavController) {
    val state by container.playback.state.collectAsStateWithLifecycle()
    val channels by container.site.channels.collectAsStateWithLifecycle()
    val context = LocalContext.current

    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(bottom = 28.dp),
    ) {
        item {
            ScreenHeader(
                title = "Плеер",
                subtitle = when (state.kind) {
                    PlaybackKind.LIVE -> "Прямой эфир"
                    PlaybackKind.EPISODE -> "Подкаст"
                    PlaybackKind.PREVIEW -> "Превью"
                    PlaybackKind.NONE -> "Сейчас играет"
                },
                onBack = { navController.popBackStack() },
                actions = {
                    IconButton(onClick = { navController.navigate("equalizer") }) {
                        Icon(Icons.Rounded.GraphicEq, contentDescription = "Эквалайзер", tint = RmOrange)
                    }
                },
            )
        }
        if (state.mediaId == null) {
            item {
                EmptyState(
                    title = "Сейчас ничего не играет",
                    subtitle = "Включите прямой эфир Radio Medved или Zoomer Radio.",
                    icon = Icons.Rounded.Headphones,
                )
                Box(modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp), contentAlignment = Alignment.Center) {
                    PrimaryPillButton(
                        text = "Включить эфир",
                        icon = Icons.Rounded.PlayArrow,
                        onClick = {
                            val channel = channels.firstOrNull() ?: Channel.fallback.first()
                            container.playback.playLive(channel, "320")
                        },
                    )
                }
            }
            return@LazyColumn
        }
        item {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 20.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                val isLive = state.kind == PlaybackKind.LIVE
                val liveChannelId = state.channelId
                Box(
                    modifier = Modifier
                        .size(240.dp)
                        .clip(RoundedCornerShape(28.dp))
                        .background(
                            Brush.linearGradient(
                                listOf(RmOrange.copy(alpha = 0.35f), RmBgElev),
                            ),
                        )
                        .border(1.dp, RmBorder, RoundedCornerShape(28.dp)),
                    contentAlignment = Alignment.Center,
                ) {
                    if (isLive && liveChannelId != null) {
                        ChannelCover(logoUrl = null, channelId = liveChannelId, size = 190.dp)
                    } else {
                        CoverArt(url = state.artworkUrl, modifier = Modifier.fillMaxSize(), shape = RoundedCornerShape(28.dp))
                    }
                    if (isLive) {
                        Box(
                            modifier = Modifier
                                .align(Alignment.TopStart)
                                .padding(12.dp)
                                .clip(CircleShape)
                                .background(RmLive)
                                .padding(horizontal = 10.dp, vertical = 4.dp),
                        ) {
                            Text("В ЭФИРЕ", color = Color.White, fontWeight = FontWeight.Black, fontSize = 9.sp, letterSpacing = 1.sp)
                        }
                    }
                }
                Spacer(Modifier.height(20.dp))
                Text(
                    text = state.title.ifBlank { if (isLive) "Прямой эфир" else "Без названия" },
                    color = RmText,
                    fontFamily = Figtree,
                    fontWeight = FontWeight.ExtraBold,
                    fontSize = 24.sp,
                    lineHeight = 28.sp,
                    textAlign = TextAlign.Center,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
                Spacer(Modifier.height(5.dp))
                Text(
                    text = state.artist.ifBlank { "Radio Medved" },
                    color = RmTextSub,
                    fontWeight = FontWeight.SemiBold,
                    fontSize = 14.sp,
                    textAlign = TextAlign.Center,
                )
                if (isLive && state.channelId != null) {
                    Spacer(Modifier.height(8.dp))
                    val channel = channels.firstOrNull { it.id == state.channelId }
                    Text(
                        text = "${channel?.name ?: state.channelId} · AAC ${state.quality ?: "320"}",
                        color = RmOrange,
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Bold,
                    )
                }
                Spacer(Modifier.height(20.dp))
                if (!isLive && state.durationMs > 0L) {
                    Slider(
                        value = state.positionMs.toFloat().coerceIn(0f, state.durationMs.toFloat()),
                        onValueChange = { container.playback.seekTo(it.toLong()) },
                        valueRange = 0f..state.durationMs.toFloat(),
                        colors = SliderDefaults.colors(
                            thumbColor = RmOrange,
                            activeTrackColor = RmOrange,
                            inactiveTrackColor = Color.White.copy(alpha = 0.12f),
                        ),
                    )
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        Text(formatDurationMs(state.positionMs), color = RmTextSub, fontSize = 10.sp)
                        Text(formatDurationMs(state.durationMs), color = RmTextSub, fontSize = 10.sp)
                    }
                    Spacer(Modifier.height(10.dp))
                }
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(20.dp),
                ) {
                    if (!isLive) {
                        IconButton(onClick = { container.playback.seekTo((state.positionMs - 10_000).coerceAtLeast(0)) }) {
                            Icon(Icons.Rounded.Replay10, contentDescription = "-10 секунд", tint = RmTextSub, modifier = Modifier.size(28.dp))
                        }
                    }
                    Box(
                        modifier = Modifier
                            .size(72.dp)
                            .clip(CircleShape)
                            .background(RmOrange)
                            .clickable { container.playback.togglePlayPause() },
                        contentAlignment = Alignment.Center,
                    ) {
                        if (state.isBuffering) {
                            androidx.compose.material3.CircularProgressIndicator(
                                color = Color.Black,
                                strokeWidth = 2.5.dp,
                                modifier = Modifier.size(28.dp),
                            )
                        } else {
                            Icon(
                                imageVector = if (state.isPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow,
                                contentDescription = if (state.isPlaying) "Пауза" else "Играть",
                                tint = Color.Black,
                                modifier = Modifier.size(42.dp),
                            )
                        }
                    }
                    if (!isLive) {
                        IconButton(onClick = { container.playback.seekTo(state.positionMs + 10_000) }) {
                            Icon(Icons.Rounded.Forward10, contentDescription = "+10 секунд", tint = RmTextSub, modifier = Modifier.size(28.dp))
                        }
                    } else {
                        IconButton(onClick = { container.playback.stop() }) {
                            Icon(Icons.Rounded.Stop, contentDescription = "Остановить", tint = RmTextSub, modifier = Modifier.size(28.dp))
                        }
                    }
                }
                if (!isLive) {
                    Spacer(Modifier.height(8.dp))
                    SecondaryPillButton(
                        text = "Остановить",
                        icon = Icons.Rounded.Stop,
                        onClick = { container.playback.stop() },
                    )
                }
                Spacer(Modifier.height(20.dp))
                GlassCard(
                    modifier = Modifier.fillMaxWidth(),
                    contentPadding = 14.dp,
                ) {
                    Column {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            IconButton(
                                onClick = {
                                    container.playback.setVolume(if (state.volume > 0.01f) 0f else 0.8f)
                                },
                            ) {
                                Icon(
                                    imageVector = if (state.volume <= 0.01f) Icons.Rounded.VolumeOff else Icons.Rounded.VolumeUp,
                                    contentDescription = "Звук",
                                    tint = RmTextSub,
                                    modifier = Modifier.size(21.dp),
                                )
                            }
                            Slider(
                                value = state.volume,
                                onValueChange = { container.playback.setVolume(it) },
                                modifier = Modifier.weight(1f),
                                colors = SliderDefaults.colors(
                                    thumbColor = RmOrange,
                                    activeTrackColor = RmOrange,
                                    inactiveTrackColor = Color.White.copy(alpha = 0.12f),
                                ),
                            )
                            Text("${(state.volume * 100).toInt()}%", color = RmTextSub, fontSize = 11.sp, modifier = Modifier.width(40.dp))
                        }
                        Spacer(Modifier.height(8.dp))
                        SecondaryPillButton(
                            text = "Открыть эквалайзер",
                            icon = Icons.Rounded.GraphicEq,
                            onClick = { navController.navigate("equalizer") },
                            modifier = Modifier.fillMaxWidth(),
                        )
                    }
                }
                if (state.kind == PlaybackKind.LIVE && state.channelId != null) {
                    Spacer(Modifier.height(14.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        channels.forEach { channel ->
                            SecondaryPillButton(
                                text = channel.name,
                                onClick = { container.playback.playLive(channel, if (channel.id == "zoomer") "320" else (state.quality ?: "320")) },
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
fun AboutScreen(container: AppContainer, navController: NavController) {
    val settings by container.site.settings.collectAsStateWithLifecycle()
    val context = LocalContext.current

    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(bottom = 28.dp),
    ) {
        item {
            ScreenHeader(
                title = "О проекте",
                subtitle = "Radio Medved",
                onBack = { navController.popBackStack() },
            )
        }
        item {
            Column(modifier = Modifier.padding(horizontal = 16.dp)) {
                GlassCard(modifier = Modifier.fillMaxWidth(), contentPadding = 18.dp) {
                    Column {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            ChannelCover(logoUrl = null, channelId = "medved", size = 54.dp)
                            Spacer(Modifier.width(12.dp))
                            Column {
                                Text(
                                    text = settings.infoAboutTitle.ifBlank { "Medved" },
                                    color = RmText,
                                    fontWeight = FontWeight.ExtraBold,
                                    fontSize = 20.sp,
                                )
                                Text(settings.aboutText, color = RmTextSub, fontSize = 12.sp)
                            }
                        }
                        if (settings.infoAboutText.isNotBlank()) {
                            Spacer(Modifier.height(14.dp))
                            Text(settings.infoAboutText, color = Color.White.copy(alpha = 0.86f), fontSize = 13.sp, lineHeight = 19.sp)
                        }
                    }
                }
                Spacer(Modifier.height(12.dp))
                GlassCard(
                    modifier = Modifier.fillMaxWidth(),
                    onClick = { openUrl(context, "https://www.radiomedved.ru") },
                    contentPadding = 14.dp,
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text("Официальный сайт", color = RmText, fontWeight = FontWeight.Bold, fontSize = 14.sp)
                            Text("radiomedved.ru", color = RmOrange, fontSize = 12.sp)
                        }
                        Icon(Icons.Rounded.Headphones, contentDescription = null, tint = RmOrange)
                    }
                }
                Spacer(Modifier.height(12.dp))
                SectionTitle("Контакты и связь")
                Spacer(Modifier.height(8.dp))
                if (settings.infoContactsText.isNotBlank()) {
                    Text(
                        settings.infoContactsText,
                        color = RmTextSub,
                        fontSize = 12.sp,
                        lineHeight = 17.sp,
                        modifier = Modifier.padding(horizontal = 4.dp, vertical = 4.dp),
                    )
                }
                Spacer(Modifier.height(6.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    ContactChip("ВКонтакте", onClick = { openUrl(context, settings.infoVk) }, modifier = Modifier.weight(1f))
                    ContactChip("Telegram", onClick = { openUrl(context, settings.infoTg) }, modifier = Modifier.weight(1f))
                }
                if (settings.infoEmail.isNotBlank()) {
                    Spacer(Modifier.height(8.dp))
                    ContactChip(
                        text = settings.infoEmail,
                        onClick = {
                            val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                            clipboard?.setPrimaryClip(ClipData.newPlainText("email", settings.infoEmail))
                        },
                        modifier = Modifier.fillMaxWidth(),
                        subtitle = "Нажмите, чтобы скопировать",
                    )
                }
                if (settings.showDonation) {
                    Spacer(Modifier.height(18.dp))
                    GlassCard(
                        modifier = Modifier.fillMaxWidth(),
                        onClick = { openUrl(context, settings.donationUrl) },
                        contentPadding = 16.dp,
                    ) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Icon(Icons.Rounded.Favorite, contentDescription = null, tint = RmOrange, modifier = Modifier.size(24.dp))
                            Spacer(Modifier.width(10.dp))
                            Column(modifier = Modifier.weight(1f)) {
                                Text("Поддержать радио", color = RmText, fontWeight = FontWeight.Bold, fontSize = 14.sp)
                                Text("dalink.to/radiomedved — сбор на аэрогриль для студии", color = RmTextSub, fontSize = 11.sp)
                            }
                        }
                    }
                }
                Spacer(Modifier.height(18.dp))
                SectionTitle(settings.infoRightsTitle.ifBlank { "Правообладателям" })
                Spacer(Modifier.height(8.dp))
                if (settings.infoRightsText.isNotBlank()) {
                    Text(
                        settings.infoRightsText,
                        color = RmTextSub,
                        fontSize = 11.sp,
                        lineHeight = 16.sp,
                        modifier = Modifier.padding(horizontal = 4.dp),
                    )
                }
                Spacer(Modifier.height(16.dp))
                Text(
                    text = "Radio Medved для Android · версия 0.2.0\nПотоки, метаданные, обложки, каталог и аккаунт — с официального сайта radiomedved.ru. Названия, логотипы, контент и аудиопотоки принадлежат их правообладателям.",
                    color = RmTextSub.copy(alpha = 0.55f),
                    fontSize = 10.sp,
                    lineHeight = 15.sp,
                    modifier = Modifier.padding(horizontal = 4.dp),
                )
            }
        }
    }
}

@Composable
private fun ContactChip(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    subtitle: String? = null,
) {
    Column(
        modifier = modifier
            .clip(RoundedCornerShape(14.dp))
            .background(RmBgElev)
            .border(1.dp, RmBorder, RoundedCornerShape(14.dp))
            .clickable(onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 10.dp),
    ) {
        Text(text, color = RmText, fontWeight = FontWeight.Bold, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        if (subtitle != null) {
            Text(subtitle, color = RmTextSub, fontSize = 10.sp)
        }
    }
}
