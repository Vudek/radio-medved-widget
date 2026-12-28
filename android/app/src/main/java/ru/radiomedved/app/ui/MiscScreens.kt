package ru.radiomedved.app.ui

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.widget.Toast
import androidx.annotation.DrawableRes
import androidx.compose.foundation.Image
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
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.Forward10
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.Email
import androidx.compose.material.icons.rounded.Headphones
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Replay10
import androidx.compose.material.icons.rounded.Stop
import androidx.compose.material.icons.rounded.Wifi
import androidx.compose.material.icons.automirrored.rounded.VolumeOff
import androidx.compose.material.icons.automirrored.rounded.VolumeUp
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
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import ru.radiomedved.app.AppContainer
import ru.radiomedved.app.BuildConfig
import ru.radiomedved.app.R
import ru.radiomedved.app.data.Channel
import ru.radiomedved.app.playback.PlaybackKind
import ru.radiomedved.app.playback.PlayerUiState
import ru.radiomedved.app.sync.LanPeer
import ru.radiomedved.app.ui.theme.Figtree
import ru.radiomedved.app.ui.theme.RmBgElev
import ru.radiomedved.app.ui.theme.RmBorder
import ru.radiomedved.app.ui.theme.RmFillStrong
import ru.radiomedved.app.ui.theme.RmGreen
import ru.radiomedved.app.ui.theme.RmLive
import ru.radiomedved.app.ui.theme.RmOrange
import ru.radiomedved.app.ui.theme.RmText
import ru.radiomedved.app.ui.theme.RmTextMuted
import ru.radiomedved.app.ui.theme.RmTextSub

const val DEVELOPER_TELEGRAM_URL = "https://t.me/vudekosu"

@Composable
fun PlayerScreen(container: AppContainer, navController: NavController) {
    val state by container.playback.state.collectAsStateWithLifecycle()
    val channels by container.site.channels.collectAsStateWithLifecycle()
    val window = LocalRmWindowInfo.current
    val wide = window.isWide
    val isLive = state.kind == PlaybackKind.LIVE
    val liveChannelId = state.channelId
    val liveChannel = channels.firstOrNull { it.id == liveChannelId }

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
                    RmIconButton(onClick = { navController.navigate("equalizer") }) {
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
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = if (wide) 24.dp else 16.dp),
                    contentAlignment = Alignment.Center,
                ) {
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
            val coverSize = when {
                window.isTv -> 252.dp
                wide -> 280.dp
                else -> 240.dp
            }
            if (wide) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 24.dp, vertical = 8.dp),
                    horizontalArrangement = Arrangement.spacedBy(28.dp),
                    verticalAlignment = Alignment.Top,
                ) {
                    Column(
                        modifier = Modifier.weight(0.9f),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        PlayerArtwork(state, isLive, liveChannelId, coverSize)
                        Spacer(Modifier.height(16.dp))
                        PlayerTitleBlock(state, isLive, liveChannel, centered = true)
                    }
                    Column(
                        modifier = Modifier.weight(1.1f),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        PlayerControlsBlock(container, navController, state, isLive, channels)
                    }
                }
            } else {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 20.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    PlayerArtwork(state, isLive, liveChannelId, coverSize)
                    Spacer(Modifier.height(20.dp))
                    PlayerTitleBlock(state, isLive, liveChannel, centered = true)
                    Spacer(Modifier.height(20.dp))
                    PlayerControlsBlock(container, navController, state, isLive, channels)
                }
            }
        }
    }
}

@Composable
private fun PlayerArtwork(state: PlayerUiState, isLive: Boolean, liveChannelId: String?, size: Dp) {
    Box(
        modifier = Modifier
            .size(size)
            .clip(RoundedCornerShape(28.dp))
            .background(
                Brush.linearGradient(
                    listOf(RmOrange.copy(alpha = 0.22f), RmBgElev),
                ),
            )
            .border(1.dp, RmBorder, RoundedCornerShape(28.dp)),
        contentAlignment = Alignment.Center,
    ) {
        if (isLive && liveChannelId != null) {
            ChannelCover(logoUrl = null, channelId = liveChannelId, size = size * 0.78f)
        } else {
            CoverArt(
                url = state.artworkUrl,
                modifier = Modifier.fillMaxSize(),
                shape = RoundedCornerShape(28.dp),
            )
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
                Text(
                    text = "В ЭФИРЕ",
                    color = Color.White,
                    fontWeight = FontWeight.Black,
                    fontSize = 11.sp,
                    letterSpacing = 0.6.sp,
                )
            }
        }
    }
}

@Composable
private fun PlayerTitleBlock(
    state: PlayerUiState,
    isLive: Boolean,
    liveChannel: Channel?,
    centered: Boolean,
) {
    Text(
        text = state.title.ifBlank { if (isLive) "Прямой эфир" else "Без названия" },
        color = RmText,
        fontFamily = Figtree,
        fontWeight = FontWeight.ExtraBold,
        fontSize = 24.sp,
        lineHeight = 28.sp,
        textAlign = if (centered) TextAlign.Center else TextAlign.Start,
        maxLines = 2,
        overflow = TextOverflow.Ellipsis,
    )
    Spacer(Modifier.height(5.dp))
    Text(
        text = state.artist.ifBlank { "Radio Medved" },
        color = RmTextSub,
        fontWeight = FontWeight.SemiBold,
        fontSize = 14.sp,
        textAlign = if (centered) TextAlign.Center else TextAlign.Start,
    )
    if (isLive && state.channelId != null) {
        Spacer(Modifier.height(8.dp))
        Text(
            text = "${liveChannel?.name ?: state.channelId} · AAC ${state.quality ?: "320"}",
            color = RmOrange,
            fontSize = 12.sp,
            fontWeight = FontWeight.Bold,
        )
    }
}

@Composable
private fun PlayerControlsBlock(
    container: AppContainer,
    navController: NavController,
    state: PlayerUiState,
    isLive: Boolean,
    channels: List<Channel>,
) {
    val wide = LocalRmWindowInfo.current.isWide
    if (!isLive && state.durationMs > 0L) {
        Slider(
            value = state.positionMs.toFloat().coerceIn(0f, state.durationMs.toFloat()),
            onValueChange = { container.playback.seekTo(it.toLong()) },
            valueRange = 0f..state.durationMs.toFloat(),
            modifier = Modifier
                .fillMaxWidth()
                .rmFocusRing(RoundedCornerShape(12.dp))
                .rmSliderKeys(
                    value = state.positionMs.toFloat().coerceIn(0f, state.durationMs.toFloat()),
                    range = 0f..state.durationMs.toFloat(),
                    step = 5_000f,
                    onChange = { container.playback.seekTo(it.toLong()) },
                )
                .semantics { contentDescription = "Позиция воспроизведения" },
            colors = SliderDefaults.colors(
                thumbColor = RmOrange,
                activeTrackColor = RmOrange,
                inactiveTrackColor = RmFillStrong,
            ),
        )
        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Text(formatDurationMs(state.positionMs), color = RmTextSub, fontSize = 11.sp)
            Text(formatDurationMs(state.durationMs), color = RmTextSub, fontSize = 11.sp)
        }
        Spacer(Modifier.height(10.dp))
    }
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(20.dp),
    ) {
        if (!isLive) {
            RmIconButton(onClick = { container.playback.seekTo((state.positionMs - 10_000).coerceAtLeast(0)) }) {
                Icon(Icons.Rounded.Replay10, contentDescription = "Назад на 10 секунд", tint = RmTextSub, modifier = Modifier.size(28.dp))
            }
        }
        CirclePlayButton(
            isPlaying = state.isPlaying,
            isBuffering = state.isBuffering,
            label = if (state.isPlaying) "Пауза" else "Воспроизвести",
            onClick = { container.playback.togglePlayPause() },
            visualSize = if (wide) 72.dp else 64.dp,
            iconSize = if (wide) 38.dp else 34.dp,
        )
        if (!isLive) {
            RmIconButton(onClick = { container.playback.seekTo(state.positionMs + 10_000) }) {
                Icon(Icons.Rounded.Forward10, contentDescription = "Вперёд на 10 секунд", tint = RmTextSub, modifier = Modifier.size(28.dp))
            }
        } else {
            RmIconButton(onClick = { container.playback.stop() }) {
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
    Spacer(Modifier.height(if (wide) 18.dp else 20.dp))
    RmCard(
        modifier = Modifier.fillMaxWidth(),
        contentPadding = 14.dp,
    ) {
        Column {
            Row(verticalAlignment = Alignment.CenterVertically) {
                val muted = state.muted || state.volume <= 0.01f
                RmIconButton(
                    onClick = { container.playback.toggleMute() },
                ) {
                    Icon(
                        imageVector = if (muted) Icons.AutoMirrored.Rounded.VolumeOff else Icons.AutoMirrored.Rounded.VolumeUp,
                        contentDescription = if (muted) "Включить звук" else "Выключить звук",
                        tint = RmTextSub,
                        modifier = Modifier.size(21.dp),
                    )
                }
                Slider(
                    value = state.volume,
                    onValueChange = { container.playback.setVolume(it) },
                    modifier = Modifier
                        .weight(1f)
                        .rmFocusRing(RoundedCornerShape(12.dp))
                        .rmSliderKeys(
                            value = state.volume,
                            range = 0f..1f,
                            step = 0.05f,
                            onChange = { container.playback.setVolume(it) },
                        )
                        .semantics { contentDescription = "Громкость радио" },
                    colors = SliderDefaults.colors(
                        thumbColor = RmOrange,
                        activeTrackColor = RmOrange,
                        inactiveTrackColor = RmFillStrong,
                    ),
                )
                Text(
                    text = "${(state.volume * 100).toInt()}%",
                    color = RmTextSub,
                    fontSize = 12.sp,
                    modifier = Modifier.width(44.dp),
                    textAlign = TextAlign.End,
                )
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
    if (isLive && state.channelId != null) {
        Spacer(Modifier.height(14.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            channels.forEach { channel ->
                ChipButton(
                    text = channel.name,
                    selected = state.channelId == channel.id,
                    onClick = {
                        container.playback.playLive(
                            channel,
                            if (channel.id == "zoomer") "320" else (state.quality ?: "320"),
                        )
                    },
                )
            }
        }
    }
}

@Composable
fun AboutScreen(container: AppContainer, navController: NavController) {
    val settings by container.site.settings.collectAsStateWithLifecycle()
    val lanActive by container.lanSync.active.collectAsStateWithLifecycle()
    val lanPeers by container.lanSync.peers.collectAsStateWithLifecycle()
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
                RmCard(modifier = Modifier.fillMaxWidth(), contentPadding = 18.dp) {
                    Column {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            ChannelCover(logoUrl = null, channelId = "medved", size = 54.dp)
                            Spacer(Modifier.width(12.dp))
                            Column {
                                Text(
                                    text = settings.infoAboutTitle.ifBlank { "Medved" },
                                    color = RmText,
                                    fontFamily = Figtree,
                                    fontWeight = FontWeight.ExtraBold,
                                    fontSize = 20.sp,
                                )
                                Text(settings.aboutText, color = RmTextSub, fontSize = 13.sp, lineHeight = 18.sp)
                            }
                        }
                        if (settings.infoAboutText.isNotBlank()) {
                            Spacer(Modifier.height(14.dp))
                            Text(
                                text = settings.infoAboutText,
                                color = RmText,
                                fontSize = 13.sp,
                                lineHeight = 20.sp,
                            )
                        }
                    }
                }
                Spacer(Modifier.height(12.dp))
                LanSyncCard(
                    active = lanActive,
                    selfName = container.lanSync.deviceName,
                    peers = lanPeers.values
                        .filterNot { it.isSelf }
                        .sortedBy { it.deviceName.lowercase() },
                )
                Spacer(Modifier.height(12.dp))
                RmCard(
                    modifier = Modifier.fillMaxWidth(),
                    onClick = { openUrl(context, "https://www.radiomedved.ru") },
                    contentPadding = 14.dp,
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text("Официальный сайт", color = RmText, fontWeight = FontWeight.Bold, fontSize = 14.sp)
                            Text("radiomedved.ru", color = RmOrange, fontSize = 13.sp)
                        }
                        Icon(Icons.Rounded.Headphones, contentDescription = null, tint = RmOrange)
                    }
                }
                Spacer(Modifier.height(16.dp))
                SectionTitle("Контакты и связь")
                if (settings.infoContactsText.isNotBlank()) {
                    Spacer(Modifier.height(6.dp))
                    Text(
                        text = settings.infoContactsText,
                        color = RmTextSub,
                        fontSize = 13.sp,
                        lineHeight = 18.sp,
                        modifier = Modifier.padding(horizontal = 4.dp, vertical = 4.dp),
                    )
                }
                Spacer(Modifier.height(6.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    ContactChip(
                        text = "ВКонтакте",
                        iconRes = R.drawable.ic_vk,
                        onClick = { openUrl(context, settings.infoVk) },
                        modifier = Modifier.weight(1f),
                    )
                    ContactChip(
                        text = "Telegram",
                        iconRes = R.drawable.ic_telegram,
                        onClick = { openUrl(context, settings.infoTg) },
                        modifier = Modifier.weight(1f),
                    )
                }
                if (settings.infoEmail.isNotBlank()) {
                    Spacer(Modifier.height(8.dp))
                    ContactChip(
                        text = settings.infoEmail,
                        icon = Icons.Rounded.Email,
                        onClick = {
                            val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                            clipboard?.setPrimaryClip(ClipData.newPlainText("email", settings.infoEmail))
                            Toast.makeText(context, "Email скопирован", Toast.LENGTH_SHORT).show()
                        },
                        modifier = Modifier.fillMaxWidth(),
                        subtitle = "Нажмите, чтобы скопировать",
                    )
                }
                Spacer(Modifier.height(8.dp))
                ContactChip(
                    text = "@vudekosu",
                    iconRes = R.drawable.ic_telegram,
                    onClick = { openUrl(context, DEVELOPER_TELEGRAM_URL) },
                    modifier = Modifier.fillMaxWidth(),
                    subtitle = "Разработчик · обновления и обратная связь",
                )
                if (settings.showDonation) {
                    Spacer(Modifier.height(16.dp))
                    RmCard(
                        modifier = Modifier.fillMaxWidth(),
                        onClick = { openUrl(context, settings.donationUrl) },
                        contentPadding = 16.dp,
                    ) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Icon(Icons.Rounded.Favorite, contentDescription = null, tint = RmOrange, modifier = Modifier.size(24.dp))
                            Spacer(Modifier.width(10.dp))
                            Column(modifier = Modifier.weight(1f)) {
                                Text("Поддержать радио", color = RmText, fontWeight = FontWeight.Bold, fontSize = 14.sp)
                                Text(
                                    text = "dalink.to/radiomedved — сбор на аэрогриль для студии",
                                    color = RmTextSub,
                                    fontSize = 12.sp,
                                    lineHeight = 17.sp,
                                )
                            }
                        }
                    }
                }
                if (settings.infoRightsText.isNotBlank()) {
                    Spacer(Modifier.height(18.dp))
                    SectionTitle(settings.infoRightsTitle.ifBlank { "Правообладателям" })
                    Spacer(Modifier.height(6.dp))
                    Text(
                        text = settings.infoRightsText,
                        color = RmTextSub,
                        fontSize = 12.sp,
                        lineHeight = 18.sp,
                        modifier = Modifier.padding(horizontal = 4.dp),
                    )
                }
                Spacer(Modifier.height(18.dp))
                Text(
                    text = "Radio Medved для Android · версия ${BuildConfig.VERSION_NAME}\n" +
                        "Потоки, метаданные, обложки, каталог и аккаунт — с официального сайта radiomedved.ru. " +
                        "Названия, логотипы, контент и аудиопотоки принадлежат их правообладателям.",
                    color = RmTextMuted,
                    fontSize = 11.sp,
                    lineHeight = 16.sp,
                    modifier = Modifier.padding(horizontal = 4.dp),
                )
            }
        }
    }
}

@Composable
private fun LanSyncCard(
    active: Boolean,
    selfName: String,
    peers: List<LanPeer>,
) {
    val isTv = LocalRmWindowInfo.current.isTv
    RmCard(
        modifier = Modifier.fillMaxWidth(),
        contentPadding = if (isTv) 18.dp else 16.dp,
    ) {
        Column {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(
                    modifier = Modifier
                        .size(38.dp)
                        .clip(RoundedCornerShape(12.dp))
                        .background(RmOrange.copy(alpha = 0.14f)),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Wifi,
                        contentDescription = null,
                        tint = RmOrange,
                        modifier = Modifier.size(20.dp),
                    )
                }
                Spacer(Modifier.width(12.dp))
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = "Локальная сеть",
                        color = RmText,
                        fontWeight = FontWeight.ExtraBold,
                        fontSize = 16.sp,
                    )
                    Text(
                        text = "Синхронизация с устройствами в одной Wi-Fi сети",
                        color = RmTextSub,
                        fontSize = 12.sp,
                        lineHeight = 16.sp,
                    )
                }
                Spacer(Modifier.width(8.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(
                        modifier = Modifier
                            .size(8.dp)
                            .clip(CircleShape)
                            .background(if (active) RmGreen else RmTextMuted),
                    )
                    Spacer(Modifier.width(6.dp))
                    Text(
                        text = if (active) "Активна" else "Недоступна",
                        color = if (active) RmGreen else RmTextMuted,
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Bold,
                    )
                }
            }
            Spacer(Modifier.height(12.dp))
            Text(
                text = "Это устройство",
                color = RmTextMuted,
                fontSize = 11.sp,
                fontWeight = FontWeight.SemiBold,
            )
            Spacer(Modifier.height(3.dp))
            Text(
                text = selfName,
                color = RmText,
                fontWeight = FontWeight.Bold,
                fontSize = 13.sp,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
            Spacer(Modifier.height(10.dp))
            Text(
                text = if (peers.isEmpty()) {
                    "Другие устройства пока не найдены"
                } else {
                    "В сети: ${pluralRu(peers.size, "устройство", "устройства", "устройств")}"
                },
                color = RmTextSub,
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold,
            )
            if (peers.isNotEmpty()) {
                Spacer(Modifier.height(4.dp))
                peers.forEach { peer ->
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(vertical = 4.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Box(
                            modifier = Modifier
                                .size(6.dp)
                                .clip(CircleShape)
                                .background(RmGreen),
                        )
                        Spacer(Modifier.width(8.dp))
                        Text(
                            text = peer.deviceName,
                            color = RmText,
                            fontSize = 13.sp,
                            fontWeight = FontWeight.SemiBold,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f),
                        )
                        Spacer(Modifier.width(8.dp))
                        Text(
                            text = lanPlatformLabel(peer.platform),
                            color = RmOrange,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.Bold,
                        )
                    }
                }
            }
            Spacer(Modifier.height(10.dp))
            Text(
                text = "Локальная сеть · без шифрования",
                color = RmTextMuted,
                fontSize = 11.sp,
            )
        }
    }
}

private fun lanPlatformLabel(platform: String): String = when (platform) {
    "android" -> "Android"
    "windows" -> "Windows"
    "linux" -> "Linux"
    "ios" -> "iOS"
    "macos" -> "macOS"
    else -> platform.replaceFirstChar { it.uppercase() }
}

@Composable
private fun ContactChip(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    subtitle: String? = null,
    icon: ImageVector? = null,
    @DrawableRes iconRes: Int? = null,
) {
    Row(
        modifier = modifier
            .heightIn(min = 48.dp)
            .clip(RoundedCornerShape(14.dp))
            .background(RmBgElev)
            .border(1.dp, RmBorder, RoundedCornerShape(14.dp))
            .rmFocusRing(RoundedCornerShape(14.dp))
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        when {
            iconRes != null -> Image(
                painter = painterResource(iconRes),
                contentDescription = null,
                modifier = Modifier.size(24.dp),
            )
            icon != null -> Icon(
                imageVector = icon,
                contentDescription = null,
                tint = RmOrange,
                modifier = Modifier.size(22.dp),
            )
        }
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = text,
                color = RmText,
                fontWeight = FontWeight.Bold,
                fontSize = 13.sp,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
            if (subtitle != null) {
                Text(subtitle, color = RmTextSub, fontSize = 11.sp, lineHeight = 15.sp)
            }
        }
    }
}
