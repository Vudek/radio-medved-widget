package ru.radiomedved.app.audio

import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.provider.Settings

enum class SystemAudioOutputKind {
    BLUETOOTH_A2DP,
    BLUETOOTH_SCO,
    BLUETOOTH_LE,
    USB,
    WIRED,
    HDMI,
    OTHER,
    BUILTIN,
}

data class SystemAudioOutput(
    val id: Int,
    val name: String,
    val typeLabel: String,
    val kind: SystemAudioOutputKind,
) {
    val isBluetooth: Boolean
        get() = kind == SystemAudioOutputKind.BLUETOOTH_A2DP ||
            kind == SystemAudioOutputKind.BLUETOOTH_SCO ||
            kind == SystemAudioOutputKind.BLUETOOTH_LE
}

/**
 * Read-only view of Android system audio outputs + safe system-settings intents.
 * Android does not expose a public API to switch A2DP/Bluetooth routing from an
 * app; the route is controlled by the system/media output switcher, so the UI
 * only lists connected outputs and opens system settings.
 */
object SystemAudioOutputs {
    // AudioDeviceInfo type values kept as stable ints so pure helpers are JVM-testable.
    private const val TYPE_BUILTIN_EARPIECE = 1
    private const val TYPE_BUILTIN_SPEAKER = 2
    private const val TYPE_WIRED_HEADSET = 3
    private const val TYPE_WIRED_HEADPHONES = 4
    private const val TYPE_LINE_ANALOG = 5
    private const val TYPE_LINE_DIGITAL = 6
    private const val TYPE_BLUETOOTH_SCO = 7
    private const val TYPE_BLUETOOTH_A2DP = 8
    private const val TYPE_HDMI = 9
    private const val TYPE_HDMI_ARC = 10
    private const val TYPE_USB_DEVICE = 11
    private const val TYPE_USB_ACCESSORY = 12
    private const val TYPE_DOCK = 13
    private const val TYPE_AUX_LINE = 19
    private const val TYPE_USB_HEADSET = 22
    private const val TYPE_BLE_HEADSET = 26
    private const val TYPE_BLE_SPEAKER = 27
    private const val TYPE_HDMI_EARC = 29

    fun kindForType(type: Int): SystemAudioOutputKind = when (type) {
        TYPE_BLUETOOTH_A2DP -> SystemAudioOutputKind.BLUETOOTH_A2DP
        TYPE_BLUETOOTH_SCO -> SystemAudioOutputKind.BLUETOOTH_SCO
        TYPE_BLE_HEADSET, TYPE_BLE_SPEAKER -> SystemAudioOutputKind.BLUETOOTH_LE
        TYPE_WIRED_HEADSET, TYPE_WIRED_HEADPHONES, TYPE_DOCK, TYPE_AUX_LINE -> SystemAudioOutputKind.WIRED
        TYPE_USB_DEVICE, TYPE_USB_ACCESSORY, TYPE_USB_HEADSET -> SystemAudioOutputKind.USB
        TYPE_HDMI, TYPE_HDMI_ARC, TYPE_HDMI_EARC -> SystemAudioOutputKind.HDMI
        TYPE_BUILTIN_EARPIECE, TYPE_BUILTIN_SPEAKER -> SystemAudioOutputKind.BUILTIN
        else -> SystemAudioOutputKind.OTHER
    }

    fun labelForType(type: Int): String = when (type) {
        TYPE_BLUETOOTH_A2DP -> "Bluetooth (A2DP)"
        TYPE_BLUETOOTH_SCO -> "Bluetooth-гарнитура (SCO)"
        TYPE_BLE_HEADSET, TYPE_BLE_SPEAKER -> "Bluetooth LE"
        TYPE_WIRED_HEADSET -> "Проводная гарнитура"
        TYPE_WIRED_HEADPHONES -> "Проводные наушники"
        TYPE_DOCK -> "Док-станция"
        TYPE_AUX_LINE -> "AUX / линейный выход"
        TYPE_USB_DEVICE -> "USB-аудио"
        TYPE_USB_ACCESSORY, TYPE_USB_HEADSET -> "USB-гарнитура"
        TYPE_HDMI, TYPE_HDMI_ARC, TYPE_HDMI_EARC -> "HDMI-аудио"
        TYPE_LINE_ANALOG, TYPE_LINE_DIGITAL -> "Линейный выход"
        TYPE_BUILTIN_SPEAKER -> "Динамик устройства"
        TYPE_BUILTIN_EARPIECE -> "Разговорный динамик"
        else -> "Системный вывод"
    }

    fun isRelevantType(type: Int): Boolean = when (type) {
        TYPE_BLUETOOTH_A2DP,
        TYPE_BLUETOOTH_SCO,
        TYPE_BLE_HEADSET,
        TYPE_BLE_SPEAKER,
        TYPE_WIRED_HEADSET,
        TYPE_WIRED_HEADPHONES,
        TYPE_USB_DEVICE,
        TYPE_USB_ACCESSORY,
        TYPE_USB_HEADSET,
        TYPE_HDMI,
        TYPE_HDMI_ARC,
        TYPE_HDMI_EARC,
        TYPE_LINE_ANALOG,
        TYPE_LINE_DIGITAL,
        TYPE_AUX_LINE,
        TYPE_DOCK,
        TYPE_BUILTIN_SPEAKER,
        TYPE_BUILTIN_EARPIECE,
        -> true
        else -> false
    }

    fun displayName(productName: String?, type: Int): String {
        val clean = productName?.trim()?.takeIf { it.isNotEmpty() }
        return clean ?: labelForType(type)
    }

    fun sortOutputs(outputs: List<SystemAudioOutput>): List<SystemAudioOutput> =
        outputs.sortedWith(
            compareBy<SystemAudioOutput>(
                { priority(it.kind) },
                { it.name.lowercase() },
                { it.id },
            ),
        )

    private fun priority(kind: SystemAudioOutputKind): Int = when (kind) {
        SystemAudioOutputKind.BLUETOOTH_A2DP,
        SystemAudioOutputKind.BLUETOOTH_SCO,
        SystemAudioOutputKind.BLUETOOTH_LE,
        -> 0
        SystemAudioOutputKind.USB -> 1
        SystemAudioOutputKind.WIRED -> 2
        SystemAudioOutputKind.HDMI -> 3
        SystemAudioOutputKind.OTHER -> 4
        SystemAudioOutputKind.BUILTIN -> 5
    }

    /** Reads currently connected output devices; refreshes whenever the picker opens. */
    fun query(context: Context): List<SystemAudioOutput> {
        val outputs = runCatching {
            val audioManager = context.applicationContext
                .getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return emptyList()
            audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
                .mapNotNull { device ->
                    runCatching {
                        if (!isRelevantType(device.type)) return@runCatching null
                        val product = device.productName?.toString()
                        SystemAudioOutput(
                            id = device.id,
                            name = displayName(product, device.type),
                            typeLabel = labelForType(device.type),
                            kind = kindForType(device.type),
                        )
                    }.getOrNull()
                }
        }.getOrDefault(emptyList())
        return sortOutputs(outputs.distinctBy { it.id })
    }

    fun openBluetoothSettings(context: Context): Boolean =
        openSettings(context, Settings.ACTION_BLUETOOTH_SETTINGS)

    fun openSoundSettings(context: Context): Boolean =
        openSettings(context, Settings.ACTION_SOUND_SETTINGS)

    private fun openSettings(context: Context, action: String): Boolean = runCatching {
        val intent = Intent(action).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        context.applicationContext.startActivity(intent)
        true
    }.getOrDefault(false)
}
