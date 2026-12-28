package ru.radiomedved.app.ui

import android.annotation.SuppressLint
import android.graphics.Bitmap
import android.net.Uri
import android.webkit.CookieManager
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Email
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.Visibility
import androidx.compose.material.icons.rounded.VisibilityOff
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import ru.radiomedved.app.AppContainer
import ru.radiomedved.app.ui.theme.Figtree
import ru.radiomedved.app.ui.theme.RmBg
import ru.radiomedved.app.ui.theme.RmBgElev
import ru.radiomedved.app.ui.theme.RmBorder
import ru.radiomedved.app.ui.theme.RmOrange
import ru.radiomedved.app.ui.theme.RmScrim
import ru.radiomedved.app.ui.theme.RmText
import ru.radiomedved.app.ui.theme.RmTextSub

private enum class AuthMode { CODE, PASSWORD }
private enum class CodeStep { EMAIL, VERIFY }

private val VkBlue = Color(0xFF0066CC)

@Composable
fun AuthDialog(
    visible: Boolean,
    container: AppContainer,
    onDismiss: () -> Unit,
) {
    if (!visible) return
    val isTv = LocalRmWindowInfo.current.isTv
    val scope = rememberCoroutineScope()
    var mode by remember { mutableStateOf(AuthMode.CODE) }
    var step by remember { mutableStateOf(CodeStep.EMAIL) }
    var email by remember { mutableStateOf(container.auth.persistedEmail()) }
    var password by remember { mutableStateOf("") }
    var code by remember { mutableStateOf("") }
    var username by remember { mutableStateOf("") }
    var gender by remember { mutableStateOf("") }
    var isNew by remember { mutableStateOf(false) }
    var cooldown by remember { mutableIntStateOf(0) }
    var loading by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var success by remember { mutableStateOf<String?>(null) }
    var passwordVisible by remember { mutableStateOf(false) }
    var vkEnabled by remember { mutableStateOf(false) }
    var showVk by remember { mutableStateOf(false) }

    BackHandler(enabled = showVk) { showVk = false }

    LaunchedEffect(visible) {
        if (visible) {
            error = null
            success = null
            loading = false
            runCatching { container.api.vkConfig().enabled }.onSuccess { vkEnabled = it }
        }
    }
    LaunchedEffect(cooldown) {
        while (cooldown > 0) {
            delay(1_000)
            cooldown -= 1
        }
    }

    val sendCode: (String) -> Unit = { targetEmail ->
        val address = targetEmail.trim()
        if (!address.contains('@') || address.length < 3) {
            error = "Введите корректный email"
        } else {
            loading = true
            error = null
            success = null
            scope.launch {
                runCatching { container.auth.sendAuthCode(address) }
                    .onSuccess { result ->
                        cooldown = result.cooldown.coerceAtLeast(0)
                        isNew = result.isNew
                        success = "Код отправлен на $address"
                        step = CodeStep.VERIFY
                        code = ""
                    }
                    .onFailure { error = it.message ?: "Не удалось отправить код" }
                loading = false
            }
        }
    }

    Dialog(
        onDismissRequest = { if (showVk) showVk = false else onDismiss() },
        properties = DialogProperties(usePlatformDefaultWidth = false),
    ) {
        if (showVk) {
            VkLoginScreen(
                container = container,
                onClose = { showVk = false },
                onSuccess = {
                    showVk = false
                    onDismiss()
                },
            )
        } else {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(RmScrim)
                    .imePadding()
                    .clickable(enabled = !isTv, onClick = onDismiss),
            ) {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .verticalScroll(rememberScrollState())
                        .systemBarsPadding()
                        .padding(horizontal = 16.dp, vertical = 24.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .widthIn(max = 440.dp)
                            .clip(RoundedCornerShape(24.dp))
                            .background(RmBgElev)
                            .border(1.dp, RmBorder, RoundedCornerShape(24.dp))
                            .clickable(
                                enabled = !isTv,
                                interactionSource = remember { MutableInteractionSource() },
                                indication = null,
                            ) {}
                            .padding(22.dp),
                    ) {
                        Row(verticalAlignment = Alignment.Top) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    text = when {
                                        mode == AuthMode.PASSWORD -> "Вход по паролю"
                                        step == CodeStep.EMAIL -> "Вход по почте"
                                        else -> "Подтверждение"
                                    },
                                    color = RmText,
                                    fontFamily = Figtree,
                                    fontWeight = FontWeight.Black,
                                    fontSize = 24.sp,
                                    letterSpacing = (-0.5).sp,
                                )
                                Spacer(Modifier.height(4.dp))
                                Text(
                                    text = when {
                                        mode == AuthMode.PASSWORD -> "Для пользователей со старым паролем"
                                        step == CodeStep.EMAIL -> "Без паролей: вышлем 6-значный код на email"
                                        else -> "Введите код, отправленный на почту"
                                    },
                                    color = RmTextSub,
                                    fontSize = 13.sp,
                                    lineHeight = 18.sp,
                                )
                            }
                            RmIconButton(onClick = onDismiss) {
                                Icon(Icons.Rounded.Close, contentDescription = "Закрыть", tint = RmTextSub)
                            }
                        }
                        Spacer(Modifier.height(16.dp))
                        ErrorBanner(error)
                        SuccessBanner(success)
                        if (error != null || success != null) Spacer(Modifier.height(12.dp))

                        if (mode == AuthMode.CODE) {
                            if (step == CodeStep.EMAIL) {
                                Text(
                                    text = "Ваш адрес электронной почты",
                                    color = RmTextSub,
                                    fontSize = 13.sp,
                                    fontWeight = FontWeight.SemiBold,
                                )
                                Spacer(Modifier.height(8.dp))
                                RmTextField(
                                    value = email,
                                    onValueChange = { email = it },
                                    placeholder = "name@example.com",
                                    modifier = Modifier.fillMaxWidth(),
                                    leadingIcon = Icons.Rounded.Email,
                                    keyboardOptions = KeyboardOptions(
                                        keyboardType = KeyboardType.Email,
                                        imeAction = ImeAction.Done,
                                    ),
                                )
                                Spacer(Modifier.height(16.dp))
                                PrimaryPillButton(
                                    text = "Получить код",
                                    onClick = { sendCode(email) },
                                    enabled = email.isNotBlank(),
                                    loading = loading,
                                    modifier = Modifier.fillMaxWidth(),
                                )
                            } else {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                ) {
                                    Text(
                                        text = "Отправлено на $email",
                                        color = RmTextSub,
                                        fontSize = 12.sp,
                                        modifier = Modifier.weight(1f),
                                    )
                                    TextButton(
                                        onClick = {
                                            step = CodeStep.EMAIL
                                            error = null
                                            success = null
                                        },
                                        contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 8.dp),
                                    ) {
                                        Text(
                                            text = "Изменить",
                                            color = RmOrange,
                                            fontWeight = FontWeight.Bold,
                                            fontSize = 12.sp,
                                        )
                                    }
                                }
                                Spacer(Modifier.height(4.dp))
                                RmTextField(
                                    value = code,
                                    onValueChange = { value -> code = value.filter { it.isDigit() }.take(6) },
                                    placeholder = "••••••",
                                    modifier = Modifier.fillMaxWidth(),
                                    leadingIcon = Icons.Rounded.Lock,
                                    keyboardOptions = KeyboardOptions(
                                        keyboardType = KeyboardType.NumberPassword,
                                        imeAction = ImeAction.Done,
                                    ),
                                )
                                if (isNew) {
                                    Spacer(Modifier.height(14.dp))
                                    Text("Ваш пол *", color = RmTextSub, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                                    Spacer(Modifier.height(4.dp))
                                    Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                                        listOf("male" to "Мужской", "female" to "Женский", "other" to "Другой").forEach { (id, label) ->
                                            ChipButton(
                                                text = label,
                                                selected = gender == id,
                                                onClick = { gender = id },
                                            )
                                        }
                                    }
                                    Spacer(Modifier.height(10.dp))
                                    Text(
                                        text = "Имя или ник (необязательно)",
                                        color = RmTextSub,
                                        fontSize = 13.sp,
                                        fontWeight = FontWeight.SemiBold,
                                    )
                                    Spacer(Modifier.height(8.dp))
                                    RmTextField(
                                        value = username,
                                        onValueChange = { username = it.take(50) },
                                        placeholder = "Как к вам обращаться",
                                        modifier = Modifier.fillMaxWidth(),
                                    )
                                }
                                Spacer(Modifier.height(16.dp))
                                PrimaryPillButton(
                                    text = "Войти",
                                    onClick = {
                                        val cleanCode = code.trim()
                                        if (cleanCode.length != 6) {
                                            error = "Введите 6-значный код из письма"
                                        } else if (isNew && gender.isBlank()) {
                                            error = "Выберите пол для завершения регистрации"
                                        } else {
                                            loading = true
                                            error = null
                                            scope.launch {
                                                runCatching {
                                                    container.auth.verifyAuthCode(
                                                        email = email.trim(),
                                                        code = cleanCode,
                                                        username = username.trim().takeIf { it.isNotBlank() },
                                                        gender = gender.takeIf { it.isNotBlank() },
                                                    )
                                                }.onSuccess {
                                                    container.auth.rememberEmail(email.trim())
                                                    onDismiss()
                                                }.onFailure {
                                                    error = it.message ?: "Неверный код"
                                                }
                                                loading = false
                                            }
                                        }
                                    },
                                    enabled = code.length == 6 && (!isNew || gender.isNotBlank()),
                                    loading = loading,
                                    modifier = Modifier.fillMaxWidth(),
                                )
                                Spacer(Modifier.height(6.dp))
                                Box(modifier = Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                                    if (cooldown > 0) {
                                        Text(
                                            text = formatCooldown(cooldown),
                                            color = RmTextSub,
                                            fontSize = 12.sp,
                                        )
                                    } else {
                                        TextButton(
                                            onClick = { sendCode(email) },
                                            enabled = !loading,
                                            contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 10.dp),
                                        ) {
                                            Text(
                                                text = "Отправить код повторно",
                                                color = RmOrange,
                                                fontWeight = FontWeight.Bold,
                                                fontSize = 12.sp,
                                            )
                                        }
                                    }
                                }
                            }
                        } else {
                            RmTextField(
                                value = email,
                                onValueChange = { email = it },
                                placeholder = "Email",
                                modifier = Modifier.fillMaxWidth(),
                                leadingIcon = Icons.Rounded.Email,
                                keyboardOptions = KeyboardOptions(
                                    keyboardType = KeyboardType.Email,
                                    imeAction = ImeAction.Next,
                                ),
                            )
                            Spacer(Modifier.height(10.dp))
                            RmTextField(
                                value = password,
                                onValueChange = { password = it },
                                placeholder = "Пароль",
                                modifier = Modifier.fillMaxWidth(),
                                leadingIcon = Icons.Rounded.Lock,
                                visualTransformation = if (passwordVisible) {
                                    VisualTransformation.None
                                } else {
                                    PasswordVisualTransformation()
                                },
                                trailingIcon = {
                                    RmIconButton(onClick = { passwordVisible = !passwordVisible }) {
                                        Icon(
                                            imageVector = if (passwordVisible) Icons.Rounded.VisibilityOff else Icons.Rounded.Visibility,
                                            contentDescription = if (passwordVisible) "Скрыть пароль" else "Показать пароль",
                                            tint = RmTextSub,
                                            modifier = Modifier.size(19.dp),
                                        )
                                    }
                                },
                                keyboardOptions = KeyboardOptions(
                                    keyboardType = KeyboardType.Password,
                                    imeAction = ImeAction.Done,
                                ),
                            )
                            Spacer(Modifier.height(16.dp))
                            PrimaryPillButton(
                                text = "Войти",
                                onClick = {
                                    if (email.isBlank() || password.isBlank()) {
                                        error = "Введите email и пароль"
                                    } else {
                                        loading = true
                                        error = null
                                        scope.launch {
                                            runCatching { container.auth.login(email.trim(), password) }
                                                .onSuccess {
                                                    container.auth.rememberEmail(email.trim())
                                                    onDismiss()
                                                }
                                                .onFailure { error = it.message ?: "Ошибка входа" }
                                            loading = false
                                        }
                                    }
                                },
                                enabled = email.isNotBlank() && password.isNotBlank(),
                                loading = loading,
                                modifier = Modifier.fillMaxWidth(),
                            )
                        }

                        if (vkEnabled) {
                            Spacer(Modifier.height(18.dp))
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Box(
                                    modifier = Modifier
                                        .weight(1f)
                                        .height(1.dp)
                                        .background(RmBorder),
                                )
                                Text(
                                    text = "или",
                                    color = RmTextSub,
                                    fontSize = 12.sp,
                                    modifier = Modifier.padding(horizontal = 10.dp),
                                )
                                Box(
                                    modifier = Modifier
                                        .weight(1f)
                                        .height(1.dp)
                                        .background(RmBorder),
                                )
                            }
                            Spacer(Modifier.height(12.dp))
                            Button(
                                onClick = { showVk = true },
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(48.dp),
                                shape = CircleShape,
                                colors = ButtonDefaults.buttonColors(
                                    containerColor = VkBlue,
                                    contentColor = Color.White,
                                ),
                            ) {
                                Text("Войти через ВКонтакте", fontWeight = FontWeight.Bold, fontSize = 14.sp)
                            }
                        }

                        Spacer(Modifier.height(10.dp))
                        Box(modifier = Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                            TextButton(
                                onClick = {
                                    mode = if (mode == AuthMode.CODE) AuthMode.PASSWORD else AuthMode.CODE
                                    step = CodeStep.EMAIL
                                    error = null
                                    success = null
                                },
                                contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 10.dp),
                            ) {
                                Text(
                                    text = if (mode == AuthMode.CODE) "Войти по паролю" else "Войти по коду на почту",
                                    color = if (mode == AuthMode.CODE) RmTextSub else RmOrange,
                                    fontSize = 13.sp,
                                    fontWeight = FontWeight.Bold,
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

@SuppressLint("SetJavaScriptEnabled")
@Composable
private fun VkLoginScreen(
    container: AppContainer,
    onClose: () -> Unit,
    onSuccess: () -> Unit,
) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(RmBg)
            .systemBarsPadding(),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 4.dp, vertical = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            RmIconButton(onClick = onClose) {
                Icon(Icons.AutoMirrored.Rounded.ArrowBack, contentDescription = "Назад", tint = RmText)
            }
            Text(
                text = "Вход через ВКонтакте",
                color = RmText,
                fontWeight = FontWeight.Bold,
                fontSize = 17.sp,
                modifier = Modifier.weight(1f),
            )
            TextButton(
                onClick = {
                    container.auth.importWebViewSession()
                    onSuccess()
                },
            ) {
                Text(
                    text = "Готово",
                    color = RmOrange,
                    fontWeight = FontWeight.Bold,
                    fontSize = 14.sp,
                )
            }
        }
        AndroidView(
            modifier = Modifier
                .fillMaxSize()
                .navigationBarsPadding(),
            factory = { context ->
                WebView(context).apply {
                    settings.javaScriptEnabled = true
                    settings.domStorageEnabled = true
                    CookieManager.getInstance().setAcceptCookie(true)
                    CookieManager.getInstance().setAcceptThirdPartyCookies(this, true)
                    webViewClient = object : WebViewClient() {
                        override fun onPageStarted(view: WebView?, url: String?, favicon: Bitmap?) {
                            super.onPageStarted(view, url, favicon)
                        }

                        override fun onPageFinished(view: WebView?, url: String?) {
                            super.onPageFinished(view, url)
                            val uri = url?.let(Uri::parse)
                            val host = uri?.host.orEmpty()
                            val path = uri?.path.orEmpty()
                            if (host == "www.radiomedved.ru" && (path.isBlank() || path == "/")) {
                                container.auth.importWebViewSession()
                                onSuccess()
                            }
                        }
                    }
                    loadUrl(container.api.vkLoginUrl)
                }
            },
        )
    }
}
