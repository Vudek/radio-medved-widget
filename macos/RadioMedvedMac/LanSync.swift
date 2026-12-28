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
//    255.255.255.255:47820 через отдельный POSIX UDP-сокет с
//    SO_REUSEADDR/SO_REUSEPORT (основной канал для Android/desktop).
//  • Любая ошибка сокета/Bonjour не роняет приложение: каналы работают
//    независимо и деградируют по отдельности.

// MARK: - POSIX multicast/broadcast transport

final class LanUDPTransport {
    private let queue = DispatchQueue(label: "ru.radiomedved.mac.lan.udp", qos: .utility)
    private var fd: Int32 = -1
    private var source: DispatchSourceRead?
    /// Вызывается на внутренней очереди; сервис сам переходит на MainActor.
    var onDatagram: ((Data) -> Void)?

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
        }
    }

    deinit {
        source?.cancel()
    }

    /// Асинхронная отправка в multicast и broadcast; ошибки намеренно игнорируются.
    func send(_ data: Data) {
        guard !data.isEmpty else { return }
        queue.async { [weak self] in
            guard let self = self, self.fd >= 0 else { return }
            self.sendTo(host: LanSyncConstants.multicastHost, data: data)
            self.sendTo(host: LanSyncConstants.broadcastHost, data: data)
        }
    }

    /// Синхронная отправка multicast+broadcast — для `bye` при завершении приложения.
    func sendSync(_ data: Data) {
        guard !data.isEmpty else { return }
        queue.sync {
            guard self.fd >= 0 else { return }
            self.sendTo(host: LanSyncConstants.multicastHost, data: data)
            self.sendTo(host: LanSyncConstants.broadcastHost, data: data)
        }
    }

    // MARK: Socket setup

    private func openSocket() -> Int32 {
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
        joinMulticastGroup(fd: fd)
        return fd
    }

    /// Вступает в группу 239.255.77.77 на всех активных IPv4-интерфейсах с multicast.
    private func joinMulticastGroup(fd: Int32) {
        let group = inet_addr(LanSyncConstants.multicastHost)
        var added = false
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&interfaces) == 0, let first = interfaces {
            var cursor: UnsafeMutablePointer<ifaddrs>? = first
            while let pointer = cursor {
                let flags = Int32(pointer.pointee.ifa_flags)
                if let address = pointer.pointee.ifa_addr,
                   address.pointee.sa_family == UInt8(AF_INET),
                   (flags & IFF_UP) != 0,
                   (flags & IFF_MULTICAST) != 0 {
                    let interfaceAddress = UnsafeRawPointer(address)
                        .assumingMemoryBound(to: sockaddr_in.self)
                        .pointee
                    var membership = ip_mreq()
                    membership.imr_multiaddr.s_addr = group
                    membership.imr_interface = interfaceAddress.sin_addr
                    if setsockopt(
                        fd,
                        IPPROTO_IP,
                        IP_ADD_MEMBERSHIP,
                        &membership,
                        socklen_t(MemoryLayout<ip_mreq>.size)
                    ) == 0 {
                        added = true
                    }
                }
                cursor = pointer.pointee.ifa_next
            }
            freeifaddrs(first)
        }
        if !added {
            var membership = ip_mreq()
            membership.imr_multiaddr.s_addr = group
            membership.imr_interface.s_addr = inet_addr("0.0.0.0")
            _ = setsockopt(
                fd,
                IPPROTO_IP,
                IP_ADD_MEMBERSHIP,
                &membership,
                socklen_t(MemoryLayout<ip_mreq>.size)
            )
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
        onDatagram?(data)
    }

    private func sendTo(host: String, data: Data) {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = LanSyncConstants.udpPort.bigEndian
        address.sin_addr = in_addr(s_addr: inet_addr(host))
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

        // При старте сразу отправляем текущее состояние (rev = 0).
        Task { @MainActor [weak self] in
            self?.sendStateNow()
        }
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
        udp.onDatagram = { [weak self] data in
            Task { @MainActor [weak self] in
                self?.handleIncoming(data)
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
        if peerRegistry.prune(now: Date()) > 0 {
            publishPeers()
        }
        let directCutoff = Date().addingTimeInterval(-30)
        directEndpoints = directEndpoints.filter { $0.value.seenAt >= directCutoff }
    }

    private func publishPeers() {
        peers = peerRegistry.sortedPeers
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
            nowPlaying: nowPlaying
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
        transport?.send(data)
        var endpoints = Array(bonjourEndpoints.values)
        endpoints.append(contentsOf: directEndpoints.values.map { $0.endpoint })
        for endpoint in endpoints {
            sendUnicast(to: endpoint, data: data)
        }
    }

    private func sendBye() {
        guard let data = LanSyncCodec.encode(.bye(LanSyncBye(deviceId: deviceId))) else { return }
        // Multicast/broadcast уходит синхронно, чтобы успеть до выхода процесса.
        transport?.sendSync(data)
        var endpoints = Array(bonjourEndpoints.values)
        endpoints.append(contentsOf: directEndpoints.values.map { $0.endpoint })
        for endpoint in endpoints {
            sendUnicast(to: endpoint, data: data)
        }
    }

    // MARK: Receiving

    private func handleIncoming(_ data: Data) {
        guard started else { return }
        guard let packet = LanSyncCodec.decode(data) else { return }
        switch packet {
        case .bye(let bye):
            guard bye.deviceId != deviceId else { return }
            // Исчезновение активного peer'а не запускает звук локально:
            // activeDeviceId остаётся указателем на недоступное устройство.
            if peerRegistry.remove(deviceId: bye.deviceId) {
                publishPeers()
            }

        case .state(let remote):
            guard remote.deviceId != deviceId else { return }
            let isNewPeer = peerRegistry.recordState(remote, at: Date())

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
