package ru.radiomedved.app.cast

import kotlinx.coroutines.flow.StateFlow

const val CAST_RECEIVER_APP_ID = "CC1AD845"
const val CAST_AAC_CONTENT_TYPE = "audio/aac"

enum class CastAvailability { UNINITIALIZED, READY, UNAVAILABLE, ERROR }

data class CastDeviceInfo(
    val id: String,
    val name: String,
    val description: String = "",
)

data class CastUiState(
    val availability: CastAvailability = CastAvailability.UNINITIALIZED,
    val devices: List<CastDeviceInfo> = emptyList(),
    val connectedDevice: CastDeviceInfo? = null,
    val connectingDeviceId: String? = null,
    val error: String? = null,
) {
    val isCasting: Boolean get() = connectedDevice != null
    val isUnavailable: Boolean
        get() = availability == CastAvailability.UNAVAILABLE || availability == CastAvailability.ERROR
    val statusLabel: String? get() = CastPolicy.statusLabel(connectedDevice?.name)
}

/** Playback-facing Cast output abstraction (implemented by CastOutputManager). */
interface CastOutput {
    val state: StateFlow<CastUiState>
    val devices: StateFlow<List<CastDeviceInfo>>
    val connectedDevice: StateFlow<CastDeviceInfo?>
    fun start()
    fun refresh()
    fun connect(deviceId: String)
    fun disconnect()
    fun loadLive(
        url: String,
        title: String,
        artist: String,
        artworkUrl: String?,
        autoplay: Boolean,
    )
    fun play()
    fun pause()
    fun stop()
    fun setVolume(volume: Float)
    fun reportError(message: String)
    fun release()
}

/** Pure Cast routing/media helpers, covered by JVM unit tests. */
object CastPolicy {
    enum class ConnectDecision { ALLOW, BLOCK_LOCAL_ONLY, BLOCK_REMOTE_LAN }

    enum class DisconnectRestore { NONE, LOCAL_PLAYING, LOCAL_PAUSED, MIRROR_LIVE, MIRROR_STOPPED }

    fun contentType(): String = CAST_AAC_CONTENT_TYPE

    fun statusLabel(deviceName: String?): String? {
        val clean = deviceName?.trim()?.takeIf { it.isNotEmpty() } ?: return null
        return "Трансляция: $clean"
    }

    /** Chromecast receivers can only fetch remote http(s) artwork, never local resources. */
    fun artworkUrl(raw: String?): String? {
        val value = raw?.trim()?.takeIf { it.isNotEmpty() } ?: return null
        return if (value.startsWith("https://", ignoreCase = true) ||
            value.startsWith("http://", ignoreCase = true)
        ) {
            value
        } else {
            null
        }
    }

    fun deviceDescription(routeDescription: String?): String =
        routeDescription?.trim()?.takeIf { it.isNotEmpty() } ?: "Google Cast"

    fun decideConnect(
        isLocalOnly: Boolean,
        isLive: Boolean,
        isLanAudioOwner: Boolean,
    ): ConnectDecision = when {
        isLocalOnly -> ConnectDecision.BLOCK_LOCAL_ONLY
        isLive && !isLanAudioOwner -> ConnectDecision.BLOCK_REMOTE_LAN
        else -> ConnectDecision.ALLOW
    }

    fun connectBlockedMessage(decision: ConnectDecision): String? = when (decision) {
        ConnectDecision.ALLOW -> null
        ConnectDecision.BLOCK_LOCAL_ONLY ->
            "Подкасты и превью воспроизводятся только на этом устройстве."
        ConnectDecision.BLOCK_REMOTE_LAN ->
            "Эфиром управляет другое устройство в локальной сети — трансляция на Chromecast недоступна."
    }

    fun planDisconnect(
        wasCastingLive: Boolean,
        isLiveKind: Boolean,
        hasStation: Boolean,
        wasPlaying: Boolean,
        isLanAudioOwner: Boolean,
    ): DisconnectRestore = when {
        !wasCastingLive || !isLiveKind -> DisconnectRestore.NONE
        !hasStation -> if (isLanAudioOwner) DisconnectRestore.NONE else DisconnectRestore.MIRROR_STOPPED
        !isLanAudioOwner -> DisconnectRestore.MIRROR_LIVE
        wasPlaying -> DisconnectRestore.LOCAL_PLAYING
        else -> DisconnectRestore.LOCAL_PAUSED
    }

    fun startFailedMessage(errorCode: Int): String =
        "Не удалось подключиться к Chromecast (код $errorCode)."

    fun sessionEndedMessage(errorCode: Int): String? =
        if (errorCode == 0) null else "Сеанс Chromecast завершён (код $errorCode)."
}
