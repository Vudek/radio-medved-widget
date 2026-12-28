package ru.radiomedved.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.OpenInNew
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.SystemUpdate
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import ru.radiomedved.app.ui.theme.RmGreen
import ru.radiomedved.app.ui.theme.RmOrange
import ru.radiomedved.app.ui.theme.RmText
import ru.radiomedved.app.ui.theme.RmTextMuted
import ru.radiomedved.app.ui.theme.RmTextSub
import ru.radiomedved.app.update.UPDATE_RELEASE_PAGE_URL
import ru.radiomedved.app.update.UpdatePhase
import ru.radiomedved.app.update.UpdatePolicy
import ru.radiomedved.app.update.UpdateUiState

@Composable
fun UpdateSection(
    state: UpdateUiState,
    onCheck: () -> Unit,
    onDownloadAndInstall: () -> Unit,
    onCancel: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    val isTv = LocalRmWindowInfo.current.isTv
    val release = state.release
    val releaseUrl = state.releaseUrl?.takeIf { it.isNotBlank() }
        ?: release?.releasePageUrl
        ?: UPDATE_RELEASE_PAGE_URL

    RmCard(
        modifier = modifier.fillMaxWidth(),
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
                        imageVector = Icons.Rounded.SystemUpdate,
                        contentDescription = null,
                        tint = RmOrange,
                        modifier = Modifier.size(20.dp),
                    )
                }
                Spacer(Modifier.width(12.dp))
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = "Обновление приложения",
                        color = RmText,
                        fontWeight = FontWeight.ExtraBold,
                        fontSize = 16.sp,
                        modifier = Modifier.semantics { heading() },
                    )
                    Text(
                        text = UpdatePolicy.currentVersionLabel(state.currentVersion),
                        color = RmTextSub,
                        fontSize = 12.sp,
                        lineHeight = 16.sp,
                    )
                }
            }
            Spacer(Modifier.height(12.dp))
            UpdateStatusBlock(state = state)
            Spacer(Modifier.height(10.dp))
            Text(
                text = UpdatePolicy.updateExplanation(),
                color = RmTextMuted,
                fontSize = 11.sp,
                lineHeight = 16.sp,
            )
            Spacer(Modifier.height(12.dp))
            UpdateActions(
                state = state,
                releaseUrl = releaseUrl,
                onCheck = onCheck,
                onDownloadAndInstall = onDownloadAndInstall,
                onCancel = onCancel,
                onOpenRelease = { openUrl(context, releaseUrl) },
            )
        }
    }
}

@Composable
private fun UpdateStatusBlock(state: UpdateUiState) {
    when (state.phase) {
        UpdatePhase.IDLE -> {
            Text(
                text = UpdatePolicy.checkIdleHint(),
                color = RmTextSub,
                fontSize = 13.sp,
                lineHeight = 18.sp,
            )
        }
        UpdatePhase.CHECKING -> {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .semantics { liveRegion = LiveRegionMode.Polite },
                verticalAlignment = Alignment.CenterVertically,
            ) {
                CircularProgressIndicator(
                    color = RmOrange,
                    strokeWidth = 2.dp,
                    modifier = Modifier.size(18.dp),
                )
                Spacer(Modifier.width(10.dp))
                Text(
                    text = "Проверка обновлений…",
                    color = RmText,
                    fontWeight = FontWeight.SemiBold,
                    fontSize = 13.sp,
                )
            }
        }
        UpdatePhase.AVAILABLE -> {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .semantics { liveRegion = LiveRegionMode.Polite },
            ) {
                Text(
                    text = UpdatePolicy.availableTitle(state.release?.versionName.orEmpty()),
                    color = RmText,
                    fontWeight = FontWeight.Bold,
                    fontSize = 14.sp,
                )
                Spacer(Modifier.height(3.dp))
                Text(
                    text = "Новая версия опубликована на GitHub. Её можно скачать и установить прямо из приложения.",
                    color = RmTextSub,
                    fontSize = 12.sp,
                    lineHeight = 17.sp,
                )
            }
        }
        UpdatePhase.DOWNLOADING -> {
            val progress = UpdatePolicy.progressPercent(state.bytesDownloaded, state.totalBytes)
            Column(modifier = Modifier.fillMaxWidth()) {
                Text(
                    text = UpdatePolicy.downloadProgressLabel(state.bytesDownloaded, state.totalBytes),
                    color = RmText,
                    fontWeight = FontWeight.SemiBold,
                    fontSize = 13.sp,
                )
                Spacer(Modifier.height(8.dp))
                RmProgressBar(
                    progress = if (progress != null) progress / 100f else 0f,
                    modifier = Modifier
                        .fillMaxWidth()
                        .semantics {
                            contentDescription = if (progress != null) {
                                "Загрузка обновления, $progress%"
                            } else {
                                "Загрузка обновления"
                            }
                        },
                )
            }
        }
        UpdatePhase.READY_TO_INSTALL -> {
            Text(
                text = state.message ?: UpdatePolicy.readyMessage(),
                color = RmText,
                fontSize = 13.sp,
                lineHeight = 18.sp,
                fontWeight = FontWeight.SemiBold,
                modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
            )
        }
        UpdatePhase.INSTALLING -> {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .semantics { liveRegion = LiveRegionMode.Polite },
                verticalAlignment = Alignment.CenterVertically,
            ) {
                CircularProgressIndicator(
                    color = RmOrange,
                    strokeWidth = 2.dp,
                    modifier = Modifier.size(18.dp),
                )
                Spacer(Modifier.width(10.dp))
                Text(
                    text = state.message ?: UpdatePolicy.installingMessage(),
                    color = RmText,
                    fontSize = 13.sp,
                    lineHeight = 18.sp,
                    fontWeight = FontWeight.SemiBold,
                )
            }
        }
        UpdatePhase.INSTALLED -> {
            SuccessBanner(
                message = state.message ?: UpdatePolicy.installedMessage(state.release?.versionName),
            )
        }
        UpdatePhase.UP_TO_DATE -> {
            Text(
                text = state.message ?: UpdatePolicy.upToDateMessage(),
                color = RmGreen,
                fontSize = 13.sp,
                lineHeight = 18.sp,
                fontWeight = FontWeight.SemiBold,
                modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
            )
        }
        UpdatePhase.ERROR -> {
            ErrorBanner(message = state.message ?: "Не удалось выполнить обновление.")
        }
    }
}

@Composable
private fun UpdateActions(
    state: UpdateUiState,
    releaseUrl: String,
    onCheck: () -> Unit,
    onDownloadAndInstall: () -> Unit,
    onCancel: () -> Unit,
    onOpenRelease: () -> Unit,
) {
    when (state.phase) {
        UpdatePhase.IDLE, UpdatePhase.UP_TO_DATE -> {
            PrimaryPillButton(
                text = "Проверить обновления",
                icon = Icons.Rounded.Refresh,
                onClick = onCheck,
                modifier = Modifier.fillMaxWidth(),
            )
        }
        UpdatePhase.CHECKING -> Unit
        UpdatePhase.AVAILABLE -> {
            PrimaryPillButton(
                text = "Скачать и установить",
                icon = Icons.Rounded.Download,
                onClick = onDownloadAndInstall,
                modifier = Modifier.fillMaxWidth(),
            )
            Spacer(Modifier.height(8.dp))
            SecondaryPillButton(
                text = "Открыть страницу релиза",
                icon = Icons.AutoMirrored.Rounded.OpenInNew,
                onClick = onOpenRelease,
                modifier = Modifier.fillMaxWidth(),
            )
        }
        UpdatePhase.DOWNLOADING -> {
            SecondaryPillButton(
                text = "Отмена",
                onClick = onCancel,
                modifier = Modifier.fillMaxWidth(),
            )
        }
        UpdatePhase.READY_TO_INSTALL, UpdatePhase.INSTALLING -> {
            SecondaryPillButton(
                text = "Открыть страницу релиза",
                icon = Icons.AutoMirrored.Rounded.OpenInNew,
                onClick = onOpenRelease,
                modifier = Modifier.fillMaxWidth(),
            )
        }
        UpdatePhase.INSTALLED -> Unit
        UpdatePhase.ERROR -> {
            if (state.release != null) {
                PrimaryPillButton(
                    text = "Повторить",
                    icon = Icons.Rounded.Refresh,
                    onClick = onDownloadAndInstall,
                    modifier = Modifier.fillMaxWidth(),
                )
            } else {
                PrimaryPillButton(
                    text = "Проверить обновления",
                    icon = Icons.Rounded.Refresh,
                    onClick = onCheck,
                    modifier = Modifier.fillMaxWidth(),
                )
            }
            Spacer(Modifier.height(8.dp))
            SecondaryPillButton(
                text = "Открыть страницу релиза",
                icon = Icons.AutoMirrored.Rounded.OpenInNew,
                onClick = onOpenRelease,
                modifier = Modifier.fillMaxWidth(),
            )
        }
    }
}
