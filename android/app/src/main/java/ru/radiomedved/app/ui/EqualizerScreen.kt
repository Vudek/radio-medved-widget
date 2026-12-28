package ru.radiomedved.app.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.horizontalScroll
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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import ru.radiomedved.app.AppContainer
import ru.radiomedved.app.audio.EQ_BAND_LABELS
import ru.radiomedved.app.audio.EQ_BANDS
import ru.radiomedved.app.audio.EQ_MAX_DB
import ru.radiomedved.app.audio.EQ_MIN_DB
import ru.radiomedved.app.audio.EQ_PREAMP_MAX_DB
import ru.radiomedved.app.audio.EQ_PREAMP_MIN_DB
import ru.radiomedved.app.audio.EQ_PRESETS
import ru.radiomedved.app.ui.theme.RmBorder
import ru.radiomedved.app.ui.theme.RmFillMedium
import ru.radiomedved.app.ui.theme.RmFillStrong
import ru.radiomedved.app.ui.theme.RmOnOrange
import ru.radiomedved.app.ui.theme.RmOrange
import ru.radiomedved.app.ui.theme.RmOrangeLight
import ru.radiomedved.app.ui.theme.RmText
import ru.radiomedved.app.ui.theme.RmTextSub
import java.util.Locale

@Composable
fun EqualizerScreen(container: AppContainer, navController: NavController) {
    val state by container.equalizer.state.collectAsStateWithLifecycle()
    val playback by container.playback.state.collectAsStateWithLifecycle()
    val window = LocalRmWindowInfo.current
    val useScrollableBands = LocalDensity.current.fontScale > 1.3f

    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(bottom = 28.dp),
    ) {
        item {
            ScreenHeader(
                title = "Эквалайзер",
                subtitle = "10-полосный DSP",
                onBack = { navController.popBackStack() },
                actions = {
                    SecondaryPillButton(
                        text = "Сброс",
                        icon = Icons.Rounded.Refresh,
                        onClick = { container.equalizer.reset() },
                    )
                },
            )
        }
        item {
            RmCard(
                modifier = Modifier
                    .padding(horizontal = 16.dp)
                    .fillMaxWidth(),
                contentPadding = 16.dp,
            ) {
                Column {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Box(
                            modifier = Modifier
                                .size(46.dp)
                                .clip(RoundedCornerShape(14.dp))
                                .background(Brush.linearGradient(listOf(RmOrange, RmOrangeLight))),
                            contentAlignment = Alignment.Center,
                        ) {
                            Icon(Icons.Rounded.Tune, contentDescription = null, tint = RmOnOrange, modifier = Modifier.size(24.dp))
                        }
                        Spacer(Modifier.width(12.dp))
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = if (state.enabled) "Эквалайзер включён" else "Эквалайзер выключен",
                                color = RmText,
                                fontWeight = FontWeight.ExtraBold,
                                fontSize = 17.sp,
                            )
                            Text(
                                text = "Обработка звука в реальном времени для эфира, подкастов и превью",
                                color = RmTextSub,
                                fontSize = 12.sp,
                                lineHeight = 16.sp,
                            )
                        }
                        Switch(
                            checked = state.enabled,
                            onCheckedChange = { container.equalizer.setEnabled(it) },
                            modifier = Modifier
                                .rmFocusRing(CircleShape)
                                .semantics {
                                    contentDescription = "Эквалайзер"
                                },
                            colors = SwitchDefaults.colors(
                                checkedThumbColor = RmOnOrange,
                                checkedTrackColor = RmOrange,
                                uncheckedThumbColor = RmTextSub,
                                uncheckedTrackColor = RmFillMedium,
                                uncheckedBorderColor = RmBorder,
                            ),
                        )
                    }
                    if (playback.mediaId != null) {
                        Spacer(Modifier.height(12.dp))
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Box(
                                modifier = Modifier
                                    .size(7.dp)
                                    .clip(CircleShape)
                                    .background(if (playback.isPlaying) RmOrange else RmTextSub),
                            )
                            Spacer(Modifier.width(7.dp))
                            Text(
                                text = if (playback.isPlaying) {
                                    "Сейчас играет: ${playback.title.ifBlank { "эфир" }}"
                                } else {
                                    "Плеер на паузе"
                                },
                                color = RmTextSub,
                                fontSize = 12.sp,
                                maxLines = 1,
                            )
                        }
                    }
                }
            }
        }
        item {
            Spacer(Modifier.height(16.dp))
            SectionTitle(
                title = "Пресеты",
                modifier = Modifier.padding(horizontal = 16.dp),
            )
            Spacer(Modifier.height(4.dp))
            LazyRow(
                modifier = Modifier.fillMaxWidth(),
                contentPadding = PaddingValues(horizontal = 16.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                items(EQ_PRESETS, key = { it.name }) { preset ->
                    val selected = state.preset == preset.name &&
                        state.gains == preset.gains &&
                        kotlin.math.abs(state.preampDb - preset.preampDb) < 0.01f
                    ChipButton(
                        text = preset.name,
                        selected = selected,
                        onClick = { container.equalizer.applyPreset(preset) },
                    )
                }
            }
            if (state.preset == "Custom") {
                Spacer(Modifier.height(2.dp))
                Text(
                    text = "Пользовательская настройка",
                    color = RmOrange,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier.padding(horizontal = 20.dp),
                )
            }
        }
        item {
            Spacer(Modifier.height(12.dp))
            RmCard(
                modifier = Modifier
                    .padding(horizontal = 12.dp)
                    .fillMaxWidth(),
                contentPadding = 10.dp,
            ) {
                Column {
                    if (useScrollableBands) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .horizontalScroll(rememberScrollState())
                                .padding(horizontal = 4.dp),
                            horizontalArrangement = Arrangement.spacedBy(4.dp),
                        ) {
                            EQ_BAND_LABELS.forEachIndexed { index, label ->
                                EqBandColumn(
                                    label = label,
                                    value = state.gains.getOrElse(index) { 0f },
                                    onChange = { container.equalizer.setBand(index, it) },
                                    modifier = Modifier.width(54.dp),
                                )
                            }
                        }
                    } else {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 4.dp),
                            horizontalArrangement = Arrangement.SpaceBetween,
                        ) {
                            EQ_BAND_LABELS.forEachIndexed { index, label ->
                                EqBandColumn(
                                    label = label,
                                    value = state.gains.getOrElse(index) { 0f },
                                    onChange = { container.equalizer.setBand(index, it) },
                                    modifier = Modifier.weight(1f),
                                )
                            }
                        }
                    }
                    Spacer(Modifier.height(10.dp))
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            text = "Предусилитель",
                            color = RmTextSub,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.SemiBold,
                            modifier = Modifier.width(98.dp),
                        )
                        Slider(
                            value = state.preampDb,
                            onValueChange = { container.equalizer.setPreamp(it) },
                            valueRange = EQ_PREAMP_MIN_DB..EQ_PREAMP_MAX_DB,
                            modifier = Modifier
                                .weight(1f)
                                .rmFocusRing(RoundedCornerShape(12.dp))
                                .rmSliderKeys(
                                    value = state.preampDb,
                                    range = EQ_PREAMP_MIN_DB..EQ_PREAMP_MAX_DB,
                                    step = 0.5f,
                                    onChange = { container.equalizer.setPreamp(it) },
                                )
                                .semantics { contentDescription = "Предусилитель" },
                            colors = SliderDefaults.colors(
                                thumbColor = RmOrange,
                                activeTrackColor = RmOrange,
                                inactiveTrackColor = RmFillStrong,
                            ),
                        )
                        Text(
                            text = formatDb(state.preampDb),
                            color = RmText,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Bold,
                            textAlign = TextAlign.End,
                            modifier = Modifier.width(48.dp),
                        )
                    }
                }
            }
        }
        item {
            Spacer(Modifier.height(14.dp))
            Column(modifier = Modifier.padding(horizontal = 16.dp)) {
                Text(
                    text = "Полосы: ${EQ_BANDS.joinToString(" / ")} Гц. Настройки сохраняются на устройстве и применяются ко всем аудиопотокам приложения.",
                    color = RmTextSub,
                    fontSize = 11.sp,
                    lineHeight = 16.sp,
                )
            }
        }
    }
}

@Composable
private fun EqBandColumn(
    label: String,
    value: Float,
    onChange: (Float) -> Unit,
    modifier: Modifier = Modifier,
) {
    val valueText = formatDb(value)
    val isTv = LocalRmWindowInfo.current.isTv
    Column(
        modifier = modifier,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(
            text = valueText,
            color = if (kotlin.math.abs(value) > 0.05f) RmOrange else RmTextSub,
            fontSize = 11.sp,
            fontWeight = FontWeight.Bold,
            maxLines = 1,
        )
        Spacer(Modifier.height(4.dp))
        VerticalEqSlider(
            value = value,
            range = EQ_MIN_DB..EQ_MAX_DB,
            label = label,
            valueText = valueText,
            onChange = onChange,
            modifier = Modifier
                .fillMaxWidth()
                .height(if (isTv) 224.dp else 176.dp),
        )
        Spacer(Modifier.height(6.dp))
        Text(
            text = label,
            color = RmTextSub,
            fontSize = 11.sp,
            fontWeight = FontWeight.SemiBold,
            maxLines = 1,
        )
    }
}

private fun formatDb(value: Float): String {
    val rounded = if (kotlin.math.abs(value) < 0.05f) 0f else value
    return String.format(Locale.US, "%+.1f", rounded)
}

@Composable
private fun VerticalEqSlider(
    value: Float,
    range: ClosedFloatingPointRange<Float>,
    label: String,
    valueText: String,
    onChange: (Float) -> Unit,
    modifier: Modifier = Modifier,
) {
    var heightPx by remember { mutableFloatStateOf(1f) }
    val currentRange by rememberUpdatedState(range)
    val currentOnChange by rememberUpdatedState(onChange)
    val fraction = ((value - range.start) / (range.endInclusive - range.start)).coerceIn(0f, 1f)
    val accent = RmOrange
    val onAccent = RmOnOrange
    val trackColor = RmFillStrong

    fun updateFromY(y: Float) {
        val usableHeight = (heightPx - 16f).coerceAtLeast(1f)
        val ratio = 1f - ((y - 8f) / usableHeight).coerceIn(0f, 1f)
        val span = currentRange.endInclusive - currentRange.start
        currentOnChange(currentRange.start + ratio * span)
    }

    Box(
        modifier = modifier
            .onSizeChanged { heightPx = it.height.toFloat() }
            .rmFocusRing(RoundedCornerShape(12.dp))
            .onPreviewKeyEvent { event ->
                if (event.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                val delta = when (event.key) {
                    Key.DirectionUp, Key.DirectionRight -> 0.5f
                    Key.DirectionDown, Key.DirectionLeft -> -0.5f
                    else -> 0f
                }
                if (delta == 0f) return@onPreviewKeyEvent false
                currentOnChange(adjustEqualizerValue(value, delta, range.start, range.endInclusive))
                true
            }
            .focusable()
            .semantics {
                contentDescription = "Полоса $label"
                stateDescription = "$valueText дБ"
                progressBarRangeInfo = ProgressBarRangeInfo(value, range)
                setProgress { target ->
                    currentOnChange(target)
                    true
                }
            }
            .pointerInput(Unit) {
                detectTapGestures { offset -> updateFromY(offset.y) }
            }
            .pointerInput(Unit) {
                detectDragGestures { change, _ ->
                    change.consume()
                    updateFromY(change.position.y)
                }
            },
        contentAlignment = Alignment.Center,
    ) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val cx = size.width / 2f
            val top = 8.dp.toPx()
            val bottom = size.height - 8.dp.toPx()
            val trackWidth = 5.dp.toPx()
            val radius = CornerRadius(trackWidth / 2f, trackWidth / 2f)
            drawRoundRect(
                color = trackColor,
                topLeft = Offset(cx - trackWidth / 2f, top),
                size = Size(trackWidth, bottom - top),
                cornerRadius = radius,
            )
            val y = bottom - fraction * (bottom - top)
            val zeroFraction = ((0f - range.start) / (range.endInclusive - range.start)).coerceIn(0f, 1f)
            val zeroY = bottom - zeroFraction * (bottom - top)
            val activeTop = minOf(y, zeroY)
            val activeBottom = maxOf(y, zeroY)
            if (activeBottom - activeTop > 1f) {
                drawRoundRect(
                    color = accent,
                    topLeft = Offset(cx - trackWidth / 2f, activeTop),
                    size = Size(trackWidth, activeBottom - activeTop),
                    cornerRadius = radius,
                )
            }
            drawCircle(
                color = accent,
                radius = 7.dp.toPx(),
                center = Offset(cx, y),
            )
            drawCircle(
                color = onAccent,
                radius = 2.5.dp.toPx(),
                center = Offset(cx, y),
            )
        }
    }
}
