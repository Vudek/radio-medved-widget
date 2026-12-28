import Foundation
import XCTest
@testable import RadioMedved

final class LanSyncHelpersTests: XCTestCase {
    func testIPv4NormalizationFiltersAndCaps() {
        let raw = [
            " 192.168.1.10 ",
            "192.168.1.10",
            "127.0.0.1",
            "0.0.0.0",
            "224.0.0.1",
            "255.255.255.255",
            "not-an-ip",
            "10.0.0.1",
            "172.16.0.1",
            "192.168.2.1",
            "192.168.3.1",
            "192.168.4.1",
            "192.168.5.1",
            "192.168.6.1",
            "192.168.7.1",
        ]
        XCTAssertEqual(LanIPv4Address.normalizeList(raw), [
            "192.168.1.10",
            "10.0.0.1",
            "172.16.0.1",
            "192.168.2.1",
            "192.168.3.1",
            "192.168.4.1",
            "192.168.5.1",
            "192.168.6.1",
        ])
        XCTAssertNil(LanIPv4Address.normalize("224.0.0.1"))
        XCTAssertNil(LanIPv4Address.normalize("255.255.255.255"))
        XCTAssertNil(LanIPv4Address.normalize("127.1.2.3"))
        XCTAssertNil(LanIPv4Address.normalize("01.2.3.4"))
    }

    func testListenPortNormalization() {
        XCTAssertEqual(LanIPv4Address.normalizePort(nil), 47820)
        XCTAssertEqual(LanIPv4Address.normalizePort(0), 47820)
        XCTAssertEqual(LanIPv4Address.normalizePort(65536), 47820)
        XCTAssertEqual(LanIPv4Address.normalizePort(1), 1)
        XCTAssertEqual(LanIPv4Address.normalizePort(65535), 65535)
        XCTAssertEqual(LanIPv4Address.normalizePort(47821), 47821)
    }

    func testDirectedBroadcast() throws {
        let address = try XCTUnwrap(LanIPv4Address.parseHostOrder("192.168.1.10"))
        let mask = try XCTUnwrap(LanIPv4Address.parseHostOrder("255.255.255.0"))
        let broadcast = try XCTUnwrap(LanIPv4Address.directedBroadcast(address: address, netmask: mask))
        XCTAssertEqual(LanIPv4Address.format(broadcast), "192.168.1.255")

        let hostMask = try XCTUnwrap(LanIPv4Address.parseHostOrder("255.255.255.255"))
        XCTAssertNil(LanIPv4Address.directedBroadcast(address: address, netmask: hostMask))
        let zeroMask = try XCTUnwrap(LanIPv4Address.parseHostOrder("0.0.0.0"))
        XCTAssertNil(LanIPv4Address.directedBroadcast(address: address, netmask: zeroMask))
        let invalidMask = try XCTUnwrap(LanIPv4Address.parseHostOrder("255.0.255.0"))
        XCTAssertNil(LanIPv4Address.directedBroadcast(address: address, netmask: invalidMask))
    }

    func testInterfaceNamePolicy() {
        XCTAssertTrue(LanInterfacePolicy.isPhysicalInterfaceName("en0"))
        XCTAssertTrue(LanInterfacePolicy.isPhysicalInterfaceName("en1"))
        for name in [
            "lo0", "utun3", "ppp0", "ipsec0", "tun0", "tap0", "wg0",
            "tailscale0", "zerotier1", "awdl0", "llw0", "bridge0",
            "pdp_ip0", "ap1",
        ] {
            XCTAssertFalse(LanInterfacePolicy.isPhysicalInterfaceName(name), name)
        }
    }

    func testLegacyStatePacketDecodesWithoutTransportFields() throws {
        let json = """
        {"v":2,"type":"state","deviceId":"peer-1","deviceName":"Old","platform":"android","rev":3,"sentAt":1,"activeDeviceId":null,"volume":0.5,"muted":false,"playback":null,"equalizer":{"enabled":false,"gains":[],"preampDb":0,"preset":"Flat"}}
        """
        let decoded = LanSyncCodec.decode(Data(json.utf8))
        guard let decoded = decoded, case .state(let packet) = decoded else {
            return XCTFail("Legacy v2 state did not decode")
        }
        XCTAssertEqual(packet.addresses, [])
        XCTAssertEqual(packet.listenPort, 47820)
        XCTAssertEqual(packet.volume, 0.5)
    }

    func testStatePacketNormalizesAndEncodesTransportFields() throws {
        let equalizer = LanEqualizerPayload(settings: EqualizerSettings())
        let packet = LanStatePacket(
            deviceId: "self-id",
            deviceName: "iPhone",
            rev: 1,
            volume: 1,
            muted: false,
            playback: nil,
            equalizer: equalizer,
            nowPlaying: nil,
            addresses: [" 192.168.1.5 ", "127.0.0.1", "192.168.1.5", "224.0.0.1"],
            listenPort: 70000
        )
        XCTAssertEqual(packet.addresses, ["192.168.1.5"])
        XCTAssertEqual(packet.listenPort, 47820)

        let data = try XCTUnwrap(LanSyncCodec.encodeState(packet))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["addresses"] as? [String], ["192.168.1.5"])
        XCTAssertEqual(object["listenPort"] as? Int, 47820)
        XCTAssertEqual(object["v"] as? Int, 2)

        let other = LanStatePacket(
            deviceId: "self-id",
            deviceName: "iPhone",
            rev: 1,
            volume: 1,
            muted: false,
            playback: nil,
            equalizer: equalizer,
            nowPlaying: nil,
            addresses: ["10.0.0.7"],
            listenPort: 47821
        )
        XCTAssertEqual(LanSyncSnapshot(packet: packet), LanSyncSnapshot(packet: other))
        XCTAssertTrue(
            LanSyncArbitrator.payloadsEqual(
                LanSyncSnapshot(packet: packet),
                LanSyncSnapshot(packet: other)
            )
        )
        XCTAssertFalse(
            LanSyncEchoPolicy.shouldSendOwnState(
                isNewPeer: false,
                acceptedRemote: false,
                remoteSnapshot: LanSyncSnapshot(packet: other),
                localSnapshot: LanSyncSnapshot(packet: packet)
            )
        )
    }

    func testStatePacketRejectsInvalidTransportFieldTypesButKeepsPayload() throws {
        let json = """
        {"v":2,"type":"state","deviceId":"peer-2","deviceName":"BadFields","platform":"ios","rev":1,"sentAt":1,"activeDeviceId":null,"volume":0.8,"muted":true,"playback":null,"equalizer":{"enabled":true,"gains":[],"preampDb":0,"preset":"Flat"},"addresses":"bad","listenPort":"bad"}
        """
        let decoded = LanSyncCodec.decode(Data(json.utf8))
        guard let decoded = decoded, case .state(let packet) = decoded else {
            return XCTFail("State with invalid transport fields did not decode")
        }
        XCTAssertEqual(packet.addresses, [])
        XCTAssertEqual(packet.listenPort, 47820)
        XCTAssertEqual(packet.volume, 0.8, accuracy: 0.001)

        let mixedJSON = """
        {"v":2,"type":"state","deviceId":"peer-3","deviceName":"Mixed","platform":"ios","rev":2,"sentAt":1,"activeDeviceId":null,"volume":1,"muted":false,"playback":null,"equalizer":{"enabled":true,"gains":[],"preampDb":0,"preset":"Flat"},"addresses":[" 192.168.1.5 ",42,"10.0.0.7","127.0.0.1",null],"listenPort":47821}
        """
        let mixed = LanSyncCodec.decode(Data(mixedJSON.utf8))
        guard let mixed = mixed, case .state(let mixedPacket) = mixed else {
            return XCTFail("State with mixed address entries did not decode")
        }
        XCTAssertEqual(mixedPacket.addresses, ["192.168.1.5", "10.0.0.7"])
        XCTAssertEqual(mixedPacket.listenPort, 47821)
    }

    func testKnownPeerStoreIsBoundedAndPrunes() {
        let suiteName = "ru.radiomedved.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var peers: [LanKnownPeer] = []
        for index in 0..<20 {
            peers = LanKnownPeerStore.upsert(
                peers,
                id: "peer-\(index)",
                endpoints: [LanPeerEndpoint(address: "192.168.1.\(index + 1)", port: 47820)],
                now: now.addingTimeInterval(TimeInterval(index))
            )
        }
        XCTAssertEqual(peers.count, 16)
        XCTAssertTrue(peers.contains { $0.id == "peer-19" })
        XCTAssertFalse(peers.contains { $0.id == "peer-0" })

        let removed = LanKnownPeerStore.remove(peers, id: "peer-19")
        XCTAssertFalse(removed.contains { $0.id == "peer-19" })
        LanKnownPeerStore.save(removed, defaults: defaults, now: now.addingTimeInterval(100))
        let loaded = LanKnownPeerStore.load(defaults: defaults, now: now.addingTimeInterval(100))
        XCTAssertEqual(loaded, removed)

        let expired = LanKnownPeerStore.prune(
            removed,
            now: now.addingTimeInterval(LanKnownPeerStore.maxAge + 1000)
        )
        XCTAssertTrue(expired.isEmpty)
    }
}
