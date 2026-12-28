import XCTest

/// Юнит-тесты чистого протокола LAN Sync v1 (без сети и UI).
/// Цель RadioMedvedMacTests компилирует LanSyncProtocol.swift напрямую,
/// поэтому тесты не запускают hosted-приложение и не требуют окна/сети.
final class LanSyncProtocolTests: XCTestCase {
    private let selfId = "11111111-1111-4111-8111-111111111111"
    private let remoteId = "22222222-2222-4222-8222-222222222222"

    private func makeState(
        rev: Int = 0,
        deviceId: String? = nil,
        volume: Float = 0.8,
        muted: Bool = false,
        playback: LanSyncPlayback? = LanSyncPlayback(station: "medved", quality: "320", playing: true),
        equalizer: LanSyncEqualizer = LanSyncEqualizer(
            enabled: true,
            gains: [7, 6, 4.5, 2, 0, 0, 0, 0, 0, 0],
            preampDb: -2,
            preset: "Bass Boost"
        )
    ) -> LanSyncState {
        LanSyncState(
            deviceId: deviceId ?? selfId,
            deviceName: "macOS · Test Mac",
            platform: "macos",
            rev: rev,
            sentAt: 1_730_000_000_000,
            volume: volume,
            muted: muted,
            playback: playback,
            equalizer: equalizer,
            nowPlaying: LanSyncNowPlaying(title: "Love Out Loud", artist: "DASH BERLIN")
        )
    }

    // MARK: 1. Codec / normalization

    func testStateRoundTrip() throws {
        let state = makeState(rev: 12)
        let data = try XCTUnwrap(LanSyncCodec.encode(.state(state)))
        let text = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertFalse(text.contains("\n"))
        XCTAssertLessThanOrEqual(data.count, 1200)

        let decoded = try XCTUnwrap(LanSyncCodec.decode(data))
        guard case .state(let parsed) = decoded else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertEqual(parsed, state)
    }

    func testStateWithPodcastSendsPlaybackNull() throws {
        let state = makeState(rev: 3, playback: nil)
        let data = try XCTUnwrap(LanSyncCodec.encode(.state(state)))
        let text = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertTrue(text.contains("\"playback\":null"))

        let decoded = try XCTUnwrap(LanSyncCodec.decode(data))
        guard case .state(let parsed) = decoded else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertNil(parsed.playback)
        XCTAssertEqual(parsed.volume, state.volume)
        XCTAssertEqual(parsed.equalizer, state.equalizer)
    }

    func testStoppedPlaybackRoundTrip() throws {
        let stopped = LanSyncPlayback(station: nil, quality: "320", playing: false)
        let state = makeState(rev: 1, playback: stopped)
        let data = try XCTUnwrap(LanSyncCodec.encode(.state(state)))
        let decoded = try XCTUnwrap(LanSyncCodec.decode(data))
        guard case .state(let parsed) = decoded else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertEqual(parsed.playback, stopped)
    }

    func testByeRoundTrip() throws {
        let bye = LanSyncBye(deviceId: "abcdef01-2345-4678-9abc-def012345678")
        let data = try XCTUnwrap(LanSyncCodec.encode(.bye(bye)))
        let decoded = try XCTUnwrap(LanSyncCodec.decode(data))
        XCTAssertEqual(decoded, .bye(bye))
    }

    func testNormalizationClampsAndSanitizes() throws {
        let json = #"""
        {"v":1,"type":"state","deviceId":" AABBCCDD-0000-4000-8000-000000000000 ","deviceName":"  Mac\u0007Book\nPro  ","platform":"MACOS","rev":3,"sentAt":1730000000000,"volume":4.2,"muted":1,"playback":{"station":"zoomer","quality":"128","playing":true},"equalizer":{"enabled":true,"gains":[20,-20,3.333,0,0,0,0,0,0,0,99],"preampDb":99,"preset":"BASS BOOST"},"unknownField":"ignored"}
        """#
        let packet = try XCTUnwrap(LanSyncCodec.decode(Data(json.utf8)))
        guard case .state(let state) = packet else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertEqual(state.deviceId, "AABBCCDD-0000-4000-8000-000000000000")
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
        {"v":1,"type":"state","deviceId":"remote-1","rev":0,"volume":-1,"playback":{"station":"unknown","quality":"256","playing":true},"equalizer":{"enabled":false,"gains":[1,2],"preampDb":-100,"preset":"Disco"}}
        """#
        let packet = try XCTUnwrap(LanSyncCodec.decode(Data(json.utf8)))
        guard case .state(let state) = packet else {
            XCTFail("Ожидался state")
            return
        }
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
        {"v":1,"type":"state","deviceId":"remote-1","rev":2,"volume":0.5,"playback":{"station":"medved","quality":"128","playing":false}}
        """#
        let packet = try XCTUnwrap(LanSyncCodec.decode(Data(json.utf8)))
        guard case .state(let state) = packet else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertEqual(state.playback, LanSyncPlayback(station: "medved", quality: "128", playing: false))
    }

    func testMalformedAndUnsupportedPacketsAreIgnored() {
        let cases: [String] = [
            "",
            "not-json",
            #"{"v":2,"type":"state","deviceId":"a","rev":1}"#,
            #"{"v":1,"type":"other","deviceId":"a"}"#,
            #"{"v":1,"type":"state","deviceId":"","rev":1}"#,
            #"{"v":1,"type":"state","deviceId":"a","rev":-1}"#,
            #"{"v":1,"type":"state","deviceId":"a"}"#,
            #"{"v":1,"type":"state","rev":1}"#,
            #"{"type":"state","deviceId":"a","rev":1}"#,
            #"{"v":true,"type":"state","deviceId":"a","rev":1}"#,
            #"{"v":1,"type":"bye"}"#,
            #"[]"#,
        ]
        for text in cases {
            XCTAssertNil(LanSyncCodec.decode(Data(text.utf8)), "Должен игнорироваться пакет: \(text)")
        }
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
        // При равном rev и remoteId > selfId правило tie-break формально разрешает
        // применение, но payload совпадает, поэтому сервис не трогает UI/аудио и не
        // переотправляет пакет; часы остаются на 5.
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
        {"v":1,"type":"state","deviceId":"remote","rev":4,"volume":0.42,"muted":true,"playback":null,"equalizer":{"enabled":true,"gains":[1,2,3,4,5,6,7,8,9,10],"preampDb":1.5,"preset":"Rock"}}
        """#
        let packet = try XCTUnwrap(LanSyncCodec.decode(Data(json.utf8)))
        guard case .state(let remote) = packet else {
            XCTFail("Ожидался state")
            return
        }
        XCTAssertNil(remote.playback)
        let payload = remote.payload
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
            volume: 0.9,
            muted: false,
            playback: LanSyncPlayback(station: "medved", quality: "320", playing: true),
            equalizer: LanSyncEqualizer()
        )
        XCTAssertNotEqual(payload.playback, live.playback)
        XCTAssertNotEqual(payload.volume, live.volume)
        XCTAssertNotEqual(payload.equalizer, live.equalizer)
    }

    // MARK: 3b. Reducer: семантика playback

    private func payload(
        volume: Float = 0.8,
        muted: Bool = false,
        playback: LanSyncPlayback? = LanSyncPlayback(station: "medved", quality: "320", playing: true),
        equalizer: LanSyncEqualizer = LanSyncEqualizer()
    ) -> LanSyncPayload {
        LanSyncPayload(volume: volume, muted: muted, playback: playback, equalizer: equalizer)
    }

    func testPlaybackNullUpdatesOtherFieldsButNotPlayback() {
        let local = payload(volume: 0.5, playback: LanSyncPlayback(station: "medved", quality: "320", playing: true))
        let remote = payload(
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
            localKind: .live,
            localStation: "medved",
            localQuality: "320",
            localPlaying: true
        )
        XCTAssertTrue(plan.applyVolume)
        XCTAssertTrue(plan.applyMuted)
        XCTAssertTrue(plan.applyEqualizer)
        XCTAssertEqual(plan.playback, .none)
        XCTAssertTrue(plan.hasChanges)
    }

    func testPlaybackIgnoredWhileLocalPodcastOrPreviewPlays() {
        let remote = payload(volume: 0.9, playback: LanSyncPlayback(station: "zoomer", quality: "320", playing: true))
        let local = payload(volume: 0.2, playback: nil)
        let plan = LanSyncReducer.plan(
            remote: remote,
            local: local,
            localKind: .other,
            localStation: nil,
            localQuality: nil,
            localPlaying: true
        )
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
            _ remote: LanSyncPlayback?
        ) -> LanSyncPlaybackAction {
            LanSyncReducer.playbackAction(
                localKind: kind,
                localStation: station,
                localQuality: quality,
                localPlaying: playing,
                remote: remote
            )
        }

        // Уже играет эта станция с этим качеством — поток не перезапускаем.
        XCTAssertEqual(
            action(.live, "medved", "320", true, LanSyncPlayback(station: "medved", quality: "320", playing: true)),
            .none
        )
        // Пауза → свежее подключение к эфиру.
        XCTAssertEqual(
            action(.live, "medved", "320", false, LanSyncPlayback(station: "medved", quality: "320", playing: true)),
            .resumeLive
        )
        // Смена качества на играющей станции → перезапуск с новым качеством.
        XCTAssertEqual(
            action(.live, "medved", "320", true, LanSyncPlayback(station: "medved", quality: "128", playing: true)),
            .startLive(station: "medved", quality: "128")
        )
        // Смена станции; Zoomer всегда нормализуется к 320.
        XCTAssertEqual(
            action(.live, "medved", "320", true, LanSyncPlayback(station: "zoomer", quality: "128", playing: true)),
            .startLive(station: "zoomer", quality: "320")
        )
        // Ничего не играло → запускаем эфир.
        XCTAssertEqual(
            action(.none, nil, nil, false, LanSyncPlayback(station: "medved", quality: "320", playing: true)),
            .startLive(station: "medved", quality: "320")
        )
        // Играет → удалённая пауза: пауза без подключения к потоку.
        XCTAssertEqual(
            action(.live, "medved", "320", true, LanSyncPlayback(station: "medved", quality: "320", playing: false)),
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
            action(.live, "medved", "320", true, LanSyncPlayback(station: nil, quality: "320", playing: false)),
            .stopLive
        )
        XCTAssertEqual(
            action(.none, nil, nil, false, LanSyncPlayback(station: nil, quality: "320", playing: false)),
            .none
        )
        // playback: null не трогает воспроизведение.
        XCTAssertEqual(action(.live, "medved", "320", true, nil), .none)
        // Локальный подкаст/превью игнорирует любой входящий playback.
        XCTAssertEqual(
            action(.other, nil, nil, true, LanSyncPlayback(station: nil, quality: "320", playing: false)),
            .none
        )
        XCTAssertEqual(
            action(.other, nil, nil, true, LanSyncPlayback(station: "medved", quality: "320", playing: true)),
            .none
        )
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
            station: String? = "medved",
            playing: Bool = true,
            gains: [Float] = Array(repeating: 0, count: 10)
        ) -> LanSyncPayload {
            let playback: LanSyncPlayback? = station.map {
                LanSyncPlayback(station: $0, quality: "320", playing: playing)
            }
            return LanSyncPayload(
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
                    localKind: localPlayback == nil ? .other : .live,
                    localStation: localPlayback?.station,
                    localQuality: localPlayback?.quality ?? "320",
                    localPlaying: localPlayback?.playing ?? false
                )
                if accepted, plan.hasChanges {
                    node.payload = remote.payload
                }
            }
        }

        let idA = "aaaaaaaa-0000-4000-8000-000000000000"
        let idB = "bbbbbbbb-0000-4000-8000-000000000000"
        var a = Node(id: idA, payload: nodePayload(0.5))
        var b = Node(id: idB, payload: nodePayload(0.5))
        var netAB: [Data] = []
        var netBA: [Data] = []

        // A меняет громкость → B применяет (rev 1).
        try localChange(&a, nodePayload(0.8), queue: &netAB)
        try deliver(&netAB, to: &b)
        XCTAssertEqual(b.payload.volume, 0.8)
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
        try localChange(&b, nodePayload(0.8, gains: bassBoost), queue: &netBA)
        XCTAssertEqual(b.clock.localRev, 2)
        try deliver(&netBA, to: &a)
        XCTAssertEqual(a.clock.localRev, 2)
        XCTAssertEqual(a.payload.equalizer.gains, LanSyncNormalize.gains(bassBoost))

        // A переключает на Zoomer Radio на паузе → rev = 3 побеждает у B.
        try localChange(&a, nodePayload(0.8, station: "zoomer", playing: false, gains: bassBoost), queue: &netAB)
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
        let state = makeState(rev: 1, deviceId: remoteId)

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
        XCTAssertEqual(Set(entries), ["v=1", "id=abc", "name=macOS · Mac", "platform=macos"])
    }
}
