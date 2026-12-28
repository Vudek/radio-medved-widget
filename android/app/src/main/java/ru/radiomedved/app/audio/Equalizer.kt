package ru.radiomedved.app.audio

import android.content.Context
import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.util.UnstableApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin

val EQ_BANDS = listOf(32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000)
val EQ_BAND_LABELS = listOf("32", "64", "125", "250", "500", "1K", "2K", "4K", "8K", "16K")
const val EQ_MIN_DB = -12f
const val EQ_MAX_DB = 12f
const val EQ_PREAMP_MIN_DB = -12f
const val EQ_PREAMP_MAX_DB = 6f

data class EqualizerSettings(
    val enabled: Boolean = false,
    val gains: List<Float> = List(EQ_BANDS.size) { 0f },
    val preampDb: Float = 0f,
    val preset: String = "Flat",
)

data class EqualizerPreset(val name: String, val gains: List<Float>, val preampDb: Float = 0f)

val EQ_PRESETS = listOf(
    EqualizerPreset("Flat", List(10) { 0f }),
    EqualizerPreset("Bass Boost", listOf(7f, 6f, 4.5f, 2f, 0f, 0f, 0f, 0f, 0f, 0f), -2f),
    EqualizerPreset("Club", listOf(4f, 3f, 2f, 0f, 0f, 2f, 3f, 4f, 4f, 3f), -1f),
    EqualizerPreset("Electronic", listOf(5f, 4f, 1f, 0f, -1f, 1f, 2f, 4f, 5f, 4f), -1f),
    EqualizerPreset("Pop", listOf(-1f, 1f, 3f, 4f, 2f, 0f, -1f, -1f, 0f, 1f)),
    EqualizerPreset("Rock", listOf(5f, 4f, 2f, 0f, -1f, 1f, 3f, 4f, 5f, 4f), -1f),
    EqualizerPreset("Vocal", listOf(-2f, -1f, 0f, 2f, 5f, 5f, 3f, 1f, 0f, -1f)),
    EqualizerPreset("Acoustic", listOf(3f, 2f, 1f, 1f, 2f, 2f, 3f, 3f, 2f, 2f)),
    EqualizerPreset("Lo-fi", listOf(2f, 3f, 4f, 2f, 0f, -3f, -4f, -5f, -6f, -7f)),
)

val EQ_PRESET_NAMES: Set<String> = (EQ_PRESETS.map { it.name } + "Custom").toSet()

class EqualizerRepository(context: Context) {
    private val prefs = context.applicationContext.getSharedPreferences("rm_equalizer", Context.MODE_PRIVATE)
    private val _state = MutableStateFlow(load())
    val state: StateFlow<EqualizerSettings> = _state.asStateFlow()

    /** Called only for local user equalizer mutations (LAN sync dirty hook). */
    var onLocalChange: (() -> Unit)? = null

    private fun normalize(settings: EqualizerSettings): EqualizerSettings {
        val gains = List(EQ_BANDS.size) { index ->
            val raw = settings.gains.getOrNull(index) ?: 0f
            if (raw.isFinite()) raw.coerceIn(EQ_MIN_DB, EQ_MAX_DB) else 0f
        }
        val preamp = if (settings.preampDb.isFinite()) {
            settings.preampDb.coerceIn(EQ_PREAMP_MIN_DB, EQ_PREAMP_MAX_DB)
        } else {
            0f
        }
        val preset = if (settings.preset in EQ_PRESET_NAMES) settings.preset else "Custom"
        return EqualizerSettings(
            enabled = settings.enabled,
            gains = gains,
            preampDb = preamp,
            preset = preset,
        )
    }

    private fun load(): EqualizerSettings {
        val gainsRaw = prefs.getString("gains", null)
        val gains = gainsRaw?.split(',')?.mapNotNull { it.toFloatOrNull() }
            ?.takeIf { it.size == EQ_BANDS.size }
            ?: List(EQ_BANDS.size) { 0f }
        return normalize(
            EqualizerSettings(
                enabled = prefs.getBoolean("enabled", false),
                gains = gains,
                preampDb = prefs.getFloat("preamp", 0f),
                preset = prefs.getString("preset", "Flat") ?: "Flat",
            ),
        )
    }

    private fun persist(settings: EqualizerSettings) {
        prefs.edit()
            .putBoolean("enabled", settings.enabled)
            .putString("gains", settings.gains.joinToString(","))
            .putFloat("preamp", settings.preampDb)
            .putString("preset", settings.preset)
            .apply()
    }

    private fun update(
        notifyLocal: Boolean = true,
        transform: (EqualizerSettings) -> EqualizerSettings,
    ) {
        val next = transform(_state.value)
        if (next == _state.value) return
        _state.value = next
        persist(next)
        if (notifyLocal) onLocalChange?.invoke()
    }

    fun setEnabled(enabled: Boolean) = update { it.copy(enabled = enabled) }

    fun setBand(index: Int, value: Float) = update { current ->
        val gains = current.gains.toMutableList()
        if (index in gains.indices) gains[index] = value.coerceIn(EQ_MIN_DB, EQ_MAX_DB)
        current.copy(gains = gains, preset = "Custom")
    }

    fun setPreamp(value: Float) = update { current ->
        val clamped = value.coerceIn(EQ_PREAMP_MIN_DB, EQ_PREAMP_MAX_DB)
        if (clamped == current.preampDb) {
            current
        } else {
            current.copy(preampDb = clamped, preset = "Custom")
        }
    }

    fun applyPreset(preset: EqualizerPreset) = update {
        it.copy(enabled = true, gains = preset.gains, preampDb = preset.preampDb, preset = preset.name)
    }

    fun reset() = update { EqualizerSettings() }

    /** Quiet remote LAN update: updates/persists state without marking local dirty. */
    fun applyRemote(settings: EqualizerSettings) {
        update(notifyLocal = false) { normalize(settings) }
    }
}

/** Transposed direct-form II biquad peaking filter. */
private class Biquad {
    var b0 = 1f
    var b1 = 0f
    var b2 = 0f
    var a1 = 0f
    var a2 = 0f
    private var z1 = 0f
    private var z2 = 0f

    fun setPeaking(sampleRate: Int, frequency: Float, gainDb: Float, q: Float = 1.41f) {
        val a = 10f.pow(gainDb / 40f)
        val w0 = 2.0 * PI * frequency.toDouble() / sampleRate.toDouble()
        val alpha = sin(w0) / (2.0 * q.toDouble())
        val cosW0 = cos(w0)
        val a0 = 1.0 + alpha / a
        b0 = ((1.0 + alpha * a) / a0).toFloat()
        b1 = ((-2.0 * cosW0) / a0).toFloat()
        b2 = ((1.0 - alpha * a) / a0).toFloat()
        a1 = ((-2.0 * cosW0) / a0).toFloat()
        a2 = ((1.0 - alpha / a) / a0).toFloat()
        clear()
    }

    fun setFlat() {
        b0 = 1f
        b1 = 0f
        b2 = 0f
        a1 = 0f
        a2 = 0f
        clear()
    }

    fun clear() {
        z1 = 0f
        z2 = 0f
    }

    fun process(x: Float): Float {
        val y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2
        z2 = b2 * x - a2 * y
        return y
    }
}

/** Custom 10-band graphic equalizer implemented as a Media3 AudioProcessor (16-bit PCM). */
@androidx.annotation.OptIn(UnstableApi::class)
class EqualizerAudioProcessor : BaseAudioProcessor() {
    @Volatile
    private var settings = EqualizerSettings()
    @Volatile
    private var settingsRevision = 0L

    private var appliedRevision = -1L
    private var sampleRate = 48_000
    private var channelCount = 2
    private var bytesPerFrame = 4
    private var filters = Array(2) { Array(EQ_BANDS.size) { Biquad() } }

    fun updateSettings(newSettings: EqualizerSettings) {
        settings = newSettings
        settingsRevision += 1
    }

    override fun onConfigure(inputAudioFormat: AudioProcessor.AudioFormat): AudioProcessor.AudioFormat {
        if (inputAudioFormat.encoding != C.ENCODING_PCM_16BIT) {
            return AudioProcessor.AudioFormat.NOT_SET
        }
        sampleRate = inputAudioFormat.sampleRate.coerceAtLeast(8_000)
        channelCount = inputAudioFormat.channelCount.coerceIn(1, 8)
        bytesPerFrame = channelCount * 2
        filters = Array(channelCount) { Array(EQ_BANDS.size) { Biquad() } }
        appliedRevision = -1L
        return inputAudioFormat
    }

    override fun isActive(): Boolean = super.isActive()

    private fun updateCoefficientsIfNeeded() {
        val currentSettings = settings
        val revision = settingsRevision
        if (appliedRevision == revision) return
        appliedRevision = revision
        val gains = currentSettings.gains
        for (channel in 0 until channelCount) {
            for (band in EQ_BANDS.indices) {
                val gain = gains.getOrElse(band) { 0f }
                if (!currentSettings.enabled || kotlin.math.abs(gain) < 0.05f) {
                    filters[channel][band].setFlat()
                } else {
                    filters[channel][band].setPeaking(sampleRate, EQ_BANDS[band].toFloat(), gain)
                }
            }
        }
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        if (!inputBuffer.hasRemaining()) return
        val remaining = inputBuffer.remaining()
        val output = replaceOutputBuffer(remaining)
        val currentSettings = settings
        if (!currentSettings.enabled) {
            output.put(inputBuffer)
            output.flip()
            return
        }
        updateCoefficientsIfNeeded()
        val inputOrder = inputBuffer.order()
        val outputOrder = output.order()
        inputBuffer.order(ByteOrder.LITTLE_ENDIAN)
        output.order(ByteOrder.LITTLE_ENDIAN)
        val preamp = 10f.pow(currentSettings.preampDb / 20f)
        val usable = remaining - (remaining % bytesPerFrame)
        var processed = 0
        while (processed < usable) {
            for (channel in 0 until channelCount) {
                var sample = inputBuffer.short.toFloat() / 32768f
                for (band in EQ_BANDS.indices) {
                    sample = filters[channel][band].process(sample)
                }
                sample *= preamp
                if (sample > 1f) sample = 1f
                if (sample < -1f) sample = -1f
                output.putShort((sample * 32767f).roundToInt().coerceIn(-32768, 32767).toShort())
            }
            processed += bytesPerFrame
        }
        // Consume any unexpected trailing bytes so the pipeline never stalls.
        while (inputBuffer.hasRemaining()) output.put(inputBuffer.get())
        inputBuffer.order(inputOrder)
        output.order(outputOrder)
        output.flip()
    }

    override fun onFlush() {
        for (channel in 0 until channelCount) {
            for (band in EQ_BANDS.indices) filters[channel][band].clear()
        }
        appliedRevision = -1L
    }

    override fun onReset() {
        onFlush()
    }
}
