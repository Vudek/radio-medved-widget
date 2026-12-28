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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ChevronLeft
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.History
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.minimumInteractiveComponentSize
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
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import kotlinx.coroutines.launch
import ru.radiomedved.app.AppContainer
import ru.radiomedved.app.data.HistoryItem
import ru.radiomedved.app.data.HourCount
import ru.radiomedved.app.ui.theme.RmBgElev
import ru.radiomedved.app.ui.theme.RmBorder
import ru.radiomedved.app.ui.theme.RmOrange
import ru.radiomedved.app.ui.theme.RmText
import ru.radiomedved.app.ui.theme.RmTextMuted
import ru.radiomedved.app.ui.theme.RmTextSub
import java.time.LocalDate
import java.time.ZoneId

@Composable
fun HistoryScreen(container: AppContainer, navController: NavController) {
    val channels by container.site.channels.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()
    var channelId by rememberSaveable { mutableStateOf("medved") }
    val zone = ZoneId.of("Europe/Moscow")
    val today = LocalDate.now(zone)
    var dateIso by rememberSaveable { mutableStateOf(today.toString()) }
    val date = runCatching { LocalDate.parse(dateIso) }.getOrDefault(today)
    val canGoForward = date < today
    var selectedHour by remember(channelId, dateIso) { mutableStateOf<Int?>(null) }
    var hours by remember { mutableStateOf<List<HourCount>>(emptyList()) }
    var items by remember { mutableStateOf<List<HistoryItem>>(emptyList()) }
    var loading by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }
    var reloadKey by remember { mutableIntStateOf(0) }

    LaunchedEffect(channelId, dateIso) {
        selectedHour = null
        runCatching { container.api.historyHours(channelId, dateIso) }
            .onSuccess { hours = it }
            .onFailure { hours = emptyList() }
    }
    LaunchedEffect(channelId, dateIso, selectedHour, reloadKey) {
        loading = true
        error = null
        runCatching {
            container.api.history(
                channel = channelId,
                date = dateIso,
                hour = selectedHour,
                limit = 250,
            )
        }.onSuccess {
            items = it
            loading = false
        }.onFailure {
            error = it.message ?: "Не удалось загрузить историю"
            loading = false
        }
    }

    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(bottom = 28.dp),
    ) {
        item {
            ScreenHeader(
                title = "История эфира",
                subtitle = "Что звучало",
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
            Spacer(Modifier.height(14.dp))
            Row(
                modifier = Modifier
                    .padding(horizontal = 16.dp)
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(16.dp))
                    .background(RmBgElev)
                    .border(1.dp, RmBorder, RoundedCornerShape(16.dp))
                    .padding(horizontal = 4.dp, vertical = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                RmIconButton(onClick = { dateIso = date.minusDays(1).toString() }) {
                    Icon(Icons.Rounded.ChevronLeft, contentDescription = "Предыдущий день", tint = RmText)
                }
                Column(
                    modifier = Modifier.weight(1f),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Text(relativeDayLabel(date), color = RmText, fontWeight = FontWeight.ExtraBold, fontSize = 15.sp)
                    Text(dateIso, color = RmTextSub, fontSize = 12.sp)
                }
                RmIconButton(
                    onClick = { dateIso = date.plusDays(1).toString() },
                    enabled = canGoForward,
                ) {
                    Icon(
                        Icons.Rounded.ChevronRight,
                        contentDescription = "Следующий день",
                        tint = if (canGoForward) RmText else RmTextMuted.copy(alpha = 0.5f),
                    )
                }
            }
        }
        if (date != today) {
            item {
                Box(
                    modifier = Modifier
                        .padding(horizontal = 16.dp),
                    contentAlignment = Alignment.CenterStart,
                ) {
                    Row(
                        modifier = Modifier
                            .minimumInteractiveComponentSize()
                            .clip(CircleShape)
                            .background(RmOrange.copy(alpha = 0.12f))
                            .rmFocusRing(CircleShape)
                            .clickable(role = Role.Button) { dateIso = today.toString() }
                            .padding(horizontal = 14.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text("Вернуться к сегодняшнему дню", color = RmOrange, fontWeight = FontWeight.Bold, fontSize = 12.sp)
                    }
                }
            }
        }
        if (hours.isNotEmpty()) {
            item {
                Spacer(Modifier.height(8.dp))
                LazyRow(
                    contentPadding = PaddingValues(horizontal = 16.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    item {
                        ChipButton(
                            text = "Все часы",
                            selected = selectedHour == null,
                            onClick = { selectedHour = null },
                        )
                    }
                    items(hours, key = { it.hour }) { hour ->
                        ChipButton(
                            text = "%02d:00 · %d".format(hour.hour, hour.count),
                            selected = selectedHour == hour.hour,
                            onClick = { selectedHour = hour.hour },
                        )
                    }
                }
            }
        }
        item {
            Spacer(Modifier.height(14.dp))
            Column(modifier = Modifier.padding(horizontal = 16.dp)) {
                if (error != null) ErrorBanner(error, onRetry = { reloadKey += 1 })
                if (loading) {
                    LoadingState("Загружаем историю...")
                } else if (items.isEmpty() && error == null) {
                    EmptyState(
                        title = "В этот час ничего не найдено",
                        subtitle = "Попробуйте выбрать другое время или день.",
                        icon = Icons.Rounded.History,
                    )
                }
            }
        }
        items(items, key = { "${it.playedAt}-${it.id}" }) { item ->
            MediaRow(
                title = item.title,
                subtitle = item.artist,
                coverUrl = item.coverUrl,
                onClick = { navController.navigate("track/${item.id}") },
                modifier = Modifier.padding(horizontal = 12.dp),
                leading = {
                    Text(
                        text = formatTime(item.playedAt),
                        color = RmOrange,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Bold,
                    )
                },
                trailing = {
                    RmIconButton(
                        onClick = {
                            scope.launch {
                                val track = runCatching { container.api.trackById(item.id) }.getOrNull()
                                val url = track?.customClipUrl ?: track?.previewUrl
                                if (url != null) {
                                    container.playback.playPreview(url, item.title, item.artist, item.coverUrl)
                                }
                            }
                        },
                    ) {
                        Icon(Icons.Rounded.PlayArrow, contentDescription = "Прослушать превью", tint = RmOrange, modifier = Modifier.size(24.dp))
                    }
                },
            )
        }
    }
}
