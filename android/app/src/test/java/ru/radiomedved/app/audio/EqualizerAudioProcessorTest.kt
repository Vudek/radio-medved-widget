package ru.radiomedved.app.audio

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.sin
import kotlin.math.sqrt

class EqualizerAudioProcessorTest {
    private fun configure(processor: EqualizerAudioProcessor) {
        val format = AudioProcessor.AudioFormat(48_000, 2, C.ENCODING_PCM_16BIT)
        processor.configure(format)
        processor.flush()
    }

    private fun sineInput(frames: Int = 1200, amplitude: Float = 0.2f, frequency: Float = 1000f): ByteBuffer {
        val buffer = ByteBuffer.allocateDirect(frames * 2 * 2).order(ByteOrder.LITTLE_ENDIAN)
        for (i in 0 until frames) {
            val value = (sin(2.0 * PI * frequency * i / 48_000.0).toFloat() * amplitude * 32767f).toInt().toShort()
            buffer.putShort(value)
            buffer.putShort(value)
        }
        buffer.flip()
        return buffer
    }

    private fun rms(samples: ShortArray, from: Int, to: Int): Double {
        var sum = 0.0
        var count = 0
        for (i in from until to) {
            val value = samples[i] / 32768.0
            sum += value * value
            count += 1
        }
        return sqrt(sum / count.coerceAtLeast(1))
    }

    private fun process(processor: EqualizerAudioProcessor, input: ByteBuffer): ShortArray {
        processor.queueInput(input)
        val output = processor.getOutput()
        val bytes = ByteArray(output.remaining())
        output.get(bytes)
        val buffer = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
        val samples = ShortArray(bytes.size / 2)
        for (i in samples.indices) samples[i] = buffer.short
        return samples
    }

    @Test
    fun disabledProcessorIsBitExactPassThrough() {
        val processor = EqualizerAudioProcessor()
        configure(processor)
        processor.updateSettings(EqualizerSettings(enabled = false, gains = List(10) { 6f }))
        val input = sineInput()
        val expected = ByteArray(input.remaining())
        input.duplicate().get(expected)
        val output = process(processor, input)
        val outputBytes = ByteBuffer.allocate(output.size * 2).order(ByteOrder.LITTLE_ENDIAN)
        output.forEach { outputBytes.putShort(it) }
        assertEquals(expected.toList(), outputBytes.array().toList())
    }

    @Test
    fun flatPresetIsNearlyTransparent() {
        val processor = EqualizerAudioProcessor()
        configure(processor)
        processor.updateSettings(EqualizerSettings(enabled = true, gains = List(10) { 0f }))
        val input = sineInput()
        val expected = ByteBuffer.allocate(input.remaining()).order(ByteOrder.LITTLE_ENDIAN)
        val duplicate = input.duplicate()
        while (duplicate.hasRemaining()) expected.put(duplicate.get())
        val output = process(processor, input)
        val expectedSamples = ShortArray(output.size)
        expected.flip()
        for (i in expectedSamples.indices) expectedSamples[i] = expected.short
        var maxDiff = 0
        for (i in output.indices) {
            maxDiff = maxOf(maxDiff, kotlin.math.abs(output[i].toInt() - expectedSamples[i].toInt()))
        }
        assertTrue("Flat EQ changed signal too much: maxDiff=$maxDiff", maxDiff <= 2)
    }

    @Test
    fun boostAtOneKilohertzIncreasesAmplitude() {
        val processor = EqualizerAudioProcessor()
        configure(processor)
        processor.updateSettings(
            EqualizerSettings(
                enabled = true,
                gains = listOf(0f, 0f, 0f, 0f, 0f, 6f, 0f, 0f, 0f, 0f),
            ),
        )
        val input = sineInput()
        val inputBytes = ByteArray(input.remaining())
        input.duplicate().get(inputBytes)
        val inputBuffer = ByteBuffer.wrap(inputBytes).order(ByteOrder.LITTLE_ENDIAN)
        val inputSamples = ShortArray(inputBytes.size / 2) { inputBuffer.short }
        val output = process(processor, input)
        val inputRms = rms(inputSamples, 400, inputSamples.size)
        val outputRms = rms(output, 400, output.size)
        assertTrue("Expected boosted signal: in=$inputRms out=$outputRms", outputRms > inputRms * 1.4)
    }
}
