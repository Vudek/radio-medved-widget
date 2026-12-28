import Foundation
import CoreFoundation

// LAN Sync v2 — чистый протокол без сетевых зависимостей.
// Формат, нормализация, активное устройство и правила конфликтов описаны в docs/LAN_SYNC.md.

enum LanSyncConstants {
    static let protocolVersion = 2
    static let udpPort: UInt16 = 47820
    static let defaultListenPort = 47820
    static let maxAdvertisedAddresses = 8
    static let multicastHost = "239.255.77.77"
    static let broadcastHost = "255.255.255.255"
    static let bonjourType = "_radiomedved._udp"
    static let bonjourDomain = "local."
    static let platform = "macos"
    static let heartbeatInterval: TimeInterval = 2.0
    static let peerTimeout: TimeInterval = 6.0
    /// ~25 Гц: отправка при перетаскивании ползунков троттлится с хвостовым пакетом.
    static let dirtyThrottle: TimeInterval = 0.04
    static let maxDeviceNameLength = 48
    static let eqBandCount = 10
}

// MARK: - Normalization

enum LanSyncNormalize {
    static let stations: Set<String> = ["medved", "zoomer"]
    static let allowedPlatforms: Set<String> = ["android", "windows", "linux", "ios", "macos"]
    static let allowedPresets: [String] = [
        "Flat", "Bass Boost", "Club", "Electronic", "Pop", "Rock", "Vocal", "Acoustic", "Lo-fi", "Custom",
    ]
    static let minGainDb: Float = -12
    static let maxGainDb: Float = 12
    static let minPreampDb: Float = -12
    static let maxPreampDb: Float = 6

    static func clamp(_ value: Float, _ lower: Float, _ upper: Float) -> Float {
        min(max(value, lower), upper)
    }

    /// Громкость ползунка 0…1 (не «эффективная» при mute).
    static func volume(_ raw: Float) -> Float {
        let safe = raw.isFinite ? raw : 0
        return clamp(safe, 0, 1)
    }

    static func gain(_ raw: Float) -> Float {
        let safe = raw.isFinite ? raw : 0
        return clamp(safe, minGainDb, maxGainDb)
    }

    static func preamp(_ raw: Float) -> Float {
        let safe = raw.isFinite ? raw : 0
        return clamp(safe, minPreampDb, maxPreampDb)
    }

    /// Ровно 10 полос в диапазоне −12…+12 дБ; недостающие добиваются нулями.
    static func gains(_ raw: [Float]) -> [Float] {
        var result = Array(raw.prefix(LanSyncConstants.eqBandCount)).map { gain($0) }
        if result.count < LanSyncConstants.eqBandCount {
            result.append(contentsOf: Array(repeating: Float(0), count: LanSyncConstants.eqBandCount - result.count))
        }
        return result
    }

    /// Санитизация имени устройства: без управляющих символов, с схлопыванием
    /// пробелов и ограничением до 48 символов.
    static func sanitizeDeviceName(
        _ raw: String,
        fallback: String = "Устройство",
        maxLength: Int = LanSyncConstants.maxDeviceNameLength
    ) -> String {
        var result = ""
        var lastWasSpace = false
        for scalar in raw.unicodeScalars {
            if CharacterSet.controlCharacters.contains(scalar) || CharacterSet.newlines.contains(scalar) {
                if !lastWasSpace {
                    result.append(" ")
                    lastWasSpace = true
                }
                continue
            }
            if scalar == " " {
                if !lastWasSpace {
                    result.append(" ")
                    lastWasSpace = true
                }
                continue
            }
            result.append(String(scalar))
            lastWasSpace = false
        }
        let trimmed = result.trimmingCharacters(in: .whitespacesAndNewlines)
        let limited = String(trimmed.prefix(max(1, maxLength)))
        return limited.isEmpty ? fallback : limited
    }

    /// deviceId обрезается по краям и не должен содержать управляющие символы;
    /// регистр сохраняется, чтобы лексикографическое сравнение при равных rev
    /// совпадало с desktop/Android/iOS.
    static func deviceId(_ raw: String) -> String? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned.count <= 128,
              !cleaned.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            return nil
        }
        return cleaned
    }

    /// `activeDeviceId`: строка или null. Отсутствие/null/невалидное значение → nil;
    /// пробелы обрезаются, пустой/длиннее 128/с управляющими символами → nil.
    /// Регистр сохраняется; собственный deviceId разрешён.
    static func activeDeviceId(_ raw: String?) -> String? {
        guard let raw = raw else { return nil }
        return deviceId(raw)
    }

    /// Значение поля JSON: принимается только строка (не число/boolean/массив).
    static func activeDeviceId(jsonValue raw: Any?) -> String? {
        guard let string = raw as? String else { return nil }
        return activeDeviceId(string)
    }

    static func station(_ raw: String?) -> String? {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else { return nil }
        return stations.contains(value) ? value : nil
    }

    static func quality(_ raw: String?, station: String?) -> String {
        guard let station = station else { return "320" }
        if station == "zoomer" { return "320" }
        return raw?.trimmingCharacters(in: .whitespacesAndNewlines) == "128" ? "128" : "320"
    }

    static func preset(_ raw: String?) -> String {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return "Custom"
        }
        if allowedPresets.contains(value) { return value }
        if let match = allowedPresets.first(where: { $0.caseInsensitiveCompare(value) == .orderedSame }) {
            return match
        }
        return "Custom"
    }

    static func platform(_ raw: String?) -> String {
        let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        return allowedPlatforms.contains(value) ? value : "unknown"
    }

    /// Нормализация playback: неизвестная станция → остановлено (station=null),
    /// Zoomer Radio всегда AAC 320, при station=null playing=false.
    static func playback(station rawStation: String?, quality rawQuality: String?, playing: Bool) -> LanSyncPlayback {
        guard let station = Self.station(rawStation) else {
            return LanSyncPlayback(station: nil, quality: "320", playing: false)
        }
        let quality = Self.quality(rawQuality, station: station)
        return LanSyncPlayback(station: station, quality: quality, playing: playing)
    }

    /// Строгий IPv4-адрес без пробелов/ведущих нулей. Транспортные адреса
    /// отбрасывают loopback (127/8), unspecified (0.0.0.0), multicast (224/4)
    /// и broadcast (255.255.255.255); невалидные строки возвращают nil.
    static func ipv4Address(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var octets: [Int] = []
        octets.reserveCapacity(4)
        for part in parts {
            guard !part.isEmpty, part.count <= 3, !(part.count > 1 && part.hasPrefix("0")) else {
                return nil
            }
            var value = 0
            for scalar in part.unicodeScalars {
                guard scalar.value >= 48, scalar.value <= 57 else { return nil }
                value = value * 10 + Int(scalar.value - 48)
            }
            guard value <= 255 else { return nil }
            octets.append(value)
        }
        let first = octets[0]
        let second = octets[1]
        let third = octets[2]
        let fourth = octets[3]
        if first == 0 && second == 0 && third == 0 && fourth == 0 { return nil }
        if first == 127 { return nil }
        if first >= 224 && first <= 239 { return nil }
        if first == 255 && second == 255 && third == 255 && fourth == 255 { return nil }
        return "\(first).\(second).\(third).\(fourth)"
    }

    /// Нормализация транспортных addresses: trim/валидация IPv4, фильтр
    /// loopback/unspecified/multicast/broadcast, дедупликация и лимит 8.
    static func addresses(_ raw: [String]) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        result.reserveCapacity(min(raw.count, LanSyncConstants.maxAdvertisedAddresses))
        for item in raw {
            guard let normalized = ipv4Address(item) else { continue }
            guard seen.insert(normalized).inserted else { continue }
            result.append(normalized)
            if result.count >= LanSyncConstants.maxAdvertisedAddresses { break }
        }
        return result
    }

    /// Безопасный разбор JSON-массива addresses: не-массивы и не-строки
    /// игнорируются (старые v2-пакеты без поля получают []).
    static func addresses(jsonValue raw: Any?) -> [String] {
        guard let array = raw as? [Any] else { return [] }
        return addresses(array.compactMap { $0 as? String })
    }

    /// listenPort 1…65535; отсутствующее/невалидное значение → 47820.
    static func listenPort(_ raw: Int?) -> Int {
        guard let raw = raw, (1...65535).contains(raw) else {
            return LanSyncConstants.defaultListenPort
        }
        return raw
    }

    /// Имя по умолчанию для macOS: «macOS · <hostname>» без домена .local.
    static func defaultMacDeviceName() -> String {
        let host = ProcessInfo.processInfo.hostName
        let base = host.split(separator: ".").first.map(String.init) ?? host
        let friendly = base.replacingOccurrences(of: "-", with: " ")
        return sanitizeDeviceName("macOS · \(friendly)", fallback: "macOS")
    }
}

// MARK: - Protocol types

struct LanSyncPlayback: Equatable {
    var station: String?
    var quality: String
    var playing: Bool
}

struct LanSyncEqualizer: Equatable {
    var enabled: Bool
    var gains: [Float]
    var preampDb: Float
    var preset: String

    init(
        enabled: Bool = false,
        gains: [Float] = Array(repeating: 0, count: LanSyncConstants.eqBandCount),
        preampDb: Float = 0,
        preset: String = "Flat"
    ) {
        self.enabled = enabled
        self.gains = LanSyncNormalize.gains(gains)
        self.preampDb = LanSyncNormalize.preamp(preampDb)
        self.preset = LanSyncNormalize.preset(preset)
    }
}

struct LanSyncNowPlaying: Equatable {
    var title: String
    var artist: String
}

struct LanSyncState: Equatable {
    var deviceId: String
    var deviceName: String
    var platform: String
    var rev: Int
    var sentAt: Int64
    var activeDeviceId: String?
    var volume: Float
    var muted: Bool
    var playback: LanSyncPlayback?
    var equalizer: LanSyncEqualizer
    var nowPlaying: LanSyncNowPlaying?
    /// Транспортные метаданные (не входят в payload и не влияют на эхо/Lamport):
    /// IPv4-адреса физических интерфейсов и порт unicast-приёма.
    var addresses: [String]
    var listenPort: Int

    init(
        deviceId: String,
        deviceName: String,
        platform: String,
        rev: Int,
        sentAt: Int64,
        activeDeviceId: String?,
        volume: Float,
        muted: Bool,
        playback: LanSyncPlayback?,
        equalizer: LanSyncEqualizer,
        nowPlaying: LanSyncNowPlaying?,
        addresses: [String] = [],
        listenPort: Int = 47820
    ) {
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.platform = platform
        self.rev = rev
        self.sentAt = sentAt
        self.activeDeviceId = activeDeviceId
        self.volume = volume
        self.muted = muted
        self.playback = playback
        self.equalizer = equalizer
        self.nowPlaying = nowPlaying
        self.addresses = addresses
        self.listenPort = listenPort
    }

    /// Синхронизируемая часть состояния без метаданных отправителя, часов и
    /// транспортных адресов/порта: по ней определяется, нужно ли реально
    /// применять изменения и трогать UI.
    var payload: LanSyncPayload {
        LanSyncPayload(
            activeDeviceId: activeDeviceId,
            volume: volume,
            muted: muted,
            playback: playback,
            equalizer: equalizer
        )
    }
}

struct LanSyncPayload: Equatable {
    var activeDeviceId: String?
    var volume: Float
    var muted: Bool
    var playback: LanSyncPlayback?
    var equalizer: LanSyncEqualizer
}

struct LanSyncBye: Equatable {
    var deviceId: String
}

enum LanSyncPacket: Equatable {
    case state(LanSyncState)
    case bye(LanSyncBye)
}

struct LanSyncPeer: Identifiable, Equatable {
    let id: String
    var name: String
    var platform: String
    var rev: Int
    var lastSeen: Date
    var nowPlayingTitle: String?
    var nowPlayingArtist: String?
    var playback: LanSyncPlayback?
}

// MARK: - Lamport clock

/// Локальные часы Lamport и детерминированное разрешение конфликтов:
/// побеждает больший `rev`, при равенстве — лексикографически больший `deviceId`.
struct LamportClock: Equatable {
    private(set) var localRev: Int
    private(set) var maxSeenRev: Int

    init(localRev: Int = 0) {
        let initial = max(0, localRev)
        self.localRev = initial
        self.maxSeenRev = initial
    }

    static func remoteWins(
        remoteRev: Int,
        localRev: Int,
        remoteDeviceId: String,
        selfDeviceId: String
    ) -> Bool {
        guard remoteDeviceId != selfDeviceId else { return false }
        if remoteRev != localRev { return remoteRev > localRev }
        return remoteDeviceId > selfDeviceId
    }

    /// Локальное изменение пользователя: `rev = max(localRev, maxSeenRev) + 1`.
    @discardableResult
    mutating func nextLocalRevision() -> Int {
        localRev = max(localRev, maxSeenRev) + 1
        maxSeenRev = localRev
        return localRev
    }

    /// Приём чужого state. Возвращает true, если состояние побеждает и его
    /// нужно применить. Часы обновляются всегда (даже если payload совпал).
    mutating func receive(remoteRev: Int, remoteDeviceId: String, selfDeviceId: String) -> Bool {
        guard remoteDeviceId != selfDeviceId else { return false }
        let clampedRemote = max(0, remoteRev)
        maxSeenRev = max(maxSeenRev, clampedRemote)
        let wins = Self.remoteWins(
            remoteRev: clampedRemote,
            localRev: localRev,
            remoteDeviceId: remoteDeviceId,
            selfDeviceId: selfDeviceId
        )
        localRev = max(localRev, clampedRemote)
        return wins
    }
}

// MARK: - Ownership rules

/// Роль локального устройства для эфира:
/// - owner: activeDeviceId == self, звук играет/должен играть локально;
/// - mirror: active — онлайн-peer, локальный звук не запускается;
/// - unassigned: active == nil или указывает на оффлайн-peer; локальная
///   live-команда автоматически назначит active=self, но входящее состояние
///   само звук не запускает.
enum LanSyncAudioRole: Equatable {
    case owner
    case mirror
    case unassigned
}

/// Чистые правила владения эфиром (docs/LAN_SYNC.md, LAN Sync v2).
enum LanSyncOwnership {
    static func audioRole(
        activeDeviceId: String?,
        selfDeviceId: String,
        onlinePeerIds: Set<String>
    ) -> LanSyncAudioRole {
        if activeDeviceId == selfDeviceId { return .owner }
        if let active = activeDeviceId, onlinePeerIds.contains(active) { return .mirror }
        return .unassigned
    }

    /// Выбрать можно только себя или онлайн-peer из LAN.
    static func canSelect(
        _ deviceId: String,
        selfDeviceId: String,
        onlinePeerIds: Set<String>
    ) -> Bool {
        deviceId == selfDeviceId || onlinePeerIds.contains(deviceId)
    }

    /// activeDeviceId указывает на не-self устройство, которого нет в сети.
    static func isActiveUnavailable(
        activeDeviceId: String?,
        selfDeviceId: String,
        onlinePeerIds: Set<String>
    ) -> Bool {
        guard let active = activeDeviceId, active != selfDeviceId else { return false }
        return !onlinePeerIds.contains(active)
    }

    /// Непустое состояние эфира: station != null или playing == true.
    static func isNonEmpty(_ playback: LanSyncPlayback?) -> Bool {
        guard let playback = playback else { return false }
        return LanSyncNormalize.station(playback.station) != nil || playback.playing
    }

    /// Автовыбор активного устройства перед локальной live-командой.
    /// Если active == nil или указывает на оффлайн-peer, а новое состояние
    /// эфира непустое — назначаем self. Онлайн-peer и self не перехватываем.
    static func activeAfterLocalLiveCommand(
        current: String?,
        selfDeviceId: String,
        onlinePeerIds: Set<String>,
        playback: LanSyncPlayback?
    ) -> String? {
        guard isNonEmpty(playback) else { return current }
        switch audioRole(activeDeviceId: current, selfDeviceId: selfDeviceId, onlinePeerIds: onlinePeerIds) {
        case .unassigned:
            return selfDeviceId
        case .owner, .mirror:
            return current
        }
    }
}

// MARK: - Pure sync reducer

/// Локальный источник воспроизведения для правил LAN Sync.
enum LanSyncLocalKind: Equatable {
    case none
    case live
    case other
}

/// Действие, которое нужно выполнить с локальным эфиром после разбора входящего playback.
enum LanSyncPlaybackAction: Equatable {
    case none
    case startLive(station: String, quality: String)
    case resumeLive
    case pauseLive(station: String, quality: String)
    case stopLive
    /// Освободить локальный аудиопоток эфира, сохранив зеркальное состояние UI.
    case releaseLive
    /// Зеркалировать эфир (station/quality/playing) без подключения к потоку.
    case mirrorLive(station: String, quality: String, playing: Bool)
}

struct LanSyncApplyPlan: Equatable {
    var applyActiveDeviceId: Bool
    var activeDeviceId: String?
    var applyVolume: Bool
    var applyMuted: Bool
    var applyEqualizer: Bool
    var playback: LanSyncPlaybackAction

    var hasChanges: Bool {
        applyActiveDeviceId || applyVolume || applyMuted || applyEqualizer || playback != .none
    }
}

/// Чистые правила применения удалённого состояния (docs/LAN_SYNC.md):
/// громкость/mute/эквалайзер применяются всегда, playback — с учётом локального
/// источника и владельца активного устройства; совпадающий эфир не перезапускается;
/// пауза не подключает поток; не-владелец только зеркалирует UI.
enum LanSyncReducer {
    static func playbackAction(
        localKind: LanSyncLocalKind,
        localStation: String?,
        localQuality: String?,
        localPlaying: Bool,
        localAudioActive: Bool,
        localActiveIsSelf: Bool,
        remoteActiveIsSelf: Bool,
        remote: LanSyncPlayback?
    ) -> LanSyncPlaybackAction {
        // Локально играет подкаст/превью — входящий playback игнорируется.
        if localKind == .other { return .none }

        // playback: null (подкаст/превью у отправителя) не меняет active и
        // не останавливает/освобождает/зеркалирует локальный эфир.
        guard let remote = remote else { return .none }

        let losingOwnership = localActiveIsSelf && !remoteActiveIsSelf

        // Активно другое устройство (или active == null): только зеркало, без звука.
        if !remoteActiveIsSelf {
            guard let station = LanSyncNormalize.station(remote.station) else {
                return localKind == .live ? .stopLive : .none
            }
            let quality = LanSyncNormalize.quality(remote.quality, station: station)
            let localStationNorm = localKind == .live ? LanSyncNormalize.station(localStation) : nil
            let localQualityNorm = localKind == .live
                ? LanSyncNormalize.quality(localQuality, station: localStationNorm)
                : "320"
            let sameSelection = localKind == .live && localStationNorm == station && localQualityNorm == quality
            if sameSelection && localPlaying == remote.playing && !localAudioActive && !losingOwnership {
                return .none
            }
            return .mirrorLive(station: station, quality: quality, playing: remote.playing)
        }

        // Активно это устройство: применяем playback к локальному аудиодвижку.
        guard let station = LanSyncNormalize.station(remote.station) else {
            // station=null, playing=false → остановить эфир (если он был).
            return localKind == .live ? .stopLive : .none
        }
        let quality = LanSyncNormalize.quality(remote.quality, station: station)
        let localStationNorm = localKind == .live ? LanSyncNormalize.station(localStation) : nil
        let localQualityNorm = localKind == .live
            ? LanSyncNormalize.quality(localQuality, station: localStationNorm)
            : "320"
        let sameSelection = localKind == .live && localStationNorm == station && localQualityNorm == quality

        if remote.playing {
            if sameSelection {
                // Уже реально играет эта станция с этим качеством — не перезапускаем поток.
                if localPlaying && localAudioActive { return .none }
                // На паузе или в зеркале — переподключаемся/запускаем свежий эфир.
                return .resumeLive
            }
            return .startLive(station: station, quality: quality)
        }
        // playing=false, station!=null → пауза без подключения к потоку.
        if sameSelection && !localPlaying && !localAudioActive && localActiveIsSelf { return .none }
        return .pauseLive(station: station, quality: quality)
    }

    static func plan(
        remote: LanSyncPayload,
        local: LanSyncPayload,
        selfDeviceId: String,
        localKind: LanSyncLocalKind,
        localStation: String?,
        localQuality: String?,
        localPlaying: Bool,
        localAudioActive: Bool = false
    ) -> LanSyncApplyPlan {
        if remote.playback == nil {
            // Подкаст/превью у отправителя: active и локальное воспроизведение
            // не меняются, применяются только громкость/mute/эквалайзер.
            return LanSyncApplyPlan(
                applyActiveDeviceId: false,
                activeDeviceId: local.activeDeviceId,
                applyVolume: remote.volume != local.volume,
                applyMuted: remote.muted != local.muted,
                applyEqualizer: remote.equalizer != local.equalizer,
                playback: .none
            )
        }
        let localActiveIsSelf = local.activeDeviceId == selfDeviceId
        let remoteActiveIsSelf = remote.activeDeviceId == selfDeviceId
        return LanSyncApplyPlan(
            applyActiveDeviceId: remote.activeDeviceId != local.activeDeviceId,
            activeDeviceId: remote.activeDeviceId,
            applyVolume: remote.volume != local.volume,
            applyMuted: remote.muted != local.muted,
            applyEqualizer: remote.equalizer != local.equalizer,
            playback: playbackAction(
                localKind: localKind,
                localStation: localStation,
                localQuality: localQuality,
                localPlaying: localPlaying,
                localAudioActive: localAudioActive,
                localActiveIsSelf: localActiveIsSelf,
                remoteActiveIsSelf: remoteActiveIsSelf,
                remote: remote.playback
            )
        )
    }

    /// Действие при локальном выборе устройства (`selectActiveDevice`).
    static func selectionAction(
        selectedId: String,
        selfDeviceId: String,
        localActiveDeviceId: String?,
        localKind: LanSyncLocalKind,
        localStation: String?,
        localQuality: String?,
        localPlaying: Bool,
        localAudioActive: Bool,
        sharedPlayback: LanSyncPlayback?
    ) -> LanSyncPlaybackAction {
        // Локальный выбор remote-устройства при локальном live без общей
        // сессии (sharedPlayback == nil) освобождает звук, сохраняя UI.
        if sharedPlayback == nil,
           localKind == .live,
           localActiveDeviceId == selfDeviceId,
           selectedId != selfDeviceId {
            return .releaseLive
        }
        return playbackAction(
            localKind: localKind,
            localStation: localStation,
            localQuality: localQuality,
            localPlaying: localPlaying,
            localAudioActive: localAudioActive,
            localActiveIsSelf: localActiveDeviceId == selfDeviceId,
            remoteActiveIsSelf: selectedId == selfDeviceId,
            remote: sharedPlayback
        )
    }
}

// MARK: - Peer registry

/// Учёт найденных устройств: имя/платформа/nowPlaying, первый контакт,
/// `bye` и таймаут 6 секунд. Время передаётся параметром — удобно тестировать.
struct LanSyncPeerRegistry: Equatable {
    private(set) var peers: [String: LanSyncPeer] = [:]
    private(set) var knownIds: Set<String> = []

    /// Обновляет запись peer. Возвращает true при первом пакете от deviceId
    /// (нужно сразу ответить своим state, не дожидаясь heartbeat).
    mutating func recordState(_ state: LanSyncState, at date: Date) -> Bool {
        let isNew = !knownIds.contains(state.deviceId)
        knownIds.insert(state.deviceId)
        let previous = peers[state.deviceId]
        peers[state.deviceId] = LanSyncPeer(
            id: state.deviceId,
            name: state.deviceName,
            platform: state.platform,
            rev: max(previous?.rev ?? 0, state.rev),
            lastSeen: date,
            nowPlayingTitle: state.nowPlaying?.title,
            nowPlayingArtist: state.nowPlaying?.artist,
            playback: state.playback
        )
        return isNew
    }

    /// `bye`: удаляет peer и забывает факт знакомства. Возвращает true, если
    /// запись о peer существовала (список в UI нужно обновить).
    @discardableResult
    mutating func remove(deviceId: String) -> Bool {
        knownIds.remove(deviceId)
        return peers.removeValue(forKey: deviceId) != nil
    }

    /// Удаляет peer'ов, не присылавших пакеты дольше timeout (по умолчанию 6 с).
    @discardableResult
    mutating func prune(now: Date, timeout: TimeInterval = LanSyncConstants.peerTimeout) -> Int {
        let cutoff = now.addingTimeInterval(-timeout)
        let expired = peers.filter { $0.value.lastSeen < cutoff }.map { $0.key }
        for id in expired {
            peers.removeValue(forKey: id)
            knownIds.remove(id)
        }
        return expired.count
    }

    var sortedPeers: [LanSyncPeer] {
        peers.values.sorted { lhs, rhs in
            let order = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            if order != .orderedSame { return order == .orderedAscending }
            return lhs.id < rhs.id
        }
    }
}

// MARK: - Codec

enum LanSyncCodec {
    static let maxPacketBytes = 8192

    static func nowMillis() -> Int64 {
        Int64((Date().timeIntervalSince1970 * 1000).rounded())
    }

    // MARK: Encode

    static func encode(_ packet: LanSyncPacket) -> Data? {
        let object: [String: Any]
        switch packet {
        case .state(let state):
            let eq = LanSyncEqualizer(
                enabled: state.equalizer.enabled,
                gains: state.equalizer.gains,
                preampDb: state.equalizer.preampDb,
                preset: state.equalizer.preset
            )
            var dict: [String: Any] = [
                "v": LanSyncConstants.protocolVersion,
                "type": "state",
                "deviceId": state.deviceId,
                "deviceName": LanSyncNormalize.sanitizeDeviceName(state.deviceName, fallback: "macOS"),
                "platform": state.platform,
                "addresses": LanSyncNormalize.addresses(state.addresses),
                "listenPort": LanSyncNormalize.listenPort(state.listenPort),
                "rev": max(0, state.rev),
                "sentAt": state.sentAt > 0 ? state.sentAt : nowMillis(),
                "volume": Double(LanSyncNormalize.volume(state.volume)),
                "muted": state.muted,
                "equalizer": [
                    "enabled": eq.enabled,
                    "gains": eq.gains.map { Double($0) },
                    "preampDb": Double(eq.preampDb),
                    "preset": eq.preset,
                ],
            ]
            if let activeDeviceId = LanSyncNormalize.activeDeviceId(state.activeDeviceId) {
                dict["activeDeviceId"] = activeDeviceId
            } else {
                // Явный null (не отсутствие поля), чтобы v2-клиенты видели пустого владельца.
                dict["activeDeviceId"] = NSNull()
            }
            if let playback = state.playback {
                let normalized = LanSyncNormalize.playback(
                    station: playback.station,
                    quality: playback.quality,
                    playing: playback.playing
                )
                if let station = normalized.station {
                    dict["playback"] = [
                        "station": station,
                        "quality": normalized.quality,
                        "playing": normalized.playing,
                    ]
                } else {
                    dict["playback"] = [
                        "station": NSNull(),
                        "quality": "320",
                        "playing": false,
                    ]
                }
            } else {
                // Подкаст/превью: явный null, чтобы получатель не менял своё воспроизведение.
                dict["playback"] = NSNull()
            }
            if let nowPlaying = state.nowPlaying {
                dict["nowPlaying"] = [
                    "title": String(nowPlaying.title.prefix(120)),
                    "artist": String(nowPlaying.artist.prefix(120)),
                ]
            }
            object = dict
        case .bye(let bye):
            object = [
                "v": LanSyncConstants.protocolVersion,
                "type": "bye",
                "deviceId": bye.deviceId,
            ]
        }
        guard JSONSerialization.isValidJSONObject(object) else { return nil }
        return try? JSONSerialization.data(withJSONObject: object, options: [])
    }

    // MARK: Decode

    /// Возвращает nil для битых пакетов, чужой/неподдерживаемой версии `v`
    /// и неизвестного `type`. Все поля нормализуются.
    static func decode(_ data: Data) -> LanSyncPacket? {
        guard !data.isEmpty, data.count <= maxPacketBytes else { return nil }
        guard let raw = try? JSONSerialization.jsonObject(with: data, options: []),
              let dict = raw as? [String: Any] else { return nil }
        guard let version = intValue(dict["v"]), version == LanSyncConstants.protocolVersion else { return nil }
        guard let type = dict["type"] as? String else { return nil }
        guard let rawId = dict["deviceId"] as? String,
              let deviceId = LanSyncNormalize.deviceId(rawId) else { return nil }

        switch type {
        case "bye":
            return .bye(LanSyncBye(deviceId: deviceId))
        case "state":
            guard let rev = intValue(dict["rev"]), rev >= 0 else { return nil }
            let deviceName = LanSyncNormalize.sanitizeDeviceName(
                (dict["deviceName"] as? String) ?? "",
                fallback: "Устройство"
            )
            let platform = LanSyncNormalize.platform(dict["platform"] as? String)
            let volume = LanSyncNormalize.volume(floatValue(dict["volume"]) ?? 1)
            let muted = boolValue(dict["muted"]) ?? false
            let activeDeviceId = LanSyncNormalize.activeDeviceId(jsonValue: dict["activeDeviceId"])
            let playback = parsePlayback(dict["playback"])
            let equalizer = parseEqualizer(dict["equalizer"])
            let nowPlaying = parseNowPlaying(dict["nowPlaying"])
            let addresses = LanSyncNormalize.addresses(jsonValue: dict["addresses"])
            let listenPort = LanSyncNormalize.listenPort(strictIntValue(dict["listenPort"]))
            let sentAt = int64Value(dict["sentAt"]) ?? 0
            let state = LanSyncState(
                deviceId: deviceId,
                deviceName: deviceName,
                platform: platform,
                rev: min(rev, 1_000_000_000),
                sentAt: max(0, sentAt),
                activeDeviceId: activeDeviceId,
                volume: volume,
                muted: muted,
                playback: playback,
                equalizer: equalizer,
                nowPlaying: nowPlaying,
                addresses: addresses,
                listenPort: listenPort
            )
            return .state(state)
        default:
            return nil
        }
    }

    // MARK: Field parsing

    private static func parsePlayback(_ value: Any?) -> LanSyncPlayback? {
        guard let dict = value as? [String: Any] else { return nil }
        // Отсутствие ключа station — некорректный объект; null в station — остановлено.
        guard dict.keys.contains("station") else { return nil }
        let station = LanSyncNormalize.station(stringValue(dict["station"]))
        let quality = stringValue(dict["quality"])
        let playing = boolValue(dict["playing"]) ?? false
        return LanSyncNormalize.playback(station: station, quality: quality, playing: playing)
    }

    private static func parseEqualizer(_ value: Any?) -> LanSyncEqualizer {
        guard let dict = value as? [String: Any] else {
            return LanSyncEqualizer()
        }
        let enabled = boolValue(dict["enabled"]) ?? false
        var gains: [Float] = []
        if let rawGains = dict["gains"] as? [Any] {
            gains = rawGains.prefix(LanSyncConstants.eqBandCount).map { floatValue($0) ?? 0 }
        }
        let preampDb = floatValue(dict["preampDb"]) ?? 0
        let presetRaw = (dict["preset"] as? String) ?? "Flat"
        let preset = LanSyncNormalize.preset(presetRaw)
        return LanSyncEqualizer(enabled: enabled, gains: gains, preampDb: preampDb, preset: preset)
    }

    private static func parseNowPlaying(_ value: Any?) -> LanSyncNowPlaying? {
        guard let dict = value as? [String: Any] else { return nil }
        let title = cleanText(dict["title"], maxLength: 120)
        let artist = cleanText(dict["artist"], maxLength: 120)
        if title.isEmpty && artist.isEmpty { return nil }
        return LanSyncNowPlaying(title: title, artist: artist)
    }

    private static func cleanText(_ value: Any?, maxLength: Int) -> String {
        guard let raw = value as? String else { return "" }
        var result = ""
        for scalar in raw.unicodeScalars where !CharacterSet.controlCharacters.contains(scalar) {
            result.append(String(scalar))
        }
        return String(result.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxLength))
    }

    private static func stringValue(_ value: Any?) -> String? {
        if let string = value as? String { return string }
        if let number = numberValue(value) { return number.stringValue }
        return nil
    }

    /// NSNumber, но не CFBoolean: JSON-boolean не должен приниматься за число.
    private static func numberValue(_ value: Any?) -> NSNumber? {
        guard let number = value as? NSNumber else { return nil }
        if CFGetTypeID(number) == CFBooleanGetTypeID() { return nil }
        return number
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let number = numberValue(value) {
            let double = number.doubleValue
            guard double.isFinite, double >= Double(Int.min), double <= Double(Int.max) else { return nil }
            return Int(double.rounded(.towardZero))
        }
        if let string = value as? String, let parsed = Int(string) {
            return parsed
        }
        return nil
    }

    /// Строго целое JSON-число (без строк и дробных значений) — для listenPort.
    private static func strictIntValue(_ value: Any?) -> Int? {
        guard let number = numberValue(value) else { return nil }
        let double = number.doubleValue
        guard double.isFinite,
              double >= Double(Int.min),
              double <= Double(Int.max),
              double.rounded(.towardZero) == double else { return nil }
        return Int(double)
    }

    private static func int64Value(_ value: Any?) -> Int64? {
        if let number = numberValue(value) {
            let double = number.doubleValue
            guard double.isFinite, double >= Double(Int64.min), double <= Double(Int64.max) else { return nil }
            return Int64(double.rounded(.towardZero))
        }
        if let string = value as? String, let parsed = Int64(string) {
            return parsed
        }
        return nil
    }

    private static func floatValue(_ value: Any?) -> Float? {
        if let number = numberValue(value) {
            let double = number.doubleValue
            guard double.isFinite else { return nil }
            return Float(double)
        }
        if let string = value as? String, let parsed = Double(string), parsed.isFinite {
            return Float(parsed)
        }
        return nil
    }

    private static func boolValue(_ value: Any?) -> Bool? {
        if let bool = value as? Bool { return bool }
        if let number = value as? NSNumber { return number.boolValue }
        if let string = value as? String {
            switch string.lowercased() {
            case "true", "1": return true
            case "false", "0": return false
            default: return nil
            }
        }
        return nil
    }
}

// MARK: - Bonjour helpers

enum LanSyncBonjour {
    /// Bonjour TXT-запись в проводном формате DNS-SD: длина (1 байт) + "key=value".
    static func txtRecordData(deviceId: String, name: String, platform: String) -> Data {
        let entries: [(String, String)] = [
            ("v", String(LanSyncConstants.protocolVersion)),
            ("id", deviceId),
            ("name", name),
            ("platform", platform),
        ]
        var data = Data()
        for (key, value) in entries {
            let entry = "\(key)=\(value)"
            let bytes = Array(entry.utf8.prefix(255))
            data.append(UInt8(bytes.count))
            data.append(contentsOf: bytes)
        }
        return data
    }
}
