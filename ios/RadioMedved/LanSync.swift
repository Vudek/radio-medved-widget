import Foundation
import Combine
import Network
import UIKit
import Darwin

// MARK: - UDP socket (multicast/broadcast/direct unicast, guarded)

struct LanUdpEndpoint: Hashable {
    let address: UInt32 // host byte order
    let port: UInt16
}

final class LanUdpSocket {
    private let queue: DispatchQueue
    private let onPacket: (Data, UInt32, UInt16) -> Void
    private let multicastAddress: UInt32
    private let broadcastAddress: UInt32
    private let directedBroadcasts: [UInt32]
    private(set) var localAddresses: [String]
    private var fd: Int32 = -1
    private var source: DispatchSourceRead?

    init?(
        listenPort: UInt16 = LanSyncProtocol.port,
        onPacket: @escaping (Data, UInt32, UInt16) -> Void
    ) {
        self.queue = DispatchQueue(label: "ru.radiomedved.lansync.udp", qos: .utility)
        self.onPacket = onPacket
        self.multicastAddress = LanIPv4Address.parseHostOrder(LanSyncProtocol.multicastHost) ?? 0
        self.broadcastAddress = UInt32.max
        let physicalInterfaces = LanNetworkInterfaces.discover()
        self.localAddresses = LanIPv4Address.normalizeList(
            physicalInterfaces.map { LanIPv4Address.format($0.address) }
        )
        var broadcasts: [UInt32] = []
        var seenBroadcasts = Set<UInt32>()
        for interface in physicalInterfaces {
            if let broadcast = interface.broadcast,
               seenBroadcasts.insert(broadcast).inserted {
                broadcasts.append(broadcast)
            }
        }
        self.directedBroadcasts = broadcasts

        let socketFD = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard socketFD >= 0 else { return nil }

        var yes: Int32 = 1
        _ = setsockopt(socketFD, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        _ = setsockopt(socketFD, SOL_SOCKET, SO_REUSEPORT, &yes, socklen_t(MemoryLayout<Int32>.size))
        _ = setsockopt(socketFD, SOL_SOCKET, SO_BROADCAST, &yes, socklen_t(MemoryLayout<Int32>.size))

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = listenPort.bigEndian
        address.sin_addr = in_addr(s_addr: 0)
        let bindResult = withUnsafePointer(to: &address) { pointer -> Int32 in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                bind(socketFD, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else {
            Darwin.close(socketFD)
            return nil
        }

        // Привязка к физическому интерфейсу: VPN default route (utun/ppp/...)
        // не должен уводить multicast/broadcast/unicast в туннель.
        let primary = physicalInterfaces.first
        if let primary = primary {
            if primary.index != 0 {
                var interfaceIndex = primary.index
                _ = setsockopt(
                    socketFD,
                    IPPROTO_IP,
                    IP_BOUND_IF,
                    &interfaceIndex,
                    socklen_t(MemoryLayout<UInt32>.size)
                )
            }
            var multicastInterface = in_addr(s_addr: primary.address.bigEndian)
            _ = setsockopt(
                socketFD,
                IPPROTO_IP,
                IP_MULTICAST_IF,
                &multicastInterface,
                socklen_t(MemoryLayout<in_addr>.size)
            )
        }

        // imr_interface = IPv4 физического интерфейса, не INADDR_ANY/VPN.
        if let primary = primary {
            var membership = ip_mreq()
            membership.imr_multiaddr = in_addr(s_addr: multicastAddress.bigEndian)
            membership.imr_interface = in_addr(s_addr: primary.address.bigEndian)
            _ = setsockopt(
                socketFD,
                IPPROTO_IP,
                IP_ADD_MEMBERSHIP,
                &membership,
                socklen_t(MemoryLayout<ip_mreq>.size)
            )
        }
        var ttl: UInt8 = 1
        _ = setsockopt(socketFD, IPPROTO_IP, IP_MULTICAST_TTL, &ttl, socklen_t(MemoryLayout<UInt8>.size))
        var loopEnabled: UInt8 = 1
        _ = setsockopt(
            socketFD,
            IPPROTO_IP,
            IP_MULTICAST_LOOP,
            &loopEnabled,
            socklen_t(MemoryLayout<UInt8>.size)
        )

        let flags = fcntl(socketFD, F_GETFL, 0)
        if flags >= 0 {
            _ = fcntl(socketFD, F_SETFL, flags | O_NONBLOCK)
        }

        self.fd = socketFD

        let readSource = DispatchSource.makeReadSource(fileDescriptor: socketFD, queue: queue)
        readSource.setEventHandler { [weak self] in
            self?.readAvailable()
        }
        readSource.setCancelHandler {
            Darwin.close(socketFD)
        }
        self.source = readSource
        readSource.resume()
    }

    func sendMulticast(_ data: Data) {
        queue.async { [weak self] in
            guard let self = self, self.fd >= 0 else { return }
            self.sendOnQueue(data, address: self.multicastAddress, port: LanSyncProtocol.port)
        }
    }

    func sendBroadcast(_ data: Data) {
        queue.async { [weak self] in
            guard let self = self, self.fd >= 0 else { return }
            self.sendOnQueue(data, address: self.broadcastAddress, port: LanSyncProtocol.port)
            for broadcast in self.directedBroadcasts where broadcast != self.broadcastAddress {
                self.sendOnQueue(data, address: broadcast, port: LanSyncProtocol.port)
            }
        }
    }

    func sendUnicast(_ data: Data, address: UInt32, port: UInt16 = LanSyncProtocol.port) {
        queue.async { [weak self] in
            guard let self = self, self.fd >= 0, address != 0, port != 0 else { return }
            self.sendOnQueue(data, address: address, port: port)
        }
    }

    func sendUnicast(_ data: Data, to endpoint: LanUdpEndpoint) {
        sendUnicast(data, address: endpoint.address, port: endpoint.port)
    }

    /// Отправляет bye по всем каналам и закрывает сокет в рамках одной очереди.
    func sendAndClose(data: Data, unicastTargets: [LanUdpEndpoint]) {
        queue.async {
            if self.fd >= 0 {
                self.sendOnQueue(data, address: self.multicastAddress, port: LanSyncProtocol.port)
                self.sendOnQueue(data, address: self.broadcastAddress, port: LanSyncProtocol.port)
                for broadcast in self.directedBroadcasts where broadcast != self.broadcastAddress {
                    self.sendOnQueue(data, address: broadcast, port: LanSyncProtocol.port)
                }
                var seen = Set<LanUdpEndpoint>()
                for target in unicastTargets where target.address != 0 && target.port != 0 {
                    guard seen.insert(target).inserted else { continue }
                    self.sendOnQueue(data, address: target.address, port: target.port)
                }
            }
            self.closeOnQueue()
        }
    }

    func close() {
        queue.async {
            self.closeOnQueue()
        }
    }

    private func closeOnQueue() {
        if let source = source {
            self.source = nil
            fd = -1
            source.cancel()
        } else if fd >= 0 {
            Darwin.close(fd)
            fd = -1
        }
    }

    private func sendOnQueue(_ data: Data, address: UInt32, port: UInt16) {
        guard fd >= 0, !data.isEmpty, data.count <= LanSyncProtocol.maxPacketBytes, port != 0 else { return }
        var target = sockaddr_in()
        target.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        target.sin_family = sa_family_t(AF_INET)
        target.sin_port = port.bigEndian
        target.sin_addr = in_addr(s_addr: address.bigEndian)
        _ = data.withUnsafeBytes { rawBuffer -> Int in
            guard let baseAddress = rawBuffer.baseAddress else { return -1 }
            return withUnsafePointer(to: &target) { pointer -> Int in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                    sendto(
                        fd,
                        baseAddress,
                        data.count,
                        0,
                        sockaddrPointer,
                        socklen_t(MemoryLayout<sockaddr_in>.size)
                    )
                }
            }
        }
    }

    private func readAvailable() {
        guard fd >= 0 else { return }
        let bufferSize = 8192
        var buffer = [UInt8](repeating: 0, count: bufferSize)
        while true {
            var sender = sockaddr_in()
            var senderLength = socklen_t(MemoryLayout<sockaddr_in>.size)
            let received = withUnsafeMutablePointer(to: &sender) { senderPointer -> Int in
                senderPointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer -> Int in
                    buffer.withUnsafeMutableBytes { rawBuffer -> Int in
                        guard let baseAddress = rawBuffer.baseAddress else { return -1 }
                        return recvfrom(
                            fd,
                            baseAddress,
                            bufferSize,
                            0,
                            sockaddrPointer,
                            &senderLength
                        )
                    }
                }
            }
            if received <= 0 { break }
            guard senderLength >= socklen_t(MemoryLayout<sockaddr_in>.size),
                  sender.sin_family == sa_family_t(AF_INET),
                  received <= bufferSize else { continue }
            let data = Data(buffer.prefix(received))
            let address = UInt32(bigEndian: sender.sin_addr.s_addr)
            let port = UInt16(bigEndian: sender.sin_port)
            onPacket(data, address, port)
        }
    }
}

// MARK: - Bonjour advertising (NetService) and unicast connections

final class LanBonjourPublisher: NSObject, NetServiceDelegate {
    private let deviceId: String
    private let deviceName: String
    private var service: NetService?

    init(deviceId: String, deviceName: String) {
        self.deviceId = deviceId
        self.deviceName = deviceName
        super.init()
    }

    func start() {
        let serviceName = "RadioMedved-\(deviceId.prefix(8))"
        let service = NetService(
            domain: LanSyncProtocol.serviceDomain,
            type: LanSyncProtocol.netServiceType,
            name: serviceName,
            port: Int32(LanSyncProtocol.port)
        )
        service.delegate = self
        let txt: [String: Data] = [
            "v": Data(String(LanSyncProtocol.version).utf8),
            "id": Data(deviceId.utf8),
            "name": Data(deviceName.utf8),
            "platform": Data(LanSyncProtocol.platform.utf8),
        ]
        service.setTXTRecord(NetService.data(fromTXTRecord: txt))
        service.schedule(in: RunLoop.current, forMode: .common)
        service.publish()
        self.service = service
    }

    func stop() {
        service?.stop()
        service = nil
    }

    func netServiceDidPublish(_ sender: NetService) {}

    func netService(_ sender: NetService, didNotPublish errorDict: [String: NSNumber]) {}

    func netServiceWillPublish(_ sender: NetService) {}
}

final class LanUnicastPeerConnection {
    private let queue: DispatchQueue
    private let connection: NWConnection
    private var isReady = false
    private var pendingData: Data?
    private var isCancelled = false
    private var cancelWhenSent = false

    init(endpoint: NWEndpoint, queue: DispatchQueue) {
        self.queue = queue
        self.connection = NWConnection(to: endpoint, using: NWParameters.udp)
        connection.stateUpdateHandler = { [weak self] state in
            self?.handle(state)
        }
        connection.start(queue: queue)
    }

    func send(_ data: Data) {
        queue.async { [weak self] in
            guard let self = self, !self.isCancelled else { return }
            if self.isReady {
                self.sendOnQueue(data)
            } else {
                self.pendingData = data
            }
        }
    }

    func sendAndCancel(_ data: Data) {
        queue.async {
            guard !self.isCancelled else { return }
            if self.isReady {
                self.connection.send(content: data, completion: .contentProcessed { _ in
                    self.cancelOnQueue()
                })
            } else {
                self.pendingData = data
                self.cancelWhenSent = true
                self.queue.asyncAfter(deadline: .now() + 0.35) {
                    self.cancelOnQueue()
                }
            }
        }
    }

    func cancel() {
        queue.async {
            self.cancelOnQueue()
        }
    }

    private func sendOnQueue(_ data: Data) {
        connection.send(content: data, completion: .contentProcessed { _ in })
    }

    private func handle(_ state: NWConnection.State) {
        guard !isCancelled else { return }
        switch state {
        case .ready:
            isReady = true
            if let pending = pendingData {
                pendingData = nil
                sendOnQueue(pending)
                if cancelWhenSent {
                    cancelOnQueue()
                }
            }
        case .failed(_), .waiting(_), .cancelled:
            isReady = false
        case .setup, .preparing:
            break
        @unknown default:
            break
        }
    }

    private func cancelOnQueue() {
        guard !isCancelled else { return }
        isCancelled = true
        isReady = false
        pendingData = nil
        connection.cancel()
    }
}

private struct LanBonjourService: @unchecked Sendable {
    let id: String
    let endpoint: NWEndpoint
}

private final class LanBonjourPeer {
    let id: String
    let endpointKey: String
    let connection: LanUnicastPeerConnection

    init(service: LanBonjourService, connection: LanUnicastPeerConnection) {
        self.id = service.id
        self.endpointKey = String(describing: service.endpoint)
        self.connection = connection
    }
}

private struct LanPeerRecord {
    let id: String
    var name: String
    var platform: String
    var nowPlaying: LanNowPlayingPayload?
    var lastSeen: Date
    var advertisedAddresses: [String]
    var listenPort: Int
    var learnedEndpoint: LanPeerEndpoint?

    init(packet: LanStatePacket, lastSeen: Date) {
        self.id = packet.deviceId
        self.name = packet.deviceName
        self.platform = packet.platform
        self.nowPlaying = packet.nowPlaying
        self.lastSeen = lastSeen
        self.advertisedAddresses = packet.addresses
        self.listenPort = packet.listenPort
        self.learnedEndpoint = nil
    }
}

// MARK: - LAN Sync service

@MainActor
final class LanSyncService: ObservableObject {
    @Published private(set) var peers: [LanPeer] = []
    @Published private(set) var activeDeviceId: String? = nil
    @Published private(set) var isRunning = false

    let deviceId: String
    let deviceName: String
    private let defaults: UserDefaults
    private let bonjourQueue = DispatchQueue(label: "ru.radiomedved.lansync.bonjour", qos: .utility)
    private var callbacks: LanSyncCallbacks?
    private var arbitrator: LanSyncArbitrator
    private var snapshot: LanSyncSnapshot = .empty
    private var peerRecords: [String: LanPeerRecord] = [:]
    private var knownPeers: [LanKnownPeer] = []
    private var localAddresses: [String] = []
    private var lastKnownPeerPersist = Date.distantPast
    private var bonjourPeers: [String: LanBonjourPeer] = [:]
    private var udpSocket: LanUdpSocket?
    private var publisher: LanBonjourPublisher?
    private var browser: NWBrowser?
    private var bonjourListener: NWListener?
    private var inboundConnections: [ObjectIdentifier: NWConnection] = [:]
    private var tickerTask: Task<Void, Never>?
    private var dirtyFlushTask: Task<Void, Never>?
    private var pendingDirty = false
    private var lastDirtySentAt = Date.distantPast
    private var started = false
    private var terminationObserver: NSObjectProtocol?

    init(
        defaults: UserDefaults = .standard,
        deviceId: String? = nil,
        deviceName: String? = nil
    ) {
        let resolvedId = deviceId ?? LanDeviceIdentity.resolveDeviceId(defaults: defaults)
        self.deviceId = resolvedId
        self.deviceName = deviceName ?? LanDeviceIdentity.localDeviceName()
        self.defaults = defaults
        self.arbitrator = LanSyncArbitrator(selfDeviceId: resolvedId)
    }

    var isLocalActiveDevice: Bool {
        activeDeviceId == deviceId
    }

    /// Активно удалённое устройство (не self и не nil); только чтение.
    var hasRemoteActiveDevice: Bool {
        guard let activeDeviceId = activeDeviceId else { return false }
        return activeDeviceId != deviceId
    }

    var activePeer: LanPeer? {
        guard let activeDeviceId = activeDeviceId, activeDeviceId != deviceId else { return nil }
        return peers.first(where: { $0.id == activeDeviceId })
    }

    var isActiveDeviceUnavailable: Bool {
        LanActiveDevicePolicy.isUnavailable(
            activeDeviceId: activeDeviceId,
            selfDeviceId: deviceId,
            onlinePeerIds: Set(peerRecords.keys)
        )
    }

    func configure(callbacks: LanSyncCallbacks) {
        self.callbacks = callbacks
        self.snapshot = callbacks.readSnapshot()
    }

    /// Явный выбор устройства из UI: self или онлайн-peer. Невалидный id
    /// игнорируется, повторный выбор текущего активного — no-op.
    func selectActiveDevice(_ id: String) {
        guard let candidate = LanActiveDeviceId.normalize(id) else { return }
        let peerIds = Set(peerRecords.keys)
        guard LanActiveDevicePolicy.canSelect(
            candidate,
            selfDeviceId: deviceId,
            onlinePeerIds: peerIds
        ) else { return }
        guard candidate != activeDeviceId else { return }

        activeDeviceId = candidate
        if let callbacks = callbacks {
            callbacks.applyActiveDeviceSelection(candidate == deviceId)
            snapshot = callbacks.readSnapshot()
        }
        guard started else { return }
        _ = arbitrator.beginLocalChange()
        pendingDirty = true
        scheduleDirtyFlush()
    }

    /// Вызывается перед локальной командой эфира в AudioPlayer.
    /// Возвращает true, если звук должен играть локально; при active == nil
    /// или оффлайн-активном назначает активным это устройство (rev поднимет
    /// последующий handleLocalStateChanged с уже изменённым playback).
    func resolveLiveOwnershipForLocalCommand() -> Bool {
        let peerIds = Set(peerRecords.keys)
        guard LanActiveDevicePolicy.shouldClaimLocalOwnership(
            activeDeviceId: activeDeviceId,
            selfDeviceId: deviceId,
            onlinePeerIds: peerIds
        ) else { return false }
        if activeDeviceId != deviceId {
            activeDeviceId = deviceId
        }
        return true
    }

    func start() {
        guard !started, callbacks != nil else { return }
        started = true
        snapshot = callbacks?.readSnapshot() ?? .empty
        knownPeers = LanKnownPeerStore.load(defaults: defaults)
        localAddresses = LanNetworkInterfaces.localAddresses()
        lastKnownPeerPersist = .distantPast

        let socket = LanUdpSocket(onPacket: { [weak self] data, senderAddress, senderPort in
            Task { @MainActor [weak self] in
                self?.handleIncoming(
                    data: data,
                    senderAddress: senderAddress,
                    senderPort: senderPort
                )
            }
        })
        udpSocket = socket
        if let socket = socket, !socket.localAddresses.isEmpty {
            localAddresses = socket.localAddresses
        }

        let publisher = LanBonjourPublisher(deviceId: deviceId, deviceName: deviceName)
        self.publisher = publisher
        publisher.start()
        startBonjourListener()
        startBrowser()

        terminationObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.shutdown()
            }
        }

        isRunning = true
        // Немедленный state + unicast-hello сохранённым peer'ам из UserDefaults.
        sendCurrentState()
        startTicker()
    }

    /// Отправляет bye и корректно останавливает сеть (вызывается при завершении и в тестах).
    func shutdown() {
        guard started else { return }
        started = false
        isRunning = false
        tickerTask?.cancel()
        tickerTask = nil
        cancelPendingDirty()

        let unicastTargets = currentUnicastTargets()
        if let bye = LanSyncCodec.encodeBye(deviceId: deviceId) {
            for peer in bonjourPeers.values {
                peer.connection.sendAndCancel(bye)
            }
            udpSocket?.sendAndClose(data: bye, unicastTargets: unicastTargets)
        } else {
            for peer in bonjourPeers.values {
                peer.connection.cancel()
            }
            udpSocket?.close()
        }
        udpSocket = nil
        bonjourPeers.removeAll()
        peerRecords.removeAll()
        refreshPublishedPeers()
        LanKnownPeerStore.save(knownPeers, defaults: defaults)

        if let observer = terminationObserver {
            NotificationCenter.default.removeObserver(observer)
            terminationObserver = nil
        }
        if let browser = browser {
            bonjourQueue.async {
                browser.cancel()
            }
            self.browser = nil
        }
        bonjourListener?.cancel()
        bonjourListener = nil
        for (_, connection) in inboundConnections {
            connection.cancel()
        }
        inboundConnections.removeAll()
        publisher?.stop()
        publisher = nil
    }

    /// Принимает Bonjour/unicast UDP на том же порту 47820 (IPv4/IPv6).
    /// Основной BSD-сокет остаётся для multicast/broadcast; ошибки слушателя
    /// не критичны, если второй сокет не смог занять порт.
    private func startBonjourListener() {
        let parameters = NWParameters.udp
        parameters.allowLocalEndpointReuse = true
        guard let port = NWEndpoint.Port(rawValue: LanSyncProtocol.port) else { return }
        let listener: NWListener
        do {
            listener = try NWListener(using: parameters, on: port)
        } catch {
            return
        }
        listener.newConnectionHandler = { [weak self, weak listener] connection in
            Task { @MainActor [weak self] in
                guard let self = self, let listener = listener, self.bonjourListener === listener else {
                    connection.cancel()
                    return
                }
                self.acceptInbound(connection)
            }
        }
        listener.start(queue: bonjourQueue)
        self.bonjourListener = listener
    }

    private func acceptInbound(_ connection: NWConnection) {
        inboundConnections[ObjectIdentifier(connection)] = connection
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            switch state {
            case .failed, .cancelled:
                guard let connection = connection else { return }
                Task { @MainActor [weak self] in
                    self?.inboundConnections.removeValue(forKey: ObjectIdentifier(connection))
                }
            default:
                break
            }
        }
        connection.start(queue: bonjourQueue)
        receiveNext(on: connection)
    }

    private nonisolated func receiveNext(on connection: NWConnection) {
        connection.receiveMessage { [weak self, weak connection] data, _, _, error in
            guard let connection = connection else { return }
            if let data = data, !data.isEmpty {
                Task { @MainActor [weak self] in
                    self?.handleIncoming(data: data, senderAddress: 0, senderPort: 0)
                }
            }
            if error != nil {
                connection.cancel()
            } else {
                self?.receiveNext(on: connection)
            }
        }
    }

    /// Локальное изменение состояния: поднимает Lamport rev и отправляет state с троттлингом.
    func handleLocalStateChanged() {
        guard started, let callbacks = callbacks else { return }
        let next = callbacks.readSnapshot()
        guard next != snapshot else { return }
        snapshot = next
        _ = arbitrator.beginLocalChange()
        pendingDirty = true
        scheduleDirtyFlush()
    }

    private func scheduleDirtyFlush() {
        let now = Date()
        let elapsed = now.timeIntervalSince(lastDirtySentAt)
        if elapsed >= LanSyncProtocol.dirtyThrottle {
            flushDirty()
            return
        }
        guard dirtyFlushTask == nil else { return }
        let delay = Swift.max(LanSyncProtocol.dirtyThrottle - elapsed, 0.001)
        let nanos = UInt64(delay * 1_000_000_000)
        dirtyFlushTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(nanoseconds: nanos)
            } catch {
                return
            }
            self?.flushDirty()
        }
    }

    private func flushDirty() {
        dirtyFlushTask = nil
        guard pendingDirty else { return }
        pendingDirty = false
        lastDirtySentAt = Date()
        sendCurrentState()
    }

    private func cancelPendingDirty() {
        dirtyFlushTask?.cancel()
        dirtyFlushTask = nil
        pendingDirty = false
    }

    private func startTicker() {
        tickerTask?.cancel()
        let tickSeconds = 0.5
        let ticksPerHeartbeat = max(1, Int(LanSyncProtocol.heartbeatInterval / tickSeconds))
        let tickNanoseconds = UInt64(tickSeconds * 1_000_000_000)
        tickerTask = Task { @MainActor [weak self] in
            var tick = 0
            while !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds: tickNanoseconds)
                } catch {
                    return
                }
                guard let self = self else { return }
                tick += 1
                self.prunePeers()
                if tick % ticksPerHeartbeat == 0 {
                    self.refreshLocalAddresses()
                    self.pruneKnownPeers()
                    self.sendCurrentState()
                }
            }
        }
    }

    private func startBrowser() {
        let browser = NWBrowser(
            for: .bonjour(type: LanSyncProtocol.serviceType, domain: LanSyncProtocol.serviceDomain),
            using: NWParameters.udp
        )
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let discovered: [LanBonjourService] = results.compactMap { result in
                guard case let .bonjour(txt) = result.metadata else { return nil }
                guard txt["v"] == String(LanSyncProtocol.version),
                      let rawId = txt["id"]?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !rawId.isEmpty,
                      rawId.count <= 128 else { return nil }
                return LanBonjourService(id: rawId, endpoint: result.endpoint)
            }
            Task { @MainActor [weak self] in
                self?.updateBonjourServices(discovered)
            }
        }
        browser.start(queue: bonjourQueue)
        self.browser = browser
    }

    private func updateBonjourServices(_ services: [LanBonjourService]) {
        guard started else { return }
        let valid = services.filter { $0.id != deviceId }
        let newIds = Set(valid.map { $0.id })
        let currentIds = Array(bonjourPeers.keys)
        for id in currentIds where !newIds.contains(id) {
            bonjourPeers[id]?.connection.cancel()
            bonjourPeers.removeValue(forKey: id)
        }
        for service in valid {
            let endpointKey = String(describing: service.endpoint)
            if let existing = bonjourPeers[service.id] {
                if existing.endpointKey != endpointKey {
                    existing.connection.cancel()
                    let connection = LanUnicastPeerConnection(endpoint: service.endpoint, queue: bonjourQueue)
                    bonjourPeers[service.id] = LanBonjourPeer(service: service, connection: connection)
                    if let data = makeStateData() {
                        connection.send(data)
                    }
                }
            } else {
                let connection = LanUnicastPeerConnection(endpoint: service.endpoint, queue: bonjourQueue)
                bonjourPeers[service.id] = LanBonjourPeer(service: service, connection: connection)
                if let data = makeStateData() {
                    connection.send(data)
                }
            }
        }
    }

    private func handleIncoming(data: Data, senderAddress: UInt32, senderPort: UInt16) {
        guard started else { return }
        guard let packet = LanSyncCodec.decode(data) else { return }
        switch packet {
        case .bye(let peerId):
            guard peerId != self.deviceId else { return }
            removePeer(id: peerId)
        case .state(let state):
            guard state.deviceId != deviceId else { return }
            let now = Date()
            let isNewPeer = peerRecords[state.deviceId] == nil
            var record = peerRecords[state.deviceId] ?? LanPeerRecord(packet: state, lastSeen: now)
            record.name = state.deviceName
            record.platform = state.platform
            record.nowPlaying = state.nowPlaying
            record.lastSeen = now
            record.advertisedAddresses = state.addresses
            record.listenPort = state.listenPort
            if let learned = learnedEndpoint(address: senderAddress, port: senderPort) {
                record.learnedEndpoint = learned
            }
            peerRecords[state.deviceId] = record
            let recordEndpoints = endpoints(for: record)
            let previousKnown = knownPeers.first(where: { $0.id == state.deviceId })
            knownPeers = LanKnownPeerStore.upsert(
                knownPeers,
                id: state.deviceId,
                endpoints: recordEndpoints,
                now: now
            )
            let endpointsChanged = previousKnown?.endpoints != recordEndpoints
            if previousKnown == nil
                || endpointsChanged
                || now.timeIntervalSince(lastKnownPeerPersist) >= 30 {
                LanKnownPeerStore.save(knownPeers, defaults: defaults, now: now)
                lastKnownPeerPersist = now
            }
            refreshPublishedPeers()

            let shouldApply = arbitrator.receive(
                remoteRev: state.rev,
                remoteDeviceId: state.deviceId
            )
            if shouldApply {
                applyRemote(state)
            }
            let incomingSnapshot = LanSyncSnapshot(packet: state)
            if LanSyncEchoPolicy.shouldSendOwnState(
                isNewPeer: isNewPeer,
                acceptedRemote: shouldApply,
                remoteSnapshot: incomingSnapshot,
                localSnapshot: snapshot
            ) {
                sendCurrentState()
            }
        }
    }

    private func learnedEndpoint(address: UInt32, port: UInt16) -> LanPeerEndpoint? {
        guard address != 0, port != 0,
              LanIPv4Address.isTransportAddress(address) else { return nil }
        return LanPeerEndpoint(address: LanIPv4Address.format(address), port: Int(port))
    }

    private func endpoints(for record: LanPeerRecord) -> [LanPeerEndpoint] {
        var raw = record.advertisedAddresses.map {
            LanPeerEndpoint(address: $0, port: record.listenPort)
        }
        if let learned = record.learnedEndpoint {
            raw.append(learned)
        }
        return LanKnownPeerStore.normalizedEndpoints(raw)
    }

    private func udpTarget(for endpoint: LanPeerEndpoint) -> LanUdpEndpoint? {
        guard let address = LanIPv4Address.parseHostOrder(endpoint.address),
              (1...65535).contains(endpoint.port) else { return nil }
        return LanUdpEndpoint(address: address, port: UInt16(endpoint.port))
    }

    private func currentUnicastTargets() -> [LanUdpEndpoint] {
        var targets: [LanUdpEndpoint] = []
        var seen = Set<LanUdpEndpoint>()
        for record in peerRecords.values {
            for endpoint in endpoints(for: record) {
                guard let target = udpTarget(for: endpoint),
                      seen.insert(target).inserted else { continue }
                targets.append(target)
            }
        }
        for peer in knownPeers {
            for endpoint in peer.endpoints {
                guard let target = udpTarget(for: endpoint),
                      seen.insert(target).inserted else { continue }
                targets.append(target)
            }
        }
        return targets
    }

    private func refreshLocalAddresses() {
        let updated = LanNetworkInterfaces.localAddresses()
        if updated != localAddresses {
            localAddresses = updated
        }
    }

    private func pruneKnownPeers() {
        let pruned = LanKnownPeerStore.prune(knownPeers, now: Date())
        if pruned != knownPeers {
            knownPeers = pruned
            LanKnownPeerStore.save(pruned, defaults: defaults)
        }
    }

    private func applyRemote(_ packet: LanStatePacket) {
        guard let callbacks = callbacks else { return }
        // playback: null (подкаст/превью) не меняет activeDeviceId и не трогает
        // локальное воспроизведение; применяются только громкость/mute/эквалайзер.
        if packet.playback != nil, activeDeviceId != packet.activeDeviceId {
            activeDeviceId = packet.activeDeviceId
        }
        let effectiveActiveDeviceId = activeDeviceId
        let localNonLive = callbacks.localStateIsNonLive()
        callbacks.applyVolume(packet.volume, packet.muted)
        callbacks.applyEqualizer(packet.equalizer)
        callbacks.applyRemoteActiveDevice(effectiveActiveDeviceId, packet.playback, localNonLive)
        snapshot = callbacks.readSnapshot()
        cancelPendingDirty()
    }

    private func makeStateData() -> Data? {
        guard let callbacks = callbacks else { return nil }
        let current = callbacks.readSnapshot()
        let packet = LanStatePacket(
            deviceId: deviceId,
            deviceName: deviceName,
            platform: LanSyncProtocol.platform,
            rev: arbitrator.localRev,
            activeDeviceId: activeDeviceId,
            volume: current.volume,
            muted: current.muted,
            playback: current.playback,
            equalizer: current.equalizer,
            nowPlaying: callbacks.readNowPlaying(),
            addresses: localAddresses,
            listenPort: LanSyncProtocol.defaultListenPort
        )
        return LanSyncCodec.encodeState(packet)
    }

    private func sendCurrentState() {
        guard started, let data = makeStateData() else { return }
        udpSocket?.sendMulticast(data)
        udpSocket?.sendBroadcast(data)
        for target in currentUnicastTargets() {
            udpSocket?.sendUnicast(data, to: target)
        }
        for peer in bonjourPeers.values {
            peer.connection.send(data)
        }
    }

    private func prunePeers() {
        let cutoff = Date().addingTimeInterval(-LanSyncProtocol.peerTimeout)
        let expired = peerRecords.filter { $0.value.lastSeen < cutoff }.map { $0.key }
        guard !expired.isEmpty else { return }
        for id in expired {
            peerRecords.removeValue(forKey: id)
        }
        refreshPublishedPeers()
    }

    private func removePeer(id: String) {
        var changed = false
        if peerRecords.removeValue(forKey: id) != nil {
            changed = true
        }
        if let bonjour = bonjourPeers.removeValue(forKey: id) {
            bonjour.connection.cancel()
            changed = true
        }
        let beforeKnown = knownPeers
        knownPeers = LanKnownPeerStore.remove(knownPeers, id: id)
        if knownPeers != beforeKnown {
            LanKnownPeerStore.save(knownPeers, defaults: defaults)
            lastKnownPeerPersist = Date()
            changed = true
        }
        if changed {
            refreshPublishedPeers()
        }
    }

    private func refreshPublishedPeers() {
        let updated = peerRecords.values.map { record in
            LanPeer(
                id: record.id,
                name: record.name,
                platform: record.platform,
                nowPlayingTitle: record.nowPlaying?.title,
                nowPlayingArtist: record.nowPlaying?.artist
            )
        }.sorted { lhs, rhs in
            let byName = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            if byName != .orderedSame {
                return byName == .orderedAscending
            }
            return lhs.id < rhs.id
        }
        if updated != peers {
            peers = updated
        }
    }
}
