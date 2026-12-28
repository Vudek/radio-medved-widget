package ru.radiomedved.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowForward
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.FavoriteBorder
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.Headphones
import androidx.compose.material.icons.rounded.History
import androidx.compose.material.icons.rounded.Info
import androidx.compose.material.icons.rounded.NewReleases
import androidx.compose.material.icons.rounded.Person
import androidx.compose.material.icons.rounded.Podcasts
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.automirrored.rounded.TrendingUp
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material.icons.automirrored.rounded.VolumeOff
import androidx.compose.material.icons.automirrored.rounded.VolumeUp
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import ru.radiomedved.app.AppContainer
import ru.radiomedved.app.data.Channel
import ru.radiomedved.app.data.ChartItem
import ru.radiomedved.app.data.HistoryItem
import ru.radiomedved.app.data.NewSlotItem
import ru.radiomedved.app.data.NowPlaying
import ru.radiomedved.app.data.Podcast
import ru.radiomedved.app.data.TrackItem
import ru.radiomedved.app.playback.PlaybackKind
import ru.radiomedved.app.ui.theme.Figtree
import ru.radiomedved.app.ui.theme.FigtreeItalic
import ru.radiomedved.app.ui.theme.RmBgElev
import ru.radiomedved.app.ui.theme.RmBorder
import ru.radiomedved.app.ui.theme.RmFillStrong
import ru.radiomedved.app.ui.theme.RmFillSubtle
import ru.radiomedved.app.ui.theme.RmLive
import ru.radiomedved.app.ui.theme.RmOnOrange
import ru.radiomedved.app.ui.theme.RmOrange
import ru.radiomedved.app.ui.theme.RmText
import ru.radiomedved.app.ui.theme.RmTextLive
import ru.radiomedved.app.ui.theme.RmTextSub

@Composable
fun HomeScreen(
    container: AppContainer,
    navController: NavController,
    onRequestAuth: () -> Unit,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val channels by container.site.channels.collectAsStateWithLifecycle()
    val settings by container.site.settings.collectAsStateWithLifecycle()
    val playback by container.playback.state.collectAsStateWithLifecycle()
    val user by container.auth.user.collectAsStateWithLifecycle()
    val favorites by container.auth.favorites.collectAsStateWithLifecycle()
    val window = LocalRmWindowInfo.current
    val wide = window.isWide
    val hPad = if (wide) 24.dp else 16.dp
    val coverSize = if (window.mode == RmDeviceMode.PHONE) 104.dp else 136.dp
    val trackCardWidth = if (window.mode == RmDeviceMode.PHONE) 140.dp else 176.dp
    val podcastCardWidth = if (window.mode == RmDeviceMode.PHONE) 190.dp else 236.dp

    var selectedChannelId by rememberSaveable { mutableStateOf("medved") }
    var selectedQuality by rememberSaveable { mutableStateOf("320") }
    LaunchedEffect(playback.kind, playback.channelId) {
        if (playback.kind == PlaybackKind.LIVE && playback.channelId != null) {
            selectedChannelId = playback.channelId!!
        }
    }
    val channel = channels.firstOrNull { it.id == selectedChannelId } ?: channels.firstOrNull() ?: Channel.fallback.first()
    val quality = if (channel.id == "zoomer") "320" else selectedQuality

    var nowPlaying by remember { mutableStateOf<NowPlaying?>(null) }
    var nowError by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(channel.id) {
        nowPlaying = null
        nowError = null
        while (isActive) {
            runCatching { container.api.nowPlaying(channel.id) }
                .onSuccess { nowPlaying = it; nowError = null }
                .onFailure { if (nowPlaying == null) nowError = it.message }
            delay(7_000)
        }
    }

    var newSlots by remember { mutableStateOf<List<NewSlotItem>>(emptyList()) }
    var chart by remember { mutableStateOf<List<ChartItem>>(emptyList()) }
    var history by remember { mutableStateOf<List<HistoryItem>>(emptyList()) }
    var podcasts by remember { mutableStateOf<List<Podcast>>(emptyList()) }
    LaunchedEffect(channel.id) {
        runCatching { container.api.newSlots(channel.id) }.onSuccess { newSlots = it }
        runCatching { container.api.chart(channel.id) }.onSuccess { chart = it.items }
        runCatching { container.api.history(channel.id, limit = 5) }.onSuccess { history = it }
    }
    LaunchedEffect(Unit) {
        runCatching { container.api.podcasts() }.onSuccess { podcasts = it.filterNot { p -> p.isHidden } }
    }

    val liveMatchesSelection = playback.kind == PlaybackKind.LIVE &&
        playback.channelId == channel.id &&
        playback.mediaId != null
    val liveActive = liveMatchesSelection && playback.playbackState != androidx.media3.common.Player.STATE_IDLE &&
        playback.playbackState != androidx.media3.common.Player.STATE_ENDED

    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(bottom = 28.dp),
    ) {
        item {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .then(if (window.mode == RmDeviceMode.PHONE) Modifier.statusBarsPadding() else Modifier)
                    .padding(horizontal = hPad, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(
                    modifier = Modifier
                        .size(42.dp)
                        .clip(RoundedCornerShape(13.dp))
                        .background(RmOrange),
                    contentAlignment = Alignment.Center,
                ) {
                    ChannelCover(logoUrl = null, channelId = "medved", size = 42.dp)
                }
                Spacer(Modifier.width(10.dp))
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = "RADIO MEDVED",
                        color = RmText,
                        fontFamily = FigtreeItalic,
                        fontWeight = FontWeight.Black,
                        fontSize = 20.sp,
                        letterSpacing = (-0.5).sp,
                    )
                    Text(
                        text = "Прямой эфир · ${channel.name}",
                        color = RmTextSub,
                        fontSize = 12.sp,
                    )
                }
                RmIconButton(onClick = { navController.navigate("search") }) {
                    Icon(Icons.Rounded.Search, contentDescription = "Поиск", tint = RmTextSub)
                }
                RmIconButton(onClick = { navController.navigate("equalizer") }) {
                    Icon(Icons.Rounded.GraphicEq, contentDescription = "Эквалайзер", tint = RmOrange)
                }
                RmIconButton(onClick = { navController.navigate("profile") }) {
                    Icon(
                        imageVector = if (user == null) Icons.Rounded.Person else Icons.Rounded.Person,
                        contentDescription = "Профиль",
                        tint = if (user != null) RmOrange else RmTextSub,
                    )
                }
            }
        }

        if (settings.showGuestBanner && settings.guestBannerText.isNotBlank()) {
            item {
                Box(
                    modifier = Modifier
                        .padding(horizontal = hPad, vertical = 4.dp)
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(14.dp))
                        .background(RmTextLive.copy(alpha = 0.10f))
                        .border(1.dp, RmTextLive.copy(alpha = 0.25f), RoundedCornerShape(14.dp))
                        .padding(horizontal = 14.dp, vertical = 10.dp)
                        .semantics { liveRegion = LiveRegionMode.Polite },
                ) {
                    Text(settings.guestBannerText, color = RmTextLive, fontWeight = FontWeight.Bold, fontSize = 12.sp, lineHeight = 17.sp)
                }
            }
        }

        item {
            Spacer(Modifier.height(6.dp))
            RmCard(
                modifier = Modifier
                    .padding(horizontal = hPad)
                    .fillMaxWidth(),
                contentPadding = 16.dp,
            ) {
                Column {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        channels.forEach { item ->
                            val selected = item.id == channel.id
                            Row(
                                modifier = Modifier
                                    .weight(1f)
                                    .clip(RoundedCornerShape(14.dp))
                                    .background(if (selected) RmOrange else RmFillSubtle)
                                    .border(1.dp, if (selected) RmOrange else RmBorder, RoundedCornerShape(14.dp))
                                    .rmFocusRing(RoundedCornerShape(14.dp), color = if (selected) RmText else RmOrange)
                                    .selectable(
                                        selected = selected,
                                        role = Role.RadioButton,
                                        onClick = {
                                            if (item.id != channel.id) {
                                                selectedChannelId = item.id
                                                if (playback.kind == PlaybackKind.LIVE && playback.mediaId != null) {
                                                    container.playback.playLive(item, if (item.id == "zoomer") "320" else selectedQuality)
                                                }
                                            }
                                        },
                                    )
                                    .padding(horizontal = 10.dp, vertical = 9.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                ChannelCover(logoUrl = item.logoUrl, channelId = item.id, size = 30.dp)
                                Spacer(Modifier.width(8.dp))
                                Text(
                                    text = item.name,
                                    color = if (selected) RmOnOrange else RmText,
                                    fontWeight = FontWeight.Bold,
                                    fontSize = 13.sp,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            }
                        }
                    }

                    Spacer(Modifier.height(16.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        val coverUrl = nowPlaying?.coverUrl
                        val trackId = nowPlaying?.trackId
                        Box(
                            modifier = Modifier
                                .size(coverSize)
                                .clip(RoundedCornerShape(18.dp))
                                .rmFocusRing(RoundedCornerShape(18.dp))
                                .clickable(enabled = trackId != null, role = Role.Button) {
                                    if (trackId != null) navController.navigate("track/$trackId")
                                },
                        ) {
                            CoverArt(url = coverUrl, modifier = Modifier.fillMaxSize(), shape = RoundedCornerShape(18.dp))
                            Box(
                                modifier = Modifier
                                    .align(Alignment.TopStart)
                                    .padding(8.dp)
                                    .clip(CircleShape)
                                    .background(RmLive)
                                    .padding(horizontal = 7.dp, vertical = 3.dp),
                            ) {
                                Text("В ЭФИРЕ", color = Color.White, fontWeight = FontWeight.Black, fontSize = 11.sp, letterSpacing = 0.5.sp)
                            }
                        }
                        Spacer(Modifier.width(14.dp))
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = nowPlaying?.title ?: if (nowError != null) "Нет данных эфира" else "Подключаемся...",
                                color = RmText,
                                fontFamily = Figtree,
                                fontWeight = FontWeight.ExtraBold,
                                fontSize = 19.sp,
                                lineHeight = 23.sp,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                            )
                            Spacer(Modifier.height(4.dp))
                            Text(
                                text = nowPlaying?.artist ?: channel.name,
                                color = RmTextSub,
                                fontWeight = FontWeight.SemiBold,
                                fontSize = 13.sp,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                            )
                            Spacer(Modifier.height(10.dp))
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                CirclePlayButton(
                                    isPlaying = liveActive && playback.isPlaying,
                                    isBuffering = liveMatchesSelection && playback.isBuffering,
                                    label = if (liveActive && playback.isPlaying) "Пауза" else "Слушать эфир",
                                    onClick = {
                                        if (liveMatchesSelection) {
                                            container.playback.togglePlayPause()
                                        } else {
                                            container.playback.playLive(channel, quality)
                                        }
                                    },
                                )
                                Spacer(Modifier.width(10.dp))
                                if (liveMatchesSelection) {
                                    Text(
                                        text = when {
                                            playback.isBuffering -> "Буферизация..."
                                            playback.isPlaying -> "Играет"
                                            else -> "Пауза"
                                        },
                                        color = if (playback.isPlaying) RmOrange else RmTextSub,
                                        fontSize = 12.sp,
                                        fontWeight = FontWeight.Bold,
                                    )
                                } else {
                                    Text(
                                        text = "Слушать эфир",
                                        color = RmTextSub,
                                        fontSize = 12.sp,
                                        fontWeight = FontWeight.Bold,
                                    )
                                }
                            }
                        }
                    }

                    Spacer(Modifier.height(14.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text("Качество", color = RmTextSub, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                        Spacer(Modifier.width(10.dp))
                        val qualities = if (channel.id == "zoomer") listOf("320") else listOf("320", "128")
                        qualities.forEach { q ->
                            ChipButton(
                                text = if (q == "320") "AAC 320" else "AAC 128",
                                selected = quality == q,
                                onClick = {
                                    if (q != quality) {
                                        if (channel.id == "medved") selectedQuality = q
                                        if (playback.kind == PlaybackKind.LIVE && playback.mediaId != null && playback.channelId == channel.id) {
                                            container.playback.playLive(channel, if (channel.id == "zoomer") "320" else q)
                                        }
                                    }
                                },
                                modifier = Modifier.padding(end = 4.dp),
                            )
                        }
                        Spacer(Modifier.weight(1f))
                        val coverTrackId = nowPlaying?.trackId
                        if (coverTrackId != null) {
                            val fav = coverTrackId in favorites
                            RmIconButton(
                                onClick = {
                                    if (user == null) onRequestAuth()
                                    else scope.launch {
                                        runCatching { container.auth.toggleFavorite(coverTrackId) }
                                    }
                                },
                            ) {
                                Icon(
                                    imageVector = if (fav) Icons.Rounded.Favorite else Icons.Rounded.FavoriteBorder,
                                    contentDescription = if (fav) "Убрать из избранного" else "В избранное",
                                    tint = if (fav) RmTextLive else RmTextSub,
                                    modifier = Modifier.size(20.dp),
                                )
                            }
                            RmIconButton(
                                onClick = {
                                    container.playback.playTrack(
                                        TrackItem(
                                            id = coverTrackId,
                                            title = nowPlaying?.title.orEmpty(),
                                            artist = nowPlaying?.artist.orEmpty(),
                                            coverUrl = nowPlaying?.coverUrl,
                                        ),
                                    )
                                },
                            ) {
                                Icon(Icons.Rounded.Headphones, contentDescription = "Превью трека", tint = RmTextSub, modifier = Modifier.size(20.dp))
                            }
                        }
                    }

                    Spacer(Modifier.height(10.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        val vol = playback.volume
                        val muted = playback.muted || vol <= 0.01f
                        RmIconButton(
                            onClick = { container.playback.toggleMute() },
                        ) {
                            Icon(
                                imageVector = if (muted) Icons.AutoMirrored.Rounded.VolumeOff else Icons.AutoMirrored.Rounded.VolumeUp,
                                contentDescription = if (muted) "Включить звук" else "Выключить звук",
                                tint = RmTextSub,
                                modifier = Modifier.size(20.dp),
                            )
                        }
                        Slider(
                            value = vol,
                            onValueChange = { container.playback.setVolume(it) },
                            modifier = Modifier
                                .weight(1f)
                                .rmFocusRing(RoundedCornerShape(12.dp))
                                .rmSliderKeys(
                                    value = vol,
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
                            text = "${(vol * 100).toInt()}%",
                            color = RmTextSub,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.SemiBold,
                            modifier = Modifier.width(42.dp),
                        )
                        RmIconButton(onClick = { navController.navigate("player") }) {
                            Icon(Icons.Rounded.Tune, contentDescription = "Плеер", tint = RmOrange, modifier = Modifier.size(20.dp))
                        }
                    }
                }
            }
        }

        if (settings.showDonation) {
            item {
                Spacer(Modifier.height(12.dp))
                RmCard(
                    modifier = Modifier
                        .padding(horizontal = hPad)
                        .fillMaxWidth(),
                    onClick = { openUrl(context, settings.donationUrl) },
                    contentPadding = 14.dp,
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Box(
                            modifier = Modifier
                                .size(38.dp)
                                .clip(RoundedCornerShape(12.dp))
                                .background(RmOrange.copy(alpha = 0.15f)),
                            contentAlignment = Alignment.Center,
                        ) {
                            Icon(Icons.Rounded.Favorite, contentDescription = null, tint = RmOrange, modifier = Modifier.size(20.dp))
                        }
                        Spacer(Modifier.width(12.dp))
                        Column(modifier = Modifier.weight(1f)) {
                            Text("Поддержать радио", color = RmText, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                            Text("dalink.to/radiomedved", color = RmTextSub, fontSize = 11.sp)
                        }
                        Icon(Icons.AutoMirrored.Rounded.ArrowForward, contentDescription = null, tint = RmTextSub, modifier = Modifier.size(18.dp))
                    }
                }
            }
        }

        item {
            Spacer(Modifier.height(18.dp))
            Column(modifier = Modifier.padding(horizontal = hPad)) {
                SectionTitle("Разделы")
                Spacer(Modifier.height(10.dp))
                val tiles = buildList {
                    if (settings.showHistory) {
                        add(QuickTileData("История", Icons.Rounded.History) { navController.navigate("history") })
                    }
                    if (settings.showChart) {
                        add(QuickTileData("Чарт", Icons.AutoMirrored.Rounded.TrendingUp) { navController.navigate("chart") })
                    }
                    if (settings.showNew) {
                        add(QuickTileData("Новинки", Icons.Rounded.NewReleases) { navController.navigate("new") })
                    }
                    add(QuickTileData("Подкасты", Icons.Rounded.Podcasts) { navController.navigate("podcasts") })
                    add(QuickTileData("Избранное", Icons.Rounded.Favorite) { navController.navigate("favorites") })
                    if (settings.showTest) {
                        add(QuickTileData("Тест треков", Icons.Rounded.GraphicEq) { navController.navigate("test") })
                    }
                    add(QuickTileData("Эквалайзер", Icons.Rounded.Tune) { navController.navigate("equalizer") })
                    add(QuickTileData("О проекте", Icons.Rounded.Info) { navController.navigate("about") })
                }
                val tileColumns = when {
                    window.mode == RmDeviceMode.PHONE -> 2
                    window.widthDp >= 900 -> 4
                    else -> 3
                }
                tiles.chunked(tileColumns).forEach { rowItems ->
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        rowItems.forEach { tile ->
                            QuickTile(tile, modifier = Modifier.weight(1f))
                        }
                        repeat(tileColumns - rowItems.size) {
                            Spacer(Modifier.weight(1f))
                        }
                    }
                    Spacer(Modifier.height(10.dp))
                }
            }
        }

        if (settings.showNew && newSlots.isNotEmpty()) {
            item {
                Spacer(Modifier.height(8.dp))
                SectionTitle(
                    title = "Новинки на волне",
                    actionText = "Все",
                    onAction = { navController.navigate("new") },
                    modifier = Modifier.padding(horizontal = hPad),
                )
                Spacer(Modifier.height(10.dp))
                LazyRow(
                    contentPadding = PaddingValues(horizontal = hPad),
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    items(newSlots, key = { it.slotId }) { slot ->
                        TrackCard(
                            track = slot.track,
                            onClick = { navController.navigate("track/${slot.track.id}") },
                            onPlay = { container.playback.playTrack(slot.track) },
                            width = trackCardWidth,
                        )
                    }
                }
            }
        }

        if (settings.showChart && chart.isNotEmpty()) {
            item {
                Spacer(Modifier.height(22.dp))
                SectionTitle(
                    title = "Чарт",
                    actionText = "Весь чарт",
                    onAction = { navController.navigate("chart") },
                    modifier = Modifier.padding(horizontal = hPad),
                )
                Spacer(Modifier.height(6.dp))
                Column(modifier = Modifier.padding(horizontal = 10.dp)) {
                    chart.take(5).forEach { item ->
                        MediaRow(
                            title = item.title,
                            subtitle = item.artist,
                            coverUrl = item.coverUrl,
                            onClick = { navController.navigate("track/${item.trackId}") },
                            leading = {
                                Text(
                                    text = "${item.position}",
                                    color = if (item.position <= 3) RmOrange else RmTextSub,
                                    fontWeight = FontWeight.ExtraBold,
                                    fontSize = 16.sp,
                                )
                            },
                        )
                    }
                }
            }
        }

        if (settings.showHistory && history.isNotEmpty()) {
            item {
                Spacer(Modifier.height(18.dp))
                SectionTitle(
                    title = "Недавно в эфире",
                    actionText = "Вся история",
                    onAction = { navController.navigate("history") },
                    modifier = Modifier.padding(horizontal = hPad),
                )
                Spacer(Modifier.height(6.dp))
                Column(modifier = Modifier.padding(horizontal = 10.dp)) {
                    history.forEach { item ->
                        MediaRow(
                            title = item.title,
                            subtitle = "${item.artist} · ${formatTime(item.playedAt)}",
                            coverUrl = item.coverUrl,
                            onClick = { navController.navigate("track/${item.id}") },
                        )
                    }
                }
            }
        }

        if (podcasts.isNotEmpty()) {
            item {
                Spacer(Modifier.height(18.dp))
                SectionTitle(
                    title = "Подкасты",
                    actionText = "Все",
                    onAction = { navController.navigate("podcasts") },
                    modifier = Modifier.padding(horizontal = hPad),
                )
                Spacer(Modifier.height(10.dp))
                LazyRow(
                    contentPadding = PaddingValues(horizontal = hPad),
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    items(podcasts, key = { it.id }) { podcast ->
                        PodcastCard(
                            podcast = podcast,
                            onClick = { navController.navigate("podcast/${podcast.id}") },
                            modifier = Modifier.width(podcastCardWidth),
                        )
                    }
                }
            }
        }

        item {
            Spacer(Modifier.height(22.dp))
            RmCard(
                modifier = Modifier
                    .padding(horizontal = hPad)
                    .fillMaxWidth(),
                onClick = { openUrl(context, "https://www.radiomedved.ru") },
                contentPadding = 16.dp,
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    ChannelCover(logoUrl = null, channelId = "medved", size = 44.dp)
                    Spacer(Modifier.width(12.dp))
                    Column(modifier = Modifier.weight(1f)) {
                        Text("radiomedved.ru", color = RmText, fontWeight = FontWeight.Bold, fontSize = 14.sp)
                        Text("Официальный сайт радио", color = RmTextSub, fontSize = 12.sp)
                    }
                    Icon(Icons.AutoMirrored.Rounded.ArrowForward, contentDescription = null, tint = RmOrange, modifier = Modifier.size(18.dp))
                }
            }
        }
    }
}

private data class QuickTileData(
    val label: String,
    val icon: ImageVector,
    val onClick: () -> Unit,
)

@Composable
private fun QuickTile(data: QuickTileData, modifier: Modifier = Modifier) {
    val isTv = LocalRmWindowInfo.current.isTv
    Row(
        modifier = modifier
            .heightIn(min = if (isTv) 54.dp else 0.dp)
            .clip(RoundedCornerShape(16.dp))
            .background(RmBgElev)
            .border(1.dp, RmBorder, RoundedCornerShape(16.dp))
            .rmFocusRing(RoundedCornerShape(16.dp))
            .clickable(role = Role.Button, onClick = data.onClick)
            .padding(horizontal = if (isTv) 14.dp else 12.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            modifier = Modifier
                .size(32.dp)
                .clip(RoundedCornerShape(10.dp))
                .background(RmOrange.copy(alpha = 0.13f)),
            contentAlignment = Alignment.Center,
        ) {
            Icon(data.icon, contentDescription = null, tint = RmOrange, modifier = Modifier.size(17.dp))
        }
        Spacer(Modifier.width(10.dp))
        Text(data.label, color = RmText, fontWeight = FontWeight.SemiBold, fontSize = 13.sp, maxLines = 1)
    }
}

@Composable
fun TrackCard(
    track: TrackItem,
    onClick: () -> Unit,
    onPlay: () -> Unit,
    modifier: Modifier = Modifier,
    width: Dp = 140.dp,
) {
    Column(
        modifier = modifier
            .width(width)
            .clip(RoundedCornerShape(16.dp))
            .rmFocusRing(RoundedCornerShape(16.dp))
            .clickable(role = Role.Button, onClick = onClick),
    ) {
        Box(modifier = Modifier.width(width).aspectRatio(1f)) {
            CoverArt(url = track.coverUrl, modifier = Modifier.fillMaxSize(), shape = RoundedCornerShape(16.dp))
            CirclePlayButton(
                isPlaying = false,
                isBuffering = false,
                label = "Слушать ${track.title}",
                onClick = onPlay,
                visualSize = 36.dp,
                iconSize = 20.dp,
                modifier = Modifier
                    .align(Alignment.BottomEnd)
                    .padding(2.dp),
            )
        }
        Spacer(Modifier.height(8.dp))
        Text(
            text = track.title,
            color = RmText,
            fontWeight = FontWeight.SemiBold,
            fontSize = if (LocalRmWindowInfo.current.isTv) 15.sp else 13.sp,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
        Text(
            text = track.artist,
            color = RmTextSub,
            fontSize = 11.sp,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
fun PodcastCard(
    podcast: Podcast,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    RmCard(
        modifier = modifier,
        onClick = onClick,
        contentPadding = 10.dp,
        shape = RoundedCornerShape(18.dp),
    ) {
        Column {
            CoverArt(
                url = podcast.imageUrl,
                modifier = Modifier
                    .fillMaxWidth()
                    .aspectRatio(1f),
                shape = RoundedCornerShape(12.dp),
            )
            Spacer(Modifier.height(9.dp))
            Text(
                text = podcast.title,
                color = RmText,
                fontWeight = FontWeight.ExtraBold,
                fontSize = 14.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Spacer(Modifier.height(3.dp))
            Text(
                text = if (podcast.isComingSoon) {
                    "Скоро"
                } else {
                    pluralRu(podcast.episodes.size, "выпуск", "выпуска", "выпусков")
                },
                color = if (podcast.isComingSoon) RmOrange else RmTextSub,
                fontSize = 11.sp,
                fontWeight = FontWeight.SemiBold,
            )
        }
    }
}
