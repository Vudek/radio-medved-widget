package ru.radiomedved.app.sync

import kotlinx.serialization.Serializable

/** Protocol constants for LAN Sync v2 (docs/LAN_SYNC.md). */
const val LAN_PROTOCOL_VERSION = 2
const val LAN_PORT = 47820
const val LAN_MULTICAST_GROUP = "239.255.77.77"
const val LAN_BROADCAST_ADDRESS = "255.255.255.255"
const val LAN_NSD_SERVICE_TYPE = "_radiomedved._udp"
const val LAN_PLATFORM_ANDROID = "android"
const val LAN_MAX_DEVICE_NAME = 48
const val LAN_MAX_DEVICE_ID_LENGTH = 128
const val LAN_HEARTBEAT_MS = 2_000L
const val LAN_PEER_TIMEOUT_MS = 6_000L
const val LAN_DIRTY_THROTTLE_MS = 40L
const val LAN_EQ_GAIN_COUNT = 10
const val LAN_EQ_GAIN_MIN = -12f
const val LAN_EQ_GAIN_MAX = 12f
const val LAN_EQ_PREAMP_MIN = -12f
const val LAN_EQ_PREAMP_MAX = 6f

val LAN_PLATFORMS = setOf("android", "windows", "linux", "ios", "macos")

@Serializable
data class LanNowPlaying(
    val title: String = "",
    val artist: String = "",
)

@Serializable
data class LanPlayback(
    val station: String? = null,
    val quality: String = "320",
    val playing: Boolean = false,
)

@Serializable
data class LanEqualizer(
    val enabled: Boolean = false,
    val gains: List<Float> = List(LAN_EQ_GAIN_COUNT) { 0f },
    val preampDb: Float = 0f,
    val preset: String = "Flat",
)

@Serializable
data class LanStatePacket(
    val v: Int = LAN_PROTOCOL_VERSION,
    val type: String = "state",
    val deviceId: String,
    val deviceName: String,
    val platform: String,
    val rev: Long,
    val sentAt: Long = 0L,
    val activeDeviceId: String? = null,
    val volume: Float = 1f,
    val muted: Boolean = false,
    val playback: LanPlayback? = null,
    val equalizer: LanEqualizer = LanEqualizer(),
    val nowPlaying: LanNowPlaying? = null,
    /** Transport metadata only: advertised local IPv4 addresses (never part of payload equality). */
    val addresses: List<String> = emptyList(),
    /** Transport metadata only: UDP listen port (1..65535, default 47820). */
    val listenPort: Int = LAN_PORT,
)

@Serializable
data class LanByePacket(
    val v: Int = LAN_PROTOCOL_VERSION,
    val type: String = "bye",
    val deviceId: String,
)

sealed interface LanMessage {
    data class State(val packet: LanStatePacket) : LanMessage
    data class Bye(val packet: LanByePacket) : LanMessage
}

/** User-visible metadata about a LAN peer (including the local device). */
data class LanPeer(
    val deviceId: String,
    val deviceName: String,
    val platform: String,
    val lastSeen: Long,
    val rev: Long = 0L,
    val nowPlaying: LanNowPlaying? = null,
    val isSelf: Boolean = false,
    val online: Boolean = true,
)

/** Synchronized subset of the state packet, used for idempotent/echo comparisons. */
data class LanSyncPayload(
    val volume: Float,
    val muted: Boolean,
    val playback: LanPlayback?,
    val equalizer: LanEqualizer,
    val activeDeviceId: String? = null,
)

fun LanStatePacket.syncPayload(): LanSyncPayload = LanSyncPayload(
    volume = volume,
    muted = muted,
    playback = playback,
    equalizer = equalizer,
    activeDeviceId = activeDeviceId,
)

/** Planned local effect of an accepted remote state packet. */
data class LanRemoteApply(
    val volume: Float,
    val muted: Boolean,
    val equalizer: LanEqualizer,
    val playback: LanPlayback?,
    val activeDeviceId: String? = null,
    val applyActiveDeviceId: Boolean = false,
)

/** Result of feeding a received state packet to the Lamport/peer state machine. */
data class LanInboundResult(
    val ignored: Boolean = false,
    val accepted: Boolean = false,
    val payloadChanged: Boolean = false,
    val isNewPeer: Boolean = false,
    val shouldSendOwnState: Boolean = false,
    val peer: LanPeer? = null,
)
