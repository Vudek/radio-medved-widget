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
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ArrowDownward
import androidx.compose.material.icons.rounded.ArrowUpward
import androidx.compose.material.icons.rounded.FavoriteBorder
import androidx.compose.material.icons.rounded.NewReleases
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Podcasts
import androidx.compose.material.icons.rounded.Remove
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import kotlinx.coroutines.launch
import ru.radiomedved.app.AppContainer
import ru.radiomedved.app.data.ChartData
import ru.radiomedved.app.data.NewSlotItem
import ru.radiomedved.app.data.Podcast
import ru.radiomedved.app.playback.PlaybackKind
import ru.radiomedved.app.ui.theme.RmBgElev
import ru.radiomedved.app.ui.theme.RmBorder
import ru.radiomedved.app.ui.theme.RmFillSubtle
import ru.radiomedved.app.ui.theme.RmGreen
import ru.radiomedved.app.ui.theme.RmOnOrange
import ru.radiomedved.app.ui.theme.RmOrange
import ru.radiomedved.app.ui.theme.RmText
import ru.radiomedved.app.ui.theme.RmTextLive
import ru.radiomedved.app.ui.theme.RmTextMuted
import ru.radiomedved.app.ui.theme.RmTextSub

@Composable
fun ChartScreen(container: AppContainer, navController: NavController) {
    val channels by container.site.channels.collectAsStateWithLifecycle()
    val settings by container.site.settings.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()
    var channelId by rememberSaveable { mutableStateOf("medved") }
    var chart by remember { mutableStateOf(ChartData(null, emptyList())) }
    var loading by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }
    var reloadKey by remember { mutableIntStateOf(0) }

    LaunchedEffect(channelId, reloadKey) {
        loading = true
        error = null
        runCatching { container.api.chart(channelId) }
            .onSuccess { chart = it; loading = false }
            .onFailure { error = it.message; loading = false }
    }

    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(bottom = 28.dp),
    ) {
        item {
            ScreenHeader(
                title = "Чарт",
                subtitle = "Dance-чарт радио",
                onBack = { navController.popBackStack() },
            )
        }
        item {
            LazyRow(
                contentPadding = PaddingValues(horizontal = 16.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                items(channels, key = { it.id }) { channel ->
                    ChipButton(
                        text = channel.name,
                        selected = channelId == channel.id,
                        onClick = { channelId = channel.id },
                    )
                }
            }
        }
        item {
            Spacer(Modifier.height(12.dp))
            if (error != null) {
                Box(modifier = Modifier.padding(horizontal = 16.dp)) {
                    ErrorBanner(error, onRetry = { reloadKey += 1 })
                }
            }
            if (loading) LoadingState("Загружаем чарт…")
            if (!loading && chart.items.isEmpty() && error == null) {
                EmptyState(title = "Чарт пока пуст", subtitle = "Он обновится после следующего голосования на сайте.", icon = Icons.Rounded.NewReleases)
            }
        }
        items(chart.items, key = { it.position }) { item ->
            Row(
                modifier = Modifier
                    .padding(horizontal = 12.dp)
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(14.dp))
                    .rmFocusRing(RoundedCornerShape(14.dp))
                    .clickable(role = Role.Button) { navController.navigate("track/${item.trackId}") }
                    .padding(horizontal = 6.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(
                    modifier = Modifier.width(42.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Text(
                        text = "${item.position}",
                        color = if (item.position <= 3) RmOrange else RmText,
                        fontWeight = FontWeight.ExtraBold,
                        fontSize = 21.sp,
                    )
                    val arrowIcon = when (item.arrow) {
                        "up" -> Icons.Rounded.ArrowUpward
                        "down" -> Icons.Rounded.ArrowDownward
                        else -> Icons.Rounded.Remove
                    }
                    val arrowTint = when (item.arrow) {
                        "up" -> RmGreen
                        "down" -> RmTextLive
                        else -> RmTextSub
                    }
                    Icon(arrowIcon, contentDescription = null, tint = arrowTint, modifier = Modifier.size(12.dp))
                }
                CoverArt(url = item.coverUrl, modifier = Modifier.size(52.dp))
                Spacer(Modifier.width(12.dp))
                Column(modifier = Modifier.weight(1f)) {
                    Text(item.title, color = RmText, fontWeight = FontWeight.SemiBold, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Spacer(Modifier.height(2.dp))
                    Text(item.artist, color = RmTextSub, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Spacer(Modifier.height(3.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Rounded.FavoriteBorder, contentDescription = null, tint = RmTextSub, modifier = Modifier.size(13.dp))
                        Spacer(Modifier.width(4.dp))
                        Text("${item.likeCount}", color = RmTextSub, fontSize = 11.sp)
                        if (item.prevPosition != null && item.prevPosition != item.position) {
                            Spacer(Modifier.width(8.dp))
                            Text("было #${item.prevPosition}", color = RmTextMuted, fontSize = 11.sp)
                        }
                    }
                }
                RmIconButton(
                    onClick = {
                        val url = item.previewUrl
                        if (url != null) {
                            scope.launch { container.playback.playPreview(url, item.title, item.artist, item.coverUrl) }
                        } else {
                            scope.launch {
                                val track = runCatching { container.api.trackById(item.trackId) }.getOrNull()
                                val fallback = track?.customClipUrl ?: track?.previewUrl
                                if (fallback != null) {
                                    container.playback.playPreview(fallback, item.title, item.artist, item.coverUrl)
                                }
                            }
                        }
                    },
                ) {
                    Icon(Icons.Rounded.PlayArrow, contentDescription = "Прослушать превью: ${item.title}", tint = RmOrange, modifier = Modifier.size(25.dp))
                }
            }
        }
        item {
            if (!chart.updatedAt.isNullOrBlank()) {
                Text(
                    text = "Чарт обновлён: ${formatDateTime(chart.updatedAt)}",
                    color = RmTextMuted,
                    fontSize = 11.sp,
                    modifier = Modifier.padding(horizontal = 20.dp, vertical = 14.dp),
                )
            }
        }
    }
}

@Composable
fun NewScreen(container: AppContainer, navController: NavController) {
    val channels by container.site.channels.collectAsStateWithLifecycle()
    var channelId by rememberSaveable { mutableStateOf("medved") }
    var slots by remember { mutableStateOf<List<NewSlotItem>>(emptyList()) }
    var loading by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }
    var reloadKey by remember { mutableIntStateOf(0) }

    LaunchedEffect(channelId, reloadKey) {
        loading = true
        error = null
        runCatching { container.api.newSlots(channelId) }
            .onSuccess { slots = it; loading = false }
            .onFailure { error = it.message; loading = false }
    }

    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(bottom = 28.dp),
    ) {
        item {
            ScreenHeader(
                title = "Новинки",
                subtitle = "Свежее на волне",
                onBack = { navController.popBackStack() },
            )
        }
        item {
            LazyRow(
                contentPadding = PaddingValues(horizontal = 16.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                items(channels, key = { it.id }) { channel ->
                    ChipButton(
                        text = channel.name,
                        selected = channelId == channel.id,
                        onClick = { channelId = channel.id },
                    )
                }
            }
        }
        item {
            Spacer(Modifier.height(12.dp))
            if (error != null) {
                Box(modifier = Modifier.padding(horizontal = 16.dp)) {
                    ErrorBanner(error, onRetry = { reloadKey += 1 })
                }
            }
            if (loading) LoadingState("Загружаем новинки…")
            if (!loading && slots.isEmpty() && error == null) {
                EmptyState(title = "Новинок пока нет", subtitle = "Совсем скоро здесь появятся свежие треки.", icon = Icons.Rounded.NewReleases)
            }
        }
        items(slots, key = { it.slotId }) { slot ->
            val track = slot.track
            Row(
                modifier = Modifier
                    .padding(horizontal = 16.dp, vertical = 6.dp)
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(18.dp))
                    .background(RmBgElev)
                    .border(1.dp, RmBorder, RoundedCornerShape(18.dp))
                    .rmFocusRing(RoundedCornerShape(18.dp))
                    .clickable(role = Role.Button) { navController.navigate("track/${track.id}") }
                    .padding(10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(modifier = Modifier.size(64.dp)) {
                    CoverArt(url = track.coverUrl, modifier = Modifier.fillMaxSize())
                    Box(
                        modifier = Modifier
                            .align(Alignment.TopStart)
                            .padding(5.dp)
                            .clip(CircleShape)
                            .background(RmOrange)
                            .padding(horizontal = 5.dp, vertical = 2.dp),
                    ) {
                        Text("#${slot.sortOrder}", color = RmOnOrange, fontWeight = FontWeight.Black, fontSize = 11.sp)
                    }
                }
                Spacer(Modifier.width(12.dp))
                Column(modifier = Modifier.weight(1f)) {
                    Text(track.title, color = RmText, fontWeight = FontWeight.Bold, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Spacer(Modifier.height(3.dp))
                    Text(track.artist, color = RmTextSub, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Spacer(Modifier.height(5.dp))
                    Text("♥ ${track.likeCount} · ▶ ${formatCount(track.playCount)}", color = RmTextMuted, fontSize = 11.sp)
                }
                RmIconButton(onClick = { container.playback.playTrack(track) }) {
                    Icon(Icons.Rounded.PlayArrow, contentDescription = "Слушать ${track.title}", tint = RmOrange, modifier = Modifier.size(26.dp))
                }
            }
        }
    }
}

@Composable
fun PodcastsScreen(container: AppContainer, navController: NavController) {
    val context = androidx.compose.ui.platform.LocalContext.current
    var podcasts by remember { mutableStateOf<List<Podcast>>(emptyList()) }
    var loading by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }
    var reloadKey by remember { mutableIntStateOf(0) }

    LaunchedEffect(reloadKey) {
        loading = true
        error = null
        runCatching { container.api.podcasts() }
            .onSuccess { podcasts = it.filterNot { p -> p.isHidden }; loading = false }
            .onFailure { error = it.message; loading = false }
    }

    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(bottom = 28.dp),
    ) {
        item {
            ScreenHeader(
                title = "Подкасты",
                subtitle = "Все выпуски и авторские шоу",
            )
        }
        item {
            Column(modifier = Modifier.padding(horizontal = 16.dp)) {
                if (error != null) ErrorBanner(error, onRetry = { reloadKey += 1 })
                if (loading) LoadingState("Загружаем подкасты…")
                if (!loading && podcasts.isEmpty() && error == null) {
                    EmptyState(title = "Подкастов пока нет", icon = Icons.Rounded.Podcasts)
                }
            }
        }
        items(podcasts, key = { it.id }) { podcast ->
            Row(
                modifier = Modifier
                    .padding(horizontal = 16.dp, vertical = 7.dp)
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(20.dp))
                    .background(RmBgElev)
                    .border(1.dp, RmBorder, RoundedCornerShape(20.dp))
                    .rmFocusRing(RoundedCornerShape(20.dp))
                    .clickable(role = Role.Button) { navController.navigate("podcast/${podcast.id}") }
                    .padding(12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                CoverArt(url = podcast.imageUrl, modifier = Modifier.size(90.dp), shape = RoundedCornerShape(16.dp))
                Spacer(Modifier.width(14.dp))
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = podcast.title,
                        color = RmText,
                        fontWeight = FontWeight.ExtraBold,
                        fontSize = 18.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Spacer(Modifier.height(4.dp))
                    Text(
                        text = podcast.description.lineSequence().firstOrNull().orEmpty(),
                        color = RmTextSub,
                        fontSize = 12.sp,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Spacer(Modifier.height(8.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(
                            text = if (podcast.isComingSoon) {
                                "СКОРО"
                            } else {
                                pluralRu(podcast.episodes.size, "выпуск", "выпуска", "выпусков")
                            },
                            color = if (podcast.isComingSoon) RmOrange else RmTextSub,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.Bold,
                            modifier = Modifier
                                .clip(CircleShape)
                                .background(RmFillSubtle)
                                .padding(horizontal = 8.dp, vertical = 4.dp),
                        )
                        if (podcast.episodes.isNotEmpty()) {
                            Text(
                                text = podcast.episodes.first().date,
                                color = RmTextSub,
                                fontSize = 11.sp,
                                modifier = Modifier.padding(vertical = 4.dp),
                            )
                        }
                    }
                }
            }
        }
        item {
            Spacer(Modifier.height(8.dp))
            RmCard(
                modifier = Modifier.padding(horizontal = 16.dp).fillMaxWidth(),
                onClick = { openUrl(context, container.site.settings.value.infoTg) },
                contentPadding = 14.dp,
            ) {
                Text("Слушайте новые выпуски и следите за анонсами в Telegram", color = RmTextSub, fontSize = 12.sp)
            }
        }
    }
}

@Composable
fun PodcastDetailScreen(container: AppContainer, navController: NavController, podcastId: String) {
    val playback by container.playback.state.collectAsStateWithLifecycle()
    var podcast by remember { mutableStateOf<Podcast?>(null) }
    var loading by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }
    var expandedEpisodeId by remember { mutableStateOf<Int?>(null) }
    var reloadKey by remember { mutableIntStateOf(0) }

    LaunchedEffect(podcastId, reloadKey) {
        loading = true
        error = null
        runCatching { container.api.podcasts().firstOrNull { it.id == podcastId } }
            .onSuccess { podcast = it; loading = false; if (it == null) error = "Подкаст не найден" }
            .onFailure { error = it.message; loading = false }
    }

    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(bottom = 28.dp),
    ) {
        item {
            ScreenHeader(
                title = podcast?.title ?: "Подкаст",
                subtitle = "Подкаст",
                onBack = { navController.popBackStack() },
            )
        }
        val current = podcast
        if (current != null) {
            item {
                Column(modifier = Modifier.padding(horizontal = 16.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        CoverArt(
                            url = current.imageUrl,
                            modifier = Modifier.size(140.dp),
                            shape = RoundedCornerShape(22.dp),
                        )
                        Spacer(Modifier.width(16.dp))
                        Column(modifier = Modifier.weight(1f)) {
                            Text(current.title, color = RmText, fontWeight = FontWeight.ExtraBold, fontSize = 24.sp, lineHeight = 28.sp)
                            Spacer(Modifier.height(6.dp))
                            Text(current.description, color = RmTextSub, fontSize = 12.sp, lineHeight = 17.sp)
                        }
                    }
                    Spacer(Modifier.height(18.dp))
                    SectionTitle("Выпуски (${current.episodes.size})")
                    Spacer(Modifier.height(8.dp))
                }
            }
            if (current.episodes.isEmpty()) {
                item {
                    EmptyState(
                        title = if (current.isComingSoon) "Скоро" else "Выпусков пока нет",
                        subtitle = "Выпуски этого подкаста готовятся к публикации.",
                        icon = Icons.Rounded.Podcasts,
                    )
                }
            }
            items(current.episodes, key = { it.id }) { episode ->
                val isCurrentEpisode = playback.kind == PlaybackKind.EPISODE &&
                    playback.podcastId == current.id &&
                    playback.episodeId == episode.id
                val expanded = expandedEpisodeId == episode.id
                Column(
                    modifier = Modifier
                        .padding(horizontal = 16.dp, vertical = 6.dp)
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(18.dp))
                        .background(if (isCurrentEpisode) RmOrange.copy(alpha = 0.12f) else RmBgElev)
                        .border(1.dp, if (isCurrentEpisode) RmOrange.copy(alpha = 0.5f) else RmBorder, RoundedCornerShape(18.dp))
                        .padding(12.dp),
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        CirclePlayButton(
                            isPlaying = isCurrentEpisode && playback.isPlaying,
                            isBuffering = isCurrentEpisode && playback.isBuffering,
                            label = if (isCurrentEpisode && playback.isPlaying) {
                                "Пауза"
                            } else {
                                "Слушать выпуск #${episode.num}"
                            },
                            onClick = {
                                if (isCurrentEpisode) {
                                    container.playback.togglePlayPause()
                                } else {
                                    container.playback.playEpisode(current, episode)
                                }
                            },
                            visualSize = 44.dp,
                            iconSize = 24.dp,
                        )
                        Spacer(Modifier.width(12.dp))
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = "Выпуск #${episode.num}",
                                color = RmText,
                                fontWeight = FontWeight.Bold,
                                fontSize = 14.sp,
                            )
                            Text(
                                text = "${episode.date} · ${episode.duration}",
                                color = RmTextSub,
                                fontSize = 12.sp,
                            )
                        }
                        if (episode.description.isNotBlank()) {
                            TextButton(
                                onClick = { expandedEpisodeId = if (expanded) null else episode.id },
                                contentPadding = PaddingValues(horizontal = 8.dp),
                            ) {
                                Text(
                                    text = if (expanded) "Свернуть" else "Треклист",
                                    color = RmOrange,
                                    fontWeight = FontWeight.Bold,
                                    fontSize = 12.sp,
                                )
                            }
                        }
                    }
                    if (expanded && episode.description.isNotBlank()) {
                        Spacer(Modifier.height(10.dp))
                        Text(episode.description, color = RmTextSub, fontSize = 12.sp, lineHeight = 18.sp)
                    }
                    if (isCurrentEpisode && playback.durationMs > 0L) {
                        Spacer(Modifier.height(8.dp))
                        RmProgressBar(
                            progress = playback.positionMs.toFloat() / playback.durationMs.toFloat(),
                            modifier = Modifier.fillMaxWidth(),
                        )
                    }
                }
            }
        } else {
            item {
                if (loading) LoadingState("Загружаем подкаст…")
                if (error != null) {
                    Box(modifier = Modifier.padding(16.dp)) {
                        ErrorBanner(error, onRetry = { reloadKey += 1 })
                    }
                }
            }
        }
    }
}
