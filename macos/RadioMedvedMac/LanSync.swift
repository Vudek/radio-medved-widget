import Foundation
import Combine
import Network
import Darwin
import AppKit

// LAN Sync v2 для macOS (docs/LAN_SYNC.md).
//
// Транспорт:
//  • Bonjour/mDNS: NWListener публикует `_radiomedved._udp` (TXT: v=2, id, name,
//    platform=macos) и принимает unicast; NWBrowser ищет соседей и отправляет
//    им state-датаграммы unicast через NWConnection.
//  • Multicast 239.255.77.77:47820 (TTL=1, loopback) + broadcast
//    255.255.255.255:47820 + directed broadcast физических подсетей через
//    отдельный POSIX UDP-сокет (SO_REUSEADDR/SO_REUSEPORT). Сокет привязан к
//    физическому IPv4-интерфейсу (IP_BOUND_IF / IP_MULTICAST_IF), поэтому
//    VPN-маршрут по умолчанию (utun/ppp/ipsec/...) не ломает LAN-обмен.
//  • Прямой UDP unicast: адреса/порт из state-пакета, адрес отправителя из
//    recvfrom и сохранённые peer-endpoint'ы из UserDefaults (до 16).
//  • Любая ошибка сокета/Bonjour не роняет приложение: каналы работают
//    независимо и деградируют по отдельности.

// MARK: - Endpoint metadata

struct LanUDPEndpoint: Hashable {
    let host: String
    let port: UInt16

    var key: String { "\(host):\(port)" }
}

private struct LanPhysicalInterface {
    let name: String
    let index: UInt32
    let address: String
    let addressInAddr: in_addr
    let broadcast: String?
}

private struct LanKnownPeerEndpoint {
    let endpoint: LanUDPEndpoint
    let deviceId: String
    var lastSeen: Date
}

// MARK: - POSIX multicast/broadcast/unicast transport

final class LanUDPTransport {
    private let queue = DispatchQueue(label: "ru.radiomedved.mac.lan.udp", qos: .utility)
    private var fd: Int32 = -1
    private var source: DispatchSourceRead?
    private var interfaces: [LanPhysicalInterface] = []
    /// Адреса физических IPv4-интерфейсов, которые рекламируются в state.
    /// Заполняется синхронно в start() до возврата.
    private(set) var localAddresses: [String] = []
    /// Вызывается на внутренней очереди; сервис сам переходит на MainActor.
    var onDatagram: ((Data, LanUDPEndpoint?) -> Void)?

    func start() -> Bool {
        var created: Int32 = -1
        queue.sync {
            created = self.openSocket()
            guard created >= 0 else { return }
            self.fd = created
            let readSource = DispatchSource.makeReadSource(fileDescriptor: created, queue: self.queue)
            readSource.setEventHandler { [weak self] in
                guard let self = self else { return }
                let current = self.fd
                if current >= 0 {
                    self.receiveDatagram(fd: current)
                }
            }
            let closeFd = created
            readSource.setCancelHandler {
                close(closeFd)
            }
            self.source = readSource
            readSource.resume()
        }
        return created >= 0
    }

    func stop() {
        queue.sync {
            self.fd = -1
            self.source?.cancel()
            self.source = nil
            self.interfaces = []
            self.localAddresses = []
        }
    }

    deinit {
        source?.cancel()
    }

    /// Асинхронная отправка: multicast + глобальный broadcast + directed
    /// broadcast физических подсетей + unicast на известные endpoint'ы.
    func send(_ data: Data, unicastEndpoints: [LanUDPEndpoint] = []) {
        guard !data.isEmpty else { return }
        let endpoints = unicastEndpoints
        queue.async { [weak self] in
            guard let self = self, self.fd >= 0 else { return }
            self.sendToAll(data: data, unicastEndpoints: endpoints)
        }
    }

    /// Синхронная отправка — для `bye` при завершении приложения.
    func sendSync(_ data: Data, unicastEndpoints: [LanUDPEndpoint] = []) {
        guard !data.isEmpty else { return }
        let endpoints = unicastEndpoints
        queue.sync {
            guard self.fd >= 0 else { return }
            self.sendToAll(data: data, unicastEndpoints: endpoints)
        }
    }

    // MARK: Socket setup

    private func openSocket() -> Int32 {
        let physicalInterfaces = Self.enumeratePhysicalInterfaces()
        let primary = physicalInterfaces.first

        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return -1 }
        var yes: Int32 = 1
        let optionSize = socklen_t(MemoryLayout<Int32>.size)
        _ = setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, optionSize)
        _ = setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, &yes, optionSize)
        _ = setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &yes, optionSize)

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = LanSyncConstants.udpPort.bigEndian
        address.sin_addr = in_addr(s_addr: inet_addr("0.0.0.0"))
        let bound = withUnsafePointer(to: &address) { pointer -> Int32 in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                bind(fd, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else {
            close(fd)
            return -1
        }

        var ttl: UInt8 = 1
        _ = setsockopt(fd, IPPROTO_IP, IP_MULTICAST_TTL, &ttl, socklen_t(MemoryLayout<UInt8>.size))
        var loop: UInt8 = 1
        _ = setsockopt(fd, IPPROTO_IP, IP_MULTICAST_LOOP, &loop, socklen_t(MemoryLayout<UInt8>.size))
        configurePhysicalInterface(fd: fd, primary: primary)
        joinMulticastGroup(fd: fd, interface: primary)
        interfaces = physicalInterfaces
        localAddresses = LanSyncNormalize.addresses(physicalInterfaces.map { $0.address })
        return fd
    }

    /// Привязывает исходящий трафик к физическому интерфейсу, чтобы VPN не
    /// уводил multicast/broadcast/unicast в туннель. Если IP_BOUND_IF не
    /// поддерживается, остаётся хотя бы выбор multicast-интерфейса.
    private func configurePhysicalInterface(fd: Int32, primary: LanPhysicalInterface?) {
        guard let primary = primary else { return }
        if primary.index != 0 {
            var interfaceIndex = primary.index
            _ = setsockopt(
                fd,
                IPPROTO_IP,
                IP_BOUND_IF,
                &interfaceIndex,
                socklen_t(MemoryLayout<UInt32>.size)
            )
        }
        var multicastInterface = primary.addressInAddr
        _ = setsockopt(
            fd,
            IPPROTO_IP,
            IP_MULTICAST_IF,
            &multicastInterface,
            socklen_t(MemoryLayout<in_addr>.size)
        )
    }

    /// Вступает в группу 239.255.77.77 на физическом интерфейсе (imr_interface
    /// = его IPv4); при отсутствии физических интерфейсов — INADDR_ANY.
    private func joinMulticastGroup(fd: Int32, interface: LanPhysicalInterface?) {
        var membership = ip_mreq()
        membership.imr_multiaddr.s_addr = inet_addr(LanSyncConstants.multicastHost)
        membership.imr_interface = interface?.addressInAddr ?? in_addr(s_addr: 0)
        _ = setsockopt(
            fd,
            IPPROTO_IP,
            IP_ADD_MEMBERSHIP,
            &membership,
            socklen_t(MemoryLayout<ip_mreq>.size)
        )
    }

    // MARK: Interface enumeration

    /// Перечисляет физические IPv4-интерфейсы через getifaddrs, игнорируя
    /// loopback и VPN/виртуальные интерфейсы; en* идут первыми.
    private static func enumeratePhysicalInterfaces() -> [LanPhysicalInterface] {
        var result: [LanPhysicalInterface] = []
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let first = interfaces else { return [] }
        defer { freeifaddrs(first) }

        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let pointer = cursor {
            cursor = pointer.pointee.ifa_next
            let flags = Int32(pointer.pointee.ifa_flags)
            guard (flags & IFF_UP) != 0,
                  (flags & IFF_LOOPBACK) == 0,
                  let addressPointer = pointer.pointee.ifa_addr,
                  addressPointer.pointee.sa_family == UInt8(AF_INET) else { continue }

            let name = String(cString: pointer.pointee.ifa_name)
            guard isPhysicalInterfaceName(name) else { continue }

            let interfaceSockaddr = UnsafeRawPointer(addressPointer)
                .assumingMemoryBound(to: sockaddr_in.self)
                .pointee
            let hostOrder = UInt32(bigEndian: interfaceSockaddr.sin_addr.s_addr)
            guard hostOrder != 0 else { continue }
            let rawAddress = ipv4String(hostOrder)
            guard let address = LanSyncNormalize.ipv4Address(rawAddress) else { continue }

            var broadcast: String?
            if (flags & IFF_BROADCAST) != 0,
               let netmaskPointer = pointer.pointee.ifa_netmask,
               netmaskPointer.pointee.sa_family == UInt8(AF_INET) {
                let netmaskSockaddr = UnsafeRawPointer(netmaskPointer)
                    .assumingMemoryBound(to: sockaddr_in.self)
                    .pointee
                let maskHost = UInt32(bigEndian: netmaskSockaddr.sin_addr.s_addr)
                let hostBits = ~maskHost
                if maskHost != 0, hostBits != 0 {
                    let broadcastHost = (hostOrder & maskHost) | hostBits
                    let candidate = ipv4String(broadcastHost)
                    if candidate != address, LanSyncNormalize.ipv4Address(candidate) != nil {
                        broadcast = candidate
                    }
                }
            }

            let index = UInt32(name.withCString { if_nametoindex($0) })
            result.append(LanPhysicalInterface(
                name: name,
                index: index,
                address: address,
                addressInAddr: interfaceSockaddr.sin_addr,
                broadcast: broadcast
            ))
        }

        result.sort { lhs, rhs in
            let lhsPreferred = lhs.name.hasPrefix("en")
            let rhsPreferred = rhs.name.hasPrefix("en")
            if lhsPreferred != rhsPreferred { return lhsPreferred }
            if lhs.name != rhs.name { return lhs.name < rhs.name }
            return lhs.address < rhs.address
        }
        return result
    }

    private static func isPhysicalInterfaceName(_ name: String) -> Bool {
        let lower = name.lowercased()
        if lower.hasPrefix("en") { return true }
        if lower.hasPrefix("lo") { return false }
        let ignoredPrefixes = [
            "utun", "ppp", "ipsec", "tun", "tap", "wg", "tailscale", "zerotier",
            "bridge", "awdl", "llw", "anpi", "ap", "gif", "stf", "pktap", "feth",
            "vmnet", "vboxnet", "veth", "docker", "zt", "ts",
        ]
        return !ignoredPrefixes.contains { lower.hasPrefix($0) }
    }

    private static func ipv4String(_ hostOrder: UInt32) -> String {
        let first = (hostOrder >> 24) & 0xFF
        let second = (hostOrder >> 16) & 0xFF
        let third = (hostOrder >> 8) & 0xFF
        let fourth = hostOrder & 0xFF
        return "\(first).\(second).\(third).\(fourth)"
    }

    // MARK: Sending / receiving

    private func sendToAll(data: Data, unicastEndpoints: [LanUDPEndpoint]) {
        sendTo(host: LanSyncConstants.multicastHost, port: LanSyncConstants.udpPort, data: data)
        sendTo(host: LanSyncConstants.broadcastHost, port: LanSyncConstants.udpPort, data: data)
        for interface in interfaces {
            if let broadcast = interface.broadcast {
                sendTo(host: broadcast, port: LanSyncConstants.udpPort, data: data)
            }
        }
        for endpoint in unicastEndpoints {
            sendTo(host: endpoint.host, port: endpoint.port, data: data)
        }
    }

    private func receiveDatagram(fd: Int32) {
        var buffer = [UInt8](repeating: 0, count: 65535)
        var address = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let count = buffer.withUnsafeMutableBytes { raw -> Int in
            guard let base = raw.baseAddress else { return -1 }
            return withUnsafeMutablePointer(to: &address) { pointer -> Int in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                    recvfrom(fd, base, raw.count, 0, sockaddrPointer, &length)
                }
            }
        }
        guard count > 0, count <= buffer.count else { return }
        let data = Data(buffer[0..<count])
        onDatagram?(data, Self.endpoint(from: address))
    }

    private static func endpoint(from address: sockaddr_in) -> LanUDPEndpoint? {
        let hostOrder = UInt32(bigEndian: address.sin_addr.s_addr)
        let port = UInt16(bigEndian: address.sin_port)
        guard hostOrder != 0, port != 0 else { return nil }
        return LanUDPEndpoint(host: ipv4String(hostOrder), port: port)
    }

    private func sendTo(host: String, port: UInt16, data: Data) {
        guard port != 0 else { return }
        var parsedAddress = in_addr()
        let parsed = host.withCString { cString in
            withUnsafeMutablePointer(to: &parsedAddress) { pointer in
                inet_pton(AF_INET, cString, UnsafeMutableRawPointer(pointer))
            }
        }
        guard parsed == 1 else { return }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr = parsedAddress
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                    _ = sendto(
                        fd,
                        base,
                        data.count,
                        0,
                        sockaddrPointer,
                        socklen_t(MemoryLayout<sockaddr_in>.size)
                    )
                }
            }
        }
    }
}

// MARK: - Sync service

@MainActor
final class LanSyncService: ObservableObject {
    @Published private(set) var peers: [LanSyncPeer] = []
    /// deviceId активного устройства эфира или nil, если владелец ещё не выбран.
    @Published private(set) var activeDeviceId: String? = nil
    @Published private(set) var isRunning = false
    @Published private(set) var udpAvailable = false
    @Published private(set) var bonjourReady = false

    let deviceId: String
    let deviceName: String
    var platform: String { LanSyncConstants.platform }

    private static let deviceIdKey = "rm_lan_device_id"
    private static let knownPeersKey = "rm_lan_known_peers"
    private static let maxKnownPeerEndpoints = 16
    private static let knownPeerRetention: TimeInterval = 7 * 24 * 60 * 60
    private static let knownPeerPersistInterval: TimeInterval = 30

    private let player: AudioPlayer
    private let equalizer: EqualizerStore
    private let channelProvider: (String) -> Channel?
    private let defaults: UserDefaults
    private let networkQueue = DispatchQueue(label: "ru.radiomedved.mac.lan", qos: .utility)

    private var clock = LamportClock()
    private var transport: LanUDPTransport?
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var bonjourEndpoints: [String: NWEndpoint] = [:]
    private var directEndpoints: [String: (endpoint: NWEndpoint, seenAt: Date)] = [:]
    private var knownPeerEndpoints: [String: LanKnownPeerEndpoint] = [:]
    private var lastKnownPeerPersist = Date.distantPast
    private var inboundConnections: [ObjectIdentifier: NWConnection] = [:]
    private var outboundConnections: [ObjectIdentifier: NWConnection] = [:]
    private var peerRegistry = LanSyncPeerRegistry()
    private var cancellables = Set<AnyCancellable>()
    private var heartbeatCancellable: AnyCancellable?
    private var pruneCancellable: AnyCancellable?
    private var dirtyWorkItem: DispatchWorkItem?
    private var listenerRestartWorkItem: DispatchWorkItem?
    private var lastSentAt: Date?
    private var lastAnnouncedPayload: LanSyncPayload?
    private var isApplyingRemote = false
    private var isApplyingLocalSelection = false
    private var started = false
    private var activityToken: NSObjectProtocol?

    var onlinePeerIds: Set<String> {
        Set(peerRegistry.peers.keys)
    }

    private var knownPeerUnicastEndpoints: [LanUDPEndpoint] {
        knownPeerEndpoints.values.map { $0.endpoint }
    }

    /// Роль этого устройства для live-эфира (owner / mirror / unassigned).
    var audioRole: LanSyncAudioRole {
        LanSyncOwnership.audioRole(
            activeDeviceId: activeDeviceId,
            selfDeviceId: deviceId,
            onlinePeerIds: onlinePeerIds
        )
    }

    /// Активный peer исчез из сети (bye/таймаут), но activeDeviceId ещё указывает на него.
    var isActiveUnavailable: Bool {
        LanSyncOwnership.isActiveUnavailable(
            activeDeviceId: activeDeviceId,
            selfDeviceId: deviceId,
            onlinePeerIds: onlinePeerIds
        )
    }

    private var bonjourServiceName: String {
        "RadioMedved-\(deviceId.prefix(8))"
    }

    init(
        player: AudioPlayer,
        equalizer: EqualizerStore,
        channelProvider: @escaping (String) -> Channel?
    ) {
        let storage = UserDefaults.standard
        self.defaults = storage
        self.player = player
        self.equalizer = equalizer
        self.channelProvider = channelProvider
        if let saved = storage.string(forKey: Self.deviceIdKey),
           let normalized = LanSyncNormalize.deviceId(saved) {
            self.deviceId = normalized
        } else {
            let generated = UUID().uuidString.lowercased()
            storage.set(generated, forKey: Self.deviceIdKey)
            self.deviceId = generated
        }
        self.deviceName = LanSyncNormalize.defaultMacDeviceName()
        player.audioRoleProvider = { [weak self] in
            self?.audioRole ?? .owner
        }
        player.isRemoteActiveDeviceProvider = { [weak self] in
            guard let self = self, let active = self.activeDeviceId else { return false }
            return active != self.deviceId
        }
        player.onLocalLiveCommand = { [weak self] in
            self?.handleLocalLiveCommand()
        }
    }

    // MARK: Active device selection

    /// Выбор устройства воспроизведения: только self или онлайн-peer.
    /// Меняет activeDeviceId, переносит/освобождает локальный звук, поднимает
    /// rev и рассылает state. Повторный выбор уже активного устройства не
    /// создаёт лишний пакет, если состояние не изменилось.
    func selectActiveDevice(_ id: String) {
        guard let candidate = LanSyncNormalize.activeDeviceId(id),
              LanSyncOwnership.canSelect(
                candidate,
                selfDeviceId: deviceId,
                onlinePeerIds: onlinePeerIds
              ) else { return }

        let context = localPlaybackContext()
        let sharedPlayback = currentPlayback()
        let action = LanSyncReducer.selectionAction(
            selectedId: candidate,
            selfDeviceId: deviceId,
            localActiveDeviceId: activeDeviceId,
            localKind: context.kind,
            localStation: context.station,
            localQuality: context.quality,
            localPlaying: context.playing,
            localAudioActive: player.hasLocalLiveAudio,
            sharedPlayback: sharedPlayback
        )

        isApplyingLocalSelection = true
        if activeDeviceId != candidate {
            activeDeviceId = candidate
            player.clearSavedRemoteLive()
        }
        applyPlaybackAction(action)
        isApplyingLocalSelection = false
        commitLocalChangeIfNeeded()
    }

    // MARK: Lifecycle

    /// Запускает синхронизацию автоматически, без пользовательских настроек.
    func start() {
        guard !started else { return }
        started = true
        activeDeviceId = nil
        player.clearSavedRemoteLive()
        clock = LamportClock()
        lastAnnouncedPayload = currentPayload()
        isRunning = true
        loadKnownPeerEndpoints()

        // App Nap не должен усыплять heartbeat, пока окно виджета закрыто.
        activityToken = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep,
            reason: "Radio Medved LAN Sync"
        )

        startTransport()
        startBonjourListener()
        startBonjourBrowser()
        subscribeToLocalState()
        startTimers()

        NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.stop()
                }
            }
            .store(in: &cancellables)

        // При старте сразу отправляем текущее состояние (rev = 0), в том числе
        // unicast-hello сохранённым peer'ам из UserDefaults.
        sendStateNow()
    }

    /// Остановка: рассылает `bye`, закрывает сокеты, Bonjour и таймеры.
    func stop() {
        guard started else { return }
        sendBye()
        started = false
        isRunning = false
        heartbeatCancellable?.cancel()
        heartbeatCancellable = nil
        pruneCancellable?.cancel()
        pruneCancellable = nil
        dirtyWorkItem?.cancel()
        dirtyWorkItem = nil
        listenerRestartWorkItem?.cancel()
        listenerRestartWorkItem = nil
        browser?.cancel()
        browser = nil
        listener?.cancel()
        listener = nil
        transport?.stop()
        transport = nil
        udpAvailable = false
        bonjourReady = false
        for (_, connection) in inboundConnections {
            connection.cancel()
        }
        inboundConnections.removeAll()
        // Исходящие unicast-соединения (включая bye) не отменяем сразу:
        // они закроются сами после отправки или по 3-секундному таймауту.
        if let token = activityToken {
            ProcessInfo.processInfo.endActivity(token)
            activityToken = nil
        }
        cancellables.removeAll()
        peerRegistry = LanSyncPeerRegistry()
        bonjourEndpoints = [:]
        directEndpoints = [:]
        knownPeerEndpoints = [:]
        lastKnownPeerPersist = .distantPast
        peers = []
        activeDeviceId = nil
        player.clearSavedRemoteLive()
        lastAnnouncedPayload = nil
        isApplyingRemote = false
        isApplyingLocalSelection = false
    }

    // MARK: Transport setup

    private func startTransport() {
        let udp = LanUDPTransport()
        udp.onDatagram = { [weak self] data, source in
            Task { @MainActor [weak self] in
                self?.handleIncoming(data, source: source)
            }
        }
        udpAvailable = udp.start()
        transport = udp
    }

    private func startBonjourListener() {
        let parameters = NWParameters.udp
        parameters.allowLocalEndpointReuse = true
        guard let port = NWEndpoint.Port(rawValue: LanSyncConstants.udpPort) else { return }
        let listener: NWListener
        do {
            listener = try NWListener(using: parameters, on: port)
        } catch {
            bonjourReady = false
            scheduleListenerRestart()
            return
        }
        let txt = LanSyncBonjour.txtRecordData(
            deviceId: deviceId,
            name: deviceName,
            platform: LanSyncConstants.platform
        )
        listener.service = NWListener.Service(
            name: bonjourServiceName,
            type: LanSyncConstants.bonjourType,
            domain: LanSyncConstants.bonjourDomain,
            txtRecord: txt
        )
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            switch state {
            case .ready:
                Task { @MainActor [weak self] in
                    self?.bonjourReady = true
                }
            case .failed:
                guard let listener = listener else { return }
                Task { @MainActor [weak self] in
                    guard let self = self, self.listener === listener else { return }
                    self.bonjourReady = false
                    self.listener = nil
                    listener.cancel()
                    self.scheduleListenerRestart()
                }
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self, weak listener] connection in
            Task { @MainActor [weak self] in
                guard let self = self, let listener = listener, self.listener === listener else {
                    connection.cancel()
                    return
                }
                self.acceptInbound(connection)
            }
        }
        listener.start(queue: networkQueue)
        self.listener = listener
    }

    private func scheduleListenerRestart() {
        guard started else { return }
        listenerRestartWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self = self, self.started, self.listener == nil else { return }
                self.startBonjourListener()
            }
        }
        listenerRestartWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: item)
    }

    private func startBonjourBrowser() {
        let browser = NWBrowser(
            for: .bonjour(type: LanSyncConstants.bonjourType, domain: LanSyncConstants.bonjourDomain),
            using: .udp
        )
        let ownName = bonjourServiceName
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let endpoints = results.compactMap { result -> NWEndpoint? in
                // Старые v1-соседи игнорируются по TXT-записи Bonjour.
                if case let .bonjour(txt) = result.metadata,
                   txt["v"] != String(LanSyncConstants.protocolVersion) {
                    return nil
                }
                if case .service(let name, _, _, _) = result.endpoint, name == ownName {
                    return nil
                }
                return result.endpoint
            }
            Task { @MainActor [weak self] in
                self?.updateBonjourEndpoints(endpoints)
            }
        }
        // Ошибка браузера не критична: multicast/broadcast и прямой unicast работают
        // независимо, поэтому stateUpdateHandler не требуется.
        browser.start(queue: networkQueue)
        self.browser = browser
    }

    private func updateBonjourEndpoints(_ endpoints: [NWEndpoint]) {
        var updated: [String: NWEndpoint] = [:]
        for endpoint in endpoints {
            updated[String(describing: endpoint)] = endpoint
        }
        let hasNew = updated.keys.contains(where: { bonjourEndpoints[$0] == nil })
        bonjourEndpoints = updated
        if hasNew, started {
            // Новый Bonjour-сосед: сразу шлём свой state unicast, не ждём 2 с.
            sendStateNow()
        }
    }

    // MARK: Listener connections

    private func acceptInbound(_ connection: NWConnection) {
        inboundConnections[ObjectIdentifier(connection)] = connection
        rememberDirectEndpoint(connection.endpoint)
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
        connection.start(queue: networkQueue)
        receiveNext(on: connection)
    }

    private nonisolated func receiveNext(on connection: NWConnection) {
        connection.receiveMessage { [weak self, weak connection] data, _, _, error in
            guard let connection = connection else { return }
            if let data = data, !data.isEmpty {
                Task { @MainActor [weak self] in
                    self?.handleIncoming(data)
                }
            }
            if error != nil {
                connection.cancel()
            } else {
                self?.receiveNext(on: connection)
            }
        }
    }

    private func rememberDirectEndpoint(_ endpoint: NWEndpoint) {
        directEndpoints[String(describing: endpoint)] = (endpoint, Date())
        if directEndpoints.count > 32 {
            let overflow = directEndpoints.count - 32
            let oldest = directEndpoints
                .sorted { $0.value.seenAt < $1.value.seenAt }
                .prefix(overflow)
                .map { $0.key }
            for key in oldest {
                directEndpoints.removeValue(forKey: key)
            }
        }
    }

    /// Unicast-отправка датаграммы на endpoint (Bonjour-сервис или адрес peer'а).
    /// Разрешение имени и отправка идут в networkQueue; ошибки тихо игнорируются.
    private func sendUnicast(to endpoint: NWEndpoint, data: Data) {
        let connection = NWConnection(to: endpoint, using: .udp)
        let key = ObjectIdentifier(connection)
        outboundConnections[key] = connection
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let connection = connection else { return }
            switch state {
            case .ready:
                connection.send(content: data, completion: .contentProcessed { [weak self, weak connection] _ in
                    guard let connection = connection else { return }
                    connection.cancel()
                    Task { @MainActor [weak self] in
                        self?.outboundConnections.removeValue(forKey: ObjectIdentifier(connection))
                    }
                })
            case .failed, .cancelled:
                Task { @MainActor [weak self] in
                    self?.outboundConnections.removeValue(forKey: key)
                }
            default:
                break
            }
        }
        connection.start(queue: networkQueue)
        // Страховка от зависшего разрешения Bonjour: соединение живёт не дольше 3 с.
        networkQueue.asyncAfter(deadline: .now() + 3) { [weak self, weak connection] in
            guard let connection = connection else { return }
            connection.cancel()
            Task { @MainActor [weak self] in
                self?.outboundConnections.removeValue(forKey: ObjectIdentifier(connection))
            }
        }
    }

    // MARK: Local state tracking

    private func subscribeToLocalState() {
        // Подписки без receive(on:) — реакция на @Published синхронна (willSet),
        // поэтому флаг isApplyingRemote надёжно подавляет эхо при remote-применении.
        player.$isPlaying
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.localStateMayHaveChanged() }
            }
            .store(in: &cancellables)
        player.$volume
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.localStateMayHaveChanged() }
            }
            .store(in: &cancellables)
        player.$muted
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.localStateMayHaveChanged() }
            }
            .store(in: &cancellables)
        player.$current
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.localStateMayHaveChanged() }
            }
            .store(in: &cancellables)
        equalizer.$settings
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.localStateMayHaveChanged() }
            }
            .store(in: &cancellables)
    }

    private func localStateMayHaveChanged() {
        guard started, !isApplyingRemote, !isApplyingLocalSelection, !player.isApplyingServerChange else { return }
        // @Published испускает значение в willSet — читаем модель после завершения мутации.
        Task { @MainActor [weak self] in
            self?.processLocalChange()
        }
    }

    private func processLocalChange() {
        guard started, !isApplyingRemote, !isApplyingLocalSelection else { return }
        commitLocalChangeIfNeeded()
    }

    /// Помечает локальное изменение (rev+1) и отправляет state, если payload
    /// действительно изменился. Тихие remote-пути сюда не попадают.
    private func commitLocalChangeIfNeeded() {
        guard started else { return }
        let payload = currentPayload()
        guard payload != lastAnnouncedPayload else { return }
        lastAnnouncedPayload = payload
        _ = clock.nextLocalRevision()
        scheduleDirtySend()
    }

    /// Локальная live-команда из AudioPlayer: при active == nil/оффлайн и
    /// непустом эфире автоматически назначаем active=self, затем отправляем state.
    private func handleLocalLiveCommand() {
        guard started, !isApplyingRemote, !isApplyingLocalSelection else { return }
        let desired = LanSyncOwnership.activeAfterLocalLiveCommand(
            current: activeDeviceId,
            selfDeviceId: deviceId,
            onlinePeerIds: onlinePeerIds,
            playback: currentPlayback()
        )
        if desired != activeDeviceId {
            activeDeviceId = desired
        }
        commitLocalChangeIfNeeded()
    }

    private func scheduleDirtySend() {
        guard started else { return }
        let now = Date()
        let interval = LanSyncConstants.dirtyThrottle
        if let last = lastSentAt, now.timeIntervalSince(last) < interval {
            guard dirtyWorkItem == nil else { return }
            let delay = max(0.005, interval - now.timeIntervalSince(last))
            let item = DispatchWorkItem { [weak self] in
                Task { @MainActor [weak self] in
                    self?.flushDirtySend()
                }
            }
            dirtyWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        } else {
            sendStateNow()
        }
    }

    private func flushDirtySend() {
        dirtyWorkItem = nil
        guard started else { return }
        sendStateNow()
    }

    private func startTimers() {
        heartbeatCancellable = Timer.publish(
            every: LanSyncConstants.heartbeatInterval,
            on: .main,
            in: .common
        )
        .autoconnect()
        .sink { [weak self] _ in
            MainActor.assumeIsolated { self?.sendHeartbeat() }
        }
        pruneCancellable = Timer.publish(every: 1.0, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.prunePeers() }
            }
    }

    private func sendHeartbeat() {
        guard started else { return }
        sendStateNow()
    }

    private func prunePeers() {
        guard started else { return }
        let now = Date()
        if peerRegistry.prune(now: now) > 0 {
            publishPeers()
        }
        let directCutoff = now.addingTimeInterval(-30)
        directEndpoints = directEndpoints.filter { $0.value.seenAt >= directCutoff }
        if pruneKnownPeerEndpoints(now: now) {
            persistKnownPeerEndpoints()
            lastKnownPeerPersist = now
        }
    }

    private func publishPeers() {
        peers = peerRegistry.sortedPeers
    }

    // MARK: Known peer endpoints

    /// Загружает сохранённые unicast-endpoint'ы (не более 16, старше 7 дней
    /// отбрасываются); используется для немедленного hello после запуска.
    private func loadKnownPeerEndpoints() {
        knownPeerEndpoints.removeAll()
        lastKnownPeerPersist = .distantPast
        if let data = defaults.data(forKey: Self.knownPeersKey),
           let raw = try? JSONSerialization.jsonObject(with: data, options: []),
           let items = raw as? [[String: Any]] {
            for item in items {
                guard let rawDeviceId = item["deviceId"] as? String,
                      let deviceId = LanSyncNormalize.deviceId(rawDeviceId),
                      let rawHost = item["host"] as? String,
                      let host = LanSyncNormalize.ipv4Address(rawHost),
                      let portNumber = (item["port"] as? NSNumber)?.intValue,
                      (1...65535).contains(portNumber),
                      let lastSeenSeconds = (item["lastSeen"] as? NSNumber)?.doubleValue,
                      lastSeenSeconds.isFinite else { continue }
                let endpoint = LanUDPEndpoint(host: host, port: UInt16(portNumber))
                let record = LanKnownPeerEndpoint(
                    endpoint: endpoint,
                    deviceId: deviceId,
                    lastSeen: Date(timeIntervalSince1970: lastSeenSeconds)
                )
                let key = endpoint.key
                if let existing = knownPeerEndpoints[key], existing.lastSeen >= record.lastSeen {
                    continue
                }
                knownPeerEndpoints[key] = record
            }
        }
        let now = Date()
        _ = pruneKnownPeerEndpoints(now: now)
        persistKnownPeerEndpoints()
        lastKnownPeerPersist = now
    }

    private func persistKnownPeerEndpoints() {
        let records: [[String: Any]] = knownPeerEndpoints.values
            .sorted { $0.lastSeen > $1.lastSeen }
            .map { record -> [String: Any] in
                [
                    "deviceId": record.deviceId,
                    "host": record.endpoint.host,
                    "port": Int(record.endpoint.port),
                    "lastSeen": record.lastSeen.timeIntervalSince1970,
                ]
            }
        if records.isEmpty {
            defaults.removeObject(forKey: Self.knownPeersKey)
        } else if let data = try? JSONSerialization.data(withJSONObject: records, options: []) {
            defaults.set(data, forKey: Self.knownPeersKey)
        }
    }

    /// Удаляет устаревшие (старше 7 дней) и лишние (>16) endpoint'ы.
    /// Возвращает true, если словарь изменился.
    private func pruneKnownPeerEndpoints(now: Date) -> Bool {
        let before = knownPeerEndpoints.count
        let cutoff = now.addingTimeInterval(-Self.knownPeerRetention)
        knownPeerEndpoints = knownPeerEndpoints.filter { $0.value.lastSeen >= cutoff }
        if knownPeerEndpoints.count > Self.maxKnownPeerEndpoints {
            let kept = knownPeerEndpoints
                .sorted { lhs, rhs in
                    if lhs.value.lastSeen != rhs.value.lastSeen {
                        return lhs.value.lastSeen > rhs.value.lastSeen
                    }
                    return lhs.key < rhs.key
                }
                .prefix(Self.maxKnownPeerEndpoints)
            var trimmed: [String: LanKnownPeerEndpoint] = [:]
            for (key, value) in kept {
                trimmed[key] = value
            }
            knownPeerEndpoints = trimmed
        }
        return knownPeerEndpoints.count != before
    }

    private func learnKnownPeerEndpoints(_ endpoints: [LanUDPEndpoint], deviceId: String, now: Date) {
        var metadataChanged = false
        for candidate in endpoints {
            guard candidate.port != 0,
                  let host = LanSyncNormalize.ipv4Address(candidate.host) else { continue }
            let endpoint = LanUDPEndpoint(host: host, port: candidate.port)
            let key = endpoint.key
            let previous = knownPeerEndpoints[key]
            if previous == nil || previous?.deviceId != deviceId {
                metadataChanged = true
            }
            let lastSeen = max(previous?.lastSeen ?? now, now)
            knownPeerEndpoints[key] = LanKnownPeerEndpoint(
                endpoint: endpoint,
                deviceId: deviceId,
                lastSeen: lastSeen
            )
        }
        if metadataChanged || now.timeIntervalSince(lastKnownPeerPersist) >= Self.knownPeerPersistInterval {
            _ = pruneKnownPeerEndpoints(now: now)
            persistKnownPeerEndpoints()
            lastKnownPeerPersist = now
        }
    }

    private func rememberPeerEndpoints(from state: LanSyncState, source: LanUDPEndpoint?, now: Date) {
        var endpoints: [LanUDPEndpoint] = []
        if let source = source {
            endpoints.append(source)
        }
        if (1...65535).contains(state.listenPort) {
            let port = UInt16(state.listenPort)
            for address in state.addresses {
                endpoints.append(LanUDPEndpoint(host: address, port: port))
            }
        }
        guard !endpoints.isEmpty else { return }
        learnKnownPeerEndpoints(endpoints, deviceId: state.deviceId, now: now)
    }

    private func removeKnownPeerEndpoints(forDeviceId deviceId: String) {
        let before = knownPeerEndpoints.count
        knownPeerEndpoints = knownPeerEndpoints.filter { $0.value.deviceId != deviceId }
        if knownPeerEndpoints.count != before {
            persistKnownPeerEndpoints()
            lastKnownPeerPersist = Date()
        }
    }

    // MARK: Snapshot

    private func localPlaybackContext() -> (kind: LanSyncLocalKind, station: String?, quality: String?, playing: Bool) {
        guard let current = player.current else {
            return (.none, nil, nil, false)
        }
        // Подкаст или превью трека → playback: null (получатель не меняет своё воспроизведение).
        guard current.kind == .live else {
            return (.other, nil, nil, false)
        }
        let station = current.channelId == "zoomer" ? "zoomer" : "medved"
        let quality = station == "zoomer" ? "320" : (current.quality == "128" ? "128" : "320")
        return (.live, station, quality, player.isPlaying)
    }

    private func currentPlayback() -> LanSyncPlayback? {
        let context = localPlaybackContext()
        switch context.kind {
        case .none:
            return LanSyncPlayback(station: nil, quality: "320", playing: false)
        case .other:
            return nil
        case .live:
            return LanSyncPlayback(
                station: context.station,
                quality: context.quality ?? "320",
                playing: context.playing
            )
        }
    }

    private func currentPayload() -> LanSyncPayload {
        let settings = equalizer.settings
        let eq = LanSyncEqualizer(
            enabled: settings.enabled,
            gains: settings.gains,
            preampDb: settings.preampDb,
            preset: settings.preset
        )
        return LanSyncPayload(
            activeDeviceId: activeDeviceId,
            volume: LanSyncNormalize.volume(player.volume),
            muted: player.muted,
            playback: currentPlayback(),
            equalizer: eq
        )
    }

    private func makeSnapshot(rev: Int) -> LanSyncState {
        let payload = currentPayload()
        let nowPlaying: LanSyncNowPlaying?
        if let current = player.current {
            if current.kind == .live {
                let title = player.metadataTitle.isEmpty ? current.title : player.metadataTitle
                let artist = player.metadataArtist.isEmpty ? current.artist : player.metadataArtist
                nowPlaying = (title.isEmpty && artist.isEmpty) ? nil : LanSyncNowPlaying(title: title, artist: artist)
            } else {
                nowPlaying = LanSyncNowPlaying(title: current.title, artist: current.artist)
            }
        } else {
            nowPlaying = nil
        }
        return LanSyncState(
            deviceId: deviceId,
            deviceName: deviceName,
            platform: LanSyncConstants.platform,
            rev: rev,
            sentAt: LanSyncCodec.nowMillis(),
            activeDeviceId: payload.activeDeviceId,
            volume: payload.volume,
            muted: payload.muted,
            playback: payload.playback,
            equalizer: payload.equalizer,
            nowPlaying: nowPlaying,
            addresses: transport?.localAddresses ?? [],
            listenPort: LanSyncConstants.defaultListenPort
        )
    }

    // MARK: Sending

    private func sendStateNow() {
        guard started else { return }
        dirtyWorkItem?.cancel()
        dirtyWorkItem = nil
        guard let data = LanSyncCodec.encode(.state(makeSnapshot(rev: clock.localRev))) else { return }
        lastSentAt = Date()
        sendData(data)
    }

    private func sendData(_ data: Data) {
        transport?.send(data, unicastEndpoints: knownPeerUnicastEndpoints)
        var endpoints = Array(bonjourEndpoints.values)
        endpoints.append(contentsOf: directEndpoints.values.map { $0.endpoint })
        for endpoint in endpoints {
            sendUnicast(to: endpoint, data: data)
        }
    }

    private func sendBye() {
        guard let data = LanSyncCodec.encode(.bye(LanSyncBye(deviceId: deviceId))) else { return }
        // Multicast/broadcast/directed/unicast уходят синхронно, чтобы успеть до выхода процесса.
        transport?.sendSync(data, unicastEndpoints: knownPeerUnicastEndpoints)
        var endpoints = Array(bonjourEndpoints.values)
        endpoints.append(contentsOf: directEndpoints.values.map { $0.endpoint })
        for endpoint in endpoints {
            sendUnicast(to: endpoint, data: data)
        }
    }

    // MARK: Receiving

    private func handleIncoming(_ data: Data, source: LanUDPEndpoint? = nil) {
        guard started else { return }
        guard let packet = LanSyncCodec.decode(data) else { return }
        switch packet {
        case .bye(let bye):
            guard bye.deviceId != deviceId else { return }
            removeKnownPeerEndpoints(forDeviceId: bye.deviceId)
            // Исчезновение активного peer'а не запускает звук локально:
            // activeDeviceId остаётся указателем на недоступное устройство.
            if peerRegistry.remove(deviceId: bye.deviceId) {
                publishPeers()
            }

        case .state(let remote):
            guard remote.deviceId != deviceId else { return }
            let now = Date()
            let isNewPeer = peerRegistry.recordState(remote, at: now)
            rememberPeerEndpoints(from: remote, source: source, now: now)

            let remotePayload = remote.payload
            let localPayload = currentPayload()
            // Часы обновляются всегда, даже если payload совпал или playback проигнорирован.
            let accepted = clock.receive(
                remoteRev: remote.rev,
                remoteDeviceId: remote.deviceId,
                selfDeviceId: deviceId
            )
            let context = localPlaybackContext()
            let plan = LanSyncReducer.plan(
                remote: remotePayload,
                local: localPayload,
                selfDeviceId: deviceId,
                localKind: context.kind,
                localStation: context.station,
                localQuality: context.quality,
                localPlaying: context.playing,
                localAudioActive: player.hasLocalLiveAudio
            )
            if accepted, plan.hasChanges {
                applyRemote(remotePayload, plan: plan)
                // Применённое удалённое состояние не увеличивает rev и не переотправляется;
                // фиксируем актуальный payload, чтобы последующие локальные сигналы не создавали эхо.
                lastAnnouncedPayload = currentPayload()
            }
            if accepted, context.kind == .other, let remotePlayback = remotePayload.playback {
                rememberRemoteLiveWhileLocalNonLive(remotePlayback)
            }
            publishPeers()

            if isNewPeer || (!accepted && remotePayload != localPayload) {
                // Новый peer или проигранный конфликт с другим payload:
                // сразу отвечаем своим состоянием, не дожидаясь heartbeat.
                sendStateNow()
            }
        }
    }

    // MARK: Applying remote state

    /// Пока локально играет подкаст/превью, принятый удалённый live-эфир не
    /// применяется к звуку/UI, но тихо запоминается для восстановления при
    /// остановке локального контента, если активным остаётся удалённый peer.
    /// `playback: null` сюда не попадает и сохранённую сессию не затирает.
    private func rememberRemoteLiveWhileLocalNonLive(_ playback: LanSyncPlayback) {
        guard let active = activeDeviceId, active != deviceId else {
            player.clearSavedRemoteLive()
            return
        }
        guard let station = LanSyncNormalize.station(playback.station) else {
            player.clearSavedRemoteLive()
            return
        }
        player.rememberRemotePlayback(
            station: station,
            quality: LanSyncNormalize.quality(playback.quality, station: station),
            playing: playback.playing
        )
    }

    private func applyRemote(_ remote: LanSyncPayload, plan: LanSyncApplyPlan) {
        isApplyingRemote = true
        defer { isApplyingRemote = false }

        if plan.applyActiveDeviceId {
            activeDeviceId = plan.activeDeviceId
            if plan.activeDeviceId == deviceId {
                // Владение перешло этому устройству: сохранённый чужой эфир
                // больше не нужен (owner-stop должен отправлять stopped).
                player.clearSavedRemoteLive()
            }
        }
        if let playback = remote.playback, LanSyncNormalize.station(playback.station) == nil {
            player.clearSavedRemoteLive()
        }
        // Громкость и mute применяются всегда, даже если playback проигнорирован.
        if plan.applyVolume {
            player.setVolume(remote.volume, syncServer: false)
        }
        if plan.applyMuted {
            player.setMuted(remote.muted)
        }
        if plan.applyEqualizer {
            let targetEq = EqualizerSettings(
                enabled: remote.equalizer.enabled,
                gains: remote.equalizer.gains,
                preampDb: remote.equalizer.preampDb,
                preset: remote.equalizer.preset
            )
            if equalizer.settings != targetEq {
                equalizer.applyRemote(targetEq)
            }
        }

        applyPlaybackAction(plan.playback)
    }

    private func applyPlaybackAction(_ action: LanSyncPlaybackAction) {
        switch action {
        case .none:
            break
        case .startLive(let station, let quality):
            player.playLive(channel: channelForSync(station), quality: quality)
        case .resumeLive:
            player.resume()
        case .pauseLive(let station, let quality):
            // Пауза без подключения к потоку; resume() позже откроет свежий эфир.
            player.applyPausedLive(channel: channelForSync(station), quality: quality)
        case .stopLive:
            player.stop()
        case .releaseLive:
            player.releaseLiveAudioForMirror()
        case .mirrorLive(let station, let quality, let playing):
            player.applyMirrorLive(
                channel: channelForSync(station),
                quality: quality,
                playing: playing
            )
        }
    }

    private func channelForSync(_ station: String) -> Channel {
        channelProvider(station)
            ?? Channel.fallback.first(where: { $0.id == station })
            ?? Channel.fallback[0]
    }
}
