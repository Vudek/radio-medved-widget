package ru.radiomedved.app.sync

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlin.math.abs

private class MalformedPacket : Exception()

/** Pure Kotlin codec and normalization helpers for LAN Sync v2. */
object LanProtocol {
    private val json = Json {
        encodeDefaults = true
        ignoreUnknownKeys = true
        isLenient = false
    }

    private val presetNames = listOf(
        "Flat",
        "Bass Boost",
        "Club",
        "Electronic",
        "Pop",
        "Rock",
        "Vocal",
        "Acoustic",
        "Lo-fi",
        "Custom",
    )
    private val presetByName = presetNames.associateBy { it.lowercase() }

    private fun sanitizeText(raw: String, maxChars: Int): String =
        raw.filterNot { it.isISOControl() }
            .replace(Regex("\\s+"), " ")
            .trim()
            .take(maxChars)
            .trim()

    fun sanitizeDeviceName(raw: String, fallback: String = "Android"): String {
        val cleaned = sanitizeText(raw, LAN_MAX_DEVICE_NAME)
        if (cleaned.isNotEmpty()) return cleaned
        return sanitizeText(fallback, LAN_MAX_DEVICE_NAME).ifBlank { "Android" }
    }

    fun normalizePlatform(raw: String?): String {
        val value = raw?.trim()?.lowercase()
        return if (value != null && value in LAN_PLATFORMS) value else "unknown"
    }

    fun normalizeVolume(value: Float): Float =
        if (value.isFinite()) value.coerceIn(0f, 1f) else 0f

    fun normalizeAddresses(raw: List<String>?): List<String> =
        LanEnvironment.normalizeAddresses(raw)

    fun normalizeListenPort(value: Int?): Int =
        LanEnvironment.normalizeListenPort(value)

    /**
     * Active playback device id: trimmed opaque string (case preserved), or null
     * when missing/blank/too long/contains control characters.
     */
    fun normalizeActiveDeviceId(raw: String?): String? {
        val trimmed = raw?.trim() ?: return null
        if (trimmed.isEmpty() || trimmed.length > LAN_MAX_DEVICE_ID_LENGTH) return null
        if (trimmed.any { it.isISOControl() }) return null
        return trimmed
    }

    fun normalizeStation(raw: String?): String? = when (raw?.trim()?.lowercase()) {
        "medved" -> "medved"
        "zoomer" -> "zoomer"
        else -> null
    }

    fun normalizeQuality(raw: String?, station: String?): String {
        if (station == "zoomer") return "320"
        return when (raw?.trim()?.lowercase()) {
            "128" -> "128"
            else -> "320"
        }
    }

    fun normalizePlayback(playback: LanPlayback?): LanPlayback? {
        if (playback == null) return null
        val station = normalizeStation(playback.station) ?: return LanPlayback(
            station = null,
            quality = "320",
            playing = false,
        )
        return LanPlayback(
            station = station,
            quality = normalizeQuality(playback.quality, station),
            playing = playback.playing,
        )
    }

    fun normalizePreset(raw: String?): String =
        presetByName[raw?.trim()?.lowercase()] ?: "Custom"

    fun normalizeGains(raw: List<Float>): List<Float> {
        val result = ArrayList<Float>(LAN_EQ_GAIN_COUNT)
        for (index in 0 until LAN_EQ_GAIN_COUNT) {
            val value = raw.getOrNull(index) ?: 0f
            result += if (value.isFinite()) value.coerceIn(LAN_EQ_GAIN_MIN, LAN_EQ_GAIN_MAX) else 0f
        }
        return result
    }

    fun normalizeEqualizer(equalizer: LanEqualizer): LanEqualizer {
        val preamp = if (equalizer.preampDb.isFinite()) {
            equalizer.preampDb.coerceIn(LAN_EQ_PREAMP_MIN, LAN_EQ_PREAMP_MAX)
        } else {
            0f
        }
        return LanEqualizer(
            enabled = equalizer.enabled,
            gains = normalizeGains(equalizer.gains),
            preampDb = preamp,
            preset = normalizePreset(equalizer.preset),
        )
    }

    fun normalizeState(packet: LanStatePacket): LanStatePacket = LanStatePacket(
        v = LAN_PROTOCOL_VERSION,
        type = "state",
        deviceId = packet.deviceId.trim(),
        deviceName = sanitizeDeviceName(packet.deviceName),
        platform = normalizePlatform(packet.platform),
        rev = packet.rev.coerceAtLeast(0L),
        sentAt = packet.sentAt,
        activeDeviceId = normalizeActiveDeviceId(packet.activeDeviceId),
        volume = normalizeVolume(packet.volume),
        muted = packet.muted,
        playback = normalizePlayback(packet.playback),
        equalizer = normalizeEqualizer(packet.equalizer),
        nowPlaying = packet.nowPlaying?.let {
            LanNowPlaying(
                title = sanitizeText(it.title, 160),
                artist = sanitizeText(it.artist, 160),
            )
        },
        addresses = normalizeAddresses(packet.addresses),
        listenPort = normalizeListenPort(packet.listenPort),
    )

    fun encodeState(packet: LanStatePacket): String =
        json.encodeToString(LanStatePacket.serializer(), normalizeState(packet))

    fun encodeBye(deviceId: String): String =
        json.encodeToString(
            LanByePacket.serializer(),
            LanByePacket(v = LAN_PROTOCOL_VERSION, type = "bye", deviceId = deviceId),
        )

    fun decode(raw: String): LanMessage? = try {
        decodeOrThrow(raw)
    } catch (_: Throwable) {
        null
    }

    private fun decodeOrThrow(raw: String): LanMessage {
        if (raw.isBlank()) throw MalformedPacket()
        val root = json.parseToJsonElement(raw) as? JsonObject ?: throw MalformedPacket()
        val version = root.requiredInt("v")
        if (version != LAN_PROTOCOL_VERSION) throw MalformedPacket()
        val type = root.requiredString("type")
        val deviceId = root.requiredString("deviceId").trim()
        if (deviceId.isEmpty() || deviceId.length > 128) throw MalformedPacket()
        return when (type) {
            "bye" -> LanMessage.Bye(
                LanByePacket(v = LAN_PROTOCOL_VERSION, type = "bye", deviceId = deviceId),
            )
            "state" -> {
                val rev = root.requiredLong("rev")
                if (rev < 0L) throw MalformedPacket()
                val platform = normalizePlatform(root.optionalString("platform"))
                val deviceName = sanitizeDeviceName(
                    root.optionalString("deviceName") ?: platformLabel(platform),
                )
                val volume = normalizeVolume(root.optionalFloat("volume", 1f))
                val packet = LanStatePacket(
                    v = LAN_PROTOCOL_VERSION,
                    type = "state",
                    deviceId = deviceId,
                    deviceName = deviceName,
                    platform = platform,
                    rev = rev,
                    sentAt = root.optionalLong("sentAt", 0L),
                    activeDeviceId = normalizeActiveDeviceId(root.optionalString("activeDeviceId")),
                    volume = volume,
                    muted = root.optionalBoolean("muted", false),
                    playback = root.parsePlayback(),
                    equalizer = root.parseEqualizer(),
                    nowPlaying = root.parseNowPlaying(),
                    addresses = root.parseAddresses(),
                    listenPort = root.parseListenPort(),
                )
                LanMessage.State(normalizeState(packet))
            }
            else -> throw MalformedPacket()
        }
    }

    private fun platformLabel(platform: String): String = when (platform) {
        "android" -> "Android"
        "windows" -> "Windows"
        "linux" -> "Linux"
        "ios" -> "iOS"
        "macos" -> "macOS"
        else -> "Device"
    }

    private fun JsonObject.requiredInt(key: String): Int {
        val element = this[key] as? JsonPrimitive ?: throw MalformedPacket()
        if (element is JsonNull || element.isString) throw MalformedPacket()
        return element.content.toIntOrNull() ?: throw MalformedPacket()
    }

    private fun JsonObject.requiredLong(key: String): Long {
        val element = this[key] as? JsonPrimitive ?: throw MalformedPacket()
        if (element is JsonNull || element.isString) throw MalformedPacket()
        return element.content.toLongOrNull() ?: throw MalformedPacket()
    }

    private fun JsonObject.requiredString(key: String): String {
        val element = this[key] as? JsonPrimitive ?: throw MalformedPacket()
        if (element is JsonNull || !element.isString) throw MalformedPacket()
        return element.content
    }

    private fun JsonObject.optionalString(key: String): String? {
        val element = this[key] ?: return null
        if (element is JsonNull) return null
        val primitive = element as? JsonPrimitive ?: throw MalformedPacket()
        if (!primitive.isString) throw MalformedPacket()
        return primitive.content
    }

    private fun JsonObject.optionalLong(key: String, default: Long): Long {
        val element = this[key] ?: return default
        if (element is JsonNull) return default
        val primitive = element as? JsonPrimitive ?: throw MalformedPacket()
        if (primitive.isString) throw MalformedPacket()
        return primitive.content.toLongOrNull() ?: throw MalformedPacket()
    }

    private fun JsonObject.optionalFloat(key: String, default: Float): Float {
        val element = this[key] ?: return default
        if (element is JsonNull) return default
        val primitive = element as? JsonPrimitive ?: throw MalformedPacket()
        if (primitive.isString) throw MalformedPacket()
        return primitive.content.toFloatOrNull() ?: throw MalformedPacket()
    }

    private fun JsonObject.optionalBoolean(key: String, default: Boolean): Boolean {
        val element = this[key] ?: return default
        if (element is JsonNull) return default
        val primitive = element as? JsonPrimitive ?: throw MalformedPacket()
        if (primitive.isString) throw MalformedPacket()
        return when (primitive.content) {
            "true" -> true
            "false" -> false
            else -> throw MalformedPacket()
        }
    }

    private fun JsonObject.parsePlayback(): LanPlayback? {
        val element = this["playback"] ?: return null
        if (element is JsonNull) return null
        val obj = element as? JsonObject ?: throw MalformedPacket()
        val station = normalizeStation(obj.optionalString("station"))
        if (station == null) {
            return LanPlayback(station = null, quality = "320", playing = false)
        }
        val quality = normalizeQuality(obj.optionalString("quality"), station)
        val playing = obj.optionalBoolean("playing", false)
        return LanPlayback(station = station, quality = quality, playing = playing)
    }

    private fun JsonObject.parseEqualizer(): LanEqualizer {
        val element = this["equalizer"] ?: return LanEqualizer()
        if (element is JsonNull) return LanEqualizer()
        val obj = element as? JsonObject ?: throw MalformedPacket()
        val gains = when (val rawGains = obj["gains"]) {
            null, is JsonNull -> emptyList()
            is JsonArray -> rawGains.map { item ->
                if (item is JsonPrimitive && !item.isString) {
                    item.content.toFloatOrNull() ?: 0f
                } else {
                    0f
                }
            }
            else -> throw MalformedPacket()
        }
        return normalizeEqualizer(
            LanEqualizer(
                enabled = obj.optionalBoolean("enabled", false),
                gains = gains,
                preampDb = obj.optionalFloat("preampDb", 0f),
                preset = obj.optionalString("preset") ?: "Flat",
            ),
        )
    }

    private fun JsonObject.parseNowPlaying(): LanNowPlaying? {
        val element = this["nowPlaying"] ?: return null
        if (element is JsonNull) return null
        val obj = element as? JsonObject ?: return null
        val title = (obj["title"] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content.orEmpty()
        val artist = (obj["artist"] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content.orEmpty()
        return LanNowPlaying(title = title.trim(), artist = artist.trim())
    }

    private fun JsonObject.parseAddresses(): List<String> {
        val element = this["addresses"] ?: return emptyList()
        if (element is JsonNull) return emptyList()
        val array = element as? JsonArray ?: return emptyList()
        val raw = array.mapNotNull { item ->
            val primitive = item as? JsonPrimitive ?: return@mapNotNull null
            if (primitive is JsonNull || !primitive.isString) return@mapNotNull null
            primitive.content
        }
        return normalizeAddresses(raw)
    }

    private fun JsonObject.parseListenPort(): Int {
        val element = this["listenPort"] ?: return LAN_PORT
        if (element is JsonNull) return LAN_PORT
        val primitive = element as? JsonPrimitive ?: return LAN_PORT
        if (primitive.isString) return LAN_PORT
        val value = primitive.content.toIntOrNull() ?: return LAN_PORT
        return normalizeListenPort(value)
    }

    // --- Lamport clocks and deterministic conflict resolution ---

    fun nextLocalRev(localRev: Long, maxSeenRev: Long): Long =
        maxOf(localRev, maxSeenRev) + 1L

    fun shouldAcceptRemote(
        selfDeviceId: String,
        remoteDeviceId: String,
        remoteRev: Long,
        localRev: Long,
    ): Boolean {
        if (remoteDeviceId == selfDeviceId) return false
        if (remoteRev < 0L) return false
        return remoteRev > localRev ||
            (remoteRev == localRev && remoteDeviceId > selfDeviceId)
    }

    fun mergeClock(localRev: Long, maxSeenRev: Long, remoteRev: Long): Pair<Long, Long> {
        val safeRemote = remoteRev.coerceAtLeast(0L)
        return maxOf(localRev, safeRemote) to maxOf(maxSeenRev, safeRemote)
    }

    fun planRemoteApply(packet: LanStatePacket, localAllowsPlayback: Boolean): LanRemoteApply {
        val normalized = normalizeState(packet)
        // playback == null means the sender is playing a local podcast/preview and
        // must not change anyone's live playback or active device.
        val hasLivePlayback = normalized.playback != null
        return LanRemoteApply(
            volume = normalized.volume,
            muted = normalized.muted,
            equalizer = normalized.equalizer,
            playback = if (localAllowsPlayback && hasLivePlayback) normalized.playback else null,
            activeDeviceId = if (hasLivePlayback) normalized.activeDeviceId else null,
            applyActiveDeviceId = hasLivePlayback,
        )
    }
}

private const val PAYLOAD_EPSILON = 1e-4f

fun LanSyncPayload.matches(other: LanSyncPayload, epsilon: Float = PAYLOAD_EPSILON): Boolean {
    if (activeDeviceId != other.activeDeviceId) return false
    if (muted != other.muted) return false
    if (abs(volume - other.volume) > epsilon) return false
    if (playback != other.playback) return false
    return equalizer.matches(other.equalizer, epsilon)
}

fun LanEqualizer.matches(other: LanEqualizer, epsilon: Float = PAYLOAD_EPSILON): Boolean {
    if (enabled != other.enabled) return false
    if (preset != other.preset) return false
    if (abs(preampDb - other.preampDb) > epsilon) return false
    if (gains.size != other.gains.size) return false
    for (index in gains.indices) {
        if (abs(gains[index] - other.gains[index]) > epsilon) return false
    }
    return true
}

/**
 * Pure Lamport clock + peer table state machine. All mutating calls are expected
 * to be serialized by the caller (LanSyncManager runs them on the main thread).
 */
class LanSyncCore(
    val selfId: String,
    selfName: String,
    selfPlatform: String,
    nowMs: Long,
    private val peerTimeoutMs: Long = LAN_PEER_TIMEOUT_MS,
) {
    var localRev: Long = 0L
        private set
    var maxSeenRev: Long = 0L
        private set

    private var selfName = LanProtocol.sanitizeDeviceName(selfName)
    private var selfPlatform = LanProtocol.normalizePlatform(selfPlatform)
    private var selfLastSeen = nowMs
    private var selfNowPlaying: LanNowPlaying? = null
    private val peers = LinkedHashMap<String, LanPeer>()

    init {
        peers[selfId] = buildSelfPeer()
    }

    private fun buildSelfPeer(): LanPeer = LanPeer(
        deviceId = selfId,
        deviceName = selfName,
        platform = selfPlatform,
        lastSeen = selfLastSeen,
        rev = localRev,
        nowPlaying = selfNowPlaying,
        isSelf = true,
        online = true,
    )

    private fun refreshSelf() {
        peers[selfId] = buildSelfPeer()
    }

    fun touchSelf(
        nowMs: Long,
        nowPlaying: LanNowPlaying? = selfNowPlaying,
        deviceName: String? = null,
        platform: String? = null,
    ) {
        selfLastSeen = nowMs
        selfNowPlaying = nowPlaying
        if (deviceName != null) selfName = LanProtocol.sanitizeDeviceName(deviceName)
        if (platform != null) selfPlatform = LanProtocol.normalizePlatform(platform)
        refreshSelf()
    }

    fun peersSnapshot(): Map<String, LanPeer> = LinkedHashMap(peers)

    fun nextLocalRev(): Long {
        localRev = LanProtocol.nextLocalRev(localRev, maxSeenRev)
        maxSeenRev = localRev
        refreshSelf()
        return localRev
    }

    fun onState(
        packet: LanStatePacket,
        currentPayload: LanSyncPayload,
        nowMs: Long,
    ): LanInboundResult {
        if (packet.deviceId == selfId) return LanInboundResult(ignored = true)
        val normalized = LanProtocol.normalizeState(packet)
        if (normalized.deviceId.isEmpty() || normalized.deviceId == selfId) {
            return LanInboundResult(ignored = true)
        }
        val existing = peers[normalized.deviceId]
        val isNewPeer = existing == null || !existing.online
        val peer = LanPeer(
            deviceId = normalized.deviceId,
            deviceName = normalized.deviceName,
            platform = normalized.platform,
            lastSeen = nowMs,
            rev = normalized.rev,
            nowPlaying = normalized.nowPlaying,
            isSelf = false,
            online = true,
        )
        peers[normalized.deviceId] = peer

        maxSeenRev = maxOf(maxSeenRev, normalized.rev)
        val accepted = LanProtocol.shouldAcceptRemote(
            selfDeviceId = selfId,
            remoteDeviceId = normalized.deviceId,
            remoteRev = normalized.rev,
            localRev = localRev,
        )
        localRev = maxOf(localRev, normalized.rev)
        refreshSelf()

        val incomingPayload = normalized.syncPayload()
        val payloadDiffers = !incomingPayload.matches(currentPayload)
        return if (accepted) {
            LanInboundResult(
                ignored = false,
                accepted = true,
                payloadChanged = payloadDiffers,
                isNewPeer = isNewPeer,
                shouldSendOwnState = isNewPeer,
                peer = peer,
            )
        } else {
            LanInboundResult(
                ignored = false,
                accepted = false,
                payloadChanged = false,
                isNewPeer = isNewPeer,
                shouldSendOwnState = isNewPeer || payloadDiffers,
                peer = peer,
            )
        }
    }

    fun onBye(deviceId: String): Boolean {
        if (deviceId == selfId) return false
        return peers.remove(deviceId) != null
    }

    fun expirePeers(nowMs: Long, timeoutMs: Long = peerTimeoutMs): List<String> {
        val stale = peers.values
            .filter { !it.isSelf && nowMs - it.lastSeen > timeoutMs }
            .map { it.deviceId }
        stale.forEach { peers.remove(it) }
        return stale
    }

    fun clearRemotePeers(): Boolean {
        val remoteIds = peers.keys.filter { it != selfId }
        remoteIds.forEach { peers.remove(it) }
        return remoteIds.isNotEmpty()
    }
}
