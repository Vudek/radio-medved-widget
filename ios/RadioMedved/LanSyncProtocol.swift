import Foundation
import Combine
import Network
import UIKit
import Darwin

// MARK: - Protocol constants and pure helpers

enum LanSyncProtocol {
    static let version = 2
    static let port: UInt16 = 47820
    static let defaultListenPort = 47820
    static let maxAdvertisedAddresses = 8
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

/// Транспортные метаданные LAN Sync (`addresses`/`listenPort` в state-пакете).
/// Чистые helper'ы для нормализации IPv4, directed broadcast и выбора
/// физических интерфейсов — не зависят от сокетов и пригодны для unit-тестов.
enum LanIPv4Address {
    /// Строгий разбор IPv4 (ровно 4 десятичных октета без ведущих нулей);
    /// результат в host byte order. Проверка не зависит от поведения `inet_pton`
    /// в разных версиях libc (на Apple он принимает `01.2.3.4`).
    static func parseHostOrder(_ raw: String) -> UInt32? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var octets: [UInt32] = []
        octets.reserveCapacity(4)
        for part in parts {
            let bytes = Array(part.utf8)
            guard !bytes.isEmpty, bytes.count <= 3,
                  bytes.allSatisfy({ $0 >= 48 && $0 <= 57 }),
                  !(bytes.count > 1 && bytes[0] == 48) else {
                return nil
            }
            var value: UInt32 = 0
            for byte in bytes {
                value = value * 10 + UInt32(byte - 48)
            }
            guard value <= 255 else { return nil }
            octets.append(value)
        }
        return (octets[0] << 24) | (octets[1] << 16) | (octets[2] << 8) | octets[3]
    }

    static func format(_ hostOrder: UInt32) -> String {
        let first = (hostOrder >> 24) & 0xFF
        let second = (hostOrder >> 16) & 0xFF
        let third = (hostOrder >> 8) & 0xFF
        let fourth = hostOrder & 0xFF
        return "\(first).\(second).\(third).\(fourth)"
    }

    /// Допустимый unicast IPv4 для транспортных метаданных: отбрасывает
    /// loopback (127/8), unspecified (0/8), multicast (224/4) и broadcast.
    static func isTransportAddress(_ hostOrder: UInt32) -> Bool {
        let first = hostOrder >> 24
        if first == 0 || first == 127 { return false }
        if first >= 224 && first <= 239 { return false }
        if hostOrder == UInt32.max { return false }
        return true
    }

    static func normalize(_ raw: String?) -> String? {
        guard let raw = raw else { return nil }
        guard let value = parseHostOrder(raw), isTransportAddress(value) else { return nil }
        return format(value)
    }

    /// Trim/validate IPv4, фильтр loopback/unspecified/multicast/broadcast,
    /// дедупликация с сохранением порядка и ограничение 8 адресами.
    static func normalizeList(
        _ raw: [String],
        limit: Int = LanSyncProtocol.maxAdvertisedAddresses
    ) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        for item in raw {
            guard let normalized = normalize(item) else { continue }
            guard seen.insert(normalized).inserted else { continue }
            result.append(normalized)
            if result.count >= Swift.max(0, limit) { break }
        }
        return result
    }

    /// listenPort 1…65535; отсутствующее/невалидное значение → 47820.
    static func normalizePort(_ raw: Int?) -> Int {
        guard let raw = raw, (1...65535).contains(raw) else {
            return LanSyncProtocol.defaultListenPort
        }
        return raw
    }

    /// Directed broadcast подсети по адресу и непрерывной маске.
    static func directedBroadcast(address: UInt32, netmask: UInt32) -> UInt32? {
        guard isTransportAddress(address) else { return nil }
        let hostBits = ~netmask
        guard netmask != 0, hostBits != 0 else { return nil }
        // Маска должна быть непрерывной слева (например, /24 = 255.255.255.0).
        guard (hostBits & (hostBits &+ 1)) == 0 else { return nil }
        let broadcast = (address & netmask) | hostBits
        guard broadcast != address, broadcast != UInt32.max else { return nil }
        guard isTransportAddress(broadcast) else { return nil }
        return broadcast
    }
}

struct LanPhysicalInterface: Equatable {
    let name: String
    let index: UInt32
    let address: UInt32
    let netmask: UInt32
    let broadcast: UInt32?
}

enum LanInterfacePolicy {
    /// Игнорирует loopback и VPN/виртуальные туннели; en* считается физическим.
    static func isPhysicalInterfaceName(_ name: String) -> Bool {
        let lower = name.lowercased()
        if lower.hasPrefix("en") { return true }
        if lower.hasPrefix("lo") { return false }
        let ignoredPrefixes = [
            "utun", "ppp", "ipsec", "tun", "tap", "wg", "tailscale", "zerotier",
            "bridge", "awdl", "llw", "anpi", "ap", "gif", "stf", "pktap", "feth",
            "vmnet", "vboxnet", "veth", "docker", "zt", "ts", "pdp_ip",
        ]
        return !ignoredPrefixes.contains { lower.hasPrefix($0) }
    }

    /// en* идут первыми, затем по имени и адресу.
    static func sort(_ interfaces: [LanPhysicalInterface]) -> [LanPhysicalInterface] {
        interfaces.sorted { lhs, rhs in
            let lhsPreferred = lhs.name.lowercased().hasPrefix("en")
            let rhsPreferred = rhs.name.lowercased().hasPrefix("en")
            if lhsPreferred != rhsPreferred { return lhsPreferred }
            if lhs.name != rhs.name { return lhs.name < rhs.name }
            return lhs.address < rhs.address
        }
    }
}

enum LanNetworkInterfaces {
    /// Физические IPv4-интерфейсы через getifaddrs с directed broadcast.
    static func discover() -> [LanPhysicalInterface] {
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
                  let namePointer = pointer.pointee.ifa_name,
                  let addressPointer = pointer.pointee.ifa_addr,
                  addressPointer.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: namePointer)
            guard LanInterfacePolicy.isPhysicalInterfaceName(name) else { continue }

            let sockaddr = UnsafeRawPointer(addressPointer)
                .assumingMemoryBound(to: sockaddr_in.self)
                .pointee
            let address = UInt32(bigEndian: sockaddr.sin_addr.s_addr)
            guard LanIPv4Address.isTransportAddress(address) else { continue }

            var netmask: UInt32 = 0
            if let netmaskPointer = pointer.pointee.ifa_netmask,
               netmaskPointer.pointee.sa_family == UInt8(AF_INET) {
                let maskSockaddr = UnsafeRawPointer(netmaskPointer)
                    .assumingMemoryBound(to: sockaddr_in.self)
                    .pointee
                netmask = UInt32(bigEndian: maskSockaddr.sin_addr.s_addr)
            }
            let broadcast: UInt32?
            if (flags & IFF_BROADCAST) != 0 {
                broadcast = LanIPv4Address.directedBroadcast(address: address, netmask: netmask)
            } else {
                broadcast = nil
            }
            let index = name.withCString { if_nametoindex($0) }
            result.append(LanPhysicalInterface(
                name: name,
                index: index,
                address: address,
                netmask: netmask,
                broadcast: broadcast
            ))
        }
        return LanInterfacePolicy.sort(result)
    }

    static func localAddresses() -> [String] {
        LanIPv4Address.normalizeList(discover().map { LanIPv4Address.format($0.address) })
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

private struct LanLossyString: Decodable {
    let value: String?

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.value = try? container.decode(String.self)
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
    /// Транспортные метаданные: IPv4-адреса LAN и порт прослушивания.
    /// Не входят в `LanSyncSnapshot` и сравнение payload/эхо.
    let addresses: [String]
    let listenPort: Int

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
        nowPlaying: LanNowPlayingPayload?,
        addresses: [String] = [],
        listenPort: Int = LanSyncProtocol.defaultListenPort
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
        self.addresses = LanIPv4Address.normalizeList(addresses)
        self.listenPort = LanIPv4Address.normalizePort(listenPort)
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
        // Старые v2-пакеты без новых полей должны декодироваться; невалидные
        // типы полей не должны ломать весь state-пакет.
        var decodedAddresses: [String] = []
        do {
            let rawAddresses = try container.decodeIfPresent([LanLossyString].self, forKey: .addresses) ?? []
            decodedAddresses = rawAddresses.compactMap { $0.value }
        } catch {
            decodedAddresses = []
        }
        var decodedListenPort: Int? = nil
        do {
            decodedListenPort = try container.decodeIfPresent(Int.self, forKey: .listenPort)
        } catch {
            decodedListenPort = nil
        }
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
        self.addresses = LanIPv4Address.normalizeList(decodedAddresses)
        self.listenPort = LanIPv4Address.normalizePort(decodedListenPort)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(v, forKey: .v)
        try container.encode(type, forKey: .type)
        try container.encode(deviceId, forKey: .deviceId)
        try container.encode(deviceName, forKey: .deviceName)
        try container.encode(platform, forKey: .platform)
        try container.encode(addresses, forKey: .addresses)
        try container.encode(listenPort, forKey: .listenPort)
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
        case addresses
        case listenPort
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
    /// Транспортные метаданные (`addresses`, `listenPort`) в snapshot не входят,
    /// поэтому их смена не делает состояние «грязным» и не вызывает эхо.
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

// MARK: - Known peer endpoints persistence (UserDefaults, bounded)

struct LanPeerEndpoint: Codable, Equatable, Hashable {
    let address: String
    let port: Int
}

struct LanKnownPeer: Codable, Equatable {
    let id: String
    let endpoints: [LanPeerEndpoint]
    let lastSeen: TimeInterval
}

enum LanKnownPeerStore {
    static let defaultsKey = "rm_lan_known_peers"
    static let maxPeers = 16
    static let maxEndpointsPerPeer = 16
    static let maxAge: TimeInterval = 7 * 24 * 60 * 60

    static func normalizeEndpoint(address: String, port: Int) -> LanPeerEndpoint? {
        guard let cleanAddress = LanIPv4Address.normalize(address) else { return nil }
        return LanPeerEndpoint(
            address: cleanAddress,
            port: LanIPv4Address.normalizePort(port)
        )
    }

    static func normalizedEndpoints(_ raw: [LanPeerEndpoint]) -> [LanPeerEndpoint] {
        var result: [LanPeerEndpoint] = []
        var seen = Set<LanPeerEndpoint>()
        for endpoint in raw {
            guard let clean = normalizeEndpoint(address: endpoint.address, port: endpoint.port),
                  seen.insert(clean).inserted else { continue }
            result.append(clean)
            if result.count >= maxEndpointsPerPeer { break }
        }
        return result
    }

    static func load(defaults: UserDefaults = .standard, now: Date = Date()) -> [LanKnownPeer] {
        guard let data = defaults.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode([LanKnownPeer].self, from: data) else {
            return []
        }
        return prune(decoded, now: now)
    }

    static func save(
        _ peers: [LanKnownPeer],
        defaults: UserDefaults = .standard,
        now: Date = Date()
    ) {
        let bounded = prune(peers, now: now)
        guard let data = try? JSONEncoder().encode(bounded) else { return }
        defaults.set(data, forKey: defaultsKey)
    }

    static func upsert(
        _ peers: [LanKnownPeer],
        id: String,
        endpoints: [LanPeerEndpoint],
        now: Date
    ) -> [LanKnownPeer] {
        guard let cleanId = LanActiveDeviceId.normalize(id) else { return peers }
        let cleanEndpoints = normalizedEndpoints(endpoints)
        let existing = peers.first(where: { $0.id == cleanId })
        let finalEndpoints = cleanEndpoints.isEmpty ? (existing?.endpoints ?? []) : cleanEndpoints
        var updated = peers.filter { $0.id != cleanId }
        if !finalEndpoints.isEmpty {
            updated.append(LanKnownPeer(
                id: cleanId,
                endpoints: finalEndpoints,
                lastSeen: now.timeIntervalSince1970
            ))
        }
        return prune(updated, now: now)
    }

    static func remove(_ peers: [LanKnownPeer], id: String) -> [LanKnownPeer] {
        guard let cleanId = LanActiveDeviceId.normalize(id) else { return peers }
        return peers.filter { $0.id != cleanId }
    }

    static func prune(_ peers: [LanKnownPeer], now: Date) -> [LanKnownPeer] {
        let cutoff = now.timeIntervalSince1970 - maxAge
        var result: [LanKnownPeer] = []
        var seenIds = Set<String>()
        let ordered = peers.sorted { $0.lastSeen > $1.lastSeen }
        for peer in ordered {
            guard peer.lastSeen >= cutoff,
                  let cleanId = LanActiveDeviceId.normalize(peer.id),
                  seenIds.insert(cleanId).inserted else { continue }
            let endpoints = normalizedEndpoints(peer.endpoints)
            guard !endpoints.isEmpty else { continue }
            result.append(LanKnownPeer(
                id: cleanId,
                endpoints: endpoints,
                lastSeen: peer.lastSeen
            ))
            if result.count >= maxPeers { break }
        }
        return result
    }
}
