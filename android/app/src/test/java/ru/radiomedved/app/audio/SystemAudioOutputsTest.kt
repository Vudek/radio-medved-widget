package ru.radiomedved.app.audio

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SystemAudioOutputsTest {
    @Test
    fun mapsAndroidOutputTypesToKindsAndLabels() {
        assertEquals(SystemAudioOutputKind.BLUETOOTH_A2DP, SystemAudioOutputs.kindForType(8))
        assertEquals(SystemAudioOutputKind.BLUETOOTH_SCO, SystemAudioOutputs.kindForType(7))
        assertEquals(SystemAudioOutputKind.BLUETOOTH_LE, SystemAudioOutputs.kindForType(27))
        assertEquals(SystemAudioOutputKind.USB, SystemAudioOutputs.kindForType(11))
        assertEquals(SystemAudioOutputKind.USB, SystemAudioOutputs.kindForType(22))
        assertEquals(SystemAudioOutputKind.WIRED, SystemAudioOutputs.kindForType(3))
        assertEquals(SystemAudioOutputKind.WIRED, SystemAudioOutputs.kindForType(4))
        assertEquals(SystemAudioOutputKind.HDMI, SystemAudioOutputs.kindForType(9))
        assertEquals(SystemAudioOutputKind.BUILTIN, SystemAudioOutputs.kindForType(2))
        assertEquals(SystemAudioOutputKind.OTHER, SystemAudioOutputs.kindForType(99))
        assertTrue(SystemAudioOutputs.labelForType(8).contains("Bluetooth"))
        assertTrue(SystemAudioOutputs.labelForType(3).isNotBlank())
        assertEquals("Системный вывод", SystemAudioOutputs.labelForType(99))
    }

    @Test
    fun relevantTypesAndDisplayNames() {
        assertTrue(SystemAudioOutputs.isRelevantType(8))
        assertTrue(SystemAudioOutputs.isRelevantType(3))
        assertTrue(SystemAudioOutputs.isRelevantType(11))
        assertTrue(SystemAudioOutputs.isRelevantType(2))
        assertFalse(SystemAudioOutputs.isRelevantType(14))
        assertFalse(SystemAudioOutputs.isRelevantType(17))
        assertFalse(SystemAudioOutputs.isRelevantType(0))
        assertEquals("Pixel Buds", SystemAudioOutputs.displayName("  Pixel Buds ", 8))
        assertEquals(SystemAudioOutputs.labelForType(8), SystemAudioOutputs.displayName("   ", 8))
        assertEquals(SystemAudioOutputs.labelForType(11), SystemAudioOutputs.displayName(null, 11))
    }

    @Test
    fun outputsAreSortedBluetoothUsbWiredHdmiBuiltin() {
        val outputs = listOf(
            SystemAudioOutput(1, "Динамик", "Динамик устройства", SystemAudioOutputKind.BUILTIN),
            SystemAudioOutput(2, "HDMI TV", "HDMI-аудио", SystemAudioOutputKind.HDMI),
            SystemAudioOutput(3, "Наушники", "Проводная гарнитура", SystemAudioOutputKind.WIRED),
            SystemAudioOutput(4, "USB DAC", "USB-аудио", SystemAudioOutputKind.USB),
            SystemAudioOutput(5, "Колонка", "Bluetooth (A2DP)", SystemAudioOutputKind.BLUETOOTH_A2DP),
        )
        val sorted = SystemAudioOutputs.sortOutputs(outputs)
        assertEquals(listOf(5, 4, 3, 2, 1), sorted.map { it.id })
        assertTrue(sorted.first().isBluetooth)
        assertFalse(sorted.first { it.id == 3 }.isBluetooth)
        val twoBluetooth = SystemAudioOutputs.sortOutputs(
            listOf(
                SystemAudioOutput(9, "Яндекс Станция", "Bluetooth (A2DP)", SystemAudioOutputKind.BLUETOOTH_A2DP),
                SystemAudioOutput(8, "Buds", "Bluetooth LE", SystemAudioOutputKind.BLUETOOTH_LE),
            ),
        )
        assertEquals(listOf(8, 9), twoBluetooth.map { it.id })
        assertTrue(twoBluetooth.all { it.isBluetooth })
    }
}
