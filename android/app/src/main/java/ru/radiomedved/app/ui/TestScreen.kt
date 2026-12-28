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
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import kotlinx.coroutines.launch
import ru.radiomedved.app.AppContainer
import ru.radiomedved.app.data.TestEligibility
import ru.radiomedved.app.data.TestSession
import ru.radiomedved.app.playback.PlaybackKind
import ru.radiomedved.app.ui.theme.Figtree
import ru.radiomedved.app.ui.theme.RmBorder
import ru.radiomedved.app.ui.theme.RmFillSubtle
import ru.radiomedved.app.ui.theme.RmGreen
import ru.radiomedved.app.ui.theme.RmOnOrange
import ru.radiomedved.app.ui.theme.RmOrange
import ru.radiomedved.app.ui.theme.RmText
import ru.radiomedved.app.ui.theme.RmTextLive
import ru.radiomedved.app.ui.theme.RmTextMuted
import ru.radiomedved.app.ui.theme.RmTextSub

private data class VerdictOption(val id: String, val label: String)

private val VERDICTS = listOf(
    VerdictOption("love", "Люблю"),
    VerdictOption("like", "Нравится"),
    VerdictOption("neutral", "Норм"),
    VerdictOption("tired", "Надоел"),
    VerdictOption("unknown", "Не знаю"),
)

@Composable
private fun verdictColor(id: String): Color = when (id) {
    "love" -> RmTextLive
    "like" -> RmOrange
    "neutral" -> RmText
    "tired" -> RmTextSub
    else -> RmTextMuted
}

@Composable
fun TestScreen(
    container: AppContainer,
    navController: NavController,
    onRequestAuth: () -> Unit,
) {
    val user by container.auth.user.collectAsStateWithLifecycle()
    val settings by container.site.settings.collectAsStateWithLifecycle()
    val playback by container.playback.state.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()

    var eligibility by remember { mutableStateOf<TestEligibility?>(null) }
    var loadingEligibility by remember { mutableStateOf(false) }
    var eligibilityError by remember { mutableStateOf<String?>(null) }
    var eligibilityReload by remember { mutableIntStateOf(0) }
    var session by remember { mutableStateOf<TestSession?>(null) }
    var currentIndex by remember { mutableIntStateOf(0) }
    var score by remember { mutableIntStateOf(0) }
    var verdict by remember { mutableStateOf<String?>(null) }
    var submitting by remember { mutableStateOf(false) }
    var starting by remember { mutableStateOf(false) }
    var finished by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(user?.id, settings.testActive, eligibilityReload) {
        if (user == null || !settings.testActive) {
            eligibility = null
            loadingEligibility = false
            return@LaunchedEffect
        }
        loadingEligibility = true
        eligibilityError = null
        runCatching { container.api.testEligibility() }
            .onSuccess { eligibility = it }
            .onFailure { eligibilityError = it.message }
        loadingEligibility = false
    }

    val currentTrack = session?.tracks?.getOrNull(currentIndex)
    val previewMediaId = currentTrack?.let { "preview:test:${session?.sessionId}:${it.id}" }
    val isPreviewPlaying = playback.kind == PlaybackKind.PREVIEW &&
        playback.mediaId != null &&
        previewMediaId != null &&
        playback.mediaId == previewMediaId

    DisposableEffect(Unit) {
        onDispose {
            if (container.playback.state.value.mediaId?.startsWith("preview:test:") == true) {
                container.playback.stop()
            }
        }
    }

    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(bottom = 28.dp),
    ) {
        item {
            ScreenHeader(
                title = "Тест треков",
                subtitle = "Оцените треки",
                onBack = { navController.popBackStack() },
            )
        }
        if (user == null) {
            item {
                EmptyState(
                    title = "Тест треков",
                    subtitle = "Помогите составить лучший плейлист — оцените короткие фрагменты треков. Доступно после входа.",
                    icon = Icons.Rounded.GraphicEq,
                )
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    PrimaryPillButton("Войти и начать", onClick = onRequestAuth)
                }
            }
            return@LazyColumn
        }
        if (!settings.testActive) {
            item {
                EmptyState(
                    title = "Тест треков сейчас отключён",
                    subtitle = "Раздел появится, когда редакция включит тест. Следите за анонсами в Telegram.",
                    icon = Icons.Rounded.GraphicEq,
                )
            }
            return@LazyColumn
        }
        if (finished) {
            item {
                RmCard(
                    modifier = Modifier
                        .padding(horizontal = 16.dp)
                        .fillMaxWidth(),
                    contentPadding = 24.dp,
                ) {
                    Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        Box(
                            modifier = Modifier
                                .size(64.dp)
                                .clip(CircleShape)
                                .background(RmGreen.copy(alpha = 0.14f)),
                            contentAlignment = Alignment.Center,
                        ) {
                            Icon(Icons.Rounded.Check, contentDescription = null, tint = RmGreen, modifier = Modifier.size(34.dp))
                        }
                        Spacer(Modifier.height(14.dp))
                        Text(
                            text = "Спасибо!",
                            color = RmText,
                            fontFamily = Figtree,
                            fontWeight = FontWeight.ExtraBold,
                            fontSize = 24.sp,
                        )
                        Spacer(Modifier.height(6.dp))
                        Text(
                            text = "Ваши оценки сохранены",
                            color = RmTextSub,
                            fontSize = 13.sp,
                            textAlign = TextAlign.Center,
                        )
                        Spacer(Modifier.height(20.dp))
                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            SecondaryPillButton("Мои оценки", onClick = { navController.navigate("profile") })
                            PrimaryPillButton("На главную", onClick = { navController.navigate("home") })
                        }
                    }
                }
            }
            return@LazyColumn
        }
        val activeSession = session
        if (activeSession == null) {
            item {
                if (loadingEligibility) {
                    LoadingState("Проверяем доступ...")
                } else if (eligibility != null && !eligibility!!.allowed) {
                    EmptyState(
                        title = "Тест уже пройден",
                        subtitle = "Спасибо за оценки — они помогают редактору эфира. Посмотреть их можно в профиле.",
                        icon = Icons.Rounded.Check,
                    )
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 16.dp),
                        horizontalArrangement = Arrangement.Center,
                    ) {
                        PrimaryPillButton("Мои оценки", onClick = { navController.navigate("profile") })
                    }
                } else {
                    Column(modifier = Modifier.padding(horizontal = 16.dp)) {
                        ErrorBanner(eligibilityError, onRetry = { eligibilityReload += 1 })
                        if (eligibilityError != null) Spacer(Modifier.height(10.dp))
                        RmCard(
                            modifier = Modifier.fillMaxWidth(),
                            contentPadding = 20.dp,
                        ) {
                            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                                Icon(Icons.Rounded.GraphicEq, contentDescription = null, tint = RmOrange, modifier = Modifier.size(38.dp))
                                Spacer(Modifier.height(10.dp))
                                Text(
                                    text = "Послушайте несколько коротких фрагментов",
                                    color = RmText,
                                    fontWeight = FontWeight.Bold,
                                    fontSize = 16.sp,
                                    textAlign = TextAlign.Center,
                                )
                                Spacer(Modifier.height(8.dp))
                                Text(
                                    text = "Для каждого трека поставьте оценку от 1 до 5 и выберите реакцию. Результаты помогут редактору эфира.",
                                    color = RmTextSub,
                                    fontSize = 13.sp,
                                    lineHeight = 19.sp,
                                    textAlign = TextAlign.Center,
                                )
                                Spacer(Modifier.height(18.dp))
                                ErrorBanner(error)
                                if (error != null) Spacer(Modifier.height(10.dp))
                                PrimaryPillButton(
                                    text = if (starting) "Загрузка..." else "Начать",
                                    loading = starting,
                                    onClick = {
                                        starting = true
                                        error = null
                                        container.playback.stop()
                                        scope.launch {
                                            runCatching {
                                                container.api.testStart(container.site.settings.value.testTracksPerSession)
                                            }.onSuccess { started ->
                                                session = started
                                                currentIndex = started.answered.coerceIn(
                                                    0,
                                                    (started.tracks.size - 1).coerceAtLeast(0),
                                                )
                                                score = 0
                                                verdict = null
                                            }.onFailure {
                                                error = it.message ?: "Не удалось запустить тестирование"
                                            }
                                            starting = false
                                        }
                                    },
                                )
                            }
                        }
                    }
                }
            }
            return@LazyColumn
        }
        if (currentTrack == null) {
            item {
                EmptyState(title = "Нет треков для оценки", subtitle = "Попробуйте начать тест позже.")
            }
            return@LazyColumn
        }
        item {
            Column(modifier = Modifier.padding(horizontal = 16.dp)) {
                ErrorBanner(error)
                if (error != null) Spacer(Modifier.height(10.dp))
                RmCard(
                    modifier = Modifier.fillMaxWidth(),
                    contentPadding = 16.dp,
                ) {
                    Column {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(
                                text = "Трек ${currentIndex + 1} из ${activeSession.tracks.size}",
                                color = RmTextSub,
                                fontSize = 12.sp,
                                fontWeight = FontWeight.SemiBold,
                            )
                            Spacer(Modifier.width(12.dp))
                            RmProgressBar(
                                progress = (currentIndex + 1f) / activeSession.tracks.size.coerceAtLeast(1),
                                modifier = Modifier.weight(1f),
                            )
                        }
                        Spacer(Modifier.height(14.dp))
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            val hasClip = !currentTrack.clipUrl.isNullOrBlank()
                            Box(
                                modifier = Modifier
                                    .size(112.dp)
                                    .clip(RoundedCornerShape(18.dp))
                                    .rmFocusRing(RoundedCornerShape(18.dp))
                                    .clickable(enabled = hasClip, role = Role.Button) {
                                        if (isPreviewPlaying) {
                                            container.playback.togglePlayPause()
                                        } else if (hasClip) {
                                            container.playback.playPreview(
                                                url = currentTrack.clipUrl.orEmpty(),
                                                title = currentTrack.title,
                                                artist = currentTrack.artist,
                                                artworkUrl = currentTrack.coverUrl,
                                                mediaId = previewMediaId ?: "preview:test:${currentTrack.id}",
                                            )
                                        }
                                    }
                                    .semantics {
                                        contentDescription = if (hasClip) {
                                            "Прослушать фрагмент: ${currentTrack.title}"
                                        } else {
                                            "Фрагмент недоступен"
                                        }
                                    },
                            ) {
                                CoverArt(
                                    url = currentTrack.coverUrl,
                                    modifier = Modifier.fillMaxSize(),
                                    shape = RoundedCornerShape(18.dp),
                                )
                                Box(
                                    modifier = Modifier
                                        .fillMaxSize()
                                        .background(Color.Black.copy(alpha = 0.35f)),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    if (isPreviewPlaying && playback.isBuffering) {
                                        CircularProgressIndicator(
                                            color = Color.White,
                                            strokeWidth = 2.5.dp,
                                            modifier = Modifier.size(28.dp),
                                        )
                                    } else {
                                        Icon(
                                            imageVector = if (isPreviewPlaying && playback.isPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow,
                                            contentDescription = null,
                                            tint = Color.White,
                                            modifier = Modifier.size(44.dp),
                                        )
                                    }
                                }
                                if (isPreviewPlaying && playback.durationMs > 0L) {
                                    val progress = (playback.positionMs.toFloat() / playback.durationMs.toFloat()).coerceIn(0f, 1f)
                                    Box(
                                        modifier = Modifier
                                            .align(Alignment.BottomCenter)
                                            .fillMaxWidth()
                                            .height(4.dp)
                                            .background(Color.White.copy(alpha = 0.25f)),
                                    ) {
                                        Box(
                                            modifier = Modifier
                                                .fillMaxWidth(progress)
                                                .height(4.dp)
                                                .background(RmOrange),
                                        )
                                    }
                                }
                            }
                            Spacer(Modifier.width(14.dp))
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    text = currentTrack.title,
                                    color = RmText,
                                    fontFamily = Figtree,
                                    fontWeight = FontWeight.ExtraBold,
                                    fontSize = 19.sp,
                                    lineHeight = 23.sp,
                                    maxLines = 2,
                                    overflow = TextOverflow.Ellipsis,
                                )
                                Spacer(Modifier.height(5.dp))
                                Text(
                                    text = currentTrack.artist,
                                    color = RmTextSub,
                                    fontWeight = FontWeight.SemiBold,
                                    fontSize = 13.sp,
                                    maxLines = 2,
                                    overflow = TextOverflow.Ellipsis,
                                )
                                Spacer(Modifier.height(8.dp))
                                Text(
                                    text = when {
                                        currentTrack.clipUrl.isNullOrBlank() -> "Фрагмент недоступен"
                                        isPreviewPlaying && playback.isPlaying -> "Играет фрагмент"
                                        isPreviewPlaying -> "Пауза"
                                        else -> "Нажмите на обложку, чтобы прослушать"
                                    },
                                    color = if (isPreviewPlaying && playback.isPlaying) RmOrange else RmTextMuted,
                                    fontSize = 11.sp,
                                    lineHeight = 15.sp,
                                )
                            }
                        }
                        Spacer(Modifier.height(16.dp))
                        Text(
                            text = "Оценка *",
                            color = RmTextSub,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.SemiBold,
                        )
                        Spacer(Modifier.height(6.dp))
                        Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                            for (value in 1..5) {
                                val filled = value <= score
                                Box(
                                    modifier = Modifier
                                        .size(48.dp)
                                        .clip(CircleShape)
                                        .rmFocusRing(CircleShape)
                                        .selectable(
                                            selected = score == value,
                                            role = Role.RadioButton,
                                            onClick = { score = value },
                                        )
                                        .semantics { contentDescription = "Оценка $value из 5" },
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Box(
                                        modifier = Modifier
                                            .size(38.dp)
                                            .clip(CircleShape)
                                            .background(if (filled) RmOrange else RmFillSubtle),
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        Icon(
                                            imageVector = Icons.Rounded.Star,
                                            contentDescription = null,
                                            tint = if (filled) RmOnOrange else RmTextMuted,
                                            modifier = Modifier.size(20.dp),
                                        )
                                    }
                                }
                            }
                        }
                        Spacer(Modifier.height(12.dp))
                        Text(
                            text = "Реакция *",
                            color = RmTextSub,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.SemiBold,
                        )
                        Spacer(Modifier.height(8.dp))
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            VERDICTS.forEach { option ->
                                val selected = verdict == option.id
                                Column(
                                    modifier = Modifier
                                        .weight(1f)
                                        .heightIn(min = 58.dp)
                                        .clip(RoundedCornerShape(14.dp))
                                        .background(if (selected) RmOrange.copy(alpha = 0.12f) else RmFillSubtle)
                                        .border(1.dp, if (selected) RmOrange else RmBorder, RoundedCornerShape(14.dp))
                                        .rmFocusRing(RoundedCornerShape(14.dp), color = if (selected) RmText else RmOrange)
                                        .selectable(
                                            selected = selected,
                                            role = Role.RadioButton,
                                            onClick = { verdict = option.id },
                                        )
                                        .padding(vertical = 9.dp, horizontal = 2.dp),
                                    horizontalAlignment = Alignment.CenterHorizontally,
                                    verticalArrangement = Arrangement.Center,
                                ) {
                                    Box(
                                        modifier = Modifier
                                            .size(8.dp)
                                            .clip(CircleShape)
                                            .background(verdictColor(option.id)),
                                    )
                                    Spacer(Modifier.height(5.dp))
                                    Text(
                                        text = option.label,
                                        color = if (selected) RmText else RmTextSub,
                                        fontSize = 11.sp,
                                        fontWeight = if (selected) FontWeight.ExtraBold else FontWeight.SemiBold,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                }
                            }
                        }
                        Spacer(Modifier.height(16.dp))
                        PrimaryPillButton(
                            text = when {
                                submitting -> "Сохранение..."
                                score == 0 -> "Поставьте оценку"
                                verdict == null -> "Выберите реакцию"
                                currentIndex + 1 >= activeSession.tracks.size -> "Завершить тест"
                                else -> "Следующий трек"
                            },
                            loading = submitting,
                            enabled = score > 0 && verdict != null,
                            modifier = Modifier.fillMaxWidth(),
                            onClick = {
                                val chosenVerdict = verdict ?: return@PrimaryPillButton
                                if (score == 0) return@PrimaryPillButton
                                submitting = true
                                error = null
                                if (playback.mediaId?.startsWith("preview:test:") == true) {
                                    container.playback.stop()
                                }
                                scope.launch {
                                    runCatching {
                                        container.api.testAnswer(
                                            sessionId = activeSession.sessionId,
                                            trackId = currentTrack.id,
                                            score = score,
                                            verdict = chosenVerdict,
                                        )
                                    }.onSuccess {
                                        if (currentIndex + 1 >= activeSession.tracks.size) {
                                            runCatching { container.api.testFinish(activeSession.sessionId) }
                                                .onFailure { error = it.message }
                                            container.playback.stop()
                                            finished = true
                                        } else {
                                            currentIndex += 1
                                            score = 0
                                            verdict = null
                                        }
                                    }.onFailure {
                                        error = it.message ?: "Не удалось сохранить ответ"
                                    }
                                    submitting = false
                                }
                            },
                        )
                    }
                }
            }
        }
    }
}
