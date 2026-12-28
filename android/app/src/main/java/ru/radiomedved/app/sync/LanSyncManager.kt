package ru.radiomedved.app.sync

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import androidx.core.content.ContextCompat
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import ru.radiomedved.app.audio.EqualizerRepository
import ru.radiomedved.app.audio.EqualizerSettings
import ru.radiomedved.app.playback.PlaybackController
import ru.radiomedved.app.playback.PlaybackKind
import java.net.DatagramPacket
import java.net.Inet4Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.MulticastSocket
import java.net.NetworkInterface
import java.net.SocketException
import java.net.SocketTimeoutException
import java.util.Collections
import java.util.UUID
import java.util.concurrent.atomic.AtomicBoolean

private const val RECEIVE_BUFFER_SIZE = 2048
private const val RECEIVE_TIMEOUT_MS = 250
private const val PEER_EXPIRY_CHECK_MS = 500L

private data class Transport(
    val socket: MulticastSocket,
    val lock: WifiManager.MulticastLock?,
    val multicastAddress: InetAddress,
    val broadcastAddress: InetAddress,
    val localAddresses: List<String>,
    val directedBroadcasts: List<InetAddress>,
)

private data class NsdEndpoint(
    val host: String,
    val port: Int,
    val deviceId: String,
    val deviceName: String,
    val platform: String,
)

/**
 * Process-wide LAN Sync v2 manager (docs/LAN_SYNC.md).
 *
 * The provided scope must use Dispatchers.Main.immediate; socket I/O runs on
 * Dispatchers.IO. All protocol state mutations are serialized on the main thread.
 */
class LanSyncManager(
    context: Context,
    private val playback: PlaybackController,
    private val equalizer: EqualizerRepository,
    private val scope: CoroutineScope,
) {
    private val appContext = context.applicationContext
    private val prefs = appContext.getSharedPreferences("rm_lan_sync", Context.MODE_PRIVATE)

    val deviceId: String = loadOrCreateDeviceId()
    val deviceName: String = buildDeviceName()
    val platform: String = LAN_PLATFORM_ANDROID

    private val core = LanSyncCore(
        selfId = deviceId,
        selfName = deviceName,
        selfPlatform = platform,
        nowMs = System.currentTimeMillis(),
    )

    private val knownPeersStore = KnownLanPeersStore(
        initial = LanKnownPeersCodec.decode(prefs.getString("known_peers", null)),
        selfDeviceId = deviceId,
    )

    private val _peers = MutableStateFlow<Map<String, LanPeer>>(core.peersSnapshot())
    val peers: StateFlow<Map<String, LanPeer>> = _peers.asStateFlow()

    /** Self first, then online LAN peers sorted by display name. */
    private val _devices = MutableStateFlow(buildDeviceList(core.peersSnapshot()))
    val devices: StateFlow<List<LanPeer>> = _devices.asStateFlow()

    /** Shared active playback device id (null until chosen or auto-assigned). */
    private val _activeDeviceId = MutableStateFlow<String?>(null)
    val activeDeviceId: StateFlow<String?> = _activeDeviceId.asStateFlow()

    private val _active = MutableStateFlow(false)
    val active: StateFlow<Boolean> = _active.asStateFlow()

    private val running = AtomicBoolean(false)
    private val sendMutex = Mutex()

    @Volatile
    private var socket: MulticastSocket? = null
    private var multicastLock: WifiManager.MulticastLock? = null
    private var multicastAddress: InetAddress? = null
    private var broadcastAddress: InetAddress? = null
    private var localAddresses: List<String> = emptyList()
    private var directedBroadcasts: List<InetAddress> = emptyList()

    private var receiveJob: Job? = null
    private var heartbeatJob: Job? = null
    private var expiryJob: Job? = null
    private var dirtyJob: Job? = null
    private var dirtyPending = false

    private var nsdManager: NsdManager? = null
    private var registrationListener: NsdManager.RegistrationListener? = null
    private var discoveryListener: NsdManager.DiscoveryListener? = null
    private val pendingResolves = mutableSetOf<String>()
    private val discoveredServices = mutableMapOf<String, NsdServiceInfo>()
    private val serviceInfoCallbacks = mutableMapOf<String, NsdManager.ServiceInfoCallback>()
    private val nsdTargets = mutableMapOf<String, NsdEndpoint>()
    private val nsdServiceName: String get() = "RadioMedved-${deviceId.take(8)}"

    init {
        // Hooks are invoked only by local user mutations in the controllers.
        playback.onLocalChange = { onLocalUserChange() }
        playback.lanAudioOwnerProvider = { isAudioOwner() }
        playback.lanLocalLiveCommandResolver = { station, playing ->
            resolveLocalLiveCommand(station, playing)
        }
        equalizer.onLocalChange = { onLocalUserChange() }
    }

    private fun loadOrCreateDeviceId(): String {
        val stored = prefs.getString("device_id", null)?.trim()
        if (!stored.isNullOrEmpty()) return stored
        val generated = UUID.randomUUID().toString()
        prefs.edit().putString("device_id", generated).apply()
        return generated
    }

    private fun buildDeviceName(): String {
        val manufacturer = Build.MANUFACTURER?.trim().orEmpty()
        val model = Build.MODEL?.trim().orEmpty()
        val parts = listOf(manufacturer, model)
            .filter { it.isNotBlank() }
            .distinctBy { it.lowercase() }
        val deviceLabel = parts.joinToString(" ").ifBlank { "Device" }
        return LanProtocol.sanitizeDeviceName("Android · $deviceLabel")
    }

    fun start() {
        if (!running.compareAndSet(false, true)) return
        scope.launch(Dispatchers.Main.immediate) {
            val transport = withContext(Dispatchers.IO) {
                runCatching { openTransport() }.getOrNull()
            }
            if (!running.get()) {
                transport?.let { cleanupTransport(it) }
                return@launch
            }
            if (transport == null) {
                running.set(false)
                _active.value = false
                return@launch
            }
            socket = transport.socket
            multicastLock = transport.lock
            multicastAddress = transport.multicastAddress
            broadcastAddress = transport.broadcastAddress
            localAddresses = transport.localAddresses
            directedBroadcasts = transport.directedBroadcasts
            _active.value = true
            val nowMs = System.currentTimeMillis()
            core.touchSelf(nowMs, nowPlaying = currentNowPlaying(), deviceName = deviceName, platform = platform)
            publishPeers()
            registerNsdSafe()
            startReceiveLoop(transport.socket)
            startLoops()
            // Immediate hello on startup with rev = 0 (or current local rev if changed before bind).
            sendCurrentState()
        }
    }

    private fun openTransport(): Transport {
        var lock: WifiManager.MulticastLock? = null
        var sock: MulticastSocket? = null
        try {
            lock = runCatching {
                val wifi = appContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                wifi?.createMulticastLock("radiomedved-lan-sync")?.apply {
                    setReferenceCounted(false)
                    acquire()
                }
            }.getOrNull()
            val snapshot = runCatching { AndroidLanEnvironment.snapshot(appContext) }.getOrNull()
            val created = MulticastSocket(null)
            sock = created
            created.reuseAddress = true
            created.broadcast = true
            // Bind to the non-VPN physical network where supported; fall back to
            // the default routing table if binding is unavailable/fails.
            if (snapshot?.network != null) {
                AndroidLanEnvironment.bindSocketToNetwork(created, snapshot.network)
            }
            created.bind(InetSocketAddress(LAN_PORT))
            runCatching { created.timeToLive = 1 }
            // MulticastSocket.setLoopbackMode(disable): false enables loopback.
            runCatching { created.loopbackMode = false }
            created.soTimeout = RECEIVE_TIMEOUT_MS
            joinMulticastGroup(created, snapshot)
            val multicast = InetAddress.getByName(LAN_MULTICAST_GROUP)
            val broadcast = InetAddress.getByName(LAN_BROADCAST_ADDRESS)
            val directed = snapshot?.broadcastAddresses.orEmpty().mapNotNull { host ->
                if (!LanEnvironment.isDirectedBroadcastTarget(host)) return@mapNotNull null
                runCatching { InetAddress.getByName(host) }.getOrNull()
            }.distinct()
            return Transport(
                socket = created,
                lock = lock,
                multicastAddress = multicast,
                broadcastAddress = broadcast,
                localAddresses = snapshot?.addresses.orEmpty(),
                directedBroadcasts = directed,
            )
        } catch (t: Throwable) {
            runCatching { sock?.close() }
            runCatching { lock?.release() }
            throw t
        }
    }

    @Suppress("DEPRECATION")
    private fun joinMulticastGroup(sock: MulticastSocket, snapshot: AndroidLanSnapshot?) {
        val group = runCatching { InetAddress.getByName(LAN_MULTICAST_GROUP) }.getOrNull() ?: return
        val interfaces = runCatching {
            NetworkInterface.getNetworkInterfaces()?.let { Collections.list(it) }.orEmpty()
        }.getOrDefault(emptyList())
        val byName = LinkedHashMap<String, NetworkInterface>()
        val descriptors = ArrayList<LanInterfaceDescriptor>()
        for (iface in interfaces) {
            val descriptor = runCatching {
                val name = iface.name
                byName[name] = iface
                LanInterfaceDescriptor(
                    name = name,
                    isUp = iface.isUp,
                    supportsMulticast = iface.supportsMulticast(),
                    isLoopback = iface.isLoopback,
                    isVirtual = iface.isVirtual,
                    hasIpv4 = Collections.list(iface.inetAddresses).any { it is Inet4Address },
                )
            }.getOrNull() ?: continue
            descriptors += descriptor
        }
        val ordered = LanEnvironment.selectMulticastInterfaces(
            interfaces = descriptors,
            preferredNames = snapshot?.preferredInterfaceNames.orEmpty(),
        )
        var joined = false
        for (descriptor in ordered) {
            val iface = byName[descriptor.name] ?: continue
            if (runCatching { sock.joinGroup(InetSocketAddress(group, LAN_PORT), iface) }.isSuccess) {
                joined = true
            }
        }
        if (!joined) {
            runCatching { sock.joinGroup(group) }
        }
    }

    private fun cleanupTransport(transport: Transport) {
        runCatching { transport.socket.close() }
        runCatching { transport.lock?.release() }
    }

    private fun startReceiveLoop(sock: MulticastSocket) {
        receiveJob = scope.launch(Dispatchers.IO) {
            val buffer = ByteArray(RECEIVE_BUFFER_SIZE)
            while (isActive && running.get() && !sock.isClosed) {
                try {
                    val packet = DatagramPacket(buffer, buffer.size)
                    sock.receive(packet)
                    if (packet.length <= 0 || packet.length > RECEIVE_BUFFER_SIZE) continue
                    val raw = String(packet.data, packet.offset, packet.length, Charsets.UTF_8)
                    val message = LanProtocol.decode(raw) ?: continue
                    if (message.deviceId() == deviceId) continue
                    val senderHost = packet.address?.hostAddress
                    val senderPort = packet.port
                    scope.launch(Dispatchers.Main.immediate) {
                        if (running.get()) handleMessage(message, senderHost, senderPort)
                    }
                } catch (_: SocketTimeoutException) {
                    // Loop to re-check cancellation.
                } catch (_: SocketException) {
                    if (!running.get() || sock.isClosed) break
                    delay(50)
                } catch (_: Throwable) {
                    // Malformed packets and transient socket failures must never crash the app.
                    delay(10)
                }
            }
        }
    }

    private fun LanMessage.deviceId(): String = when (this) {
        is LanMessage.State -> packet.deviceId
        is LanMessage.Bye -> packet.deviceId
    }

    private fun startLoops() {
        heartbeatJob = scope.launch(Dispatchers.Main.immediate) {
            while (isActive && running.get()) {
                delay(LAN_HEARTBEAT_MS)
                if (!running.get()) break
                val nowMs = System.currentTimeMillis()
                core.touchSelf(nowMs, nowPlaying = currentNowPlaying(), deviceName = deviceName, platform = platform)
                publishPeers()
                sendCurrentState()
            }
        }
        expiryJob = scope.launch(Dispatchers.Main.immediate) {
            while (isActive && running.get()) {
                delay(PEER_EXPIRY_CHECK_MS)
                if (!running.get()) break
                val removed = core.expirePeers(System.currentTimeMillis())
                if (removed.isNotEmpty()) publishPeers()
            }
        }
    }

    fun isAudioOwner(): Boolean = _activeDeviceId.value == deviceId

    /** Online remote peer by id, or null for self/offline/unknown ids. */
    fun onlinePeer(peerId: String): LanPeer? =
        _peers.value[peerId]?.takeIf { !it.isSelf && it.online }

    private fun onlinePeerIds(): Set<String> = _peers.value.values
        .filter { !it.isSelf && it.online }
        .mapTo(HashSet()) { it.deviceId }

    /**
     * Called by PlaybackController before applying a local live command.
     * Auto-assigns self when appropriate; returns whether local audio should be touched.
     */
    fun resolveLocalLiveCommand(station: String?, playing: Boolean): Boolean {
        val decision = LanOwnershipPolicy.resolveLocalLiveCommand(
            activeDeviceId = _activeDeviceId.value,
            selfDeviceId = deviceId,
            onlinePeerIds = onlinePeerIds(),
            resultingStation = station,
            resultingPlaying = playing,
        )
        if (decision.activeDeviceId != _activeDeviceId.value) {
            _activeDeviceId.value = decision.activeDeviceId
        }
        return decision.applyLocally
    }

    /**
     * Selects the active playback device (self or an online LAN peer), transfers
     * audio ownership quietly and publishes a regular local change (rev + 1).
     */
    fun selectActiveDevice(selectedId: String): Boolean {
        val target = selectedId.trim()
        val decision = LanOwnershipPolicy.resolveDeviceSelection(
            currentActiveDeviceId = _activeDeviceId.value,
            targetDeviceId = target,
            selfDeviceId = deviceId,
            onlinePeerIds = onlinePeerIds(),
        )
        if (!decision.valid) return false
        val activeChanged = decision.activeDeviceId != _activeDeviceId.value
        if (activeChanged) {
            _activeDeviceId.value = decision.activeDeviceId
        }
        playback.applyLocalOwnershipSelection(decision.selfIsActive)
        if (activeChanged) {
            markLocalDirty()
        }
        return true
    }

    private fun onLocalUserChange() {
        scope.launch(Dispatchers.Main.immediate) {
            markLocalDirty()
        }
    }

    private fun markLocalDirty() {
        core.nextLocalRev()
        core.touchSelf(System.currentTimeMillis(), nowPlaying = currentNowPlaying(), deviceName = deviceName, platform = platform)
        publishPeers()
        scheduleDirtySend()
    }

    private fun scheduleDirtySend() {
        if (!running.get()) return
        dirtyPending = true
        if (dirtyJob?.isActive == true) return
        dirtyJob = scope.launch(Dispatchers.Main.immediate) {
            while (dirtyPending && running.get()) {
                dirtyPending = false
                delay(LAN_DIRTY_THROTTLE_MS)
                if (!running.get()) break
                sendCurrentState()
            }
        }
    }

    private fun publishPeers() {
        val snapshot = core.peersSnapshot()
        _peers.value = snapshot
        _devices.value = buildDeviceList(snapshot)
    }

    private fun buildDeviceList(snapshot: Map<String, LanPeer>): List<LanPeer> {
        val self = snapshot[deviceId]
        val peers = snapshot.values
            .filter { !it.isSelf && it.online }
            .sortedBy { it.deviceName.lowercase() }
        return listOfNotNull(self) + peers
    }

    private fun currentNowPlaying(): LanNowPlaying? {
        val state = playback.state.value
        val title = state.title.trim()
        val artist = state.artist.trim()
        return if (title.isEmpty() && artist.isEmpty()) null else LanNowPlaying(title = title, artist = artist)
    }

    private fun currentPayload(): LanSyncPayload {
        val playerState = playback.state.value
        val eqState = equalizer.state.value
        val playbackPacket = when (playerState.kind) {
            PlaybackKind.LIVE -> {
                val station = LanProtocol.normalizeStation(playerState.channelId)
                if (station == null) {
                    LanPlayback(station = null, quality = "320", playing = false)
                } else {
                    LanPlayback(
                        station = station,
                        quality = LanProtocol.normalizeQuality(playerState.quality, station),
                        playing = playerState.isPlaying,
                    )
                }
            }
            PlaybackKind.NONE -> LanPlayback(station = null, quality = "320", playing = false)
            PlaybackKind.EPISODE, PlaybackKind.PREVIEW -> null
        }
        return LanSyncPayload(
            volume = LanProtocol.normalizeVolume(playerState.volume),
            muted = playerState.muted,
            playback = playbackPacket,
            equalizer = LanProtocol.normalizeEqualizer(
                LanEqualizer(
                    enabled = eqState.enabled,
                    gains = eqState.gains,
                    preampDb = eqState.preampDb,
                    preset = eqState.preset,
                ),
            ),
            activeDeviceId = LanProtocol.normalizeActiveDeviceId(_activeDeviceId.value),
        )
    }

    private fun buildStatePacket(): LanStatePacket {
        val payload = currentPayload()
        return LanStatePacket(
            v = LAN_PROTOCOL_VERSION,
            type = "state",
            deviceId = deviceId,
            deviceName = deviceName,
            platform = platform,
            rev = core.localRev,
            sentAt = System.currentTimeMillis(),
            activeDeviceId = payload.activeDeviceId,
            volume = payload.volume,
            muted = payload.muted,
            playback = payload.playback,
            equalizer = payload.equalizer,
            nowPlaying = currentNowPlaying(),
            addresses = localAddresses,
            listenPort = LAN_PORT,
        )
    }

    private fun sendCurrentState() {
        if (!running.get()) return
        val bytes = LanProtocol.encodeState(buildStatePacket()).toByteArray(Charsets.UTF_8)
        sendBytes(bytes)
    }

    private fun currentUnicastTargets(): List<LanEndpoint> {
        val nsdEndpoints = nsdTargets.values.map { LanEndpoint(it.host, it.port) }
        return LanEnvironment.unicastTargets(
            nsdEndpoints = nsdEndpoints,
            knownPeers = knownPeersStore.snapshot(),
            excludeAddresses = localAddresses.toSet(),
        )
    }

    private fun sendBytes(bytes: ByteArray) {
        val sock = socket ?: return
        val multicast = multicastAddress
        val broadcast = broadcastAddress
        val directed = directedBroadcasts
        val targets = currentUnicastTargets()
        scope.launch(Dispatchers.IO) {
            sendMutex.withLock {
                if (sock.isClosed || !running.get()) return@withLock
                sendPackets(sock, bytes, multicast, broadcast, directed, targets)
            }
        }
    }

    private fun sendPackets(
        sock: MulticastSocket,
        bytes: ByteArray,
        multicast: InetAddress?,
        broadcast: InetAddress?,
        directed: List<InetAddress>,
        targets: List<LanEndpoint>,
    ) {
        multicast?.let { address ->
            runCatching { sock.send(DatagramPacket(bytes, bytes.size, address, LAN_PORT)) }
        }
        broadcast?.let { address ->
            runCatching { sock.send(DatagramPacket(bytes, bytes.size, address, LAN_PORT)) }
        }
        for (address in directed) {
            runCatching { sock.send(DatagramPacket(bytes, bytes.size, address, LAN_PORT)) }
        }
        for (target in targets) {
            runCatching {
                val address = InetAddress.getByName(target.host)
                sock.send(DatagramPacket(bytes, bytes.size, address, target.port))
            }
        }
    }

    private fun rememberPeerEndpoint(
        deviceId: String,
        deviceName: String,
        endpoints: List<LanEndpoint>,
        nowMs: Long,
    ) {
        if (deviceId == this.deviceId || endpoints.isEmpty()) return
        if (knownPeersStore.upsert(deviceId, deviceName, endpoints, nowMs)) {
            persistKnownPeers()
        }
    }

    private fun forgetPeer(deviceId: String) {
        if (knownPeersStore.remove(deviceId)) {
            persistKnownPeers()
        }
    }

    private fun persistKnownPeers() {
        runCatching {
            prefs.edit()
                .putString("known_peers", LanKnownPeersCodec.encode(knownPeersStore.snapshot()))
                .apply()
        }
    }

    private fun handleMessage(message: LanMessage, senderHost: String?, senderPort: Int?) {
        if (!running.get()) return
        val nowMs = System.currentTimeMillis()
        when (message) {
            is LanMessage.State -> {
                val senderEndpoint = LanEnvironment.lanEndpointOrNull(senderHost, senderPort)
                val learned = LanEnvironment.endpointsFromState(senderEndpoint, message.packet)
                rememberPeerEndpoint(
                    deviceId = message.packet.deviceId,
                    deviceName = message.packet.deviceName,
                    endpoints = learned,
                    nowMs = nowMs,
                )
                val decision = core.onState(message.packet, currentPayload(), nowMs)
                if (decision.ignored) return
                core.touchSelf(nowMs, nowPlaying = currentNowPlaying(), deviceName = deviceName, platform = platform)
                publishPeers()
                if (decision.accepted) {
                    if (decision.payloadChanged) {
                        applyRemoteState(message.packet)
                    }
                    if (decision.isNewPeer) {
                        sendCurrentState()
                    }
                } else if (decision.shouldSendOwnState) {
                    // Rejected but different (or new peer): immediately send our own state.
                    sendCurrentState()
                }
            }
            is LanMessage.Bye -> {
                forgetPeer(message.packet.deviceId)
                nsdTargets.entries
                    .filter { it.value.deviceId == message.packet.deviceId }
                    .map { it.key }
                    .forEach { nsdTargets.remove(it) }
                if (core.onBye(message.packet.deviceId)) {
                    publishPeers()
                }
            }
        }
    }

    private fun applyRemoteState(packet: LanStatePacket) {
        val localAllowsPlayback = when (playback.state.value.kind) {
            PlaybackKind.NONE, PlaybackKind.LIVE -> true
            PlaybackKind.EPISODE, PlaybackKind.PREVIEW -> false
        }
        val plan = LanProtocol.planRemoteApply(packet, localAllowsPlayback)
        // Volume, mute and equalizer always apply quietly.
        playback.applyRemoteVolume(plan.volume, plan.muted)
        equalizer.applyRemote(
            EqualizerSettings(
                enabled = plan.equalizer.enabled,
                gains = plan.equalizer.gains,
                preampDb = plan.equalizer.preampDb,
                preset = plan.equalizer.preset,
            ),
        )
        // playback: null (podcast/preview) never changes active device or live playback.
        if (!plan.applyActiveDeviceId) return
        val previousActive = _activeDeviceId.value
        _activeDeviceId.value = plan.activeDeviceId
        val activeIsSelf = plan.activeDeviceId == deviceId
        val remotePlayback = plan.playback
        if (remotePlayback == null) {
            // Local podcast/preview ignores incoming live playback, but remember
            // the latest session so stopping local media restores the mirror.
            LanProtocol.normalizePlayback(packet.playback)?.let { incoming ->
                playback.rememberRemotePlayback(incoming.station, incoming.quality, incoming.playing)
            }
            return
        }
        playback.applyRemoteSession(
            activeIsSelf = activeIsSelf,
            station = remotePlayback.station,
            quality = remotePlayback.quality,
            playing = remotePlayback.playing,
            ownershipChanged = previousActive != plan.activeDeviceId,
        )
    }

    fun stop() {
        val wasRunning = running.getAndSet(false)
        val sock = socket
        if (wasRunning && sock != null && !sock.isClosed) {
            runCatching {
                val bytes = LanProtocol.encodeBye(deviceId).toByteArray(Charsets.UTF_8)
                val targets = currentUnicastTargets()
                val multicast = multicastAddress
                val broadcast = broadcastAddress
                val directed = directedBroadcasts
                runBlocking(Dispatchers.IO) {
                    withTimeoutOrNull(500L) {
                        sendMutex.withLock {
                            if (sock.isClosed) return@withLock
                            sendPackets(sock, bytes, multicast, broadcast, directed, targets)
                        }
                    }
                }
            }
        }
        dirtyPending = false
        dirtyJob?.cancel(); dirtyJob = null
        receiveJob?.cancel(); receiveJob = null
        heartbeatJob?.cancel(); heartbeatJob = null
        expiryJob?.cancel(); expiryJob = null
        stopNsd()
        runCatching { sock?.close() }
        socket = null
        multicastAddress = null
        broadcastAddress = null
        localAddresses = emptyList()
        directedBroadcasts = emptyList()
        runCatching { multicastLock?.release() }
        multicastLock = null
        _active.value = false
        core.clearRemotePeers()
        publishPeers()
    }

    // --- Android NSD (Bonjour/mDNS) advertise + browse ---

    private fun registerNsdSafe() {
        runCatching {
            val manager = appContext.getSystemService(Context.NSD_SERVICE) as? NsdManager ?: return
            nsdManager = manager
            val info = NsdServiceInfo().apply {
                serviceName = nsdServiceName
                serviceType = LAN_NSD_SERVICE_TYPE
                port = LAN_PORT
                setAttribute("v", "2")
                setAttribute("id", deviceId)
                setAttribute("name", deviceName)
                setAttribute("platform", platform)
            }
            val listener = object : NsdManager.RegistrationListener {
                override fun onServiceRegistered(serviceInfo: NsdServiceInfo) = Unit
                override fun onRegistrationFailed(serviceInfo: NsdServiceInfo, errorCode: Int) {
                    scope.launch(Dispatchers.Main.immediate) {
                        if (running.get()) registrationListener = null
                    }
                }
                override fun onServiceUnregistered(serviceInfo: NsdServiceInfo) = Unit
                override fun onUnregistrationFailed(serviceInfo: NsdServiceInfo, errorCode: Int) = Unit
            }
            registrationListener = listener
            manager.registerService(info, NsdManager.PROTOCOL_DNS_SD, listener)
            startDiscoverySafe(manager)
        }
    }

    private fun startDiscoverySafe(manager: NsdManager) {
        runCatching {
            val listener = object : NsdManager.DiscoveryListener {
                override fun onDiscoveryStarted(serviceType: String) = Unit
                override fun onDiscoveryStopped(serviceType: String) = Unit
                override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {
                    runCatching { manager.stopServiceDiscovery(this) }
                }
                override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) = Unit
                override fun onServiceFound(serviceInfo: NsdServiceInfo) {
                    scope.launch(Dispatchers.Main.immediate) {
                        if (running.get()) resolveNsdService(serviceInfo)
                    }
                }
                override fun onServiceLost(serviceInfo: NsdServiceInfo) {
                    scope.launch(Dispatchers.Main.immediate) {
                        if (running.get()) removeNsdService(serviceInfo.serviceName.orEmpty())
                    }
                }
            }
            manager.discoverServices(LAN_NSD_SERVICE_TYPE, NsdManager.PROTOCOL_DNS_SD, listener)
            discoveryListener = listener
        }
    }

    private fun resolveNsdService(serviceInfo: NsdServiceInfo) {
        val manager = nsdManager ?: return
        val serviceName = serviceInfo.serviceName ?: return
        if (serviceName == nsdServiceName) return
        if (discoveredServices.containsKey(serviceName) || pendingResolves.contains(serviceName)) return
        discoveredServices[serviceName] = serviceInfo
        pendingResolves += serviceName
        runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                val callback = object : NsdManager.ServiceInfoCallback {
                    override fun onServiceInfoCallbackRegistrationFailed(errorCode: Int) {
                        scope.launch(Dispatchers.Main.immediate) {
                            if (!running.get()) return@launch
                            pendingResolves.remove(serviceName)
                            discoveredServices.remove(serviceName)
                        }
                    }

                    override fun onServiceUpdated(info: NsdServiceInfo) {
                        scope.launch(Dispatchers.Main.immediate) {
                            if (running.get()) handleResolvedNsd(info, serviceName)
                        }
                    }

                    override fun onServiceLost() {
                        scope.launch(Dispatchers.Main.immediate) {
                            if (running.get()) removeNsdService(serviceName)
                        }
                    }

                    override fun onServiceInfoCallbackUnregistered() = Unit
                }
                serviceInfoCallbacks[serviceName] = callback
                manager.registerServiceInfoCallback(
                    serviceInfo,
                    ContextCompat.getMainExecutor(appContext),
                    callback,
                )
            } else {
                val listener = object : NsdManager.ResolveListener {
                    override fun onResolveFailed(info: NsdServiceInfo, errorCode: Int) {
                        scope.launch(Dispatchers.Main.immediate) {
                            if (!running.get()) return@launch
                            pendingResolves.remove(serviceName)
                            discoveredServices.remove(serviceName)
                        }
                    }

                    override fun onServiceResolved(info: NsdServiceInfo) {
                        scope.launch(Dispatchers.Main.immediate) {
                            if (running.get()) handleResolvedNsd(info, serviceName)
                        }
                    }
                }
                legacyResolveService(manager, serviceInfo, listener)
            }
        }.onFailure {
            pendingResolves.remove(serviceName)
            discoveredServices.remove(serviceName)
        }
    }

    @Suppress("DEPRECATION")
    private fun legacyResolveService(
        manager: NsdManager,
        info: NsdServiceInfo,
        listener: NsdManager.ResolveListener,
    ) {
        manager.resolveService(info, listener)
    }

    private fun handleResolvedNsd(info: NsdServiceInfo, serviceName: String) {
        if (!running.get()) return
        val attributes = runCatching { info.attributes }.getOrNull().orEmpty()
        fun attr(key: String): String? =
            attributes[key]?.let { String(it, Charsets.UTF_8).trim() }

        if (attr("v") != "2") return
        val peerId = attr("id")?.takeIf { it.isNotEmpty() } ?: return
        if (peerId == deviceId) {
            pendingResolves.remove(serviceName)
            return
        }
        val host = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            info.hostAddresses.firstOrNull { it is Inet4Address }?.hostAddress
        } else {
            legacyHostV4(info)
        } ?: return
        val port = info.port.takeIf { it > 0 } ?: LAN_PORT
        val peerName = LanProtocol.sanitizeDeviceName(
            attr("name") ?: info.serviceName ?: "Device",
        )
        val peerPlatform = LanProtocol.normalizePlatform(attr("platform"))
        val endpoint = NsdEndpoint(
            host = host,
            port = port,
            deviceId = peerId,
            deviceName = peerName,
            platform = peerPlatform,
        )
        val isNew = nsdTargets.put(serviceName, endpoint) == null
        pendingResolves.remove(serviceName)
        rememberPeerEndpoint(
            deviceId = peerId,
            deviceName = peerName,
            endpoints = listOf(LanEndpoint(host, port)),
            nowMs = System.currentTimeMillis(),
        )
        if (isNew && running.get()) {
            // Let Apple/Bonjour peers hear our state immediately over unicast.
            sendCurrentState()
        }
    }

    @Suppress("DEPRECATION")
    private fun legacyHostV4(info: NsdServiceInfo): String? {
        val addresses = listOfNotNull(info.host)
        return addresses.firstOrNull { it is Inet4Address }?.hostAddress
    }

    private fun removeNsdService(serviceName: String) {
        discoveredServices.remove(serviceName)
        pendingResolves.remove(serviceName)
        nsdTargets.remove(serviceName)
        serviceInfoCallbacks.remove(serviceName)?.let { callback ->
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                runCatching { nsdManager?.unregisterServiceInfoCallback(callback) }
            }
        }
    }

    private fun stopNsd() {
        val manager = nsdManager
        runCatching { discoveryListener?.let { manager?.stopServiceDiscovery(it) } }
        discoveryListener = null
        runCatching { registrationListener?.let { manager?.unregisterService(it) } }
        registrationListener = null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            serviceInfoCallbacks.values.forEach { callback ->
                runCatching { manager?.unregisterServiceInfoCallback(callback) }
            }
        }
        serviceInfoCallbacks.clear()
        pendingResolves.clear()
        discoveredServices.clear()
        nsdTargets.clear()
        nsdManager = null
    }
}
