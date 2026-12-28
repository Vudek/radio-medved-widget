import Foundation
import Combine
import Network
import UIKit
import Darwin

// MARK: - Protocol constants and pure helpers

enum LanSyncProtocol {
    static let version = 2
    static let port: UInt16 = 47820
    static let multicastHost = "239.255.77.77"
    static let broadcastHost = "255.255.255.255"
    static let serviceType = "_radiomedved._udp"
    static let netServiceType = "_radiomedved._udp."
    static let serviceDomain = "local."
    static let platform = "ios"
    static let heartbeatInterval: TimeInterval = 2.0
    static let peerTimeout: TimeInterval = 6.0
    static let dirtyThrottle: TimeInterval = 0.04
    static let maxDeviceNameLength = 48
    static let maxPacketBytes = 65_535
}

enum LanActiveDeviceId {
    static let maxLength = 128

    /// Нормализует `activeDeviceId`: обрезает пробелы, отклоняет пустые,
    /// слишком длинные и содержащие управляющие символы значения.
    /// Регистр сохраняется, собственный id разрешён.
    static func normalize(_ raw: String?) -> String? {
        guard let raw = raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maxLength else { return nil }
        guard trimmed.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        return trimmed
    }
}

enum LanSyncMath {
    static func clamp(_ value: Float, lower: Float, upper: Float, fallback: Float) -> Float {
        guard value.isFinite else { return fallback }
        return Swift.min(Swift.max(value, lower), upper)
    }
}

enum LanPlatform {
    static let known: Set<String> = ["android", "windows", "linux", "ios", "macos"]

    static func normalize(_ raw: String?) -> String {
        let value = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return known.contains(value) ? value : "unknown"
    }
}

enum LanDeviceIdentity {
    static let deviceIdKey = "rm_lan_device_id"

    /// Стабильный UUID v4 устройства в UserDefaults.
    static func resolveDeviceId(defaults: UserDefaults = .standard) -> String {
        if let existing = defaults.string(forKey: deviceIdKey),
           !existing.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return existing
        }
        let generated = UUID().uuidString.lowercased()
        defaults.set(generated, forKey: deviceIdKey)
        return generated
    }

    static func makeDeviceName(rawName: String, isPad: Bool) -> String {
        let prefix = isPad ? "iPad" : "iPhone"
        let clean = LanDeviceName.sanitize(rawName)
        let fallback = clean.isEmpty ? "iOS" : clean
        let available = max(1, LanSyncProtocol.maxDeviceNameLength - prefix.count - 3)
        let clipped = String(fallback.prefix(available))
        return String("\(prefix) · \(clipped)".prefix(LanSyncProtocol.maxDeviceNameLength))
    }

    @MainActor
    static func localDeviceName() -> String {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        return makeDeviceName(rawName: UIDevice.current.name, isPad: isPad)
    }
}

enum LanDeviceName {
    static func sanitize(_ raw: String) -> String {
        let withoutControls = raw.components(separatedBy: .controlCharacters).joined(separator: " ")
        return withoutControls
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    static func sanitizedDisplayName(_ raw: String) -> String {
        let clean = sanitize(raw)
        let fallback = clean.isEmpty ? "Radio Medved" : clean
        return String(fallback.prefix(LanSyncProtocol.maxDeviceNameLength))
    }
}

// MARK: - Wire payloads

struct LanPlaybackPayload: Codable, Equatable {
    let station: String?
    let quality: String
    let playing: Bool

    init(station: String?, quality: String, playing: Bool) {
        let normalizedStation = Self.normalizeStation(station)
        self.station = normalizedStation
        self.quality = Self.normalizeQuality(quality, station: normalizedStation)
        self.playing = normalizedStation != nil && playing
    }

    static func normalizeStation(_ raw: String?) -> String? {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return nil
        }
        switch value {
        case "medved", "zoomer":
            return value
        default:
            return nil
        }
    }

    static func normalizeQuality(_ raw: String?, station: String?) -> String {
        if station == "zoomer" { return "320" }
        let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value == "128" ? "128" : "320"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let station = try container.decodeIfPresent(String.self, forKey: .station)
        let quality = try container.decodeIfPresent(String.self, forKey: .quality) ?? "320"
        let playing = try container.decodeIfPresent(Bool.self, forKey: .playing) ?? false
        self.init(station: station, quality: quality, playing: playing)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let station = station {
            try container.encode(station, forKey: .station)
        } else {
            try container.encodeNil(forKey: .station)
        }
        try container.encode(quality, forKey: .quality)
        try container.encode(playing, forKey: .playing)
    }

    private enum CodingKeys: String, CodingKey {
        case station
        case quality
        case playing
    }
}

struct LanEqualizerPayload: Codable, Equatable {
    let enabled: Bool
    let gains: [Float]
    let preampDb: Float
    let preset: String

    static let presetNames: Set<String> = Set(eqPresets.map { $0.name } + ["Custom"])

    init(enabled: Bool, gains: [Float], preampDb: Float, preset: String) {
        self.enabled = enabled
        self.gains = Self.normalizeGains(gains)
        self.preampDb = LanSyncMath.clamp(preampDb, lower: eqPreampMinDb, upper: eqPreampMaxDb, fallback: 0)
        self.preset = Self.normalizePreset(preset)
    }

    init(settings: EqualizerSettings) {
        self.init(
            enabled: settings.enabled,
            gains: settings.gains,
            preampDb: settings.preampDb,
            preset: settings.preset
        )
    }

    var settings: EqualizerSettings {
        EqualizerSettings(enabled: enabled, gains: gains, preampDb: preampDb, preset: preset)
    }

    static func normalizeGains(_ values: [Float]) -> [Float] {
        var result = values.prefix(eqBands.count).map {
            LanSyncMath.clamp($0, lower: eqMinDb, upper: eqMaxDb, fallback: 0)
        }
        while result.count < eqBands.count {
            result.append(0)
        }
        return result
    }

    static func normalizePreset(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let match = presetNames.first(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return match
        }
        return "Custom"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        let gains = try container.decodeIfPresent([Float].self, forKey: .gains) ?? []
        let preamp = try container.decodeIfPresent(Float.self, forKey: .preampDb) ?? 0
        let preset = try container.decodeIfPresent(String.self, forKey: .preset) ?? "Flat"
        self.init(enabled: enabled, gains: gains, preampDb: preamp, preset: preset)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(enabled, forKey: .enabled)
        try container.encode(gains, forKey: .gains)
        try container.encode(preampDb, forKey: .preampDb)
        try container.encode(preset, forKey: .preset)
    }

    private enum CodingKeys: String, CodingKey {
        case enabled
        case gains
        case preampDb
        case preset
    }
}

struct LanNowPlayingPayload: Codable, Equatable {
    let title: String
    let artist: String

    init(title: String, artist: String) {
        self.title = String(title.prefix(120))
        self.artist = String(artist.prefix(120))
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        let artist = try container.decodeIfPresent(String.self, forKey: .artist) ?? ""
        self.init(title: title, artist: artist)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(title, forKey: .title)
        try container.encode(artist, forKey: .artist)
    }

    private enum CodingKeys: String, CodingKey {
        case title
        case artist
    }
}

struct LanStatePacket: Codable, Equatable {
    let v: Int
    let type: String
    let deviceId: String
    let deviceName: String
    let platform: String
    let rev: Int64
    let sentAt: Int64
    let activeDeviceId: String?
    let volume: Float
    let muted: Bool
    let playback: LanPlaybackPayload?
    let equalizer: LanEqualizerPayload
    let nowPlaying: LanNowPlayingPayload?

    init(
        deviceId: String,
        deviceName: String,
        platform: String = LanSyncProtocol.platform,
        rev: Int64,
        sentAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        activeDeviceId: String? = nil,
        volume: Float,
        muted: Bool,
        playback: LanPlaybackPayload?,
        equalizer: LanEqualizerPayload,
        nowPlaying: LanNowPlayingPayload?
    ) {
        self.v = LanSyncProtocol.version
        self.type = "state"
        self.deviceId = deviceId
        let cleanName = LanDeviceName.sanitizedDisplayName(deviceName)
        self.deviceName = String(cleanName.prefix(LanSyncProtocol.maxDeviceNameLength))
        self.platform = LanPlatform.normalize(platform)
        self.rev = max(0, rev)
        self.sentAt = sentAt
        self.activeDeviceId = LanActiveDeviceId.normalize(activeDeviceId)
        self.volume = LanSyncMath.clamp(volume, lower: 0, upper: 1, fallback: 1)
        self.muted = muted
        self.playback = playback
        self.equalizer = equalizer
        self.nowPlaying = nowPlaying
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let v = try container.decodeIfPresent(Int.self, forKey: .v) ?? 0
        let type = try container.decodeIfPresent(String.self, forKey: .type) ?? ""
        let rawId = try container.decodeIfPresent(String.self, forKey: .deviceId) ?? ""
        let deviceId = rawId.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawName = try container.decodeIfPresent(String.self, forKey: .deviceName) ?? "iOS"
        let platform = try container.decodeIfPresent(String.self, forKey: .platform) ?? "unknown"
        let rev = try container.decodeIfPresent(Int64.self, forKey: .rev) ?? 0
        let sentAt = try container.decodeIfPresent(Int64.self, forKey: .sentAt) ?? 0
        let rawActiveDeviceId = try container.decodeIfPresent(String.self, forKey: .activeDeviceId)
        let volume = try container.decodeIfPresent(Float.self, forKey: .volume) ?? 1
        let muted = try container.decodeIfPresent(Bool.self, forKey: .muted) ?? false
        let playback = try container.decodeIfPresent(LanPlaybackPayload.self, forKey: .playback)
        let equalizer = try container.decodeIfPresent(LanEqualizerPayload.self, forKey: .equalizer)
            ?? LanEqualizerPayload(settings: EqualizerSettings())
        let nowPlaying = try container.decodeIfPresent(LanNowPlayingPayload.self, forKey: .nowPlaying)
        self.v = v
        self.type = type
        self.deviceId = deviceId
        self.deviceName = LanDeviceName.sanitizedDisplayName(rawName)
        self.platform = LanPlatform.normalize(platform)
        self.rev = max(0, rev)
        self.sentAt = sentAt
        self.activeDeviceId = LanActiveDeviceId.normalize(rawActiveDeviceId)
        self.volume = LanSyncMath.clamp(volume, lower: 0, upper: 1, fallback: 1)
        self.muted = muted
        self.playback = playback
        self.equalizer = equalizer
        self.nowPlaying = nowPlaying
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(v, forKey: .v)
        try container.encode(type, forKey: .type)
        try container.encode(deviceId, forKey: .deviceId)
        try container.encode(deviceName, forKey: .deviceName)
        try container.encode(platform, forKey: .platform)
        try container.encode(rev, forKey: .rev)
        try container.encode(sentAt, forKey: .sentAt)
        if let activeDeviceId = activeDeviceId {
            try container.encode(activeDeviceId, forKey: .activeDeviceId)
        } else {
            try container.encodeNil(forKey: .activeDeviceId)
        }
        try container.encode(volume, forKey: .volume)
        try container.encode(muted, forKey: .muted)
        if let playback = playback {
            try container.encode(playback, forKey: .playback)
        } else {
            try container.encodeNil(forKey: .playback)
        }
        try container.encode(equalizer, forKey: .equalizer)
        if let nowPlaying = nowPlaying {
            try container.encode(nowPlaying, forKey: .nowPlaying)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case v
        case type
        case deviceId
        case deviceName
        case platform
        case rev
        case sentAt
        case activeDeviceId
        case volume
        case muted
        case playback
        case equalizer
        case nowPlaying
    }
}

struct LanByePacket: Encodable, Equatable {
    let v: Int
    let type: String
    let deviceId: String

    init(deviceId: String) {
        self.v = LanSyncProtocol.version
        self.type = "bye"
        self.deviceId = deviceId
    }
}

enum LanInboundPacket: Equatable {
    case state(LanStatePacket)
    case bye(deviceId: String)
}

enum LanSyncCodec {
    private struct Envelope: Decodable {
        let v: Int?
        let type: String?
        let deviceId: String?
        let rev: Int64?
    }

    static func decode(_ data: Data) -> LanInboundPacket? {
        guard !data.isEmpty, data.count <= LanSyncProtocol.maxPacketBytes else { return nil }
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
              envelope.v == LanSyncProtocol.version,
              let type = envelope.type,
              let rawId = envelope.deviceId else {
            return nil
        }
        let deviceId = rawId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !deviceId.isEmpty, deviceId.count <= 128 else { return nil }
        switch type {
        case "bye":
            return .bye(deviceId: deviceId)
        case "state":
            if let rev = envelope.rev, rev < 0 { return nil }
            guard let packet = try? JSONDecoder().decode(LanStatePacket.self, from: data),
                  packet.v == LanSyncProtocol.version,
                  packet.type == "state",
                  packet.deviceId == deviceId else {
                return nil
            }
            return .state(packet)
        default:
            return nil
        }
    }

    static func encodeState(_ packet: LanStatePacket) -> Data? {
        try? JSONEncoder().encode(packet)
    }

    static func encodeBye(deviceId: String) -> Data? {
        try? JSONEncoder().encode(LanByePacket(deviceId: deviceId))
    }
}

// MARK: - Lamport conflict resolution (pure, testable)

struct LanSyncClock: Equatable {
    private(set) var localRev: Int64 = 0
    private(set) var maxSeenRev: Int64 = 0

    mutating func nextLocalRevision() -> Int64 {
        localRev = Swift.max(localRev, maxSeenRev) + 1
        maxSeenRev = localRev
        return localRev
    }

    /// Обновляет часы и возвращает true, если входящее состояние выигрывает конфликт.
    @discardableResult
    mutating func receive(remoteRev: Int64, remoteDeviceId: String, selfDeviceId: String) -> Bool {
        let rev = Swift.max(0, remoteRev)
        let shouldApply = rev > localRev || (rev == localRev && remoteDeviceId > selfDeviceId)
        maxSeenRev = Swift.max(maxSeenRev, rev)
        localRev = Swift.max(localRev, rev)
        return shouldApply
    }
}

struct LanSyncArbitrator: Equatable {
    let selfDeviceId: String
    private(set) var clock = LanSyncClock()

    var localRev: Int64 { clock.localRev }
    var maxSeenRev: Int64 { clock.maxSeenRev }

    init(selfDeviceId: String) {
        self.selfDeviceId = selfDeviceId
    }

    mutating func beginLocalChange() -> Int64 {
        clock.nextLocalRevision()
    }

    @discardableResult
    mutating func receive(remoteRev: Int64, remoteDeviceId: String) -> Bool {
        guard !remoteDeviceId.isEmpty, remoteDeviceId != selfDeviceId else { return false }
        return clock.receive(
            remoteRev: remoteRev,
            remoteDeviceId: remoteDeviceId,
            selfDeviceId: selfDeviceId
        )
    }
}

enum LanPlaybackPolicy {
    /// playback: null (подкаст/превью) не меняет чужое воспроизведение;
    /// локальный подкаст/превью также игнорирует входящий playback.
    static func shouldApply(_ playback: LanPlaybackPayload?, localStateIsNonLive: Bool) -> Bool {
        playback != nil && !localStateIsNonLive
    }
}

enum LanActiveDevicePolicy {
    /// Выбрать можно это устройство или любого онлайн-peer'а.
    static func canSelect(_ id: String, selfDeviceId: String, onlinePeerIds: Set<String>) -> Bool {
        id == selfDeviceId || onlinePeerIds.contains(id)
    }

    /// activeDeviceId указывает на оффлайн-peer (не self) -> «Устройство недоступно».
    static func isUnavailable(
        activeDeviceId: String?,
        selfDeviceId: String,
        onlinePeerIds: Set<String>
    ) -> Bool {
        guard let activeDeviceId = activeDeviceId else { return false }
        return activeDeviceId != selfDeviceId && !onlinePeerIds.contains(activeDeviceId)
    }

    /// nil или оффлайн-активное устройство: локальная команда эфира
    /// автоматически назначает активным self. Онлайн-peer не перехватывается.
    static func shouldClaimLocalOwnership(
        activeDeviceId: String?,
        selfDeviceId: String,
        onlinePeerIds: Set<String>
    ) -> Bool {
        guard let activeDeviceId = activeDeviceId else { return true }
        return activeDeviceId == selfDeviceId || !onlinePeerIds.contains(activeDeviceId)
    }
}

enum LanRemotePlaybackAction: Equatable {
    case ignoreNonLive
    case applyLocally(LanPlaybackPayload)
    case mirrorLocally(LanPlaybackPayload)
    case releaseLocalLive
    case none
}

enum LanRemotePlaybackPolicy {
    /// Решение для принятого удалённого state: кто владелец эфира и что делать
    /// с локальным звуком. `playback: null` (подкаст/превью) — no-op:
    /// не меняет activeDeviceId и не трогает локальный звук.
    /// Подкаст/превью на этом устройстве игнорирует эфир.
    static func action(
        activeDeviceId: String?,
        selfDeviceId: String,
        playback: LanPlaybackPayload?,
        localStateIsNonLive: Bool
    ) -> LanRemotePlaybackAction {
        guard let playback = playback else { return .none }
        guard !localStateIsNonLive else { return .ignoreNonLive }
        let isSelf = activeDeviceId == selfDeviceId
        return isSelf ? .applyLocally(playback) : .mirrorLocally(playback)
    }

    /// Пока локально играет подкаст/превью, принятый удалённый live-эфир
    /// не применяется к звуку, но запоминается для восстановления при остановке,
    /// если активно удалённое устройство. `playback == nil` (чужой локальный
    /// подкаст/превью) возвращает nil и не затирает сохранённую сессию.
    static func remoteLiveWhileNonLive(
        activeDeviceId: String?,
        selfDeviceId: String,
        playback: LanPlaybackPayload?,
        localStateIsNonLive: Bool
    ) -> LanPlaybackPayload? {
        guard localStateIsNonLive,
              let activeDeviceId = activeDeviceId,
              activeDeviceId != selfDeviceId,
              let playback = playback else { return nil }
        return playback
    }
}

struct LanSyncSnapshot: Equatable {
    var volume: Float
    var muted: Bool
    var activeDeviceId: String?
    var playback: LanPlaybackPayload?
    var equalizer: LanEqualizerPayload

    init(
        volume: Float,
        muted: Bool,
        activeDeviceId: String? = nil,
        playback: LanPlaybackPayload?,
        equalizer: LanEqualizerPayload
    ) {
        self.volume = volume
        self.muted = muted
        self.activeDeviceId = LanActiveDeviceId.normalize(activeDeviceId)
        self.playback = playback
        self.equalizer = equalizer
    }

    init(packet: LanStatePacket) {
        self.init(
            volume: packet.volume,
            muted: packet.muted,
            activeDeviceId: packet.activeDeviceId,
            playback: packet.playback,
            equalizer: packet.equalizer
        )
    }

    static let empty = LanSyncSnapshot(
        volume: 1,
        muted: false,
        activeDeviceId: nil,
        playback: nil,
        equalizer: LanEqualizerPayload(settings: EqualizerSettings())
    )
}

extension LanSyncArbitrator {
    /// Сравнение полезной нагрузки для разрешения конфликтов и эхо-проверки.
    /// activeDeviceId входит в сравнение наравне с громкостью, playback и эквалайзером.
    static func payloadsEqual(_ lhs: LanSyncSnapshot, _ rhs: LanSyncSnapshot) -> Bool {
        lhs == rhs
    }
}

enum LanSyncEchoPolicy {
    static func shouldSendOwnState(
        isNewPeer: Bool,
        acceptedRemote: Bool,
        remoteSnapshot: LanSyncSnapshot,
        localSnapshot: LanSyncSnapshot
    ) -> Bool {
        if isNewPeer { return true }
        return !acceptedRemote && !LanSyncArbitrator.payloadsEqual(remoteSnapshot, localSnapshot)
    }
}

struct LanSyncCallbacks {
    var readSnapshot: @MainActor () -> LanSyncSnapshot
    var readNowPlaying: @MainActor () -> LanNowPlayingPayload?
    var localStateIsNonLive: @MainActor () -> Bool
    /// Локальный выбор устройства в списке (self или онлайн-peer).
    var applyActiveDeviceSelection: @MainActor (Bool) -> Void
    /// Принятый удалённый state: activeDeviceId, playback (nil = подкаст/превью)
    /// и признак локального не-эфирного воспроизведения.
    var applyRemoteActiveDevice: @MainActor (String?, LanPlaybackPayload?, Bool) -> Void
    var applyVolume: @MainActor (Float, Bool) -> Void
    var applyEqualizer: @MainActor (LanEqualizerPayload) -> Void
}

struct LanPeer: Identifiable, Equatable {
    let id: String
    let name: String
    let platform: String
    let nowPlayingTitle: String?
    let nowPlayingArtist: String?
}

extension LanPeer {
    var platformLabel: String {
        switch platform {
        case "ios": return "iPhone / iPad"
        case "android": return "Android"
        case "windows": return "Windows"
        case "linux": return "Linux"
        case "macos": return "macOS"
        default: return "Локальная сеть"
        }
    }

    var systemImage: String {
        switch platform {
        case "ios": return name.hasPrefix("iPad") ? "ipad" : "iphone"
        case "android": return "phone.fill"
        case "windows", "linux": return "desktopcomputer"
        case "macos": return "laptopcomputer"
        default: return "wifi"
        }
    }

    var detailText: String {
        let title = nowPlayingTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let artist = nowPlayingArtist?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var parts = [platformLabel]
        if !title.isEmpty {
            parts.append(artist.isEmpty ? title : "\(title) — \(artist)")
        } else if !artist.isEmpty {
            parts.append(artist)
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - UDP socket (multicast/broadcast/direct unicast, guarded)

final class LanUdpSocket {
    private let queue: DispatchQueue
    private let onPacket: (Data, UInt32) -> Void
    private let multicastAddress: UInt32
    private let broadcastAddress: UInt32
    private var fd: Int32 = -1
    private var source: DispatchSourceRead?

    init?(onPacket: @escaping (Data, UInt32) -> Void) {
        self.queue = DispatchQueue(label: "ru.radiomedved.lansync.udp", qos: .utility)
        self.onPacket = onPacket
        self.multicastAddress = LanUdpSocket.parseIPv4(LanSyncProtocol.multicastHost)
        self.broadcastAddress = LanUdpSocket.parseIPv4(LanSyncProtocol.broadcastHost)

        let socketFD = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard socketFD >= 0 else { return nil }

        var yes: Int32 = 1
        _ = setsockopt(socketFD, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        _ = setsockopt(socketFD, SOL_SOCKET, SO_REUSEPORT, &yes, socklen_t(MemoryLayout<Int32>.size))
        _ = setsockopt(socketFD, SOL_SOCKET, SO_BROADCAST, &yes, socklen_t(MemoryLayout<Int32>.size))

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = LanSyncProtocol.port.bigEndian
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

        var membership = ip_mreq()
        membership.imr_multiaddr = in_addr(s_addr: multicastAddress)
        membership.imr_interface = in_addr(s_addr: 0)
        _ = setsockopt(
            socketFD,
            IPPROTO_IP,
            IP_ADD_MEMBERSHIP,
            &membership,
            socklen_t(MemoryLayout<ip_mreq>.size)
        )
        var ttl: Int32 = 1
        _ = setsockopt(socketFD, IPPROTO_IP, IP_MULTICAST_TTL, &ttl, socklen_t(MemoryLayout<Int32>.size))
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

    private static func parseIPv4(_ text: String) -> UInt32 {
        var address = in_addr()
        let parsed = text.withCString { pointer in
            inet_pton(AF_INET, pointer, &address)
        }
        if parsed == 1 {
            return address.s_addr
        }
        return text == LanSyncProtocol.broadcastHost ? UInt32.max : 0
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
        }
    }

    func sendUnicast(_ data: Data, address: UInt32, port: UInt16 = LanSyncProtocol.port) {
        queue.async { [weak self] in
            guard let self = self, self.fd >= 0 else { return }
            self.sendOnQueue(data, address: address, port: port)
        }
    }

    /// Отправляет bye по всем каналам и закрывает сокет в рамках одной очереди.
    func sendAndClose(data: Data, directAddresses: [UInt32]) {
        queue.async {
            if self.fd >= 0 {
                self.sendOnQueue(data, address: self.multicastAddress, port: LanSyncProtocol.port)
                self.sendOnQueue(data, address: self.broadcastAddress, port: LanSyncProtocol.port)
                for address in directAddresses where address != 0 {
                    self.sendOnQueue(data, address: address, port: LanSyncProtocol.port)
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
        guard fd >= 0, !data.isEmpty, data.count <= LanSyncProtocol.maxPacketBytes else { return }
        var target = sockaddr_in()
        target.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        target.sin_family = sa_family_t(AF_INET)
        target.sin_port = port.bigEndian
        target.sin_addr = in_addr(s_addr: address)
        _ = data.withUnsafeBytes { rawBuffer -> Int in
            withUnsafePointer(to: &target) { pointer -> Int in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                    sendto(
                        fd,
                        rawBuffer.baseAddress,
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
                        recvfrom(
                            fd,
                            rawBuffer.baseAddress,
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
            let address = sender.sin_addr.s_addr
            queue.async { [weak self] in
                self?.onPacket(data, address)
            }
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
    var directAddress: UInt32?

    init(packet: LanStatePacket, lastSeen: Date) {
        self.id = packet.deviceId
        self.name = packet.deviceName
        self.platform = packet.platform
        self.nowPlaying = packet.nowPlaying
        self.lastSeen = lastSeen
        self.directAddress = nil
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
    private let bonjourQueue = DispatchQueue(label: "ru.radiomedved.lansync.bonjour", qos: .utility)
    private var callbacks: LanSyncCallbacks?
    private var arbitrator: LanSyncArbitrator
    private var snapshot: LanSyncSnapshot = .empty
    private var peerRecords: [String: LanPeerRecord] = [:]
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

        let socket = LanUdpSocket { [weak self] data, senderAddress in
            Task { @MainActor [weak self] in
                self?.handleIncoming(data: data, senderAddress: senderAddress)
            }
        }
        udpSocket = socket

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

        let directAddresses = peerRecords.values.compactMap { $0.directAddress }
        if let bye = LanSyncCodec.encodeBye(deviceId: deviceId) {
            for peer in bonjourPeers.values {
                peer.connection.sendAndCancel(bye)
            }
            udpSocket?.sendAndClose(data: bye, directAddresses: directAddresses)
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
                    self?.handleIncoming(data: data, senderAddress: 0)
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

    private func handleIncoming(data: Data, senderAddress: UInt32) {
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
            if senderAddress != 0 {
                record.directAddress = senderAddress
            }
            peerRecords[state.deviceId] = record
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
            nowPlaying: callbacks.readNowPlaying()
        )
        return LanSyncCodec.encodeState(packet)
    }

    private func sendCurrentState() {
        guard started, let data = makeStateData() else { return }
        udpSocket?.sendMulticast(data)
        udpSocket?.sendBroadcast(data)
        for record in peerRecords.values {
            if let address = record.directAddress, address != 0 {
                udpSocket?.sendUnicast(data, address: address, port: LanSyncProtocol.port)
            }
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
