package ru.radiomedved.app.ui

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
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
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.CloudUpload
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.Email
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.automirrored.rounded.Logout
import androidx.compose.material.icons.rounded.Person
import androidx.compose.material.icons.rounded.Verified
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
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import coil.compose.AsyncImage
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import ru.radiomedved.app.AppContainer
import ru.radiomedved.app.data.MyComment
import ru.radiomedved.app.data.ProfileData
import ru.radiomedved.app.data.TestHistoryItem
import ru.radiomedved.app.ui.theme.RmBgElev
import ru.radiomedved.app.ui.theme.RmBorder
import ru.radiomedved.app.ui.theme.RmFillStrong
import ru.radiomedved.app.ui.theme.RmFillSubtle
import ru.radiomedved.app.ui.theme.RmGreen
import ru.radiomedved.app.ui.theme.RmOrange
import ru.radiomedved.app.ui.theme.RmText
import ru.radiomedved.app.ui.theme.RmTextLive
import ru.radiomedved.app.ui.theme.RmTextMuted
import ru.radiomedved.app.ui.theme.RmTextSub

private enum class ProfileTab { PROFILE, SECURITY }

@Composable
fun ProfileScreen(
    container: AppContainer,
    navController: NavController,
    onRequestAuth: () -> Unit,
) {
    val user by container.auth.user.collectAsStateWithLifecycle()
    val authLoading by container.auth.loading.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()

    var profile by remember { mutableStateOf<ProfileData?>(null) }
    var ratings by remember { mutableStateOf<List<TestHistoryItem>>(emptyList()) }
    var myComments by remember { mutableStateOf<List<MyComment>>(emptyList()) }
    var loading by remember { mutableStateOf(false) }
    var reloadKey by remember { mutableIntStateOf(0) }

    var tab by remember { mutableStateOf(ProfileTab.PROFILE) }
    var username by remember { mutableStateOf("") }
    var bio by remember { mutableStateOf("") }
    var fieldsLoadedFor by remember { mutableIntStateOf(-1) }
    var savingProfile by remember { mutableStateOf(false) }
    var uploadingAvatar by remember { mutableStateOf(false) }
    var savingPassword by remember { mutableStateOf(false) }
    var currentPassword by remember { mutableStateOf("") }
    var nextPassword by remember { mutableStateOf("") }
    var confirmPassword by remember { mutableStateOf("") }
    var verifyCodeSent by remember { mutableStateOf(false) }
    var verifyEmailCooldown by remember { mutableIntStateOf(0) }
    var verifyCode by remember { mutableStateOf("") }
    var sendingVerifyCode by remember { mutableStateOf(false) }
    var verifyingEmail by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf<String?>(null) }
    var messageIsError by remember { mutableStateOf(false) }
    var actionError by remember { mutableStateOf<String?>(null) }

    fun showMessage(text: String, isError: Boolean = false) {
        message = text
        messageIsError = isError
    }

    val avatarPicker = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri ->
        if (uri != null) {
            uploadingAvatar = true
            actionError = null
            scope.launch {
                runCatching { container.api.uploadAvatar(uri) }
                    .onSuccess {
                        container.auth.refreshUser()
                        reloadKey += 1
                        showMessage("Аватар обновлён")
                    }
                    .onFailure { showMessage(it.message ?: "Ошибка загрузки (макс. 5 МБ)", true) }
                uploadingAvatar = false
            }
        }
    }

    LaunchedEffect(verifyEmailCooldown) {
        if (verifyEmailCooldown > 0) {
            while (verifyEmailCooldown > 0) {
                delay(1_000)
                verifyEmailCooldown -= 1
            }
        }
    }

    LaunchedEffect(user?.id, reloadKey) {
        val current = user
        if (current == null) {
            profile = null
            ratings = emptyList()
            myComments = emptyList()
            fieldsLoadedFor = -1
            return@LaunchedEffect
        }
        loading = true
        runCatching { container.api.profile() }.onSuccess { profile = it }
        runCatching { container.api.testHistory() }.onSuccess { ratings = it }
        runCatching { container.api.myComments() }.onSuccess { myComments = it }
        val loaded = profile
        if (loaded != null && fieldsLoadedFor != loaded.user.id) {
            username = loaded.user.username.orEmpty()
            bio = loaded.user.bio.orEmpty()
            fieldsLoadedFor = loaded.user.id
        }
        loading = false
    }

    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(bottom = 28.dp),
    ) {
        item {
            ScreenHeader(
                title = "Профиль",
                subtitle = "Аккаунт",
                actions = {
                    if (user != null) {
                        RmIconButton(onClick = {
                            container.auth.logout()
                            profile = null
                            fieldsLoadedFor = -1
                            showMessage("Вы вышли из аккаунта")
                        }) {
                            Icon(Icons.AutoMirrored.Rounded.Logout, contentDescription = "Выйти", tint = RmTextSub)
                        }
                    }
                },
            )
        }
        if (user == null) {
            item {
                if (authLoading) {
                    LoadingState("Проверяем сессию...")
                } else {
                    EmptyState(
                        title = "Профиль",
                        subtitle = "Войдите в аккаунт, чтобы сохранять избранные треки, настраивать профиль и писать комментарии.",
                        icon = Icons.Rounded.Person,
                    )
                    Box(modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp), contentAlignment = Alignment.Center) {
                        PrimaryPillButton("Войти", onClick = onRequestAuth)
                    }
                    Spacer(Modifier.height(20.dp))
                    RmCard(
                        modifier = Modifier.padding(horizontal = 16.dp).fillMaxWidth(),
                        onClick = { navController.navigate("about") },
                        contentPadding = 16.dp,
                    ) {
                        Text("О проекте, контакты и правообладателям", color = RmTextSub, fontSize = 13.sp)
                    }
                }
            }
        } else {
            val displayUser = profile?.user ?: user!!
            item {
                if (message != null) {
                    Column(modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp)) {
                        if (messageIsError) ErrorBanner(message) else SuccessBanner(message)
                    }
                }
                Spacer(Modifier.height(4.dp))
                RmCard(
                    modifier = Modifier.padding(horizontal = 16.dp).fillMaxWidth(),
                    contentPadding = 16.dp,
                ) {
                    Column {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Box(
                                modifier = Modifier
                                    .size(78.dp)
                                    .clip(RoundedCornerShape(22.dp))
                                    .background(RmOrange.copy(alpha = 0.18f))
                                    .border(1.dp, RmBorder, RoundedCornerShape(22.dp)),
                                contentAlignment = Alignment.Center,
                            ) {
                                if (!displayUser.avatarUrl.isNullOrBlank()) {
                                    AsyncImage(
                                        model = displayUser.avatarUrl,
                                        contentDescription = "Аватар",
                                        modifier = Modifier.fillMaxSize(),
                                        contentScale = androidx.compose.ui.layout.ContentScale.Crop,
                                    )
                                } else {
                                    Text(
                                        text = displayUser.displayName.take(1).uppercase(),
                                        color = RmOrange,
                                        fontWeight = FontWeight.Black,
                                        fontSize = 30.sp,
                                    )
                                }
                            }
                            Spacer(Modifier.width(14.dp))
                            Column(modifier = Modifier.weight(1f)) {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Text(
                                        text = displayUser.displayName,
                                        color = RmText,
                                        fontWeight = FontWeight.ExtraBold,
                                        fontSize = 20.sp,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                        modifier = Modifier.weight(1f, fill = false),
                                    )
                                    if (displayUser.emailVerified) {
                                        Spacer(Modifier.width(5.dp))
                                        Icon(Icons.Rounded.Verified, contentDescription = "Почта подтверждена", tint = RmGreen, modifier = Modifier.size(18.dp))
                                    }
                                }
                                Spacer(Modifier.height(3.dp))
                                Text(displayUser.email, color = RmTextSub, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                Spacer(Modifier.height(8.dp))
                                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    SecondaryPillButton(
                                        text = if (uploadingAvatar) "Загрузка…" else "Аватар",
                                        icon = Icons.Rounded.CloudUpload,
                                        enabled = !uploadingAvatar,
                                        onClick = { avatarPicker.launch("image/*") },
                                    )
                                    if (!displayUser.avatarUrl.isNullOrBlank()) {
                                        RmIconButton(
                                            onClick = {
                                                scope.launch {
                                                    runCatching { container.api.deleteAvatar() }
                                                        .onSuccess {
                                                            container.auth.refreshUser()
                                                            reloadKey += 1
                                                            showMessage("Аватар удалён")
                                                        }
                                                        .onFailure { showMessage(it.message ?: "Не удалось удалить аватар", true) }
                                                }
                                            },
                                        ) {
                                            Icon(Icons.Rounded.Delete, contentDescription = "Удалить аватар", tint = RmTextLive)
                                        }
                                    }
                                }
                            }
                        }
                        Spacer(Modifier.height(16.dp))
                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            val stats = profile?.stats
                            StatCard(
                                label = "Избранное",
                                value = "${stats?.favorites ?: 0}",
                                icon = Icons.Rounded.Favorite,
                                onClick = { navController.navigate("favorites") },
                                modifier = Modifier.weight(1f),
                            )
                            StatCard(
                                label = "Комментарии",
                                value = "${stats?.comments ?: 0}",
                                icon = Icons.Rounded.Email,
                                modifier = Modifier.weight(1f),
                            )
                            StatCard(
                                label = "Оценки",
                                value = "${ratings.size}",
                                icon = Icons.Rounded.Verified,
                                onClick = { navController.navigate("test") },
                                modifier = Modifier.weight(1f),
                            )
                        }
                    }
                }
                Spacer(Modifier.height(14.dp))
            }
            item {
                Row(
                    modifier = Modifier.padding(horizontal = 16.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    ChipButton("Данные профиля", tab == ProfileTab.PROFILE, { tab = ProfileTab.PROFILE })
                    ChipButton("Пароль и вход", tab == ProfileTab.SECURITY, { tab = ProfileTab.SECURITY })
                }
                Spacer(Modifier.height(12.dp))
            }
            item {
                RmCard(
                    modifier = Modifier.padding(horizontal = 16.dp).fillMaxWidth(),
                    contentPadding = 16.dp,
                ) {
                    if (tab == ProfileTab.PROFILE) {
                        Column {
                            Text("Имя (ник)", color = RmTextSub, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                            Spacer(Modifier.height(7.dp))
                            RmTextField(
                                value = username,
                                onValueChange = { username = it.take(50) },
                                placeholder = "Как к вам обращаться",
                                modifier = Modifier.fillMaxWidth(),
                            )
                            Spacer(Modifier.height(12.dp))
                            Text("О себе", color = RmTextSub, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                            Spacer(Modifier.height(7.dp))
                            RmTextField(
                                value = bio,
                                onValueChange = { bio = it.take(500) },
                                placeholder = "Пара слов о себе…",
                                modifier = Modifier.fillMaxWidth(),
                                singleLine = false,
                                minLines = 3,
                            )
                            Spacer(Modifier.height(12.dp))
                            ErrorBanner(actionError)
                            PrimaryPillButton(
                                text = "Сохранить",
                                loading = savingProfile,
                                onClick = {
                                    savingProfile = true
                                    actionError = null
                                    scope.launch {
                                        runCatching { container.api.updateProfile(username, bio) }
                                            .onSuccess {
                                                container.auth.refreshUser()
                                                reloadKey += 1
                                                showMessage("Профиль сохранён")
                                            }
                                            .onFailure { showMessage(it.message ?: "Не удалось сохранить", true) }
                                        savingProfile = false
                                    }
                                },
                            )
                        }
                    } else {
                        Column {
                            Text(
                                "Смена пароля нужна, только если вы используете вход по паролю. Вход по одноразовому коду на почту работает всегда.",
                                color = RmTextSub,
                                fontSize = 12.sp,
                                lineHeight = 17.sp,
                            )
                            Spacer(Modifier.height(12.dp))
                            RmTextField(
                                value = currentPassword,
                                onValueChange = { currentPassword = it },
                                placeholder = "Текущий пароль",
                                modifier = Modifier.fillMaxWidth(),
                                leadingIcon = Icons.Rounded.Lock,
                                visualTransformation = PasswordVisualTransformation(),
                                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                            )
                            Spacer(Modifier.height(8.dp))
                            RmTextField(
                                value = nextPassword,
                                onValueChange = { nextPassword = it },
                                placeholder = "Новый пароль (минимум 6 символов)",
                                modifier = Modifier.fillMaxWidth(),
                                leadingIcon = Icons.Rounded.Lock,
                                visualTransformation = PasswordVisualTransformation(),
                                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                            )
                            Spacer(Modifier.height(8.dp))
                            RmTextField(
                                value = confirmPassword,
                                onValueChange = { confirmPassword = it },
                                placeholder = "Повтори новый пароль",
                                modifier = Modifier.fillMaxWidth(),
                                leadingIcon = Icons.Rounded.Lock,
                                visualTransformation = PasswordVisualTransformation(),
                                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                            )
                            Spacer(Modifier.height(12.dp))
                            SecondaryPillButton(
                                text = "Сменить пароль",
                                loading = savingPassword,
                                enabled = currentPassword.isNotBlank() && nextPassword.isNotBlank(),
                                onClick = {
                                    if (nextPassword != confirmPassword) {
                                        showMessage("Пароли не совпадают", true)
                                    } else if (nextPassword.length < 6) {
                                        showMessage("Минимум 6 символов", true)
                                    } else {
                                        savingPassword = true
                                        actionError = null
                                        scope.launch {
                                            runCatching { container.api.changePassword(currentPassword, nextPassword) }
                                                .onSuccess {
                                                    currentPassword = ""
                                                    nextPassword = ""
                                                    confirmPassword = ""
                                                    showMessage("Пароль изменён")
                                                }
                                                .onFailure { showMessage(it.message ?: "Ошибка смены пароля", true) }
                                            savingPassword = false
                                        }
                                    }
                                },
                            )
                            Spacer(Modifier.height(20.dp))
                            Box(modifier = Modifier.fillMaxWidth().height(1.dp).background(RmBorder))
                            Spacer(Modifier.height(16.dp))
                            if (displayUser.emailVerified) {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Icon(Icons.Rounded.Verified, contentDescription = null, tint = RmGreen, modifier = Modifier.size(18.dp))
                                    Spacer(Modifier.width(6.dp))
                                    Text("Почта подтверждена", color = RmGreen, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                                }
                            } else {
                                Text("Подтверждение почты", color = RmText, fontWeight = FontWeight.Bold, fontSize = 14.sp)
                                Spacer(Modifier.height(6.dp))
                                Text("Подтвердите email, чтобы завершить настройку аккаунта.", color = RmTextSub, fontSize = 11.sp)
                                Spacer(Modifier.height(10.dp))
                                if (!verifyCodeSent) {
                                    PrimaryPillButton(
                                        text = "Получить код",
                                        loading = sendingVerifyCode,
                                        onClick = {
                                            sendingVerifyCode = true
                                            scope.launch {
                                                runCatching { container.api.sendProfileVerificationCode() }
                                                    .onSuccess { (cooldown, _) ->
                                                        verifyEmailCooldown = cooldown
                                                        verifyCodeSent = true
                                                        verifyCode = ""
                                                        showMessage("Код отправлен на почту")
                                                    }
                                                    .onFailure { showMessage(it.message ?: "Ошибка отправки кода", true) }
                                                sendingVerifyCode = false
                                            }
                                        },
                                    )
                                } else {
                                    RmTextField(
                                        value = verifyCode,
                                        onValueChange = { verifyCode = it.filter { ch -> ch.isDigit() }.take(6) },
                                        placeholder = "6-значный код",
                                        modifier = Modifier.fillMaxWidth(),
                                        leadingIcon = Icons.Rounded.Lock,
                                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
                                    )
                                    Spacer(Modifier.height(10.dp))
                                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                        PrimaryPillButton(
                                            text = "Готово",
                                            loading = verifyingEmail,
                                            enabled = verifyCode.length == 6,
                                            onClick = {
                                                verifyingEmail = true
                                                scope.launch {
                                                    runCatching { container.api.verifyProfileEmail(verifyCode.trim()) }
                                                        .onSuccess {
                                                            container.auth.refreshUser()
                                                            verifyCodeSent = false
                                                            verifyCode = ""
                                                            reloadKey += 1
                                                            showMessage("Почта подтверждена")
                                                        }
                                                        .onFailure { showMessage(it.message ?: "Неверный код", true) }
                                                    verifyingEmail = false
                                                }
                                            },
                                        )
                                        if (verifyEmailCooldown > 0) {
                                            Text(formatCooldown(verifyEmailCooldown), color = RmTextSub, fontSize = 12.sp)
                                        } else {
                                            TextButton(onClick = {
                                                scope.launch {
                                                    runCatching { container.api.sendProfileVerificationCode() }
                                                        .onSuccess { (cooldown, _) ->
                                                            verifyEmailCooldown = cooldown
                                                            showMessage("Код отправлен")
                                                        }
                                                        .onFailure { showMessage(it.message ?: "Ошибка отправки кода", true) }
                                                }
                                            }) {
                                                Text(
                                                    text = "Отправить ещё",
                                                    color = RmOrange,
                                                    fontWeight = FontWeight.Bold,
                                                    fontSize = 12.sp,
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                Spacer(Modifier.height(16.dp))
            }
            if (ratings.isNotEmpty()) {
                item {
                    SectionTitle("Мои оценки (${ratings.size})", modifier = Modifier.padding(horizontal = 16.dp))
                    Spacer(Modifier.height(6.dp))
                }
                items(ratings, key = { it.id }) { rating ->
                    MediaRow(
                        title = rating.title.ifBlank { "Трек #${rating.trackId}" },
                        subtitle = rating.artist,
                        coverUrl = rating.coverUrl,
                        onClick = { navController.navigate("track/${rating.trackId}") },
                        modifier = Modifier.padding(horizontal = 12.dp),
                        trailing = {
                            Row(
                                horizontalArrangement = Arrangement.spacedBy(3.dp),
                                modifier = Modifier.semantics {
                                    contentDescription = "Оценка ${rating.score} из 5"
                                },
                            ) {
                                repeat(5) { index ->
                                    Box(
                                        modifier = Modifier
                                            .size(7.dp)
                                            .clip(CircleShape)
                                            .background(if (index < rating.score) RmOrange else RmFillStrong),
                                    )
                                }
                            }
                        },
                    )
                }
            }
            if (myComments.isNotEmpty()) {
                item {
                    Spacer(Modifier.height(14.dp))
                    SectionTitle("Мои комментарии (${myComments.size})", modifier = Modifier.padding(horizontal = 16.dp))
                    Spacer(Modifier.height(8.dp))
                }
                items(myComments, key = { it.id }) { comment ->
                    Column(
                        modifier = Modifier
                            .padding(horizontal = 16.dp, vertical = 5.dp)
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(16.dp))
                            .background(RmBgElev)
                            .border(1.dp, RmBorder, RoundedCornerShape(16.dp))
                            .rmFocusRing(RoundedCornerShape(16.dp))
                            .clickable(role = Role.Button) { navController.navigate("track/${comment.trackId}") }
                            .padding(12.dp),
                    ) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(
                                text = comment.title.ifBlank { "Трек" },
                                color = RmText,
                                fontWeight = FontWeight.Bold,
                                fontSize = 13.sp,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.weight(1f, fill = false),
                            )
                            if (comment.isHidden) {
                                Spacer(Modifier.width(6.dp))
                                Text("скрыт", color = RmTextLive, fontSize = 11.sp, fontWeight = FontWeight.Bold)
                            }
                            Spacer(Modifier.width(8.dp))
                            Text(formatDateTime(comment.createdAt), color = RmTextMuted, fontSize = 11.sp)
                        }
                        Spacer(Modifier.height(2.dp))
                        Text(comment.body, color = RmText, fontSize = 14.sp, lineHeight = 20.sp)
                    }
                }
            }
            item {
                Spacer(Modifier.height(22.dp))
                Box(modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp), contentAlignment = Alignment.Center) {
                    SecondaryPillButton(
                        text = "Выйти из аккаунта",
                        icon = Icons.AutoMirrored.Rounded.Logout,
                        onClick = {
                            container.auth.logout()
                            profile = null
                            fieldsLoadedFor = -1
                            showMessage("Вы вышли из аккаунта")
                        },
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
            }
        }
    }
}

@Composable
private fun StatCard(
    label: String,
    value: String,
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    modifier: Modifier = Modifier,
    onClick: (() -> Unit)? = null,
) {
    Column(
        modifier = modifier
            .clip(RoundedCornerShape(16.dp))
            .background(RmFillSubtle)
            .border(1.dp, RmBorder, RoundedCornerShape(16.dp))
            .then(if (onClick != null) Modifier.rmFocusRing(RoundedCornerShape(16.dp)).clickable(role = Role.Button, onClick = onClick) else Modifier)
            .heightIn(min = 64.dp)
            .padding(10.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(label, color = RmTextSub, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
            Icon(icon, contentDescription = null, tint = RmOrange, modifier = Modifier.size(14.dp))
        }
        Spacer(Modifier.height(6.dp))
        Text(value, color = RmText, fontWeight = FontWeight.ExtraBold, fontSize = 22.sp)
    }
}
