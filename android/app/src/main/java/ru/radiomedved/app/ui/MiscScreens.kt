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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.VolumeOff
import androidx.compose.material.icons.automirrored.rounded.VolumeUp
import androidx.compose.material.icons.rounded.Bluetooth
import androidx.compose.material.icons.rounded.Cast
import androidx.compose.material.icons.rounded.Computer
import androidx.compose.material.icons.rounded.Devices
import androidx.compose.material.icons.rounded.Email
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.Forward10
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.Headphones
import androidx.compose.material.icons.rounded.Laptop
import androidx.compose.material.icons.rounded.PhoneAndroid
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Replay10
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.Smartphone
import androidx.compose.material.icons.rounded.Speaker
import androidx.compose.material.icons.rounded.Stop
import androidx.compose.material.icons.rounded.Wifi
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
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
import ru.radiomedved.app.audio.SystemAudioOutput
import ru.radiomedved.app.audio.SystemAudioOutputKind
import ru.radiomedved.app.audio.SystemAudioOutputs
import ru.radiomedved.app.cast.CastAvailability
import ru.radiomedved.app.cast.CastDeviceInfo
import ru.radiomedved.app.cast.CastPolicy
import ru.radiomedved.app.cast.CastUiState
import ru.radiomedved.app.data.Channel
import ru.radiomedved.app.playback.PlaybackKind
import ru.radiomedved.app.playback.PlayerUiState
import ru.radiomedved.app.sync.LanActiveDeviceInfo
import ru.radiomedved.app.sync.LanActiveDeviceState
import ru.radiomedved.app.sync.LanOwnershipPolicy
import ru.radiomedved.app.sync.LanPeer
import ru.radiomedved.app.ui.theme.Figtree
import ru.radiomedved.app.ui.theme.RmBgElev
import ru.radiomedved.app.ui.theme.RmBorder
import ru.radiomedved.app.ui.theme.RmFillStrong
import ru.radiomedved.app.ui.theme.RmFillSubtle
import ru.radiomedved.app.ui.theme.RmGreen
import ru.radiomedved.app.ui.theme.RmLive
import ru.radiomedved.app.ui.theme.RmOrange
import ru.radiomedved.app.ui.theme.RmText
import ru.radiomedved.app.ui.theme.RmTextLive
import ru.radiomedved.app.ui.theme.RmTextMuted
import ru.radiomedved.app.ui.theme.RmTextSub

const val DEVELOPER_TELEGRAM_URL = "https://t.me/vudekosu"

@Composable
fun PlayerScreen(container: AppContainer, navController: NavController) {
    val state by container.playback.state.collectAsStateWithLifecycle()
    val channels by container.site.channels.collectAsStateWithLifecycle()
    val lanDevices by container.lanSync.devices.collectAsStateWithLifecycle()
    val activeDeviceId by container.lanSync.activeDeviceId.collectAsStateWithLifecycle()
    val castState by container.cast.state.collectAsStateWithLifecycle()
    val window = LocalRmWindowInfo.current
    val wide = window.isWide
    val isLive = state.kind == PlaybackKind.LIVE
    val liveChannelId = state.channelId
    val liveChannel = channels.firstOrNull { it.id == liveChannelId }
    val activeDeviceInfo = LanOwnershipPolicy.activeDeviceInfo(
        activeDeviceId = activeDeviceId,
        selfDeviceId = container.lanSync.deviceId,
        devices = lanDevices,
    )
    var showDevicePicker by rememberSaveable { mutableStateOf(false) }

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
                Spacer(Modifier.height(14.dp))
                DeviceSelectorCard(
                    activeInfo = activeDeviceInfo,
                    onClick = { showDevicePicker = true },
                    modifier = Modifier.padding(horizontal = if (wide) 24.dp else 16.dp),
                    castDeviceName = state.castDeviceName,
                    isCasting = state.isCasting,
                )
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
                        PlayerTitleBlock(state, isLive, liveChannel, centered = true, activeDeviceInfo = activeDeviceInfo)
                    }
                    Column(
                        modifier = Modifier.weight(1.1f),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        PlayerControlsBlock(
                            container = container,
                            navController = navController,
                            state = state,
                            isLive = isLive,
                            channels = channels,
                            activeDeviceInfo = activeDeviceInfo,
                            onOpenDevicePicker = { showDevicePicker = true },
                        )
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
                    PlayerTitleBlock(state, isLive, liveChannel, centered = true, activeDeviceInfo = activeDeviceInfo)
                    Spacer(Modifier.height(20.dp))
                    PlayerControlsBlock(
                        container = container,
                        navController = navController,
                        state = state,
                        isLive = isLive,
                        channels = channels,
                        activeDeviceInfo = activeDeviceInfo,
                        onOpenDevicePicker = { showDevicePicker = true },
                    )
                }
            }
        }
    }
    if (showDevicePicker) {
        DevicePickerDialog(
            selfId = container.lanSync.deviceId,
            selfName = container.lanSync.deviceName,
            devices = lanDevices,
            activeDeviceId = activeDeviceId,
            activeInfo = activeDeviceInfo,
            castState = castState,
            onSelect = { id -> container.lanSync.selectActiveDevice(id) },
            onConnectCast = { id -> container.playback.connectCastDevice(id) },
            onDisconnectCast = { container.playback.disconnectCastDevice() },
            onRefreshCast = { container.cast.refresh() },
            onDismiss = { showDevicePicker = false },
        )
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
    activeDeviceInfo: LanActiveDeviceInfo,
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
    if (isLive) {
        Spacer(Modifier.height(8.dp))
        DeviceStatusLine(activeDeviceInfo)
    }
    if (state.isCasting && state.castDeviceName != null) {
        Spacer(Modifier.height(4.dp))
        CastStatusLine(deviceName = state.castDeviceName)
    }
}

@Composable
private fun PlayerControlsBlock(
    container: AppContainer,
    navController: NavController,
    state: PlayerUiState,
    isLive: Boolean,
    channels: List<Channel>,
    activeDeviceInfo: LanActiveDeviceInfo,
    onOpenDevicePicker: () -> Unit,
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
        RmIconButton(onClick = onOpenDevicePicker) {
            Icon(
                imageVector = Icons.Rounded.Cast,
                contentDescription = "Подключиться к устройству",
                tint = when {
                    state.isCasting -> RmGreen
                    activeDeviceInfo.state == LanActiveDeviceState.SELF ||
                        activeDeviceInfo.state == LanActiveDeviceState.REMOTE -> RmGreen
                    else -> RmTextSub
                },
                modifier = Modifier.size(26.dp),
            )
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
    Spacer(Modifier.height(if (wide) 12.dp else 14.dp))
    DeviceSelectorCard(
        activeInfo = activeDeviceInfo,
        onClick = onOpenDevicePicker,
        castDeviceName = state.castDeviceName,
        isCasting = state.isCasting,
    )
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
private fun DeviceStatusLine(
    activeInfo: LanActiveDeviceInfo,
    modifier: Modifier = Modifier,
) {
    val tint = when (activeInfo.state) {
        LanActiveDeviceState.SELF, LanActiveDeviceState.REMOTE -> RmGreen
        LanActiveDeviceState.UNAVAILABLE -> RmTextLive
        LanActiveDeviceState.NONE -> RmTextMuted
    }
    Row(
        modifier = modifier.semantics {
            contentDescription = "Устройство воспроизведения: ${activeInfo.label}"
        },
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Icon(
            imageVector = Icons.Rounded.Cast,
            contentDescription = null,
            tint = tint,
            modifier = Modifier.size(15.dp),
        )
        Text(
            text = activeInfo.label,
            color = tint,
            fontSize = 12.sp,
            fontWeight = FontWeight.Bold,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
private fun CastStatusLine(deviceName: String?, modifier: Modifier = Modifier) {
    val label = CastPolicy.statusLabel(deviceName) ?: return
    Row(
        modifier = modifier.semantics { contentDescription = label },
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Icon(
            imageVector = Icons.Rounded.Cast,
            contentDescription = null,
            tint = RmGreen,
            modifier = Modifier.size(15.dp),
        )
        Text(
            text = label,
            color = RmGreen,
            fontSize = 12.sp,
            fontWeight = FontWeight.Bold,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
private fun DeviceSelectorCard(
    activeInfo: LanActiveDeviceInfo,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    castDeviceName: String? = null,
    isCasting: Boolean = false,
) {
    val tint = when (activeInfo.state) {
        LanActiveDeviceState.SELF, LanActiveDeviceState.REMOTE -> RmGreen
        LanActiveDeviceState.UNAVAILABLE -> RmTextLive
        LanActiveDeviceState.NONE -> RmTextSub
    }
    val castLabel = if (isCasting) CastPolicy.statusLabel(castDeviceName) ?: "Трансляция" else null
    RmCard(
        modifier = modifier
            .fillMaxWidth()
            .semantics {
                contentDescription = buildString {
                    append("Устройство воспроизведения. ")
                    append(activeInfo.label)
                    if (castLabel != null) {
                        append(". ")
                        append(castLabel)
                    }
                    append(". Подключиться к устройству")
                }
            },
        onClick = onClick,
        contentPadding = 14.dp,
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(
                modifier = Modifier
                    .size(38.dp)
                    .clip(RoundedCornerShape(12.dp))
                    .background(RmOrange.copy(alpha = 0.14f)),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = Icons.Rounded.Cast,
                    contentDescription = null,
                    tint = RmOrange,
                    modifier = Modifier.size(20.dp),
                )
            }
            Spacer(Modifier.width(12.dp))
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = "Устройство воспроизведения",
                    color = RmText,
                    fontWeight = FontWeight.ExtraBold,
                    fontSize = 13.sp,
                )
                Spacer(Modifier.height(2.dp))
                Text(
                    text = activeInfo.label,
                    color = tint,
                    fontWeight = FontWeight.Bold,
                    fontSize = 12.sp,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                if (castLabel != null) {
                    Spacer(Modifier.height(2.dp))
                    Text(
                        text = castLabel,
                        color = RmGreen,
                        fontWeight = FontWeight.Bold,
                        fontSize = 12.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
            Spacer(Modifier.width(8.dp))
            Icon(
                imageVector = Icons.Rounded.Speaker,
                contentDescription = null,
                tint = tint,
                modifier = Modifier.size(20.dp),
            )
        }
    }
}

@Composable
private fun DevicePickerDialog(
    selfId: String,
    selfName: String,
    devices: List<LanPeer>,
    activeDeviceId: String?,
    activeInfo: LanActiveDeviceInfo,
    castState: CastUiState,
    onSelect: (String) -> Unit,
    onConnectCast: (String) -> Unit,
    onDisconnectCast: () -> Unit,
    onRefreshCast: () -> Unit,
    onDismiss: () -> Unit,
) {
    val context = LocalContext.current
    var systemOutputs by remember { mutableStateOf<List<SystemAudioOutput>>(emptyList()) }
    LaunchedEffect(Unit) {
        onRefreshCast()
        systemOutputs = SystemAudioOutputs.query(context)
    }
    val selfPeer = devices.firstOrNull { it.isSelf } ?: LanPeer(
        deviceId = selfId,
        deviceName = selfName,
        platform = "android",
        lastSeen = 0L,
        isSelf = true,
        online = true,
    )
    val remotePeers = devices
        .filter { !it.isSelf && it.online }
        .sortedBy { it.deviceName.lowercase() }
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = RmBgElev,
        titleContentColor = RmText,
        textContentColor = RmTextSub,
        title = {
            Column {
                Text(
                    text = "Устройство воспроизведения",
                    color = RmText,
                    fontFamily = Figtree,
                    fontWeight = FontWeight.ExtraBold,
                    fontSize = 20.sp,
                )
                Spacer(Modifier.height(2.dp))
                Text(
                    text = "Подключиться к устройству",
                    color = RmOrange,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Bold,
                )
            }
        },
        text = {
            Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
                if (activeInfo.state == LanActiveDeviceState.UNAVAILABLE) {
                    Text(
                        text = "Устройство недоступно. Выберите это устройство или другое в сети.",
                        color = RmTextLive,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        lineHeight = 17.sp,
                    )
                    Spacer(Modifier.height(10.dp))
                }
                val selfActive = activeDeviceId == selfPeer.deviceId
                LanDeviceRow(
                    title = "Это устройство",
                    subtitle = if (selfActive) "Играет здесь" else selfPeer.deviceName,
                    platform = selfPeer.platform,
                    isSelf = true,
                    active = selfActive,
                    onClick = {
                        onSelect(selfPeer.deviceId)
                        onDismiss()
                    },
                )
                if (remotePeers.isNotEmpty()) {
                    Spacer(Modifier.height(12.dp))
                    Text(
                        text = "Устройства в локальной сети",
                        color = RmTextSub,
                        fontSize = 11.sp,
                        fontWeight = FontWeight.SemiBold,
                    )
                    Spacer(Modifier.height(6.dp))
                }
                remotePeers.forEach { peer ->
                    val isActive = activeDeviceId == peer.deviceId
                    Spacer(Modifier.height(8.dp))
                    LanDeviceRow(
                        title = peer.deviceName,
                        subtitle = if (isActive) {
                            "Играет здесь · ${lanPlatformLabel(peer.platform)}"
                        } else {
                            lanPlatformLabel(peer.platform)
                        },
                        platform = peer.platform,
                        isSelf = false,
                        active = isActive,
                        onClick = {
                            onSelect(peer.deviceId)
                            onDismiss()
                        },
                    )
                }
                if (remotePeers.isEmpty()) {
                    Spacer(Modifier.height(10.dp))
                    Text(
                        text = "Другие устройства в сети не найдены",
                        color = RmTextSub,
                        fontSize = 12.sp,
                    )
                }
                Spacer(Modifier.height(6.dp))
                Text(
                    text = "Локальная сеть · без шифрования",
                    color = RmTextMuted,
                    fontSize = 11.sp,
                )
                Spacer(Modifier.height(16.dp))
                ChromecastPickerSection(
                    castState = castState,
                    onConnect = onConnectCast,
                    onDisconnect = onDisconnectCast,
                )
                Spacer(Modifier.height(16.dp))
                SystemOutputPickerSection(
                    outputs = systemOutputs,
                    castDeviceName = castState.connectedDevice?.name,
                    onOpenBluetoothSettings = {
                        if (!SystemAudioOutputs.openBluetoothSettings(context)) {
                            Toast.makeText(context, "Не удалось открыть настройки Bluetooth", Toast.LENGTH_SHORT).show()
                        }
                    },
                    onOpenSoundSettings = {
                        if (!SystemAudioOutputs.openSoundSettings(context)) {
                            Toast.makeText(context, "Не удалось открыть настройки звука", Toast.LENGTH_SHORT).show()
                        }
                    },
                )
            }
        },
        confirmButton = {
            TextButton(
                onClick = onDismiss,
                modifier = Modifier.rmFocusRing(RoundedCornerShape(12.dp)),
            ) {
                Text("Закрыть", color = RmOrange, fontWeight = FontWeight.Bold)
            }
        },
    )
}

@Composable
private fun ChromecastPickerSection(
    castState: CastUiState,
    onConnect: (String) -> Unit,
    onDisconnect: () -> Unit,
) {
    Column(modifier = Modifier.fillMaxWidth()) {
        Text(
            text = "Chromecast",
            color = RmText,
            fontWeight = FontWeight.ExtraBold,
            fontSize = 13.sp,
        )
        Spacer(Modifier.height(6.dp))
        when {
            castState.isUnavailable -> {
                Text(
                    text = castState.error
                        ?: "Сервисы Google Play недоступны — трансляция на Chromecast не поддерживается на этом устройстве.",
                    color = RmTextSub,
                    fontSize = 12.sp,
                    lineHeight = 17.sp,
                )
            }
            castState.availability == CastAvailability.UNINITIALIZED -> {
                Text(
                    text = "Поиск устройств Chromecast…",
                    color = RmTextSub,
                    fontSize = 12.sp,
                )
            }
            else -> {
                val connected = castState.connectedDevice
                castState.error?.let { message ->
                    Text(
                        text = message,
                        color = RmTextLive,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        lineHeight = 17.sp,
                    )
                    Spacer(Modifier.height(8.dp))
                }
                if (connected != null) {
                    CastDeviceRow(
                        device = connected,
                        subtitle = "Трансляция активна",
                        active = true,
                        connecting = false,
                        onClick = null,
                    )
                    Spacer(Modifier.height(8.dp))
                    SecondaryPillButton(
                        text = "Отключить Chromecast",
                        icon = Icons.Rounded.Cast,
                        onClick = onDisconnect,
                        modifier = Modifier.fillMaxWidth(),
                    )
                    Spacer(Modifier.height(6.dp))
                }
                val otherDevices = castState.devices.filterNot { device ->
                    connected != null &&
                        (connected.id == device.id || connected.name == device.name)
                }
                if (otherDevices.isEmpty() && connected == null) {
                    Text(
                        text = "Устройства Chromecast не найдены. Убедитесь, что телефон и Chromecast подключены к одной сети Wi‑Fi.",
                        color = RmTextSub,
                        fontSize = 12.sp,
                        lineHeight = 17.sp,
                    )
                } else if (otherDevices.isNotEmpty()) {
                    if (connected != null) {
                        Spacer(Modifier.height(4.dp))
                        Text(
                            text = "Другие устройства",
                            color = RmTextSub,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.SemiBold,
                        )
                        Spacer(Modifier.height(6.dp))
                    }
                    otherDevices.forEachIndexed { index, device ->
                        if (index > 0) Spacer(Modifier.height(8.dp))
                        val isConnecting = castState.connectingDeviceId == device.id
                        CastDeviceRow(
                            device = device,
                            subtitle = if (isConnecting) "Подключение…" else device.description,
                            active = isConnecting,
                            connecting = isConnecting,
                            onClick = if (isConnecting) null else ({ onConnect(device.id) }),
                        )
                    }
                }
                Spacer(Modifier.height(6.dp))
                Text(
                    text = "Эфир транслируется через Google Cast (CC1AD845). Подкасты и превью играют только на этом устройстве.",
                    color = RmTextMuted,
                    fontSize = 11.sp,
                    lineHeight = 15.sp,
                )
            }
        }
    }
}

@Composable
private fun CastDeviceRow(
    device: CastDeviceInfo,
    subtitle: String,
    active: Boolean,
    connecting: Boolean,
    onClick: (() -> Unit)?,
) {
    val shape = RoundedCornerShape(16.dp)
    val accent = if (active) RmGreen else RmOrange
    val description = buildString {
        append(device.name)
        append(", ")
        append(subtitle)
        if (active) append(", выбрано")
        if (connecting) append(", подключение")
    }
    val base = Modifier
        .fillMaxWidth()
        .heightIn(min = 56.dp)
        .clip(shape)
        .background(if (active) RmGreen.copy(alpha = 0.13f) else RmFillSubtle)
        .border(1.dp, if (active) RmGreen else RmBorder, shape)
    val interactive = if (onClick != null) {
        base
            .rmFocusRing(shape, color = if (active) RmGreen else RmOrange)
            .selectable(selected = active, role = Role.RadioButton, onClick = onClick)
    } else {
        base
    }
    Row(
        modifier = interactive
            .semantics { contentDescription = description }
            .padding(horizontal = 12.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            modifier = Modifier
                .size(38.dp)
                .clip(RoundedCornerShape(12.dp))
                .background(accent.copy(alpha = 0.14f)),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                imageVector = Icons.Rounded.Cast,
                contentDescription = null,
                tint = accent,
                modifier = Modifier.size(20.dp),
            )
        }
        Spacer(Modifier.width(12.dp))
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = device.name,
                color = RmText,
                fontWeight = FontWeight.Bold,
                fontSize = 14.sp,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
            Spacer(Modifier.height(2.dp))
            Text(
                text = subtitle,
                color = if (active) RmGreen else RmTextSub,
                fontWeight = if (active) FontWeight.Bold else FontWeight.SemiBold,
                fontSize = 12.sp,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
        }
        if (active) {
            Spacer(Modifier.width(8.dp))
            Icon(
                imageVector = Icons.Rounded.Speaker,
                contentDescription = "Активное устройство",
                tint = RmGreen,
                modifier = Modifier.size(22.dp),
            )
        }
    }
}

@Composable
private fun SystemOutputPickerSection(
    outputs: List<SystemAudioOutput>,
    castDeviceName: String?,
    onOpenBluetoothSettings: () -> Unit,
    onOpenSoundSettings: () -> Unit,
) {
    Column(modifier = Modifier.fillMaxWidth()) {
        Text(
            text = "Bluetooth и системный вывод",
            color = RmText,
            fontWeight = FontWeight.ExtraBold,
            fontSize = 13.sp,
        )
        Spacer(Modifier.height(6.dp))
        Text(
            text = "Маршрут звука выбирает Android. Подключите Bluetooth-наушники или колонку в системных настройках или через переключатель медиа-вывода — после подключения звук приложения пойдёт туда автоматически. Переключить Bluetooth из приложения нельзя.",
            color = RmTextSub,
            fontSize = 12.sp,
            lineHeight = 17.sp,
        )
        if (castDeviceName != null) {
            Spacer(Modifier.height(4.dp))
            Text(
                text = "Сейчас активна трансляция на Chromecast «$castDeviceName»: для прямого эфира она имеет приоритет над системным выводом.",
                color = RmTextSub,
                fontSize = 11.sp,
                lineHeight = 15.sp,
                fontWeight = FontWeight.SemiBold,
            )
        }
        Spacer(Modifier.height(8.dp))
        if (outputs.isEmpty()) {
            Text(
                text = "Подключённые устройства вывода не найдены.",
                color = RmTextSub,
                fontSize = 12.sp,
            )
        } else {
            outputs.forEachIndexed { index, output ->
                if (index > 0) Spacer(Modifier.height(6.dp))
                SystemOutputRow(output)
            }
        }
        Spacer(Modifier.height(10.dp))
        SecondaryPillButton(
            text = "Настройки Bluetooth",
            icon = Icons.Rounded.Bluetooth,
            onClick = onOpenBluetoothSettings,
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(Modifier.height(6.dp))
        SecondaryPillButton(
            text = "Настройки звука",
            icon = Icons.Rounded.Settings,
            onClick = onOpenSoundSettings,
            modifier = Modifier.fillMaxWidth(),
        )
    }
}

@Composable
private fun SystemOutputRow(output: SystemAudioOutput) {
    val shape = RoundedCornerShape(14.dp)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 48.dp)
            .clip(shape)
            .background(RmFillSubtle)
            .border(1.dp, RmBorder, shape)
            .semantics {
                contentDescription = "${output.name}, ${output.typeLabel}, системный вывод Android"
            }
            .padding(horizontal = 12.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            modifier = Modifier
                .size(32.dp)
                .clip(RoundedCornerShape(10.dp))
                .background(RmOrange.copy(alpha = 0.14f)),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                imageVector = systemOutputIcon(output.kind),
                contentDescription = null,
                tint = if (output.isBluetooth) RmGreen else RmOrange,
                modifier = Modifier.size(18.dp),
            )
        }
        Spacer(Modifier.width(10.dp))
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = output.name,
                color = RmText,
                fontWeight = FontWeight.Bold,
                fontSize = 13.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Spacer(Modifier.height(1.dp))
            Text(
                text = output.typeLabel,
                color = RmTextSub,
                fontSize = 11.sp,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

private fun systemOutputIcon(kind: SystemAudioOutputKind): ImageVector = when (kind) {
    SystemAudioOutputKind.BLUETOOTH_A2DP,
    SystemAudioOutputKind.BLUETOOTH_SCO,
    SystemAudioOutputKind.BLUETOOTH_LE,
    -> Icons.Rounded.Bluetooth
    SystemAudioOutputKind.USB -> Icons.Rounded.Devices
    SystemAudioOutputKind.WIRED -> Icons.Rounded.Headphones
    SystemAudioOutputKind.HDMI -> Icons.Rounded.Speaker
    SystemAudioOutputKind.BUILTIN -> Icons.Rounded.PhoneAndroid
    SystemAudioOutputKind.OTHER -> Icons.Rounded.Speaker
}

@Composable
private fun LanDeviceRow(
    title: String,
    subtitle: String,
    platform: String,
    isSelf: Boolean,
    active: Boolean,
    onClick: () -> Unit,
) {
    val shape = RoundedCornerShape(16.dp)
    val accent = if (active) RmGreen else RmOrange
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 56.dp)
            .clip(shape)
            .background(if (active) RmGreen.copy(alpha = 0.13f) else RmFillSubtle)
            .border(1.dp, if (active) RmGreen else RmBorder, shape)
            .rmFocusRing(shape, color = if (active) RmGreen else RmOrange)
            .selectable(selected = active, role = Role.RadioButton, onClick = onClick)
            .semantics {
                contentDescription = buildString {
                    append(title)
                    append(", ")
                    append(subtitle)
                    if (active) append(", выбрано")
                }
            }
            .padding(horizontal = 12.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            modifier = Modifier
                .size(38.dp)
                .clip(RoundedCornerShape(12.dp))
                .background(accent.copy(alpha = 0.14f)),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                imageVector = if (isSelf) Icons.Rounded.PhoneAndroid else lanPlatformIcon(platform),
                contentDescription = null,
                tint = accent,
                modifier = Modifier.size(20.dp),
            )
        }
        Spacer(Modifier.width(12.dp))
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = title,
                color = RmText,
                fontWeight = FontWeight.Bold,
                fontSize = 14.sp,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
            Spacer(Modifier.height(2.dp))
            Text(
                text = subtitle,
                color = if (active) RmGreen else RmTextSub,
                fontWeight = if (active) FontWeight.Bold else FontWeight.SemiBold,
                fontSize = 12.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        if (active) {
            Spacer(Modifier.width(8.dp))
            Icon(
                imageVector = Icons.Rounded.Speaker,
                contentDescription = "Активное устройство",
                tint = RmGreen,
                modifier = Modifier.size(22.dp),
            )
        }
    }
}

private fun lanPlatformIcon(platform: String): ImageVector = when (platform) {
    "android" -> Icons.Rounded.PhoneAndroid
    "windows", "linux" -> Icons.Rounded.Computer
    "ios" -> Icons.Rounded.Smartphone
    "macos" -> Icons.Rounded.Laptop
    else -> Icons.Rounded.Devices
}

@Composable
fun AboutScreen(container: AppContainer, navController: NavController) {
    val settings by container.site.settings.collectAsStateWithLifecycle()
    val updateState by container.update.state.collectAsStateWithLifecycle()
    val lanActive by container.lanSync.active.collectAsStateWithLifecycle()
    val lanPeers by container.lanSync.peers.collectAsStateWithLifecycle()
    val lanDevices by container.lanSync.devices.collectAsStateWithLifecycle()
    val lanActiveDeviceId by container.lanSync.activeDeviceId.collectAsStateWithLifecycle()
    val lanActiveInfo = LanOwnershipPolicy.activeDeviceInfo(
        activeDeviceId = lanActiveDeviceId,
        selfDeviceId = container.lanSync.deviceId,
        devices = lanDevices,
    )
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
                UpdateSection(
                    state = updateState,
                    onCheck = { container.update.check() },
                    onDownloadAndInstall = { container.update.downloadAndInstall() },
                    onCancel = { container.update.cancel() },
                )
                Spacer(Modifier.height(12.dp))
                LanSyncCard(
                    active = lanActive,
                    selfName = container.lanSync.deviceName,
                    peers = lanPeers.values
                        .filterNot { it.isSelf }
                        .sortedBy { it.deviceName.lowercase() },
                    activeInfo = lanActiveInfo,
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
    activeInfo: LanActiveDeviceInfo,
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
            Spacer(Modifier.height(8.dp))
            DeviceStatusLine(activeInfo)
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
                    val isActivePeer = activeInfo.state == LanActiveDeviceState.REMOTE &&
                        activeInfo.device?.deviceId == peer.deviceId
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
                                .background(if (isActivePeer) RmGreen else RmTextMuted),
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
                        if (isActivePeer) {
                            Spacer(Modifier.width(6.dp))
                            Icon(
                                imageVector = Icons.Rounded.Speaker,
                                contentDescription = "Активное устройство",
                                tint = RmGreen,
                                modifier = Modifier.size(16.dp),
                            )
                        }
                        Spacer(Modifier.width(8.dp))
                        Text(
                            text = lanPlatformLabel(peer.platform),
                            color = if (isActivePeer) RmGreen else RmOrange,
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
