package ru.radiomedved.app.sync

import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json

const val LAN_MAX_ADVERTISED_ADDRESSES = 8
const val LAN_MAX_KNOWN_PEERS = 16
const val LAN_MAX_ENDPOINTS_PER_PEER = 4
const val LAN_KNOWN_PEER_MAX_AGE_MS = 7L * 24L * 60L * 60L * 1000L
const val LAN_KNOWN_PEER_PERSIST_MS = 30_000L

/** A unicast UDP endpoint (IPv4 literal + port), used for learned/persisted peers. */
@Serializable
data class LanEndpoint(
    val host: String,
    val port: Int = LAN_PORT,
)

/** Bounded, persisted known LAN peer (transport metadata only). */
@Serializable
data class LanKnownPeer(
    val deviceId: String,
    val deviceName: String = "",
    val endpoints: List<LanEndpoint> = emptyList(),
    val lastSeenMs: Long = 0L,
)

/** Pure network/interface descriptors so the physical-network selection is JVM-testable. */
data class LanNetworkDescriptor(
    val networkId: String = "",
    val interfaceName: String? = null,
    val hasWifi: Boolean = false,
    val hasEthernet: Boolean = false,
    val isVpn: Boolean = false,
    val isActive: Boolean = false,
    val addresses: List<String> = emptyList(),
    val broadcastAddresses: List<String> = emptyList(),
)

data class LanInterfaceDescriptor(
    val name: String,
    val isUp: Boolean = true,
    val supportsMulticast: Boolean = true,
    val isLoopback: Boolean = false,
    val isVirtual: Boolean = false,
    val hasIpv4: Boolean = true,
)

/**
 * Pure LAN Sync transport helpers: IPv4 normalization, physical network/interface
 * selection, directed broadcast calculation, endpoint learning and known-peer
 * persistence codec. Android-specific ConnectivityManager/Network calls live in
 * AndroidLanEnvironment.
 */
object LanEnvironment {
    fun parseIpv4(raw: String?): String? {
        val value = raw?.trim() ?: return null
        if (value.isEmpty()) return null
        val parts = value.split('.')
        if (parts.size != 4) return null
        val octets = IntArray(4)
        for (index in parts.indices) {
            val part = parts[index]
            if (part.isEmpty() || part.length > 3) return null
            if (part.any { it !in '0'..'9' }) return null
            val octet = part.toIntOrNull() ?: return null
            if (octet !in 0..255) return null
            octets[index] = octet
        }
        return octets.joinToString(".")
    }

    private fun octets(ipv4: String): IntArray? {
        val canonical = parseIpv4(ipv4) ?: return null
        return canonical.split('.').map { it.toInt() }.toIntArray()
    }

    fun isLoopbackIpv4(raw: String): Boolean {
        val parts = octets(raw) ?: return false
        return parts[0] == 127
    }

    fun isUnspecifiedIpv4(raw: String): Boolean {
        val parts = octets(raw) ?: return false
        return parts.all { it == 0 }
    }

    fun isMulticastIpv4(raw: String): Boolean {
        val parts = octets(raw) ?: return false
        return parts[0] in 224..239
    }

    fun isBroadcastIpv4(raw: String): Boolean {
        val parts = octets(raw) ?: return false
        return parts.all { it == 255 }
    }

    /** True for a unicast IPv4 suitable for advertising to LAN peers. */
    fun isAdvertisableIpv4(raw: String): Boolean {
        val canonical = parseIpv4(raw) ?: return false
        return !isLoopbackIpv4(canonical) &&
            !isUnspecifiedIpv4(canonical) &&
            !isMulticastIpv4(canonical) &&
            !isBroadcastIpv4(canonical)
    }

    /** True for a directed/global broadcast target (loopback/unspecified/multicast excluded). */
    fun isDirectedBroadcastTarget(raw: String): Boolean {
        val canonical = parseIpv4(raw) ?: return false
        return !isLoopbackIpv4(canonical) &&
            !isUnspecifiedIpv4(canonical) &&
            !isMulticastIpv4(canonical) &&
            !isBroadcastIpv4(canonical)
    }

    fun normalizeAddresses(raw: List<String>?): List<String> {
        if (raw.isNullOrEmpty()) return emptyList()
        val result = LinkedHashSet<String>()
        for (item in raw) {
            val canonical = parseIpv4(item) ?: continue
            if (!isAdvertisableIpv4(canonical)) continue
            result += canonical
            if (result.size >= LAN_MAX_ADVERTISED_ADDRESSES) break
        }
        return result.toList()
    }

    fun normalizeBroadcastTargets(raw: List<String>?): List<String> {
        if (raw.isNullOrEmpty()) return emptyList()
        val result = LinkedHashSet<String>()
        for (item in raw) {
            val canonical = parseIpv4(item) ?: continue
            if (!isDirectedBroadcastTarget(canonical)) continue
            result += canonical
            if (result.size >= LAN_MAX_ADVERTISED_ADDRESSES) break
        }
        return result.toList()
    }

    fun normalizeListenPort(value: Int?): Int =
        if (value != null && value in 1..65535) value else LAN_PORT

    /** Endpoint validation allows loopback so loopback JVM tests can exercise direct unicast. */
    fun lanEndpointOrNull(host: String?, port: Int?): LanEndpoint? {
        val canonical = parseIpv4(host) ?: return null
        val safePort = port ?: return null
        if (safePort !in 1..65535) return null
        if (isUnspecifiedIpv4(canonical) || isMulticastIpv4(canonical) || isBroadcastIpv4(canonical)) {
            return null
        }
        return LanEndpoint(host = canonical, port = safePort)
    }

    fun normalizeEndpoints(
        endpoints: List<LanEndpoint>,
        limit: Int = LAN_MAX_ENDPOINTS_PER_PEER,
    ): List<LanEndpoint> {
        if (limit <= 0) return emptyList()
        val result = LinkedHashSet<LanEndpoint>()
        for (endpoint in endpoints) {
            val safe = lanEndpointOrNull(endpoint.host, endpoint.port) ?: continue
            result += safe
            if (result.size >= limit) break
        }
        return result.toList()
    }

    /** Directed IPv4 broadcast for a prefix (e.g. 192.168.1.42/24 -> 192.168.1.255). */
    fun directedBroadcast(ipv4: String, prefixLength: Int): String? {
        if (prefixLength !in 1..30) return null
        val parts = octets(ipv4) ?: return null
        var value = 0L
        for (part in parts) {
            value = (value shl 8) or part.toLong()
        }
        val mask = (0xFFFFFFFFL shl (32 - prefixLength)) and 0xFFFFFFFFL
        val broadcast = (value or (mask.inv() and 0xFFFFFFFFL)) and 0xFFFFFFFFL
        return listOf(
            ((broadcast shr 24) and 0xFF).toInt(),
            ((broadcast shr 16) and 0xFF).toInt(),
            ((broadcast shr 8) and 0xFF).toInt(),
            (broadcast and 0xFF).toInt(),
        ).joinToString(".")
    }

    /** Picks the active non-VPN Wi-Fi/Ethernet network (or any physical Wi-Fi/Ethernet). */
    fun selectPhysicalNetwork(networks: List<LanNetworkDescriptor>): LanNetworkDescriptor? {
        val physical = networks.filter { !it.isVpn && (it.hasWifi || it.hasEthernet) }
        return physical.firstOrNull { it.isActive }
            ?: physical.firstOrNull { it.hasWifi }
            ?: physical.firstOrNull { it.hasEthernet }
    }

    fun isLikelyVpnInterface(name: String): Boolean {
        val lower = name.trim().lowercase()
        if (lower.isEmpty()) return true
        return lower.startsWith("tun") ||
            lower.startsWith("tap") ||
            lower.startsWith("ppp") ||
            lower.startsWith("wg") ||
            lower.startsWith("ipsec") ||
            lower.startsWith("xfrm") ||
            lower.contains("vpn")
    }

    /**
     * Multicast join order: physical preferred interfaces first, then other usable
     * non-VPN interfaces. Loopback and VPN-looking interfaces are skipped.
     */
    fun selectMulticastInterfaces(
        interfaces: List<LanInterfaceDescriptor>,
        preferredNames: Set<String> = emptySet(),
    ): List<LanInterfaceDescriptor> {
        val usable = interfaces.filter {
            it.isUp &&
                it.supportsMulticast &&
                it.hasIpv4 &&
                !it.isLoopback &&
                !isLikelyVpnInterface(it.name)
        }
        val preferred = usable.filter { it.name in preferredNames }
        val rest = usable.filterNot { it.name in preferredNames }
        return (preferred + rest).distinctBy { it.name }
    }

    /** Merges freshly learned endpoints ahead of existing ones, deduped and bounded. */
    fun mergeEndpoints(
        existing: List<LanEndpoint>,
        incoming: List<LanEndpoint>,
        limit: Int = LAN_MAX_ENDPOINTS_PER_PEER,
    ): List<LanEndpoint> = normalizeEndpoints(incoming + existing, limit)

    /** Source endpoint + advertised addresses/listenPort from a received state packet. */
    fun endpointsFromState(source: LanEndpoint?, packet: LanStatePacket): List<LanEndpoint> {
        val result = ArrayList<LanEndpoint>()
        source?.let { result += it }
        val port = normalizeListenPort(packet.listenPort)
        for (address in normalizeAddresses(packet.addresses)) {
            lanEndpointOrNull(address, port)?.let { result += it }
        }
        return normalizeEndpoints(result)
    }

    fun unicastTargets(
        nsdEndpoints: List<LanEndpoint>,
        knownPeers: List<LanKnownPeer>,
        excludeAddresses: Set<String> = emptySet(),
    ): List<LanEndpoint> {
        val excluded = excludeAddresses.mapNotNull { parseIpv4(it) }.toSet()
        val result = LinkedHashSet<LanEndpoint>()
        for (endpoint in nsdEndpoints) {
            val safe = lanEndpointOrNull(endpoint.host, endpoint.port) ?: continue
            if (safe.host !in excluded) result += safe
        }
        knownPeers.sortedByDescending { it.lastSeenMs }.forEach { peer ->
            for (endpoint in peer.endpoints) {
                val safe = lanEndpointOrNull(endpoint.host, endpoint.port) ?: continue
                if (safe.host !in excluded) result += safe
            }
        }
        return result.toList()
    }

    fun normalizeKnownPeers(
        peers: List<LanKnownPeer>,
        selfDeviceId: String,
        nowMs: Long,
        maxPeers: Int = LAN_MAX_KNOWN_PEERS,
        maxAgeMs: Long = LAN_KNOWN_PEER_MAX_AGE_MS,
        maxEndpointsPerPeer: Int = LAN_MAX_ENDPOINTS_PER_PEER,
    ): List<LanKnownPeer> {
        if (maxPeers <= 0) return emptyList()
        val byId = LinkedHashMap<String, LanKnownPeer>()
        for (peer in peers) {
            val id = peer.deviceId.trim()
            if (id.isEmpty() || id.length > LAN_MAX_DEVICE_ID_LENGTH || id == selfDeviceId) continue
            if (id.any { it.isISOControl() }) continue
            val lastSeen = peer.lastSeenMs.coerceAtLeast(0L)
            if (nowMs >= lastSeen && nowMs - lastSeen > maxAgeMs) continue
            val endpoints = normalizeEndpoints(peer.endpoints, maxEndpointsPerPeer)
            if (endpoints.isEmpty()) continue
            val existing = byId[id]
            if (existing == null || lastSeen >= existing.lastSeenMs) {
                byId[id] = LanKnownPeer(
                    deviceId = id,
                    deviceName = LanProtocol.sanitizeDeviceName(peer.deviceName.ifBlank { "Device" }),
                    endpoints = endpoints,
                    lastSeenMs = lastSeen,
                )
            }
        }
        return byId.values
            .sortedByDescending { it.lastSeenMs }
            .take(maxPeers)
    }
}

/** JSON codec for the bounded known-peer list stored in SharedPreferences. */
object LanKnownPeersCodec {
    private val json = Json {
        encodeDefaults = true
        ignoreUnknownKeys = true
    }
    private val listSerializer = ListSerializer(LanKnownPeer.serializer())

    fun encode(peers: Collection<LanKnownPeer>): String =
        json.encodeToString(listSerializer, peers.toList())

    fun decode(raw: String?): List<LanKnownPeer> {
        if (raw.isNullOrBlank()) return emptyList()
        return runCatching { json.decodeFromString(listSerializer, raw) }.getOrDefault(emptyList())
    }
}

/**
 * In-memory known-peer table with bounded persistence policy. Not thread-safe by
 * itself: LanSyncManager calls it on the main thread.
 */
class KnownLanPeersStore(
    initial: List<LanKnownPeer> = emptyList(),
    private val selfDeviceId: String,
    private val maxPeers: Int = LAN_MAX_KNOWN_PEERS,
    private val maxAgeMs: Long = LAN_KNOWN_PEER_MAX_AGE_MS,
    private val maxEndpointsPerPeer: Int = LAN_MAX_ENDPOINTS_PER_PEER,
    private val clock: () -> Long = { System.currentTimeMillis() },
) {
    private val peers = LinkedHashMap<String, LanKnownPeer>()
    private val lastPersistedAt = HashMap<String, Long>()

    init {
        LanEnvironment.normalizeKnownPeers(
            initial,
            selfDeviceId,
            clock(),
            maxPeers,
            maxAgeMs,
            maxEndpointsPerPeer,
        ).forEach { peer ->
            peers[peer.deviceId] = peer
            lastPersistedAt[peer.deviceId] = peer.lastSeenMs
        }
    }

    fun snapshot(): List<LanKnownPeer> = peers.values.sortedByDescending { it.lastSeenMs }

    fun endpoints(): List<LanEndpoint> = peers.values.flatMap { it.endpoints }.distinct()

    /**
     * Records/refreshes a peer. Returns true when the persisted representation
     * should be written (new peer, changed endpoints/name, periodic refresh, or
     * pruning).
     */
    fun upsert(
        deviceId: String,
        deviceName: String,
        endpoints: List<LanEndpoint>,
        nowMs: Long = clock(),
    ): Boolean {
        val id = deviceId.trim()
        if (id.isEmpty() || id.length > LAN_MAX_DEVICE_ID_LENGTH || id == selfDeviceId) return false
        if (id.any { it.isISOControl() }) return false
        val incoming = LanEnvironment.normalizeEndpoints(endpoints, maxEndpointsPerPeer)
        if (incoming.isEmpty()) return prune(nowMs)
        val existing = peers[id]
        val merged = LanEnvironment.normalizeEndpoints(
            incoming + existing?.endpoints.orEmpty(),
            maxEndpointsPerPeer,
        )
        val name = LanProtocol.sanitizeDeviceName(
            deviceName.ifBlank { existing?.deviceName ?: "Device" },
        )
        val endpointsChanged = existing?.endpoints != merged
        val nameChanged = existing?.deviceName != name
        val lastPersisted = lastPersistedAt[id]
        val shouldPersist = existing == null ||
            endpointsChanged ||
            nameChanged ||
            lastPersisted == null ||
            nowMs < lastPersisted ||
            nowMs - lastPersisted >= LAN_KNOWN_PEER_PERSIST_MS
        peers[id] = LanKnownPeer(
            deviceId = id,
            deviceName = name,
            endpoints = merged,
            lastSeenMs = nowMs,
        )
        if (shouldPersist) lastPersistedAt[id] = nowMs
        val pruned = prune(nowMs)
        return shouldPersist || pruned
    }

    fun remove(deviceId: String): Boolean {
        val removed = peers.remove(deviceId.trim())
        lastPersistedAt.remove(deviceId.trim())
        return removed != null
    }

    fun prune(nowMs: Long = clock()): Boolean {
        val before = peers.values.toList()
        val normalized = LanEnvironment.normalizeKnownPeers(
            before,
            selfDeviceId,
            nowMs,
            maxPeers,
            maxAgeMs,
            maxEndpointsPerPeer,
        )
        val beforeById = before.associateBy { it.deviceId }
        val normalizedById = normalized.associateBy { it.deviceId }
        val changed = beforeById != normalizedById
        peers.clear()
        normalized.forEach { peers[it.deviceId] = it }
        lastPersistedAt.keys.retainAll(peers.keys)
        return changed
    }
}
