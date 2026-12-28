package ru.radiomedved.app.ui

import android.content.Context
import android.content.Intent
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
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Comment
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.FavoriteBorder
import androidx.compose.material.icons.rounded.MusicNote
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.automirrored.rounded.Send
import androidx.compose.material.icons.rounded.Share
import androidx.compose.material3.AlertDialog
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
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import ru.radiomedved.app.AppContainer
import ru.radiomedved.app.data.Comment
import ru.radiomedved.app.data.ExternalLink
import ru.radiomedved.app.data.TrackDetails
import ru.radiomedved.app.data.TrackItem
import ru.radiomedved.app.playback.PlaybackKind
import ru.radiomedved.app.ui.theme.Figtree
import ru.radiomedved.app.ui.theme.RmBgElev
import ru.radiomedved.app.ui.theme.RmBorder
import ru.radiomedved.app.ui.theme.RmFillSubtle
import ru.radiomedved.app.ui.theme.RmOnOrange
import ru.radiomedved.app.ui.theme.RmOrange
import ru.radiomedved.app.ui.theme.RmText
import ru.radiomedved.app.ui.theme.RmTextLive
import ru.radiomedved.app.ui.theme.RmTextMuted
import ru.radiomedved.app.ui.theme.RmTextSub

@Composable
fun SearchScreen(container: AppContainer, navController: NavController) {
    val scope = rememberCoroutineScope()
    var query by rememberSaveable { mutableStateOf("") }
    var results by remember { mutableStateOf<List<TrackItem>>(emptyList()) }
    var loading by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var searched by remember { mutableStateOf(false) }
    var retryKey by remember { mutableIntStateOf(0) }

    LaunchedEffect(query, retryKey) {
        val text = query.trim()
        if (text.length < 2) {
            results = emptyList()
            searched = false
            loading = false
            error = null
            return@LaunchedEffect
        }
        delay(400)
        loading = true
        error = null
        runCatching { container.api.searchTracks(text) }
            .onSuccess { results = it; searched = true; loading = false }
            .onFailure { error = it.message; searched = true; loading = false }
    }

    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(bottom = 28.dp),
    ) {
        item {
            ScreenHeader(
                title = "Поиск",
                subtitle = "Найдите любой трек",
            )
        }
        item {
            Box(modifier = Modifier.padding(horizontal = 16.dp)) {
                RmTextField(
                    value = query,
                    onValueChange = { query = it },
                    placeholder = "Название трека или исполнитель…",
                    modifier = Modifier.fillMaxWidth(),
                    leadingIcon = Icons.Rounded.Search,
                    trailingIcon = if (query.isNotBlank()) {
                        {
                            RmIconButton(onClick = { query = "" }) {
                                Icon(Icons.Rounded.Close, contentDescription = "Очистить", tint = RmTextSub, modifier = Modifier.size(18.dp))
                            }
                        }
                    } else null,
                )
            }
        }
        item {
            Spacer(Modifier.height(12.dp))
            Column(modifier = Modifier.padding(horizontal = 16.dp)) {
                if (error != null) ErrorBanner(error, onRetry = { retryKey += 1 })
                if (loading) LoadingState("Ищем треки…")
                if (!loading && !searched && query.trim().length < 2) {
                    EmptyState(
                        title = "Найдите трек из эфира",
                        subtitle = "Введите хотя бы 2 символа названия или исполнителя.",
                        icon = Icons.Rounded.Search,
                    )
                }
                if (!loading && searched && results.isEmpty() && error == null) {
                    EmptyState(
                        title = "Ничего не найдено",
                        subtitle = "Проверьте написание или попробуйте другой запрос.",
                        icon = Icons.Rounded.Search,
                    )
                }
                if (!loading && results.isNotEmpty()) {
                    Text(
                        text = "Найдено: ${results.size}",
                        color = RmTextSub,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        modifier = Modifier.padding(start = 4.dp, bottom = 6.dp),
                    )
                }
            }
        }
        items(results, key = { it.id }) { track ->
            MediaRow(
                title = track.title,
                subtitle = track.artist,
                coverUrl = track.coverUrl,
                onClick = { navController.navigate("track/${track.id}") },
                modifier = Modifier.padding(horizontal = 12.dp),
                trailing = {
                    RmIconButton(onClick = { container.playback.playTrack(track) }) {
                        Icon(Icons.Rounded.PlayArrow, contentDescription = "Слушать ${track.title}", tint = RmOrange, modifier = Modifier.size(25.dp))
                    }
                },
            )
        }
    }
}

private fun shareTrack(context: Context, track: TrackItem) {
    val text = "${track.artist} — ${track.title} | Radio Medved\nhttps://www.radiomedved.ru/track/${track.id}"
    val intent = Intent(Intent.ACTION_SEND).apply {
        type = "text/plain"
        putExtra(Intent.EXTRA_TEXT, text)
    }
    runCatching { context.startActivity(Intent.createChooser(intent, "Поделиться треком")) }
}

private fun parseColorHex(value: String, fallback: Color): Color =
    runCatching { Color(android.graphics.Color.parseColor(value)) }.getOrDefault(fallback)

@Composable
fun TrackDetailScreen(
    container: AppContainer,
    navController: NavController,
    trackId: Int,
    onRequestAuth: () -> Unit,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val user by container.auth.user.collectAsStateWithLifecycle()
    val favorites by container.auth.favorites.collectAsStateWithLifecycle()
    val playback by container.playback.state.collectAsStateWithLifecycle()
    val settings by container.site.settings.collectAsStateWithLifecycle()

    var details by remember { mutableStateOf<TrackDetails?>(null) }
    var comments by remember { mutableStateOf<List<Comment>>(emptyList()) }
    var loading by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }
    var reloadKey by remember { mutableIntStateOf(0) }

    var commentText by remember { mutableStateOf("") }
    var posting by remember { mutableStateOf(false) }
    var commentError by remember { mutableStateOf<String?>(null) }
    var commentSuccess by remember { mutableStateOf<String?>(null) }
    var commentToDelete by remember { mutableStateOf<Comment?>(null) }

    LaunchedEffect(trackId, reloadKey) {
        loading = true
        error = null
        runCatching { container.api.trackDetails(trackId) }
            .onSuccess {
                details = it
                comments = it?.comments.orEmpty()
                if (it == null) error = "Трек не найден"
                loading = false
            }
            .onFailure {
                error = it.message ?: "Не удалось загрузить трек"
                loading = false
            }
    }

    val track = details?.track
    val isFavorite = trackId in favorites
    val isThisPreview = playback.kind == PlaybackKind.PREVIEW &&
        playback.mediaId != null &&
        track != null &&
        playback.title == track.title &&
        playback.artist == track.artist

    Box(modifier = Modifier.fillMaxSize()) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(340.dp)
                .background(
                    Brush.verticalGradient(
                        listOf(
                            RmOrange.copy(alpha = 0.22f),
                            RmOrange.copy(alpha = 0.04f),
                            Color.Transparent,
                        ),
                    ),
                ),
        )
        LazyColumn(
            modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(bottom = 28.dp),
        ) {
            item {
                ScreenHeader(
                    title = "",
                    subtitle = null,
                    onBack = { navController.popBackStack() },
                    actions = {
                        if (track != null) {
                            RmIconButton(onClick = { shareTrack(context, track) }) {
                                Icon(Icons.Rounded.Share, contentDescription = "Поделиться", tint = RmText)
                            }
                        }
                    },
                )
            }
            if (loading) {
                item { LoadingState("Загружаем трек...") }
            }
            if (error != null && !loading) {
                item {
                    Column(
                        modifier = Modifier.padding(horizontal = 16.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        EmptyState(title = "Трек не найден", subtitle = "Возможно, он был удалён или скрыт.", icon = Icons.Rounded.MusicNote)
                        ErrorBanner(error, onRetry = { reloadKey += 1 })
                        Spacer(Modifier.height(10.dp))
                        PrimaryPillButton("На главную", onClick = { navController.popBackStack() })
                    }
                }
            }
            if (track != null) {
                item {
                    Column(
                        modifier = Modifier.padding(horizontal = 18.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        CoverArt(
                            url = track.coverUrl,
                            modifier = Modifier.size(200.dp),
                            shape = RoundedCornerShape(24.dp),
                        )
                        Spacer(Modifier.height(16.dp))
                        Text(
                            text = track.title,
                            color = RmText,
                            fontFamily = Figtree,
                            fontWeight = FontWeight.ExtraBold,
                            fontSize = 26.sp,
                            lineHeight = 30.sp,
                        )
                        Spacer(Modifier.height(5.dp))
                        Text(
                            text = track.artist,
                            color = RmTextSub,
                            fontWeight = FontWeight.SemiBold,
                            fontSize = 15.sp,
                        )
                        Spacer(Modifier.height(8.dp))
                        Text(
                            text = "♥ ${track.likeCount} · ▶ ${formatCount(track.playCount)}",
                            color = RmTextSub,
                            fontSize = 11.sp,
                        )
                        Spacer(Modifier.height(16.dp))
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            PrimaryPillButton(
                                text = if (isThisPreview && playback.isPlaying) "Пауза" else "Слушать превью",
                                icon = if (isThisPreview && playback.isPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow,
                                loading = isThisPreview && playback.isBuffering,
                                onClick = {
                                    if (isThisPreview) {
                                        container.playback.togglePlayPause()
                                    } else {
                                        container.playback.playTrack(track)
                                    }
                                },
                            )
                            SecondaryPillButton(
                                text = if (isFavorite) "В избранном" else "В избранное",
                                icon = if (isFavorite) Icons.Rounded.Favorite else Icons.Rounded.FavoriteBorder,
                                onClick = {
                                    if (user == null) onRequestAuth()
                                    else scope.launch {
                                        runCatching { container.auth.toggleFavorite(trackId) }
                                    }
                                },
                            )
                        }
                        if (details?.links.orEmpty().isNotEmpty()) {
                            Spacer(Modifier.height(16.dp))
                            LazyRow(
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                contentPadding = PaddingValues(horizontal = 2.dp),
                            ) {
                                items(details?.links.orEmpty(), key = { it.service + it.url }) { link ->
                                    ExternalLinkChip(link)
                                }
                            }
                        }
                    }
                }
                item {
                    Spacer(Modifier.height(22.dp))
                    Column(modifier = Modifier.padding(horizontal = 16.dp)) {
                        if (settings.commentsEnabled) {
                            SectionTitle("Комментарии (${comments.size})")
                            Spacer(Modifier.height(10.dp))
                            if (comments.isEmpty()) {
                                Text(
                                    text = "Пока нет комментариев. Напишите первым.",
                                    color = RmTextSub,
                                    fontSize = 12.sp,
                                    modifier = Modifier.padding(vertical = 10.dp, horizontal = 4.dp),
                                )
                            }
                            comments.forEach { comment ->
                                CommentCard(
                                    comment = comment,
                                    canDelete = user != null &&
                                        (user?.id == comment.userId || user?.role == "admin"),
                                    onLike = {
                                        if (user == null) onRequestAuth()
                                        else scope.launch {
                                            runCatching {
                                                val result = container.api.likeComment(trackId, comment.id)
                                                comments = comments.map {
                                                    if (it.id == comment.id) {
                                                        it.copy(likesCount = result.likesCount, isLiked = result.liked)
                                                    } else it
                                                }
                                            }.onFailure { commentError = it.message }
                                        }
                                    },
                                    onDelete = { commentToDelete = comment },
                                )
                                Spacer(Modifier.height(8.dp))
                            }
                            Spacer(Modifier.height(8.dp))
                            ErrorBanner(commentError)
                            SuccessBanner(commentSuccess)
                            if (user == null) {
                                SecondaryPillButton(
                                    text = "Войти, чтобы оставить комментарий",
                                    onClick = onRequestAuth,
                                    modifier = Modifier.fillMaxWidth(),
                                )
                            } else {
                                Spacer(Modifier.height(4.dp))
                                RmTextField(
                                    value = commentText,
                                    onValueChange = { commentText = it },
                                    placeholder = "Напишите, что думаете о треке…",
                                    modifier = Modifier.fillMaxWidth(),
                                    singleLine = false,
                                    minLines = 2,
                                )
                                Spacer(Modifier.height(8.dp))
                                PrimaryPillButton(
                                    text = "Отправить",
                                    icon = Icons.AutoMirrored.Rounded.Send,
                                    loading = posting,
                                    enabled = commentText.trim().isNotEmpty(),
                                    onClick = {
                                        val body = commentText.trim()
                                        if (body.isBlank()) return@PrimaryPillButton
                                        posting = true
                                        commentError = null
                                        commentSuccess = null
                                        scope.launch {
                                            runCatching { container.api.postComment(trackId, body) }
                                                .onSuccess { result ->
                                                    if (result.autoHidden) {
                                                        commentSuccess = "Комментарий отправлен на проверку модератором"
                                                    } else if (result.comment != null) {
                                                        comments = listOf(result.comment) + comments
                                                        commentText = ""
                                                    }
                                                }
                                                .onFailure { commentError = it.message ?: "Не удалось отправить комментарий" }
                                            posting = false
                                        }
                                    },
                                )
                            }
                        } else {
                            Text("Комментарии отключены", color = RmTextSub, fontSize = 12.sp)
                        }
                    }
                }
            }
        }
    }

    commentToDelete?.let { target ->
        AlertDialog(
            onDismissRequest = { commentToDelete = null },
            containerColor = RmBgElev,
            title = { Text("Удалить комментарий?", color = RmText, fontWeight = FontWeight.Bold) },
            text = { Text("Это действие нельзя отменить.", color = RmTextSub, fontSize = 14.sp) },
            confirmButton = {
                TextButton(onClick = {
                    commentToDelete = null
                    scope.launch {
                        runCatching { container.api.deleteComment(trackId, target.id) }
                            .onSuccess { comments = comments.filterNot { it.id == target.id } }
                            .onFailure { commentError = it.message }
                    }
                }) { Text("Удалить", color = RmTextLive, fontWeight = FontWeight.Bold) }
            },
            dismissButton = {
                TextButton(onClick = { commentToDelete = null }) { Text("Отмена", color = RmTextSub) }
            },
        )
    }
}

@Composable
private fun ExternalLinkChip(link: ExternalLink) {
    val context = LocalContext.current
    Row(
        modifier = Modifier
            .heightIn(min = 48.dp)
            .clip(CircleShape)
            .background(RmBgElev)
            .border(1.dp, RmBorder, CircleShape)
            .rmFocusRing(CircleShape)
            .clickable(role = Role.Button) { openUrl(context, link.url) }
            .padding(horizontal = 14.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            modifier = Modifier
                .size(8.dp)
                .clip(CircleShape)
                .background(parseColorHex(link.color, RmOrange)),
        )
        Spacer(Modifier.width(7.dp))
        Text(link.name, color = RmText, fontWeight = FontWeight.SemiBold, fontSize = 12.sp)
    }
}

@Composable
private fun CommentCard(
    comment: Comment,
    canDelete: Boolean,
    onLike: () -> Unit,
    onDelete: () -> Unit,
) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(16.dp))
            .background(RmBgElev)
            .border(1.dp, RmBorder, RoundedCornerShape(16.dp))
            .padding(12.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(
                modifier = Modifier
                    .size(36.dp)
                    .clip(CircleShape)
                    .background(RmOrange.copy(alpha = 0.18f)),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = comment.username.take(1).uppercase(),
                    color = RmOrange,
                    fontWeight = FontWeight.ExtraBold,
                    fontSize = 14.sp,
                )
            }
            Spacer(Modifier.width(9.dp))
            Column(modifier = Modifier.weight(1f)) {
                Text(comment.username, color = RmText, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                Text(formatDateTime(comment.createdAt), color = RmTextMuted, fontSize = 11.sp)
            }
            if (canDelete) {
                RmIconButton(onClick = onDelete) {
                    Icon(Icons.Rounded.Delete, contentDescription = "Удалить комментарий", tint = RmTextLive, modifier = Modifier.size(18.dp))
                }
            }
        }
        Spacer(Modifier.height(8.dp))
        Text(comment.body, color = RmText, fontSize = 14.sp, lineHeight = 20.sp)
        Spacer(Modifier.height(8.dp))
        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
            Row(
                modifier = Modifier
                    .heightIn(min = 48.dp)
                    .clip(CircleShape)
                    .background(if (comment.isLiked) RmTextLive.copy(alpha = 0.14f) else RmFillSubtle)
                    .rmFocusRing(CircleShape)
                    .clickable(role = Role.Button, onClick = onLike)
                    .semantics {
                        contentDescription = if (comment.isLiked) {
                            "Убрать отметку «Нравится», ${comment.likesCount}"
                        } else {
                            "Нравится, ${comment.likesCount}"
                        }
                    }
                    .padding(horizontal = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(
                    imageVector = if (comment.isLiked) Icons.Rounded.Favorite else Icons.Rounded.FavoriteBorder,
                    contentDescription = null,
                    tint = if (comment.isLiked) RmTextLive else RmTextSub,
                    modifier = Modifier.size(16.dp),
                )
                Spacer(Modifier.width(5.dp))
                Text(
                    text = "${comment.likesCount}",
                    color = if (comment.isLiked) RmTextLive else RmTextSub,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Bold,
                )
            }
        }
    }
}

@Composable
fun FavoritesScreen(
    container: AppContainer,
    navController: NavController,
    onRequestAuth: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    val user by container.auth.user.collectAsStateWithLifecycle()
    val favorites by container.auth.favorites.collectAsStateWithLifecycle()
    var items by remember { mutableStateOf<List<TrackItem>>(emptyList()) }
    var loading by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var reloadKey by remember { mutableIntStateOf(0) }

    LaunchedEffect(user?.id, favorites.size, reloadKey) {
        if (user == null) {
            items = emptyList()
            return@LaunchedEffect
        }
        loading = true
        runCatching { container.api.favorites() }
            .onSuccess { items = it; error = null; loading = false }
            .onFailure { error = it.message; loading = false }
    }

    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(bottom = 28.dp),
    ) {
        item {
            ScreenHeader(
                title = "Избранное",
                subtitle = "Плейлист",
                onBack = { navController.popBackStack() },
            )
        }
        if (user == null) {
            item {
                EmptyState(
                    title = "Избранное",
                    subtitle = "Войдите, чтобы видеть избранные треки и слушать их одной кнопкой.",
                    icon = Icons.Rounded.Favorite,
                )
                Box(modifier = Modifier.padding(horizontal = 16.dp).fillMaxWidth(), contentAlignment = Alignment.Center) {
                    PrimaryPillButton("Войти", onClick = onRequestAuth)
                }
            }
        } else {
            item {
                Row(
                    modifier = Modifier.padding(horizontal = 16.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Box(
                        modifier = Modifier
                            .size(78.dp)
                            .clip(RoundedCornerShape(18.dp))
                            .background(RmOrange),
                        contentAlignment = Alignment.Center,
                    ) {
                        Icon(Icons.Rounded.Favorite, contentDescription = null, tint = RmOnOrange, modifier = Modifier.size(36.dp))
                    }
                    Spacer(Modifier.width(14.dp))
                    Column {
                        Text("Плейлист", color = RmTextSub, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                        Text("Избранное", color = RmText, fontWeight = FontWeight.ExtraBold, fontSize = 26.sp)
                        Text(pluralRu(items.size, "трек", "трека", "треков"), color = RmTextSub, fontSize = 13.sp)
                    }
                }
                Spacer(Modifier.height(12.dp))
            }
            if (error != null) {
                item {
                    Box(modifier = Modifier.padding(horizontal = 16.dp)) {
                        ErrorBanner(error, onRetry = { reloadKey += 1 })
                    }
                }
            }
            if (loading) item { LoadingState("Загружаем избранное...") }
            if (!loading && items.isEmpty() && error == null) {
                item {
                    EmptyState(
                        title = "Пока пусто",
                        subtitle = "Добавляйте треки в избранное со страницы трека.",
                        icon = Icons.Rounded.Favorite,
                    )
                }
            }
            items(items, key = { it.id }) { track ->
                MediaRow(
                    title = track.title,
                    subtitle = track.artist,
                    coverUrl = track.coverUrl,
                    onClick = { navController.navigate("track/${track.id}") },
                    modifier = Modifier.padding(horizontal = 12.dp),
                    trailing = {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            RmIconButton(onClick = { container.playback.playTrack(track) }) {
                                Icon(Icons.Rounded.PlayArrow, contentDescription = "Слушать ${track.title}", tint = RmOrange, modifier = Modifier.size(25.dp))
                            }
                            RmIconButton(onClick = {
                                scope.launch {
                                    runCatching { container.auth.toggleFavorite(track.id) }
                                        .onSuccess { items = items.filterNot { it.id == track.id } }
                                }
                            }) {
                                Icon(Icons.Rounded.Favorite, contentDescription = "Убрать из избранного", tint = RmTextLive, modifier = Modifier.size(20.dp))
                            }
                        }
                    },
                )
            }
        }
    }
}
