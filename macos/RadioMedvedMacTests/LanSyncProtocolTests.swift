import XCTest

/// Юнит-тесты чистого протокола LAN Sync v2 (без сети и UI).
/// Цель RadioMedvedMacTests компилирует LanSyncProtocol.swift напрямую,
/// поэтому тесты не запускают hosted-приложение и не требуют окна/сети.
final class LanSyncProtocolTests: XCTestCase {
    private let selfId = "11111111-1111-4111-8111-111111111111"
    private let remoteId = "22222222-2222-4222-8222-222222222222"
    private let activeId = "8a7e6c1b-2d3f-4a5b-9c0d-1e2f3a4b5c6d"

    private func makeState(
        rev: Int = 0,
        deviceId: String? = nil,
        activeDeviceId: String? = "8a7e6c1b-2d3f-4a5b-9c0d-1e2f3a4b5c6d",
        volume: Float = 0.8,
        muted: Bool = false,
        playback: LanSyncPlayback? = LanSyncPlayback(station: "medved", quality: "320", playing: true),
        equalizer: LanSyncEqualizer = LanSyncEqualizer(
            enabled: true,
            gains: [7, 6, 4.5, 2, 0, 0, 0, 0, 0, 0],
            preampDb: -2,
            preset: "Bass Boost"
        ),
        addresses: [String] = [],
        listenPort: Int = 47820
    ) -> LanSyncState {
        LanSyncState(
            deviceId: deviceId ?? selfId,
            deviceName: "macOS · Test Mac",
            platform: "macos",
            rev: rev,
            sentAt: 1_730_000_000_000,
            activeDeviceId: activeDeviceId,
            volume: volume,
            muted: muted,
            playback: playback,
            equalizer: equalizer,
            nowPlaying: LanSyncNowPlaying(title: "Love Out Loud", artist: "DASH BERLIN"),
            addresses: addresses,
            listenPort: listenPort
        )
    }

    // MARK: 1. Codec / normalization

    func testStateRoundTrip() throws {
        let state = makeState(rev: 12, activeDeviceId: "Active-Device")
        let data = try XCTUnwrap(LanSyncCodec.encode(.state(state)))
        let text = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertFalse(text.contains("\n"))
        XCTAssertLessThanOrEqual(data.count, 1200)

        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual((object["v"] as? NSNumber)?.intValue, 2)
        XCTAssertEqual(object["activeDeviceId"] as? String, "Active-Device")

        let decoded = try XCTUnwrap(LanSyncCodec.decode(data))
        guard case .state(let parsed) = decoded else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertEqual(parsed, state)
    }

    func testStateWithPodcastSendsPlaybackNull() throws {
        let state = makeState(rev: 3, activeDeviceId: remoteId, playback: nil)
        let data = try XCTUnwrap(LanSyncCodec.encode(.state(state)))
        let text = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertTrue(text.contains("\"playback\":null"))

        let decoded = try XCTUnwrap(LanSyncCodec.decode(data))
        guard case .state(let parsed) = decoded else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertNil(parsed.playback)
        XCTAssertEqual(parsed.activeDeviceId, remoteId)
        XCTAssertEqual(parsed.volume, state.volume)
        XCTAssertEqual(parsed.equalizer, state.equalizer)
    }

    func testActiveDeviceIdRoundTripStringAndNull() throws {
        // Строковый activeDeviceId кодируется явной строкой и сохраняется.
        let stringState = makeState(rev: 4, activeDeviceId: "Active-Device")
        let stringData = try XCTUnwrap(LanSyncCodec.encode(.state(stringState)))
        let stringObject = try XCTUnwrap(JSONSerialization.jsonObject(with: stringData) as? [String: Any])
        XCTAssertEqual(stringObject["activeDeviceId"] as? String, "Active-Device")
        guard case .state(let parsedString)? = LanSyncCodec.decode(stringData) else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertEqual(parsedString.activeDeviceId, "Active-Device")

        // nil кодируется явным JSON null (ключ не исчезает).
        let nullState = makeState(rev: 4, activeDeviceId: nil)
        let nullData = try XCTUnwrap(LanSyncCodec.encode(.state(nullState)))
        let nullText = try XCTUnwrap(String(data: nullData, encoding: .utf8))
        XCTAssertTrue(nullText.contains("\"activeDeviceId\":null"))
        let nullObject = try XCTUnwrap(JSONSerialization.jsonObject(with: nullData) as? [String: Any])
        XCTAssertTrue(nullObject.keys.contains("activeDeviceId"))
        XCTAssertTrue(nullObject["activeDeviceId"] is NSNull)
        guard case .state(let parsedNull)? = LanSyncCodec.decode(nullData) else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertNil(parsedNull.activeDeviceId)
        XCTAssertEqual(parsedNull, nullState)
    }

    func testActiveDeviceIdMissingAndNormalization() throws {
        // Отсутствующее поле и явный null нормализуются к nil.
        let missing = #"{"v":2,"type":"state","deviceId":"remote","rev":1,"volume":0.5,"playback":null}"#
        guard case .state(let missingState)? = LanSyncCodec.decode(Data(missing.utf8)) else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertNil(missingState.activeDeviceId)

        let explicitNull = #"{"v":2,"type":"state","deviceId":"remote","rev":1,"activeDeviceId":null}"#
        guard case .state(let explicitNullState)? = LanSyncCodec.decode(Data(explicitNull.utf8)) else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertNil(explicitNullState.activeDeviceId)

        // Пробелы обрезаются, регистр сохраняется, собственный id разрешён.
        let normalized = #"{"v":2,"type":"state","deviceId":"remote","rev":1,"activeDeviceId":"  Peer-ABC  "}"#
        guard case .state(let normalizedState)? = LanSyncCodec.decode(Data(normalized.utf8)) else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertEqual(normalizedState.activeDeviceId, "Peer-ABC")

        let ownJSON = "{\"v\":2,\"type\":\"state\",\"deviceId\":\"\(selfId)\",\"rev\":1,\"activeDeviceId\":\"\(selfId)\"}"
        guard case .state(let ownState)? = LanSyncCodec.decode(Data(ownJSON.utf8)) else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertEqual(ownState.activeDeviceId, selfId)

        // Пустая строка, >128 символов и управляющие символы → nil.
        let empty = #"{"v":2,"type":"state","deviceId":"remote","rev":1,"activeDeviceId":"   "}"#
        guard case .state(let emptyState)? = LanSyncCodec.decode(Data(empty.utf8)) else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertNil(emptyState.activeDeviceId)

        let maxValue = String(repeating: "A", count: 128)
        let maxJSON = "{\"v\":2,\"type\":\"state\",\"deviceId\":\"remote\",\"rev\":1,\"activeDeviceId\":\"\(maxValue)\"}"
        guard case .state(let maxState)? = LanSyncCodec.decode(Data(maxJSON.utf8)) else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertEqual(maxState.activeDeviceId, maxValue)

        let tooLong = String(repeating: "A", count: 129)
        let longJSON = "{\"v\":2,\"type\":\"state\",\"deviceId\":\"remote\",\"rev\":1,\"activeDeviceId\":\"\(tooLong)\"}"
        guard case .state(let longState)? = LanSyncCodec.decode(Data(longJSON.utf8)) else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertNil(longState.activeDeviceId)

        let control = #"{"v":2,"type":"state","deviceId":"remote","rev":1,"activeDeviceId":"peer\u0001id"}"#
        guard case .state(let controlState)? = LanSyncCodec.decode(Data(control.utf8)) else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertNil(controlState.activeDeviceId)

        let nonString = #"{"v":2,"type":"state","deviceId":"remote","rev":1,"activeDeviceId":123}"#
        guard case .state(let nonStringState)? = LanSyncCodec.decode(Data(nonString.utf8)) else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertNil(nonStringState.activeDeviceId)

        XCTAssertEqual(LanSyncNormalize.activeDeviceId("  ABC-DEF \n"), "ABC-DEF")
        XCTAssertNil(LanSyncNormalize.activeDeviceId(""))
        XCTAssertNil(LanSyncNormalize.activeDeviceId("   "))
        XCTAssertNil(LanSyncNormalize.activeDeviceId(nil))
        XCTAssertNil(LanSyncNormalize.activeDeviceId(tooLong))
        XCTAssertNil(LanSyncNormalize.activeDeviceId("peer\u{0001}id"))
        XCTAssertEqual(LanSyncNormalize.activeDeviceId("Peer-ABC"), "Peer-ABC")
    }

    func testPayloadEqualityIncludesActiveDeviceId() {
        let base = LanSyncPayload(
            activeDeviceId: selfId,
            volume: 0.5,
            muted: false,
            playback: LanSyncPlayback(station: "medved", quality: "320", playing: true),
            equalizer: LanSyncEqualizer()
        )
        let otherActive = LanSyncPayload(
            activeDeviceId: remoteId,
            volume: 0.5,
            muted: false,
            playback: LanSyncPlayback(station: "medved", quality: "320", playing: true),
            equalizer: LanSyncEqualizer()
        )
        let same = LanSyncPayload(
            activeDeviceId: selfId,
            volume: 0.5,
            muted: false,
            playback: LanSyncPlayback(station: "medved", quality: "320", playing: true),
            equalizer: LanSyncEqualizer()
        )
        XCTAssertNotEqual(base, otherActive)
        XCTAssertEqual(base, same)
        XCTAssertEqual(makeState(activeDeviceId: remoteId).payload.activeDeviceId, remoteId)
        XCTAssertNil(makeState(activeDeviceId: nil).payload.activeDeviceId)
    }

    func testVersion1PacketsAreRejected() {
        let v1State = #"{"v":1,"type":"state","deviceId":"remote","rev":5,"volume":0.5,"playback":null}"#
        XCTAssertNil(LanSyncCodec.decode(Data(v1State.utf8)))
        let v1Bye = #"{"v":1,"type":"bye","deviceId":"remote"}"#
        XCTAssertNil(LanSyncCodec.decode(Data(v1Bye.utf8)))
        let v2Bye = #"{"v":2,"type":"bye","deviceId":"remote"}"#
        XCTAssertEqual(LanSyncCodec.decode(Data(v2Bye.utf8)), LanSyncPacket.bye(LanSyncBye(deviceId: "remote")))
    }

    func testStoppedPlaybackRoundTrip() throws {
        let stopped = LanSyncPlayback(station: nil, quality: "320", playing: false)
        let state = makeState(rev: 1, activeDeviceId: nil, playback: stopped)
        let data = try XCTUnwrap(LanSyncCodec.encode(.state(state)))
        let decoded = try XCTUnwrap(LanSyncCodec.decode(data))
        guard case .state(let parsed) = decoded else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertEqual(parsed.playback, stopped)
        XCTAssertNil(parsed.activeDeviceId)
    }

    func testByeRoundTrip() throws {
        let bye = LanSyncBye(deviceId: "abcdef01-2345-4678-9abc-def012345678")
        let data = try XCTUnwrap(LanSyncCodec.encode(.bye(bye)))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual((object["v"] as? NSNumber)?.intValue, 2)
        let decoded = try XCTUnwrap(LanSyncCodec.decode(data))
        XCTAssertEqual(decoded, .bye(bye))
    }

    func testNormalizationClampsAndSanitizes() throws {
        let json = #"""
        {"v":2,"type":"state","deviceId":" AABBCCDD-0000-4000-8000-000000000000 ","deviceName":"  Mac\u0007Book\nPro  ","platform":"MACOS","rev":3,"sentAt":1730000000000,"activeDeviceId":"  Active-Device  ","volume":4.2,"muted":1,"playback":{"station":"zoomer","quality":"128","playing":true},"equalizer":{"enabled":true,"gains":[20,-20,3.333,0,0,0,0,0,0,0,99],"preampDb":99,"preset":"BASS BOOST"},"unknownField":"ignored"}
        """#
        let packet = try XCTUnwrap(LanSyncCodec.decode(Data(json.utf8)))
        guard case .state(let state) = packet else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertEqual(state.deviceId, "AABBCCDD-0000-4000-8000-000000000000")
        XCTAssertEqual(state.activeDeviceId, "Active-Device")
        XCTAssertEqual(state.deviceName, "Mac Book Pro")
        XCTAssertEqual(state.platform, "macos")
        XCTAssertEqual(state.rev, 3)
        XCTAssertEqual(state.volume, 1.0)
        XCTAssertEqual(state.muted, true)
        XCTAssertEqual(state.playback, LanSyncPlayback(station: "zoomer", quality: "320", playing: true))
        XCTAssertEqual(state.equalizer.gains.count, 10)
        XCTAssertEqual(state.equalizer.gains[0], 12.0)
        XCTAssertEqual(state.equalizer.gains[1], -12.0)
        XCTAssertEqual(Double(state.equalizer.gains[2]), 3.333, accuracy: 0.0001)
        XCTAssertEqual(state.equalizer.gains[3], 0.0)
        XCTAssertEqual(state.equalizer.preampDb, 6.0)
        XCTAssertEqual(state.equalizer.preset, "Bass Boost")
    }

    func testUnknownValuesNormalizeToDefaults() throws {
        let json = #"""
        {"v":2,"type":"state","deviceId":"remote-1","rev":0,"volume":-1,"playback":{"station":"unknown","quality":"256","playing":true},"equalizer":{"enabled":false,"gains":[1,2],"preampDb":-100,"preset":"Disco"}}
        """#
        let packet = try XCTUnwrap(LanSyncCodec.decode(Data(json.utf8)))
        guard case .state(let state) = packet else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertNil(state.activeDeviceId)
        XCTAssertEqual(state.volume, 0.0)
        XCTAssertEqual(state.playback, LanSyncPlayback(station: nil, quality: "320", playing: false))
        XCTAssertEqual(state.equalizer.gains, [1, 2, 0, 0, 0, 0, 0, 0, 0, 0])
        XCTAssertEqual(state.equalizer.preampDb, -12.0)
        XCTAssertEqual(state.equalizer.preset, "Custom")
        XCTAssertEqual(state.deviceName, "Устройство")
        XCTAssertNil(state.nowPlaying)
    }

    func testPausedLiveKeepsStationAndQuality() throws {
        let json = #"""
        {"v":2,"type":"state","deviceId":"remote-1","rev":2,"activeDeviceId":"remote-1","volume":0.5,"playback":{"station":"medved","quality":"128","playing":false}}
        """#
        let packet = try XCTUnwrap(LanSyncCodec.decode(Data(json.utf8)))
        guard case .state(let state) = packet else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertEqual(state.playback, LanSyncPlayback(station: "medved", quality: "128", playing: false))
        XCTAssertEqual(state.activeDeviceId, "remote-1")
    }

    func testMalformedAndUnsupportedPacketsAreIgnored() {
        let cases: [String] = [
            "",
            "not-json",
            #"{"v":1,"type":"state","deviceId":"a","rev":1}"#,
            #"{"v":1,"type":"bye","deviceId":"a"}"#,
            #"{"v":1,"type":"other","deviceId":"a"}"#,
            #"{"v":2,"type":"other","deviceId":"a"}"#,
            #"{"v":2,"type":"state","deviceId":"","rev":1}"#,
            #"{"v":2,"type":"state","deviceId":"a","rev":-1}"#,
            #"{"v":2,"type":"state","deviceId":"a"}"#,
            #"{"v":2,"type":"state","rev":1}"#,
            #"{"type":"state","deviceId":"a","rev":1}"#,
            #"{"v":true,"type":"state","deviceId":"a","rev":1}"#,
            #"{"v":3,"type":"state","deviceId":"a","rev":1}"#,
            #"{"v":2,"type":"bye"}"#,
            #"[]"#,
        ]
        for text in cases {
            XCTAssertNil(LanSyncCodec.decode(Data(text.utf8)), "Должен игнорироваться пакет: \(text)")
        }
    }

    // MARK: 1c. Transport metadata: addresses/listenPort (v2, backward compatible)

    func testTransportMetadataRoundTrip() throws {
        let state = makeState(
            rev: 9,
            activeDeviceId: "Active-Device",
            addresses: ["192.168.1.25", "10.0.0.7"],
            listenPort: 50000
        )
        let data = try XCTUnwrap(LanSyncCodec.encode(.state(state)))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual((object["v"] as? NSNumber)?.intValue, 2)
        XCTAssertEqual(object["addresses"] as? [String], ["192.168.1.25", "10.0.0.7"])
        XCTAssertEqual((object["listenPort"] as? NSNumber)?.intValue, 50000)

        guard case .state(let parsed)? = LanSyncCodec.decode(data) else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertEqual(parsed.addresses, ["192.168.1.25", "10.0.0.7"])
        XCTAssertEqual(parsed.listenPort, 50000)
        XCTAssertEqual(parsed, state)
    }

    func testTransportMetadataDoesNotAffectPayloadEquality() {
        let first = makeState(rev: 5, addresses: ["192.168.1.10"], listenPort: 50000)
        let second = makeState(rev: 5, addresses: ["10.0.0.20"], listenPort: 47821)
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(first.payload, second.payload)
        // Метаданные/sentAt/rev/nowPlaying не входят в сравниваемый payload.
        XCTAssertEqual(first.payload, makeState(rev: 999, addresses: [], listenPort: 1234).payload)
    }

    func testAddressesNormalizationFiltersDeduplicatesAndCaps() throws {
        let raw: [String] = [
            " 192.168.1.20 ",
            "192.168.1.20",
            "127.0.0.1",
            "127.10.0.1",
            "0.0.0.0",
            "224.0.0.1",
            "239.255.77.77",
            "255.255.255.255",
            "192.168.1.256",
            "192.168.1",
            "192.168.1.1.1",
            "01.2.3.4",
            "not-an-ip",
            "   ",
            "10.0.0.5",
        ]
        XCTAssertEqual(LanSyncNormalize.addresses(raw), ["192.168.1.20", "10.0.0.5"])

        let many = (1...12).map { "10.0.0.\($0)" }
        let capped = LanSyncNormalize.addresses(many)
        XCTAssertEqual(capped, [
            "10.0.0.1", "10.0.0.2", "10.0.0.3", "10.0.0.4",
            "10.0.0.5", "10.0.0.6", "10.0.0.7", "10.0.0.8",
        ])
        XCTAssertEqual(LanSyncNormalize.ipv4Address("  192.168.0.10\n"), "192.168.0.10")
        XCTAssertNil(LanSyncNormalize.ipv4Address("127.0.0.1"))
        XCTAssertNil(LanSyncNormalize.ipv4Address("224.0.0.1"))
        XCTAssertNil(LanSyncNormalize.ipv4Address("255.255.255.255"))

        // Кодек нормализует addresses при encode и decode.
        let state = makeState(
            rev: 1,
            addresses: [" 192.168.1.5 ", "192.168.1.5", "127.0.0.1", "224.0.0.1"]
        )
        let data = try XCTUnwrap(LanSyncCodec.encode(.state(state)))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["addresses"] as? [String], ["192.168.1.5"])
        guard case .state(let decoded)? = LanSyncCodec.decode(data) else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertEqual(decoded.addresses, ["192.168.1.5"])

        let json = #"{"v":2,"type":"state","deviceId":"remote","rev":1,"addresses":[" 192.168.1.9 ","127.0.0.1",42,"10.0.0.3"]}"#
        guard case .state(let jsonDecoded)? = LanSyncCodec.decode(Data(json.utf8)) else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertEqual(jsonDecoded.addresses, ["192.168.1.9", "10.0.0.3"])
    }

    func testListenPortValidationAndDefaults() throws {
        XCTAssertEqual(LanSyncNormalize.listenPort(nil), 47820)
        XCTAssertEqual(LanSyncNormalize.listenPort(0), 47820)
        XCTAssertEqual(LanSyncNormalize.listenPort(-5), 47820)
        XCTAssertEqual(LanSyncNormalize.listenPort(65536), 47820)
        XCTAssertEqual(LanSyncNormalize.listenPort(1), 1)
        XCTAssertEqual(LanSyncNormalize.listenPort(65535), 65535)

        // Невалидный listenPort в state при encode превращается в 47820.
        let invalidState = makeState(rev: 2, listenPort: 70000)
        let data = try XCTUnwrap(LanSyncCodec.encode(.state(invalidState)))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual((object["listenPort"] as? NSNumber)?.intValue, 47820)
        guard case .state(let encodedDecoded)? = LanSyncCodec.decode(data) else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertEqual(encodedDecoded.listenPort, 47820)
        XCTAssertEqual(encodedDecoded.payload, invalidState.payload)

        // Ноль/строка/отсутствие/неверный тип → 47820.
        let invalidJSON = #"{"v":2,"type":"state","deviceId":"remote","rev":1,"listenPort":0,"addresses":"192.168.1.1"}"#
        guard case .state(let invalidDecoded)? = LanSyncCodec.decode(Data(invalidJSON.utf8)) else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertEqual(invalidDecoded.listenPort, 47820)
        XCTAssertEqual(invalidDecoded.addresses, [])

        let boolPortJSON = #"{"v":2,"type":"state","deviceId":"remote","rev":1,"listenPort":true}"#
        guard case .state(let boolDecoded)? = LanSyncCodec.decode(Data(boolPortJSON.utf8)) else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertEqual(boolDecoded.listenPort, 47820)

        let fractionalPortJSON = #"{"v":2,"type":"state","deviceId":"remote","rev":1,"listenPort":123.5}"#
        guard case .state(let fractionalDecoded)? = LanSyncCodec.decode(Data(fractionalPortJSON.utf8)) else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertEqual(fractionalDecoded.listenPort, 47820)

        let stringPortJSON = #"{"v":2,"type":"state","deviceId":"remote","rev":1,"listenPort":"12345"}"#
        guard case .state(let stringDecoded)? = LanSyncCodec.decode(Data(stringPortJSON.utf8)) else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertEqual(stringDecoded.listenPort, 47820)

        let validJSON = #"{"v":2,"type":"state","deviceId":"remote","rev":1,"listenPort":65535,"addresses":["192.168.1.30"]}"#
        guard case .state(let validDecoded)? = LanSyncCodec.decode(Data(validJSON.utf8)) else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertEqual(validDecoded.listenPort, 65535)
        XCTAssertEqual(validDecoded.addresses, ["192.168.1.30"])
    }

    func testOldV2PacketWithoutTransportFieldsStillDecodes() throws {
        let oldJSON = #"""
        {"v":2,"type":"state","deviceId":"remote","deviceName":"Old Peer","platform":"android","rev":4,"sentAt":1730000000000,"activeDeviceId":null,"volume":0.5,"muted":false,"playback":{"station":"medved","quality":"320","playing":true},"equalizer":{"enabled":false,"gains":[0,0,0,0,0,0,0,0,0,0],"preampDb":0,"preset":"Flat"}}
        """#
        guard case .state(let state)? = LanSyncCodec.decode(Data(oldJSON.utf8)) else {
            XCTFail("Старый v2-пакет без addresses/listenPort должен декодироваться")
            return
        }
        XCTAssertEqual(state.addresses, [])
        XCTAssertEqual(state.listenPort, 47820)
        XCTAssertEqual(state.deviceId, "remote")
        XCTAssertEqual(state.volume, 0.5)
        XCTAssertEqual(state.playback, LanSyncPlayback(station: "medved", quality: "320", playing: true))
        XCTAssertNil(state.payload.activeDeviceId)

        // Перекодирование добавляет явные поля, не меняя v=2 и payload.
        let reencoded = try XCTUnwrap(LanSyncCodec.encode(.state(state)))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: reencoded) as? [String: Any])
        XCTAssertEqual((object["v"] as? NSNumber)?.intValue, 2)
        XCTAssertEqual(object["addresses"] as? [String], [String]())
        XCTAssertEqual((object["listenPort"] as? NSNumber)?.intValue, 47820)
        guard case .state(let roundTrip)? = LanSyncCodec.decode(reencoded) else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertEqual(roundTrip, state)
    }

    // MARK: 2. Lamport conflicts

    func testLamportRemoteWinsRules() {
        XCTAssertTrue(LamportClock.remoteWins(remoteRev: 5, localRev: 3, remoteDeviceId: "b", selfDeviceId: "a"))
        XCTAssertFalse(LamportClock.remoteWins(remoteRev: 2, localRev: 3, remoteDeviceId: "z", selfDeviceId: "a"))
        XCTAssertTrue(LamportClock.remoteWins(remoteRev: 4, localRev: 4, remoteDeviceId: "z", selfDeviceId: "a"))
        XCTAssertFalse(LamportClock.remoteWins(remoteRev: 4, localRev: 4, remoteDeviceId: "a", selfDeviceId: "z"))
        XCTAssertFalse(LamportClock.remoteWins(remoteRev: 9, localRev: 0, remoteDeviceId: "a", selfDeviceId: "a"))
    }

    func testLamportEchoAndNextLocalRevision() {
        var clock = LamportClock()
        XCTAssertEqual(clock.localRev, 0)
        XCTAssertEqual(clock.maxSeenRev, 0)

        // Приём большего rev применяет состояние и сдвигает часы.
        XCTAssertTrue(clock.receive(remoteRev: 5, remoteDeviceId: remoteId, selfDeviceId: selfId))
        XCTAssertEqual(clock.localRev, 5)
        XCTAssertEqual(clock.maxSeenRev, 5)

        // Повторное/эховое состояние с тем же rev не увеличивает localRev.
        _ = clock.receive(remoteRev: 5, remoteDeviceId: remoteId, selfDeviceId: selfId)
        XCTAssertEqual(clock.localRev, 5)
        XCTAssertEqual(clock.maxSeenRev, 5)

        // Эхо от «меньшего» соседа при равном rev отклоняется правилом tie-break.
        var lowerNeighbour = LamportClock(localRev: 5)
        XCTAssertFalse(lowerNeighbour.receive(remoteRev: 5, remoteDeviceId: "00000000-0000-4000-8000-000000000000", selfDeviceId: selfId))
        XCTAssertEqual(lowerNeighbour.localRev, 5)

        // Локальное изменение после приёма remote получает rev + 1.
        XCTAssertEqual(clock.nextLocalRevision(), 6)
        XCTAssertEqual(clock.localRev, 6)
        XCTAssertEqual(clock.maxSeenRev, 6)

        // Собственный deviceId игнорируется, даже с большим rev.
        var own = LamportClock()
        XCTAssertFalse(own.receive(remoteRev: 99, remoteDeviceId: selfId, selfDeviceId: selfId))
        XCTAssertEqual(own.localRev, 0)
        XCTAssertEqual(own.nextLocalRevision(), 1)
    }

    func testEqualRevisionTieBreakByDeviceId() {
        let deviceA = "aaaaaaaa-0000-4000-8000-000000000000"
        let deviceZ = "zzzzzzzz-0000-4000-8000-000000000000"

        var clockA = LamportClock(localRev: 4)
        XCTAssertTrue(clockA.receive(remoteRev: 4, remoteDeviceId: deviceZ, selfDeviceId: deviceA))
        XCTAssertEqual(clockA.localRev, 4)
        XCTAssertEqual(clockA.nextLocalRevision(), 5)

        var clockZ = LamportClock(localRev: 4)
        XCTAssertFalse(clockZ.receive(remoteRev: 4, remoteDeviceId: deviceA, selfDeviceId: deviceZ))
        XCTAssertEqual(clockZ.localRev, 4)
        XCTAssertEqual(clockZ.nextLocalRevision(), 5)
    }

    // MARK: 3. playback: null и остальные поля

    func testPlaybackNullStillCarriesVolumeAndEqualizer() throws {
        let json = #"""
        {"v":2,"type":"state","deviceId":"remote","rev":4,"activeDeviceId":"remote","volume":0.42,"muted":true,"playback":null,"equalizer":{"enabled":true,"gains":[1,2,3,4,5,6,7,8,9,10],"preampDb":1.5,"preset":"Rock"}}
        """#
        let packet = try XCTUnwrap(LanSyncCodec.decode(Data(json.utf8)))
        guard case .state(let remote) = packet else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertNil(remote.playback)
        let payload = remote.payload
        XCTAssertEqual(payload.activeDeviceId, "remote")
        XCTAssertNil(payload.playback)
        XCTAssertEqual(Double(payload.volume), 0.42, accuracy: 0.0005)
        XCTAssertEqual(payload.muted, true)
        XCTAssertEqual(payload.equalizer.enabled, true)
        XCTAssertEqual(payload.equalizer.preset, "Rock")
        XCTAssertEqual(payload.equalizer.gains.count, 10)
        XCTAssertEqual(Double(payload.equalizer.preampDb), 1.5, accuracy: 0.0001)

        // Локальный эфир не должен считаться изменённым: payload с playback: null
        // не равен эфирному payload, но volume/muted/equalizer из него применяются всегда.
        let live = LanSyncPayload(
            activeDeviceId: selfId,
            volume: 0.9,
            muted: false,
            playback: LanSyncPlayback(station: "medved", quality: "320", playing: true),
            equalizer: LanSyncEqualizer()
        )
        XCTAssertNotEqual(payload.playback, live.playback)
        XCTAssertNotEqual(payload.volume, live.volume)
        XCTAssertNotEqual(payload.equalizer, live.equalizer)
    }

    // MARK: 3b. Reducer: семантика playback и владения

    private func payload(
        active: String? = "11111111-1111-4111-8111-111111111111",
        volume: Float = 0.8,
        muted: Bool = false,
        playback: LanSyncPlayback? = LanSyncPlayback(station: "medved", quality: "320", playing: true),
        equalizer: LanSyncEqualizer = LanSyncEqualizer()
    ) -> LanSyncPayload {
        LanSyncPayload(
            activeDeviceId: active,
            volume: volume,
            muted: muted,
            playback: playback,
            equalizer: equalizer
        )
    }

    func testPlaybackNullUpdatesOtherFieldsButNotPlayback() {
        let local = payload(active: selfId, volume: 0.5, playback: LanSyncPlayback(station: "medved", quality: "320", playing: true))
        let remote = payload(
            active: selfId,
            volume: 0.75,
            muted: true,
            playback: nil,
            equalizer: LanSyncEqualizer(
                enabled: true,
                gains: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10],
                preampDb: 1,
                preset: "Rock"
            )
        )
        let plan = LanSyncReducer.plan(
            remote: remote,
            local: local,
            selfDeviceId: selfId,
            localKind: .live,
            localStation: "medved",
            localQuality: "320",
            localPlaying: true,
            localAudioActive: true
        )
        XCTAssertFalse(plan.applyActiveDeviceId)
        XCTAssertTrue(plan.applyVolume)
        XCTAssertTrue(plan.applyMuted)
        XCTAssertTrue(plan.applyEqualizer)
        XCTAssertEqual(plan.playback, .none)
        XCTAssertTrue(plan.hasChanges)
    }

    func testPlaybackNullKeepsLocalActiveAndIgnoresLocalPodcastPlayback() {
        let local = payload(active: remoteId, volume: 0.5, playback: nil)
        let remote = payload(
            active: activeId,
            volume: 0.7,
            muted: true,
            playback: nil,
            equalizer: LanSyncEqualizer(
                enabled: true,
                gains: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10],
                preampDb: 1,
                preset: "Rock"
            )
        )
        let plan = LanSyncReducer.plan(
            remote: remote,
            local: local,
            selfDeviceId: selfId,
            localKind: .other,
            localStation: nil,
            localQuality: nil,
            localPlaying: true,
            localAudioActive: false
        )
        XCTAssertFalse(plan.applyActiveDeviceId)
        XCTAssertEqual(plan.activeDeviceId, remoteId)
        XCTAssertEqual(plan.playback, .none)
        XCTAssertTrue(plan.applyVolume)
        XCTAssertTrue(plan.applyMuted)
        XCTAssertTrue(plan.applyEqualizer)
        XCTAssertTrue(plan.hasChanges)
    }

    func testPlaybackIgnoredWhileLocalPodcastOrPreviewPlays() {
        let remote = payload(active: selfId, volume: 0.9, playback: LanSyncPlayback(station: "zoomer", quality: "320", playing: true))
        let local = payload(active: selfId, volume: 0.2, playback: nil)
        let plan = LanSyncReducer.plan(
            remote: remote,
            local: local,
            selfDeviceId: selfId,
            localKind: .other,
            localStation: nil,
            localQuality: nil,
            localPlaying: true
        )
        XCTAssertFalse(plan.applyActiveDeviceId)
        XCTAssertEqual(plan.playback, .none)
        XCTAssertTrue(plan.applyVolume)
        XCTAssertFalse(plan.applyEqualizer)
    }

    func testPlaybackActions() {
        func action(
            _ kind: LanSyncLocalKind,
            _ station: String?,
            _ quality: String?,
            _ playing: Bool,
            _ remote: LanSyncPlayback?,
            audioActive: Bool = false,
            localActiveIsSelf: Bool = true,
            remoteActiveIsSelf: Bool = true
        ) -> LanSyncPlaybackAction {
            LanSyncReducer.playbackAction(
                localKind: kind,
                localStation: station,
                localQuality: quality,
                localPlaying: playing,
                localAudioActive: audioActive,
                localActiveIsSelf: localActiveIsSelf,
                remoteActiveIsSelf: remoteActiveIsSelf,
                remote: remote
            )
        }

        // Уже реально играет эта станция с этим качеством — поток не перезапускаем.
        XCTAssertEqual(
            action(.live, "medved", "320", true, LanSyncPlayback(station: "medved", quality: "320", playing: true), audioActive: true),
            .none
        )
        // Зеркало показывает playing, но локального звука нет — запускаем поток.
        XCTAssertEqual(
            action(.live, "medved", "320", true, LanSyncPlayback(station: "medved", quality: "320", playing: true)),
            .resumeLive
        )
        // Пауза → свежее подключение к эфиру.
        XCTAssertEqual(
            action(.live, "medved", "320", false, LanSyncPlayback(station: "medved", quality: "320", playing: true)),
            .resumeLive
        )
        // Смена качества на играющей станции → перезапуск с новым качеством.
        XCTAssertEqual(
            action(.live, "medved", "320", true, LanSyncPlayback(station: "medved", quality: "128", playing: true), audioActive: true),
            .startLive(station: "medved", quality: "128")
        )
        // Смена станции; Zoomer всегда нормализуется к 320.
        XCTAssertEqual(
            action(.live, "medved", "320", true, LanSyncPlayback(station: "zoomer", quality: "128", playing: true), audioActive: true),
            .startLive(station: "zoomer", quality: "320")
        )
        // Ничего не играло → запускаем эфир.
        XCTAssertEqual(
            action(.none, nil, nil, false, LanSyncPlayback(station: "medved", quality: "320", playing: true)),
            .startLive(station: "medved", quality: "320")
        )
        // Играет → удалённая пауза: пауза без подключения к потоку.
        XCTAssertEqual(
            action(.live, "medved", "320", true, LanSyncPlayback(station: "medved", quality: "320", playing: false), audioActive: true),
            .pauseLive(station: "medved", quality: "320")
        )
        // Ничего не играло → удалённая пауза: выбираем станцию на паузе, поток не открываем.
        XCTAssertEqual(
            action(.none, nil, nil, false, LanSyncPlayback(station: "zoomer", quality: "320", playing: false)),
            .pauseLive(station: "zoomer", quality: "320")
        )
        // Уже на паузе та же станция/качество → no-op.
        XCTAssertEqual(
            action(.live, "medved", "320", false, LanSyncPlayback(station: "medved", quality: "320", playing: false)),
            .none
        )
        // station=null → остановить эфир; если эфира не было — ничего.
        XCTAssertEqual(
            action(.live, "medved", "320", true, LanSyncPlayback(station: nil, quality: "320", playing: false), audioActive: true),
            .stopLive
        )
        XCTAssertEqual(
            action(.none, nil, nil, false, LanSyncPlayback(station: nil, quality: "320", playing: false)),
            .none
        )
        // playback: null не трогает воспроизведение.
        XCTAssertEqual(action(.live, "medved", "320", true, nil, audioActive: true), .none)
        // Локальный подкаст/превью игнорирует любой входящий playback.
        XCTAssertEqual(
            action(.other, nil, nil, true, LanSyncPlayback(station: nil, quality: "320", playing: false)),
            .none
        )
        XCTAssertEqual(
            action(.other, nil, nil, true, LanSyncPlayback(station: "medved", quality: "320", playing: true)),
            .none
        )

        // Активно другое устройство: локальный звук освобождается, UI зеркалируется.
        XCTAssertEqual(
            action(
                .live, "medved", "320", true,
                LanSyncPlayback(station: "medved", quality: "320", playing: true),
                audioActive: true,
                localActiveIsSelf: true,
                remoteActiveIsSelf: false
            ),
            .mirrorLive(station: "medved", quality: "320", playing: true)
        )
        XCTAssertEqual(
            action(
                .live, "medved", "320", true,
                LanSyncPlayback(station: "zoomer", quality: "320", playing: true),
                audioActive: true,
                localActiveIsSelf: true,
                remoteActiveIsSelf: false
            ),
            .mirrorLive(station: "zoomer", quality: "320", playing: true)
        )
        // Уже зеркало с тем же состоянием и без звука — no-op.
        XCTAssertEqual(
            action(
                .live, "medved", "320", true,
                LanSyncPlayback(station: "medved", quality: "320", playing: true),
                audioActive: false,
                localActiveIsSelf: false,
                remoteActiveIsSelf: false
            ),
            .none
        )
        // playback: null не освобождает и не останавливает звук даже при
        // потере владения: активное устройство и эфир не меняются.
        XCTAssertEqual(
            action(
                .live, "medved", "320", true, nil,
                audioActive: true,
                localActiveIsSelf: true,
                remoteActiveIsSelf: false
            ),
            .none
        )
        XCTAssertEqual(
            action(
                .live, "medved", "320", true, nil,
                audioActive: false,
                localActiveIsSelf: false,
                remoteActiveIsSelf: false
            ),
            .none
        )
        // Возврат владения на паузе из зеркала: пауза без подключения к потоку.
        XCTAssertEqual(
            action(
                .live, "medved", "320", false,
                LanSyncPlayback(station: "medved", quality: "320", playing: false),
                audioActive: false,
                localActiveIsSelf: false,
                remoteActiveIsSelf: true
            ),
            .pauseLive(station: "medved", quality: "320")
        )
    }

    // MARK: 3c. Чистые правила активного устройства

    func testOwnershipRules() {
        let peers: Set<String> = [remoteId]
        XCTAssertEqual(
            LanSyncOwnership.audioRole(activeDeviceId: selfId, selfDeviceId: selfId, onlinePeerIds: peers),
            .owner
        )
        XCTAssertEqual(
            LanSyncOwnership.audioRole(activeDeviceId: remoteId, selfDeviceId: selfId, onlinePeerIds: peers),
            .mirror
        )
        XCTAssertEqual(
            LanSyncOwnership.audioRole(activeDeviceId: nil, selfDeviceId: selfId, onlinePeerIds: peers),
            .unassigned
        )
        XCTAssertEqual(
            LanSyncOwnership.audioRole(activeDeviceId: "offline", selfDeviceId: selfId, onlinePeerIds: peers),
            .unassigned
        )

        XCTAssertTrue(LanSyncOwnership.canSelect(selfId, selfDeviceId: selfId, onlinePeerIds: peers))
        XCTAssertTrue(LanSyncOwnership.canSelect(remoteId, selfDeviceId: selfId, onlinePeerIds: peers))
        XCTAssertFalse(LanSyncOwnership.canSelect("offline", selfDeviceId: selfId, onlinePeerIds: peers))

        XCTAssertFalse(LanSyncOwnership.isActiveUnavailable(activeDeviceId: nil, selfDeviceId: selfId, onlinePeerIds: peers))
        XCTAssertFalse(LanSyncOwnership.isActiveUnavailable(activeDeviceId: selfId, selfDeviceId: selfId, onlinePeerIds: peers))
        XCTAssertFalse(LanSyncOwnership.isActiveUnavailable(activeDeviceId: remoteId, selfDeviceId: selfId, onlinePeerIds: peers))
        XCTAssertTrue(LanSyncOwnership.isActiveUnavailable(activeDeviceId: "offline", selfDeviceId: selfId, onlinePeerIds: peers))

        let playing = LanSyncPlayback(station: "medved", quality: "320", playing: true)
        let paused = LanSyncPlayback(station: "medved", quality: "320", playing: false)
        let stopped = LanSyncPlayback(station: nil, quality: "320", playing: false)

        // active == nil/оффлайн + непустой эфир → автоназначение self.
        XCTAssertEqual(
            LanSyncOwnership.activeAfterLocalLiveCommand(
                current: nil, selfDeviceId: selfId, onlinePeerIds: peers, playback: playing
            ),
            selfId
        )
        XCTAssertEqual(
            LanSyncOwnership.activeAfterLocalLiveCommand(
                current: nil, selfDeviceId: selfId, onlinePeerIds: peers, playback: paused
            ),
            selfId
        )
        XCTAssertEqual(
            LanSyncOwnership.activeAfterLocalLiveCommand(
                current: "offline", selfDeviceId: selfId, onlinePeerIds: peers, playback: playing
            ),
            selfId
        )
        // Пустое состояние / stop не назначает владельца.
        XCTAssertNil(
            LanSyncOwnership.activeAfterLocalLiveCommand(
                current: nil, selfDeviceId: selfId, onlinePeerIds: peers, playback: stopped
            )
        )
        XCTAssertEqual(
            LanSyncOwnership.activeAfterLocalLiveCommand(
                current: "offline", selfDeviceId: selfId, onlinePeerIds: peers, playback: stopped
            ),
            "offline"
        )
        XCTAssertNil(
            LanSyncOwnership.activeAfterLocalLiveCommand(
                current: nil, selfDeviceId: selfId, onlinePeerIds: peers, playback: nil
            )
        )
        // Онлайн-peer и self не перехватываются локальной командой.
        XCTAssertEqual(
            LanSyncOwnership.activeAfterLocalLiveCommand(
                current: remoteId, selfDeviceId: selfId, onlinePeerIds: peers, playback: playing
            ),
            remoteId
        )
        XCTAssertEqual(
            LanSyncOwnership.activeAfterLocalLiveCommand(
                current: selfId, selfDeviceId: selfId, onlinePeerIds: peers, playback: playing
            ),
            selfId
        )
    }

    func testLocalSelectionTransferRules() {
        let playing = LanSyncPlayback(station: "medved", quality: "320", playing: true)
        let paused = LanSyncPlayback(station: "medved", quality: "320", playing: false)
        let stopped = LanSyncPlayback(station: nil, quality: "320", playing: false)

        // Выбор self из зеркала с playing → локально запускаем/переподключаем поток.
        XCTAssertEqual(
            LanSyncReducer.selectionAction(
                selectedId: selfId,
                selfDeviceId: selfId,
                localActiveDeviceId: remoteId,
                localKind: .live,
                localStation: "medved",
                localQuality: "320",
                localPlaying: true,
                localAudioActive: false,
                sharedPlayback: playing
            ),
            .resumeLive
        )
        // Выбор self из зеркала на паузе → пауза без подключения.
        XCTAssertEqual(
            LanSyncReducer.selectionAction(
                selectedId: selfId,
                selfDeviceId: selfId,
                localActiveDeviceId: remoteId,
                localKind: .live,
                localStation: "medved",
                localQuality: "320",
                localPlaying: false,
                localAudioActive: false,
                sharedPlayback: paused
            ),
            .pauseLive(station: "medved", quality: "320")
        )
        // Выбор другого устройства при локальном звуке → освободить звук и зеркалировать.
        XCTAssertEqual(
            LanSyncReducer.selectionAction(
                selectedId: remoteId,
                selfDeviceId: selfId,
                localActiveDeviceId: selfId,
                localKind: .live,
                localStation: "medved",
                localQuality: "320",
                localPlaying: true,
                localAudioActive: true,
                sharedPlayback: playing
            ),
            .mirrorLive(station: "medved", quality: "320", playing: true)
        )
        // Выбор другого устройства при playback: null → releaseLive без смены UI.
        XCTAssertEqual(
            LanSyncReducer.selectionAction(
                selectedId: remoteId,
                selfDeviceId: selfId,
                localActiveDeviceId: selfId,
                localKind: .live,
                localStation: "medved",
                localQuality: "320",
                localPlaying: true,
                localAudioActive: true,
                sharedPlayback: nil
            ),
            .releaseLive
        )
        // Выбор другого при пустом локальном UI → показать зеркало общей сессии.
        XCTAssertEqual(
            LanSyncReducer.selectionAction(
                selectedId: remoteId,
                selfDeviceId: selfId,
                localActiveDeviceId: nil,
                localKind: .none,
                localStation: nil,
                localQuality: nil,
                localPlaying: false,
                localAudioActive: false,
                sharedPlayback: playing
            ),
            .mirrorLive(station: "medved", quality: "320", playing: true)
        )
        // Выбор self при остановленном эфире → ничего не запускаем.
        XCTAssertEqual(
            LanSyncReducer.selectionAction(
                selectedId: selfId,
                selfDeviceId: selfId,
                localActiveDeviceId: remoteId,
                localKind: .none,
                localStation: nil,
                localQuality: nil,
                localPlaying: false,
                localAudioActive: false,
                sharedPlayback: stopped
            ),
            .none
        )
        // Локальный подкаст/превью выбор устройства не прерывает.
        XCTAssertEqual(
            LanSyncReducer.selectionAction(
                selectedId: selfId,
                selfDeviceId: selfId,
                localActiveDeviceId: remoteId,
                localKind: .other,
                localStation: nil,
                localQuality: nil,
                localPlaying: true,
                localAudioActive: false,
                sharedPlayback: playing
            ),
            .none
        )
    }

    func testIncomingOwnershipPlanTransitions() {
        let playing = LanSyncPlayback(station: "medved", quality: "320", playing: true)
        let paused = LanSyncPlayback(station: "medved", quality: "320", playing: false)

        // Зеркало получает active=self и playing → запускает реальный поток.
        let mirrorLocal = payload(active: remoteId, playback: playing)
        let mirrorRemote = payload(active: selfId, playback: playing)
        let toSelf = LanSyncReducer.plan(
            remote: mirrorRemote,
            local: mirrorLocal,
            selfDeviceId: selfId,
            localKind: .live,
            localStation: "medved",
            localQuality: "320",
            localPlaying: true,
            localAudioActive: false
        )
        XCTAssertTrue(toSelf.applyActiveDeviceId)
        XCTAssertEqual(toSelf.activeDeviceId, selfId)
        XCTAssertEqual(toSelf.playback, .resumeLive)
        XCTAssertFalse(toSelf.applyVolume)
        XCTAssertFalse(toSelf.applyMuted)
        XCTAssertFalse(toSelf.applyEqualizer)

        // Владелец получает active=peer → освобождает локальный звук и зеркалирует.
        let ownerLocal = payload(active: selfId, playback: playing)
        let ownerRemote = payload(active: remoteId, playback: playing)
        let toOther = LanSyncReducer.plan(
            remote: ownerRemote,
            local: ownerLocal,
            selfDeviceId: selfId,
            localKind: .live,
            localStation: "medved",
            localQuality: "320",
            localPlaying: true,
            localAudioActive: true
        )
        XCTAssertTrue(toOther.applyActiveDeviceId)
        XCTAssertEqual(toOther.activeDeviceId, remoteId)
        XCTAssertEqual(toOther.playback, .mirrorLive(station: "medved", quality: "320", playing: true))

        // playback: null (подкаст/превью у соседа) не меняет active и не
        // останавливает/освобождает локальный эфир, но применяет
        // громкость/mute/эквалайзер.
        let nullRemote = payload(
            active: remoteId,
            volume: 0.75,
            muted: true,
            playback: nil,
            equalizer: LanSyncEqualizer(
                enabled: true,
                gains: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10],
                preampDb: 1,
                preset: "Rock"
            )
        )
        let lostWithNull = LanSyncReducer.plan(
            remote: nullRemote,
            local: ownerLocal,
            selfDeviceId: selfId,
            localKind: .live,
            localStation: "medved",
            localQuality: "320",
            localPlaying: true,
            localAudioActive: true
        )
        XCTAssertFalse(lostWithNull.applyActiveDeviceId)
        XCTAssertEqual(lostWithNull.activeDeviceId, selfId)
        XCTAssertEqual(lostWithNull.playback, .none)
        XCTAssertTrue(lostWithNull.applyVolume)
        XCTAssertTrue(lostWithNull.applyMuted)
        XCTAssertTrue(lostWithNull.applyEqualizer)
        XCTAssertTrue(lostWithNull.hasChanges)

        // Локальный подкаст игнорирует playback, но active/громкость применяются.
        let podcastLocal = payload(active: selfId, volume: 0.5, playback: nil)
        let podcastRemote = payload(active: remoteId, volume: 0.5, playback: playing)
        let podcastPlan = LanSyncReducer.plan(
            remote: podcastRemote,
            local: podcastLocal,
            selfDeviceId: selfId,
            localKind: .other,
            localStation: nil,
            localQuality: nil,
            localPlaying: true,
            localAudioActive: false
        )
        XCTAssertTrue(podcastPlan.applyActiveDeviceId)
        XCTAssertEqual(podcastPlan.playback, .none)
        XCTAssertFalse(podcastPlan.applyVolume)
        XCTAssertTrue(podcastPlan.hasChanges)

        // Смена активного peer'а без изменения зеркального playback.
        let otherA = payload(active: remoteId, playback: playing)
        let otherB = payload(active: "33333333-3333-4333-8333-333333333333", playback: playing)
        let switchPeer = LanSyncReducer.plan(
            remote: otherB,
            local: otherA,
            selfDeviceId: selfId,
            localKind: .live,
            localStation: "medved",
            localQuality: "320",
            localPlaying: true,
            localAudioActive: false
        )
        XCTAssertTrue(switchPeer.applyActiveDeviceId)
        XCTAssertEqual(switchPeer.activeDeviceId, "33333333-3333-4333-8333-333333333333")
        XCTAssertEqual(switchPeer.playback, .none)
        XCTAssertTrue(switchPeer.hasChanges)

        // Получение владения на паузе → показать паузу без подключения к потоку.
        let gainedPaused = LanSyncReducer.plan(
            remote: payload(active: selfId, playback: paused),
            local: payload(active: remoteId, playback: paused),
            selfDeviceId: selfId,
            localKind: .live,
            localStation: "medved",
            localQuality: "320",
            localPlaying: false,
            localAudioActive: false
        )
        XCTAssertTrue(gainedPaused.applyActiveDeviceId)
        XCTAssertEqual(gainedPaused.playback, .pauseLive(station: "medved", quality: "320"))

        // Повторный одинаковый state не создаёт изменений и не перезапускает поток.
        let repeated = LanSyncReducer.plan(
            remote: ownerLocal,
            local: ownerLocal,
            selfDeviceId: selfId,
            localKind: .live,
            localStation: "medved",
            localQuality: "320",
            localPlaying: true,
            localAudioActive: true
        )
        XCTAssertFalse(repeated.hasChanges)
        XCTAssertEqual(repeated.playback, .none)
    }

    // MARK: 4. Двухузловая симуляция сходимости (без сети)

    func testTwoNodeConvergenceWithoutEcho() throws {
        struct Node {
            var id: String
            var clock = LamportClock()
            var payload: LanSyncPayload
        }

        func nodePayload(
            _ volume: Float,
            active: String,
            station: String? = "medved",
            playing: Bool = true,
            gains: [Float] = Array(repeating: 0, count: 10)
        ) -> LanSyncPayload {
            let playback: LanSyncPlayback? = station.map {
                LanSyncPlayback(station: $0, quality: "320", playing: playing)
            }
            return LanSyncPayload(
                activeDeviceId: active,
                volume: volume,
                muted: false,
                playback: playback,
                equalizer: LanSyncEqualizer(enabled: true, gains: gains, preampDb: 0, preset: "Custom")
            )
        }

        func makePacket(_ node: Node) throws -> Data {
            let state = LanSyncState(
                deviceId: node.id,
                deviceName: node.id,
                platform: "macos",
                rev: node.clock.localRev,
                sentAt: 1,
                activeDeviceId: node.payload.activeDeviceId,
                volume: node.payload.volume,
                muted: node.payload.muted,
                playback: node.payload.playback,
                equalizer: node.payload.equalizer,
                nowPlaying: nil
            )
            return try XCTUnwrap(LanSyncCodec.encode(.state(state)))
        }

        /// Локальное изменение узла: rev = max(local, seen) + 1, один пакет в сеть.
        func localChange(_ node: inout Node, _ newPayload: LanSyncPayload, queue: inout [Data]) throws {
            node.payload = newPayload
            node.clock.nextLocalRevision()
            queue.append(try makePacket(node))
        }

        /// Доставка всех пакетов из очереди. Удалённое применение не создаёт
        /// новых пакетов (эхо отсутствует) и не увеличивает rev.
        func deliver(_ queue: inout [Data], to node: inout Node) throws {
            while !queue.isEmpty {
                let data = queue.removeFirst()
                guard case .state(let remote)? = LanSyncCodec.decode(data), remote.deviceId != node.id else {
                    continue
                }
                let accepted = node.clock.receive(
                    remoteRev: remote.rev,
                    remoteDeviceId: remote.deviceId,
                    selfDeviceId: node.id
                )
                let localPlayback = node.payload.playback
                let plan = LanSyncReducer.plan(
                    remote: remote.payload,
                    local: node.payload,
                    selfDeviceId: node.id,
                    localKind: localPlayback == nil ? .other : .live,
                    localStation: localPlayback?.station,
                    localQuality: localPlayback?.quality ?? "320",
                    localPlaying: localPlayback?.playing ?? false,
                    localAudioActive: localPlayback?.playing ?? false
                )
                if accepted, plan.hasChanges {
                    node.payload = remote.payload
                }
            }
        }

        let idA = "aaaaaaaa-0000-4000-8000-000000000000"
        let idB = "bbbbbbbb-0000-4000-8000-000000000000"
        var a = Node(id: idA, payload: nodePayload(0.5, active: idA))
        var b = Node(id: idB, payload: nodePayload(0.5, active: idB))
        var netAB: [Data] = []
        var netBA: [Data] = []

        // A меняет громкость → B применяет (rev 1), active тоже сходится к A.
        try localChange(&a, nodePayload(0.8, active: idA), queue: &netAB)
        try deliver(&netAB, to: &b)
        XCTAssertEqual(b.payload.volume, 0.8)
        XCTAssertEqual(b.payload.activeDeviceId, idA)
        XCTAssertEqual(b.clock.localRev, 1)

        // Эхо от B (если бы B переотправил своё состояние) не меняет rev и payload A.
        netBA.append(try makePacket(b))
        let aBefore = a
        try deliver(&netBA, to: &a)
        XCTAssertEqual(a.clock.localRev, aBefore.clock.localRev)
        XCTAssertEqual(a.payload, aBefore.payload)
        XCTAssertEqual(a.clock.localRev, 1)

        // B двигает полосу эквалайзера → rev = 2, A применяет.
        let bassBoost: [Float] = [7, 6, 4.5, 2, 0, 0, 0, 0, 0, 0]
        try localChange(&b, nodePayload(0.8, active: idA, gains: bassBoost), queue: &netBA)
        XCTAssertEqual(b.clock.localRev, 2)
        try deliver(&netBA, to: &a)
        XCTAssertEqual(a.clock.localRev, 2)
        XCTAssertEqual(a.payload.equalizer.gains, LanSyncNormalize.gains(bassBoost))
        XCTAssertEqual(a.payload.activeDeviceId, idA)

        // A переключает на Zoomer Radio на паузе → rev = 3 побеждает у B.
        try localChange(&a, nodePayload(0.8, active: idA, station: "zoomer", playing: false, gains: bassBoost), queue: &netAB)
        XCTAssertEqual(a.clock.localRev, 3)
        try deliver(&netAB, to: &b)
        XCTAssertEqual(b.clock.localRev, 3)
        XCTAssertEqual(b.payload.playback, LanSyncPlayback(station: "zoomer", quality: "320", playing: false))
        XCTAssertEqual(a.payload, b.payload)
        XCTAssertEqual(a.clock.localRev, b.clock.localRev)
    }

    // MARK: 5. Peer registry: новый peer, bye, таймаут 6 с

    func testPeerRegistryNewPeerByeAndTimeout() {
        var registry = LanSyncPeerRegistry()
        let start = Date(timeIntervalSince1970: 1_000)
        let state = makeState(rev: 1, deviceId: remoteId, activeDeviceId: selfId)

        XCTAssertTrue(registry.recordState(state, at: start)) // первый пакет от незнакомца
        XCTAssertFalse(registry.recordState(state, at: start.addingTimeInterval(1))) // уже знаком
        XCTAssertEqual(registry.sortedPeers.count, 1)
        XCTAssertEqual(registry.sortedPeers.first?.lastSeen, start.addingTimeInterval(1))

        // Через 7.0 с от последнего пакета (6.0 с таймаута) — ещё онлайн; через 7.1 с — оффлайн.
        XCTAssertEqual(registry.prune(now: start.addingTimeInterval(7.0)), 0)
        XCTAssertEqual(registry.sortedPeers.count, 1)
        XCTAssertEqual(registry.prune(now: start.addingTimeInterval(7.1)), 1)
        XCTAssertTrue(registry.sortedPeers.isEmpty)

        // Появление после таймаута снова считается новым peer (сразу шлём state).
        XCTAssertTrue(registry.recordState(state, at: start.addingTimeInterval(20)))

        // bye удаляет peer сразу, повторный bye ничего не меняет.
        XCTAssertTrue(registry.remove(deviceId: remoteId))
        XCTAssertTrue(registry.sortedPeers.isEmpty)
        XCTAssertFalse(registry.remove(deviceId: remoteId))
        XCTAssertTrue(registry.recordState(state, at: start.addingTimeInterval(21)))
    }

    // MARK: Идентификация и Bonjour

    func testDeviceNameAndIdSanitization() {
        let name = LanSyncNormalize.sanitizeDeviceName("  macOS ·\n MacBook\u{0007}Pro  ")
        XCTAssertEqual(name, "macOS · MacBook Pro")

        let long = String(repeating: "Я", count: 80)
        XCTAssertEqual(LanSyncNormalize.sanitizeDeviceName(long).count, 48)
        XCTAssertEqual(LanSyncNormalize.sanitizeDeviceName("   \n\t "), "Устройство")
        XCTAssertEqual(LanSyncNormalize.sanitizeDeviceName(" \n ", fallback: "macOS"), "macOS")

        XCTAssertEqual(LanSyncNormalize.deviceId("  ABC-DEF \n"), "ABC-DEF")
        XCTAssertNil(LanSyncNormalize.deviceId("\n\t"))
    }

    func testBonjourTXTRecord() {
        let data = LanSyncBonjour.txtRecordData(deviceId: "abc", name: "macOS · Mac", platform: "macos")
        var entries: [String] = []
        var index = data.startIndex
        while index < data.endIndex {
            let length = Int(data[index])
            index = data.index(after: index)
            let end = data.index(index, offsetBy: length)
            entries.append(String(decoding: data[index..<end], as: UTF8.self))
            index = end
        }
        XCTAssertEqual(Set(entries), ["v=2", "id=abc", "name=macOS · Mac", "platform=macos"])
    }
}
