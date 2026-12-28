use super::*;

fn decode(json: &str) -> Option<Packet> {
    decode_packet(json.as_bytes())
}

fn state_packet(
    device_id: &str,
    rev: u64,
    volume: f32,
    playback: Option<PlaybackPacket>,
) -> StatePacket {
    StatePacket {
        v: PROTOCOL_VERSION,
        device_id: device_id.to_string(),
        device_name: "Test · host".to_string(),
        platform: "linux".to_string(),
        rev,
        sent_at: 1_730_000_000_000,
        active_device_id: None,
        volume,
        muted: false,
        playback,
        equalizer: EqualizerPacket::default(),
        now_playing: None,
        addresses: Vec::new(),
        listen_port: SYNC_PORT,
    }
    .normalized()
    .unwrap()
}

fn default_local() -> LocalState {
    LocalState {
        active_device_id: None,
        volume: 0.8,
        muted: false,
        playback: Some(PlaybackPacket {
            station: Some("medved".to_string()),
            quality: "320".to_string(),
            playing: true,
        }),
        equalizer: EqualizerPacket::default(),
        now_playing: None,
    }
    .normalized()
}

fn test_transport(destinations: Vec<SocketAddr>) -> (Transport, SocketAddr) {
    let socket = UdpSocket::bind("127.0.0.1:0").unwrap();
    socket.set_nonblocking(true).unwrap();
    let addr = socket.local_addr().unwrap();
    (
        Transport {
            socket,
            destinations,
            interfaces: Vec::new(),
            local_addresses: Vec::new(),
            listen_port: addr.port(),
        },
        addr,
    )
}

fn recv_one(socket: &UdpSocket) -> Option<Packet> {
    let mut buf = [0u8; 4096];
    match socket.recv_from(&mut buf) {
        Ok((len, _)) => decode_packet(&buf[..len]),
        Err(_) => None,
    }
}

/// Опрашивает сокет, пока условие не выполнится: без sleep и реальных часов.
fn poll_until(
    sync: &mut LanSync,
    now: Duration,
    local: &LocalState,
    ready: impl Fn(&LanSync) -> bool,
) -> Vec<StatePacket> {
    let mut accepted = Vec::new();
    for _ in 0..10_000 {
        accepted = sync.poll(now, local);
        if ready(sync) {
            return accepted;
        }
        std::thread::yield_now();
    }
    accepted
}

#[test]
fn state_and_bye_roundtrip_wire_shape() {
    let state = StatePacket {
        v: PROTOCOL_VERSION,
        device_id: "0f5d5f9e-4f3e-4d2a-9c7f-1c2d3e4f5a6b".to_string(),
        device_name: "Android · Pixel 6".to_string(),
        platform: "android".to_string(),
        rev: 12,
        sent_at: 1_730_000_000_000,
        active_device_id: Some("8a7e6c1b-2d3f-4a5b-9c0d-1e2f3a4b5c6d".to_string()),
        volume: 0.8,
        muted: false,
        playback: Some(PlaybackPacket {
            station: Some("medved".to_string()),
            quality: "320".to_string(),
            playing: true,
        }),
        equalizer: EqualizerPacket {
            enabled: true,
            gains: vec![7.0, 6.0, 4.5, 2.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
            preamp_db: -2.0,
            preset: "Bass Boost".to_string(),
        },
        now_playing: Some(NowPlayingPacket {
            title: "Love Out Loud".to_string(),
            artist: "DASH BERLIN".to_string(),
        }),
        addresses: vec!["192.168.1.50".to_string(), "10.0.0.5".to_string()],
        listen_port: 47820,
    };
    let bytes = encode_packet(&Packet::State(state.clone()));
    let text = std::str::from_utf8(&bytes).unwrap();
    assert!(!text.contains('\n'));
    let value: serde_json::Value = serde_json::from_str(text).unwrap();
    assert_eq!(value["v"], 2);
    assert_eq!(value["type"], "state");
    assert_eq!(value["deviceId"], "0f5d5f9e-4f3e-4d2a-9c7f-1c2d3e4f5a6b");
    assert_eq!(value["deviceName"], "Android · Pixel 6");
    assert_eq!(value["platform"], "android");
    assert_eq!(value["rev"], 12);
    assert_eq!(value["sentAt"], 1_730_000_000_000_i64);
    assert_eq!(
        value["activeDeviceId"],
        "8a7e6c1b-2d3f-4a5b-9c0d-1e2f3a4b5c6d"
    );
    assert_eq!(value["playback"]["station"], "medved");
    assert_eq!(value["playback"]["quality"], "320");
    assert_eq!(value["playback"]["playing"], true);
    assert_eq!(value["equalizer"]["enabled"], true);
    assert_eq!(value["equalizer"]["gains"].as_array().unwrap().len(), 10);
    assert_eq!(value["equalizer"]["preampDb"], -2.0);
    assert_eq!(value["equalizer"]["preset"], "Bass Boost");
    assert_eq!(value["nowPlaying"]["title"], "Love Out Loud");
    assert_eq!(value["addresses"][0], "192.168.1.50");
    assert_eq!(value["addresses"][1], "10.0.0.5");
    assert_eq!(value["listenPort"], 47820);
    assert_eq!(decode(text), Some(Packet::State(state)));

    // Explicit null activeDeviceId is serialized and decodes to None.
    let mut null_state = match decode(text).unwrap() {
        Packet::State(state) => state,
        Packet::Bye(_) => unreachable!(),
    };
    null_state.active_device_id = None;
    let null_text = String::from_utf8(encode_packet(&Packet::State(null_state.clone()))).unwrap();
    let null_active: serde_json::Value = serde_json::from_str(&null_text).unwrap();
    assert!(null_active.get("activeDeviceId").is_some());
    assert!(null_active["activeDeviceId"].is_null());
    assert_eq!(decode(&null_text), Some(Packet::State(null_state)));

    let bye = ByePacket {
        v: PROTOCOL_VERSION,
        device_id: "0f5d5f9e-4f3e-4d2a-9c7f-1c2d3e4f5a6b".to_string(),
    };
    let bye_bytes = encode_packet(&Packet::Bye(bye.clone()));
    let bye_value: serde_json::Value = serde_json::from_slice(&bye_bytes).unwrap();
    assert_eq!(bye_value["v"], 2);
    assert_eq!(bye_value["type"], "bye");
    assert_eq!(bye_value["deviceId"], bye.device_id);
    assert_eq!(decode_packet(&bye_bytes), Some(Packet::Bye(bye.clone())));
    assert_eq!(
        decode("{\"v\":1,\"type\":\"bye\",\"deviceId\":\"x\"}"),
        None
    );
    assert_eq!(
        decode("{\"v\":1,\"type\":\"state\",\"deviceId\":\"x\",\"rev\":1}"),
        None
    );
}

#[test]
fn malformed_and_foreign_packets_are_dropped() {
    assert_eq!(decode("not json"), None);
    assert_eq!(
        decode("{\"v\":1,\"type\":\"unknown\",\"deviceId\":\"x\"}"),
        None
    );
    assert_eq!(decode("{\"v\":1,\"type\":\"state\"}"), None);
    assert_eq!(
        decode("{\"v\":1,\"type\":\"state\",\"deviceId\":\"peer\",\"rev\":1}"),
        None
    );
    assert_eq!(decode("{\"v\":2,\"type\":\"bye\",\"deviceId\":\"\"}"), None);
    assert_eq!(
        decode("{\"v\":1,\"type\":\"state\",\"deviceId\":\"peer\",\"rev\":-1}"),
        None
    );
}

#[test]
fn normalization_clamps_and_normalizes_all_fields() {
    let raw = StatePacket {
        v: PROTOCOL_VERSION,
        device_id: "  peer  ".to_string(),
        device_name: "Name\u{0007}\n Lt".to_string(),
        platform: "LINUX".to_string(),
        rev: 3,
        sent_at: 0,
        active_device_id: Some("  Active-Device  ".to_string()),
        volume: 4.5,
        muted: true,
        playback: Some(PlaybackPacket {
            station: Some("zoomer".to_string()),
            quality: "128".to_string(),
            playing: true,
        }),
        equalizer: EqualizerPacket {
            enabled: true,
            gains: vec![99.0, -99.0, f32::NAN, 1.5],
            preamp_db: 42.0,
            preset: "Unknown".to_string(),
        },
        now_playing: Some(NowPlayingPacket {
            title: "  Title ".to_string(),
            artist: "".to_string(),
        }),
        addresses: Vec::new(),
        listen_port: SYNC_PORT,
    };
    let normalized = raw.normalized().unwrap();
    assert_eq!(normalized.device_id, "peer");
    assert_eq!(normalized.device_name, "Name Lt");
    assert_eq!(normalized.platform, "linux");
    assert_eq!(
        normalized.active_device_id.as_deref(),
        Some("Active-Device")
    );
    assert_eq!(normalized.volume, 1.0);
    assert_eq!(
        normalized.playback.as_ref().unwrap().station.as_deref(),
        Some("zoomer")
    );
    assert_eq!(normalized.playback.as_ref().unwrap().quality, "320");
    let eq = &normalized.equalizer;
    assert_eq!(eq.gains.len(), 10);
    assert_eq!(eq.gains[0], 12.0);
    assert_eq!(eq.gains[1], -12.0);
    assert_eq!(eq.gains[2], 0.0);
    assert_eq!(eq.gains[3], 1.5);
    assert!(eq.gains[4..].iter().all(|gain| *gain == 0.0));
    assert_eq!(eq.preamp_db, 6.0);
    assert_eq!(eq.preset, "Custom");
    assert_eq!(normalized.now_playing.as_ref().unwrap().title, "Title");

    let negative = StatePacket {
        volume: -2.0,
        equalizer: EqualizerPacket {
            enabled: true,
            gains: vec![],
            preamp_db: -99.0,
            preset: "Rock".to_string(),
        },
        ..normalized
    }
    .normalized()
    .unwrap();
    assert_eq!(negative.volume, 0.0);
    assert_eq!(negative.equalizer.gains.len(), 10);
    assert_eq!(negative.equalizer.preamp_db, -12.0);
    assert_eq!(negative.equalizer.preset, "Rock");

    let bass = EqualizerPacket {
        enabled: true,
        gains: vec![7.0, 6.0, 4.5, 2.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
        preamp_db: -2.0,
        preset: "Bass Boost".to_string(),
    }
    .normalized();
    assert_eq!(bass.preset, "Bass Boost");
    let known_mismatched = EqualizerPacket {
        gains: vec![0.0; 10],
        preset: "rock".to_string(),
        ..bass.clone()
    }
    .normalized();
    assert_eq!(known_mismatched.preset, "Rock");
}

#[test]
fn playback_normalization_covers_unknowns_and_null() {
    let zoomer = PlaybackPacket {
        station: Some("ZOOMER".to_string()),
        quality: "128".to_string(),
        playing: true,
    }
    .normalized();
    assert_eq!(zoomer.station.as_deref(), Some("zoomer"));
    assert_eq!(zoomer.quality, "320");
    assert!(zoomer.playing);

    let medved_128 = PlaybackPacket {
        station: Some("medved".to_string()),
        quality: "128".to_string(),
        playing: false,
    }
    .normalized();
    assert_eq!(medved_128.quality, "128");
    assert!(!medved_128.playing);

    let medved_bad_quality = PlaybackPacket {
        station: Some("medved".to_string()),
        quality: "999".to_string(),
        playing: true,
    }
    .normalized();
    assert_eq!(medved_bad_quality.quality, "320");

    let unknown_station = PlaybackPacket {
        station: Some("other".to_string()),
        quality: "320".to_string(),
        playing: true,
    }
    .normalized();
    assert_eq!(unknown_station.station, None);
    assert_eq!(unknown_station.quality, "320");
    assert!(!unknown_station.playing);

    let nullish = PlaybackPacket {
        station: None,
        quality: "128".to_string(),
        playing: true,
    }
    .normalized();
    assert_eq!(nullish, PlaybackPacket::stopped());

    let packet = decode(
        "{\"v\":2,\"type\":\"state\",\"deviceId\":\"peer\",\"volume\":0.4,\"muted\":true,\"playback\":null}",
    )
    .unwrap();
    match packet {
        Packet::State(state) => {
            assert_eq!(state.playback, None);
            assert_eq!(state.active_device_id, None);
            assert_eq!(state.volume, 0.4);
            assert!(state.muted);
        }
        Packet::Bye(_) => panic!("expected state"),
    }

    // Некорректный activeDeviceId нормализуется к null, валидный сохраняет регистр.
    let invalid_active = StatePacket {
        active_device_id: Some("x".repeat(129)),
        ..state_packet("peer", 1, 0.5, None)
    }
    .normalized()
    .unwrap();
    assert_eq!(invalid_active.active_device_id, None);
    let control_active = StatePacket {
        active_device_id: Some("peer\u{0001}".to_string()),
        ..state_packet("peer", 1, 0.5, None)
    }
    .normalized()
    .unwrap();
    assert_eq!(control_active.active_device_id, None);
    let valid_active = StatePacket {
        active_device_id: Some("Peer-ABC".to_string()),
        ..state_packet("peer", 1, 0.5, None)
    }
    .normalized()
    .unwrap();
    assert_eq!(valid_active.active_device_id.as_deref(), Some("Peer-ABC"));
}

#[test]
fn device_identity_helpers_are_valid() {
    let id = generate_uuid_v4();
    assert!(is_valid_uuid_v4(&id), "invalid uuid: {id}");
    assert_ne!(id, generate_uuid_v4());
    assert_eq!(format_uuid(&[0xab; 16]).len(), 36);
    assert!(!is_valid_uuid_v4("not-a-uuid"));
    let name = make_device_name("Linux", "my\nhost\u{0007}name");
    assert_eq!(name, "Linux · myhostname");
    let long = make_device_name("Windows", &"x".repeat(100));
    assert!(long.chars().count() <= DEVICE_NAME_MAX);
    assert!(long.starts_with("Windows · "));
}

#[test]
fn lamport_rules_tie_break_and_echo_prevention() {
    let mut sync = LanSync::without_transport("00000000-0000-4000-8000-0000000000aa");
    let now = Duration::ZERO;
    let local = default_local();

    // Больший rev принимается; часы подтягиваются.
    let higher = state_packet("peer-high", 5, 0.5, None);
    let accepted = sync
        .handle_packet(Packet::State(higher), now, &local)
        .unwrap();
    assert_eq!(accepted.rev, 5);
    assert_eq!(sync.local_rev, 5);
    assert_eq!(sync.max_seen_rev, 5);
    assert!(!sync.dirty);

    // Меньший rev отклоняется.
    let lower = state_packet("peer-low", 4, 0.3, None);
    assert!(sync
        .handle_packet(Packet::State(lower), now, &local)
        .is_none());
    assert_eq!(sync.local_rev, 5);
    assert_eq!(sync.max_seen_rev, 5);

    // При равном rev побеждает лексикографически больший deviceId.
    let bigger_id = state_packet("ffffffff-ffff-4fff-8fff-ffffffffffff", 5, 0.2, None);
    assert!(sync
        .handle_packet(Packet::State(bigger_id), now, &local)
        .is_some());
    let smaller_id = state_packet("00000000-0000-4000-8000-000000000001", 5, 0.1, None);
    assert!(sync
        .handle_packet(Packet::State(smaller_id), now, &local)
        .is_none());
    assert_eq!(sync.local_rev, 5);

    // Свой deviceId игнорируется полностью (даже с огромным rev).
    let own = state_packet("00000000-0000-4000-8000-0000000000aa", 99, 0.0, None);
    assert!(sync
        .handle_packet(Packet::State(own), now, &local)
        .is_none());
    assert_eq!(sync.local_rev, 5);
    assert_eq!(sync.max_seen_rev, 5);
    assert_eq!(sync.peers.len(), 4);
    assert!(!sync
        .peers
        .contains_key("00000000-0000-4000-8000-0000000000aa"));

    // Принятое удалённое состояние не создаёт dirty; локальное изменение → rev+1.
    sync.note_local_change();
    assert!(sync.dirty);
    assert_eq!(sync.local_rev, 6);
    assert_eq!(sync.max_seen_rev, 6);
    sync.dirty = false;

    // После приёма remote и локального изменения локальный rev = remote.rev + 1.
    let remote = state_packet("peer-next", 10, 0.4, None);
    assert!(sync
        .handle_packet(Packet::State(remote), now, &local)
        .is_some());
    assert_eq!(sync.local_rev, 10);
    assert!(!sync.dirty);
    sync.note_local_change();
    assert_eq!(sync.local_rev, 11);
    assert_eq!(sync.max_seen_rev, 11);
    assert!(sync.dirty);

    // Bye удаляет peer, но не меняет часы; свой bye игнорируется.
    let bye = Packet::Bye(ByePacket {
        v: PROTOCOL_VERSION,
        device_id: "peer-high".to_string(),
    });
    assert!(sync.handle_packet(bye, now, &local).is_none());
    assert!(!sync.peers.contains_key("peer-high"));
    assert_eq!(sync.local_rev, 11);
    let own_bye = Packet::Bye(ByePacket {
        v: PROTOCOL_VERSION,
        device_id: "00000000-0000-4000-8000-0000000000aa".to_string(),
    });
    assert!(sync.handle_packet(own_bye, now, &local).is_none());
}

#[test]
fn equal_state_does_not_set_dirty_or_trigger_reject_resend() {
    let mut sync = LanSync::without_transport("00000000-0000-4000-8000-0000000000ff");
    let now = Duration::ZERO;
    let local = default_local();
    // rev 0, id peer < own id, payload совпадает → отклонено, но не отличается.
    let mut remote = state_packet(
        "00000000-0000-4000-8000-000000000001",
        0,
        0.8,
        existing_playback(),
    );
    remote.equalizer = local.equalizer.clone();
    assert!(sync
        .handle_packet(Packet::State(remote.clone()), now, &local)
        .is_none());
    // Первый пакет от нового peer всё равно требует немедленного ответа;
    // для проверки «payload совпадает» сбрасываем флаг.
    assert!(sync.immediate_send);
    sync.immediate_send = false;
    // Повтор с тем же payload не требует ответа.
    assert!(sync
        .handle_packet(Packet::State(remote.clone()), now, &local)
        .is_none());
    assert!(!sync.immediate_send);
    // Тот же rev, но payload отличается → нужна немедленная отправка.
    let mut active_remote = remote.clone();
    active_remote.active_device_id = Some("00000000-0000-4000-8000-0000000000ff".to_string());
    assert!(sync
        .handle_packet(Packet::State(active_remote), now, &local)
        .is_none());
    assert!(sync.immediate_send);
    sync.immediate_send = false;
    remote.volume = 0.25;
    assert!(sync
        .handle_packet(Packet::State(remote), now, &local)
        .is_none());
    assert!(sync.immediate_send);
}

fn existing_playback() -> Option<PlaybackPacket> {
    Some(PlaybackPacket {
        station: Some("medved".to_string()),
        quality: "320".to_string(),
        playing: true,
    })
}

#[test]
fn dirty_sends_are_throttled_and_heartbeat_runs_every_two_seconds() {
    let (receiver, receiver_addr) = test_transport(Vec::new());
    let (sender_transport, _) = test_transport(vec![receiver_addr]);
    let mut sync = LanSync::with_transport(
        Identity::test_instance("device-a", "Linux · a", "linux"),
        Some(sender_transport),
    );
    let local = default_local();
    let t0 = Duration::ZERO;

    // Startup: сразу state rev 0.
    sync.flush(t0, &local);
    let first = recv_one(&receiver.socket).unwrap();
    match first {
        Packet::State(state) => {
            assert_eq!(state.rev, 0);
            assert_eq!(state.device_id, "device-a");
        }
        Packet::Bye(_) => panic!("unexpected bye"),
    }

    // Грязное изменение в пределах 40 мс не отправляется (throttle).
    sync.note_local_change();
    sync.flush(t0 + Duration::from_millis(10), &local);
    assert!(recv_one(&receiver.socket).is_none());
    sync.flush(t0 + Duration::from_millis(39), &local);
    assert!(recv_one(&receiver.socket).is_none());

    // Trailing edge: через 40 мс уходит актуальный state.
    sync.flush(t0 + Duration::from_millis(40), &local);
    let throttled = recv_one(&receiver.socket).unwrap();
    match throttled {
        Packet::State(state) => assert_eq!(state.rev, 1),
        Packet::Bye(_) => panic!("unexpected bye"),
    }

    // Ещё одно изменение сразу после отправки ждёт следующий слот.
    sync.note_local_change();
    sync.flush(t0 + Duration::from_millis(50), &local);
    assert!(recv_one(&receiver.socket).is_none());
    sync.flush(t0 + Duration::from_millis(80), &local);
    match recv_one(&receiver.socket).unwrap() {
        Packet::State(state) => assert_eq!(state.rev, 2),
        Packet::Bye(_) => panic!("unexpected bye"),
    }

    // Heartbeat через 2 секунды без изменений (rev не меняется).
    sync.flush(
        t0 + Duration::from_millis(80) + Duration::from_secs(2),
        &local,
    );
    match recv_one(&receiver.socket).unwrap() {
        Packet::State(state) => assert_eq!(state.rev, 2),
        Packet::Bye(_) => panic!("unexpected bye"),
    }
}

#[test]
fn loopback_two_instances_sync_peers_and_bye() {
    let (transport_a, addr_a) = test_transport(Vec::new());
    let (transport_b, addr_b) = test_transport(Vec::new());
    let mut a_transport = transport_a;
    a_transport.destinations = vec![addr_b];
    let mut b_transport = transport_b;
    b_transport.destinations = vec![addr_a];
    // Отдельные приёмники для наблюдения за пакетами не нужны: каждый
    // экземпляр шлёт напрямую на сокет другого.
    let id_a = "11111111-1111-4111-8111-111111111111";
    let id_b = "22222222-2222-4222-8222-222222222222";
    let mut a = LanSync::with_transport(
        Identity::test_instance(id_a, "Linux · a", "linux"),
        Some(a_transport),
    );
    let mut b = LanSync::with_transport(
        Identity::test_instance(id_b, "Linux · b", "linux"),
        Some(b_transport),
    );
    let mut local_a = default_local();
    let mut local_b = LocalState {
        active_device_id: None,
        volume: 0.2,
        muted: false,
        playback: Some(PlaybackPacket::stopped()),
        equalizer: EqualizerPacket::default(),
        now_playing: None,
    }
    .normalized();
    let t0 = Duration::ZERO;

    // Startup: A отправляет rev 0; B видит нового peer и тоже отвечает.
    a.flush(t0, &local_a);
    let accepted_b = poll_until(&mut b, t0, &local_b, |b| b.peers.contains_key(id_a));
    assert!(b.peers.contains_key(id_a));
    assert!(accepted_b.is_empty()); // id_b > id_a при равном rev
    b.flush(t0, &local_b);
    let accepted_a = poll_until(&mut a, t0, &local_a, |a| a.peers.contains_key(id_b));
    assert_eq!(accepted_a.len(), 1);
    assert_eq!(accepted_a[0].device_id, id_b);
    assert!(a.peers.len() == 1 && b.peers.len() == 1);
    assert!(a.online_peers().iter().any(|peer| peer.device_id == id_b));

    // A меняет станцию/громкость/эквалайзер → B принимает и применяет.
    local_a.volume = 0.65;
    local_a.playback = Some(PlaybackPacket {
        station: Some("zoomer".to_string()),
        quality: "320".to_string(),
        playing: true,
    });
    local_a.equalizer = EqualizerPacket {
        enabled: true,
        gains: vec![7.0, 6.0, 4.5, 2.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
        preamp_db: -2.0,
        preset: "Bass Boost".to_string(),
    }
    .normalized();
    a.note_local_change();
    a.flush(t0 + Duration::from_millis(50), &local_a);
    let accepted_b = poll_until(&mut b, t0 + Duration::from_millis(50), &local_b, |b| {
        b.peers.get(id_a).is_some_and(|peer| peer.rev == 1)
    });
    assert_eq!(accepted_b.len(), 1);
    let remote = accepted_b[0].clone();
    assert_eq!(remote.rev, 1);
    assert_eq!(remote.volume, 0.65);
    assert_eq!(
        remote.playback.as_ref().unwrap().station.as_deref(),
        Some("zoomer")
    );
    assert_eq!(remote.equalizer.gains[0], 7.0);
    local_b.volume = remote.volume;
    local_b.playback = remote.playback.clone();
    local_b.equalizer = remote.equalizer.clone();

    // B двигает ползунок → A принимает (rev > 1).
    local_b.volume = 0.35;
    local_b.equalizer.gains[0] = 3.0;
    local_b.equalizer.preset = "Custom".to_string();
    b.note_local_change();
    b.flush(t0 + Duration::from_millis(100), &local_b);
    let accepted_a = poll_until(&mut a, t0 + Duration::from_millis(100), &local_a, |a| {
        a.peers.get(id_b).is_some_and(|peer| peer.rev == 2)
    });
    assert_eq!(accepted_a.len(), 1);
    let remote = &accepted_a[0];
    assert_eq!(remote.device_id, id_b);
    assert_eq!(remote.rev, 2);
    assert_eq!(remote.volume, 0.35);
    assert_eq!(remote.equalizer.gains[0], 3.0);
    assert_eq!(remote.equalizer.preset, "Custom");

    // Bye удаляет peer сразу, таймаут >6 с тоже.
    b.shutdown();
    let bye_result = poll_until(&mut a, t0 + Duration::from_millis(120), &local_a, |a| {
        !a.peers.contains_key(id_b)
    });
    assert!(bye_result.is_empty());
    assert!(a.online_peers().is_empty());
    assert!(b.peers.contains_key(id_a));

    a.flush(t0 + Duration::from_millis(130), &local_a);
    poll_until(&mut b, t0 + Duration::from_millis(130), &local_b, |b| {
        b.peers
            .get(id_a)
            .is_some_and(|peer| peer.last_seen == t0 + Duration::from_millis(130))
    });
    assert!(b.peers.contains_key(id_a));
    b.poll(
        t0 + Duration::from_millis(130) + PEER_TIMEOUT + Duration::from_millis(1),
        &local_b,
    );
    assert!(b.online_peers().is_empty());
}

#[test]
fn loopback_active_device_transfer_and_remote_control() {
    let (transport_a, addr_a) = test_transport(Vec::new());
    let (transport_b, addr_b) = test_transport(Vec::new());
    let mut a_transport = transport_a;
    a_transport.destinations = vec![addr_b];
    let mut b_transport = transport_b;
    b_transport.destinations = vec![addr_a];
    let id_a = "11111111-1111-4111-8111-111111111111";
    let id_b = "22222222-2222-4222-8222-222222222222";
    let mut a = LanSync::with_transport(
        Identity::test_instance(id_a, "Linux · a", "linux"),
        Some(a_transport),
    );
    let mut b = LanSync::with_transport(
        Identity::test_instance(id_b, "Linux · b", "linux"),
        Some(b_transport),
    );
    let active_a = Some(id_a.to_string());
    let active_b = Some(id_b.to_string());
    let playing = Some(PlaybackPacket {
        station: Some("medved".to_string()),
        quality: "320".to_string(),
        playing: true,
    });
    let mut local_a = LocalState {
        active_device_id: active_a.clone(),
        volume: 0.8,
        muted: false,
        playback: playing.clone(),
        equalizer: EqualizerPacket::default(),
        now_playing: None,
    }
    .normalized();
    let mut local_b = LocalState {
        active_device_id: active_a.clone(),
        volume: 0.8,
        muted: false,
        playback: playing.clone(),
        equalizer: EqualizerPacket::default(),
        now_playing: None,
    }
    .normalized();
    let t0 = Duration::ZERO;

    // Знакомство и начальный state: A — активное устройство.
    a.flush(t0, &local_a);
    poll_until(&mut b, t0, &local_b, |b| b.peers.contains_key(id_a));
    b.flush(t0, &local_b);
    let accepted_a = poll_until(&mut a, t0, &local_a, |a| a.peers.contains_key(id_b));
    if let Some(remote) = accepted_a.last() {
        assert_eq!(remote.active_device_id, active_a);
        assert_eq!(remote.device_id, id_b);
    }
    assert!(a.online_peers().iter().any(|p| p.device_id == id_b));
    assert!(b.online_peers().iter().any(|p| p.device_id == id_a));

    // B — пульт: меняет станцию, не забирая владение (active остаётся A).
    local_b.playback = Some(PlaybackPacket {
        station: Some("zoomer".to_string()),
        quality: "320".to_string(),
        playing: true,
    });
    b.note_local_change();
    b.flush(t0 + Duration::from_millis(50), &local_b);
    let accepted_a = poll_until(&mut a, t0 + Duration::from_millis(50), &local_a, |a| {
        a.peers.get(id_b).is_some_and(|peer| peer.rev == 1)
    });
    assert_eq!(accepted_a.len(), 1);
    let remote_a = accepted_a[0].clone();
    assert_eq!(remote_a.device_id, id_b);
    assert_eq!(remote_a.active_device_id, active_a);
    assert_eq!(
        remote_a.playback.as_ref().unwrap().station.as_deref(),
        Some("zoomer")
    );
    assert_eq!(remote_a.rev, 1);
    local_a.playback = remote_a.playback.clone();

    // A переносит воспроизведение на B: activeDeviceId = id_b.
    local_a.active_device_id = active_b.clone();
    a.note_local_change();
    a.flush(t0 + Duration::from_millis(100), &local_a);
    let accepted_b = poll_until(&mut b, t0 + Duration::from_millis(100), &local_b, |b| {
        b.peers.get(id_a).is_some_and(|peer| peer.rev == 2)
    });
    assert_eq!(accepted_b.len(), 1);
    let remote_b = accepted_b[0].clone();
    assert_eq!(remote_b.device_id, id_a);
    assert_eq!(remote_b.active_device_id, active_b);
    assert_eq!(remote_b.rev, 2);
    assert_eq!(
        remote_b.playback.as_ref().unwrap().station.as_deref(),
        Some("zoomer")
    );
    local_b.active_device_id = remote_b.active_device_id.clone();

    // Теперь B — активное устройство и ставит эфир на паузу; A принимает.
    local_b.playback = Some(PlaybackPacket {
        station: Some("zoomer".to_string()),
        quality: "320".to_string(),
        playing: false,
    });
    b.note_local_change();
    b.flush(t0 + Duration::from_millis(150), &local_b);
    let accepted_a = poll_until(&mut a, t0 + Duration::from_millis(150), &local_a, |a| {
        a.peers.get(id_b).is_some_and(|peer| peer.rev == 3)
    });
    assert_eq!(accepted_a.len(), 1);
    let remote_a = &accepted_a[0];
    assert_eq!(remote_a.active_device_id, active_b);
    assert_eq!(
        remote_a.playback.as_ref().map(|playback| playback.playing),
        Some(false)
    );
    assert_eq!(remote_a.rev, 3);
}

#[test]
fn state_metadata_roundtrip_filtering_and_old_packet_compatibility() {
    // Default fields are still encoded explicitly.
    let default_state = state_packet("peer-defaults", 1, 0.5, None);
    let default_text = String::from_utf8(encode_packet(&Packet::State(default_state))).unwrap();
    let default_value: serde_json::Value = serde_json::from_str(&default_text).unwrap();
    assert_eq!(default_value["addresses"], serde_json::json!([]));
    assert_eq!(default_value["listenPort"], 47820);

    // Old v2 state packets without transport metadata still decode.
    let old_text = "{\
        \"v\":2,\"type\":\"state\",\"deviceId\":\"old-peer\",\"rev\":7,\
        \"volume\":0.5,\"muted\":false,\"playback\":null,\
        \"equalizer\":{\"enabled\":false,\"gains\":[0,0,0,0,0,0,0,0,0,0],\
        \"preampDb\":0,\"preset\":\"Flat\"}}";
    let old = decode(old_text).unwrap();
    match old {
        Packet::State(state) => {
            assert_eq!(state.device_id, "old-peer");
            assert_eq!(state.rev, 7);
            assert!(state.addresses.is_empty());
            assert_eq!(state.listen_port, SYNC_PORT);
        }
        Packet::Bye(_) => panic!("expected state"),
    }

    // Addresses are trimmed, validated, deduplicated in order and capped.
    let addresses_text = "{\
        \"v\":2,\"type\":\"state\",\"deviceId\":\"peer-addr\",\"rev\":1,\
        \"addresses\":[\" 192.168.1.10 \",\"127.0.0.1\",\"0.0.0.0\",\
        \"1.2.3.4/24\",\"not-ip\",\"224.0.0.1\",\"255.255.255.255\",\
        \"192.168.1.10\",\"10.0.0.2\",\"8.8.8.8\",\"172.16.0.1\",\
        \"172.16.0.2\",\"172.16.0.3\",\"172.16.0.4\",\"172.16.0.5\",\
        \"172.16.0.6\",\"172.16.0.7\"],\"listenPort\":50123}";
    match decode(addresses_text).unwrap() {
        Packet::State(state) => {
            assert_eq!(
                state.addresses,
                vec![
                    "192.168.1.10",
                    "10.0.0.2",
                    "8.8.8.8",
                    "172.16.0.1",
                    "172.16.0.2",
                    "172.16.0.3",
                    "172.16.0.4",
                    "172.16.0.5",
                ]
            );
            assert_eq!(state.listen_port, 50123);
            let encoded = encode_packet(&Packet::State(state.clone()));
            assert_eq!(decode_packet(&encoded), Some(Packet::State(state)));
        }
        Packet::Bye(_) => panic!("expected state"),
    }

    // Non-array / non-string addresses are safely ignored.
    let weird_addresses = decode(
        "{\"v\":2,\"type\":\"state\",\"deviceId\":\"peer-weird\",\"rev\":1,\
         \"addresses\":[123,null,\" 10.1.2.3 \"],\"listenPort\":40000}",
    )
    .unwrap();
    match weird_addresses {
        Packet::State(state) => {
            assert_eq!(state.addresses, vec!["10.1.2.3"]);
            assert_eq!(state.listen_port, 40000);
        }
        Packet::Bye(_) => panic!("expected state"),
    }
    match decode(
        "{\"v\":2,\"type\":\"state\",\"deviceId\":\"peer-weird\",\"rev\":1,\
         \"addresses\":\"oops\"}",
    )
    .unwrap()
    {
        Packet::State(state) => assert!(state.addresses.is_empty()),
        Packet::Bye(_) => panic!("expected state"),
    }

    // Invalid or missing listenPort falls back to the default.
    for (raw_port, expected) in [
        ("0", 47820),
        ("70000", 47820),
        ("-5", 47820),
        ("\"1234\"", 47820),
        ("null", 47820),
        ("50000", 50000),
        ("65535", 65535),
    ] {
        let text = format!(
            "{{\"v\":2,\"type\":\"state\",\"deviceId\":\"peer-port\",\
             \"rev\":1,\"listenPort\":{raw_port}}}"
        );
        match decode(&text).unwrap() {
            Packet::State(state) => assert_eq!(state.listen_port, expected, "{raw_port}"),
            Packet::Bye(_) => panic!("expected state"),
        }
    }
}

#[test]
fn transport_metadata_does_not_affect_payload_equality_or_echoes() {
    let local = default_local();
    let mut remote = state_packet(
        "00000000-0000-4000-8000-000000000001",
        0,
        0.8,
        existing_playback(),
    );
    remote.equalizer = local.equalizer.clone();
    remote.addresses = vec!["192.168.1.77".to_string()];
    remote.listen_port = 50001;
    assert!(state_matches_local(&remote, &local));

    let mut sync = LanSync::without_transport("00000000-0000-4000-8000-0000000000ff");
    let now = Duration::ZERO;
    assert!(sync
        .handle_packet(Packet::State(remote.clone()), now, &local)
        .is_none());
    assert!(sync.immediate_send);
    sync.immediate_send = false;
    remote.addresses = vec!["10.0.0.99".to_string()];
    remote.listen_port = 50002;
    assert!(sync
        .handle_packet(Packet::State(remote), now, &local)
        .is_none());
    assert!(!sync.dirty);
    assert!(!sync.immediate_send);
}

#[test]
fn lan_interface_discovery_helpers_filter_virtual_and_prefer_private() {
    assert_eq!(
        directed_broadcast(
            Ipv4Addr::new(192, 168, 1, 42),
            Ipv4Addr::new(255, 255, 255, 0)
        ),
        Some(Ipv4Addr::new(192, 168, 1, 255))
    );
    assert_eq!(
        directed_broadcast(Ipv4Addr::new(10, 1, 2, 3), Ipv4Addr::new(255, 255, 0, 0)),
        Some(Ipv4Addr::new(10, 1, 255, 255))
    );
    assert_eq!(
        directed_broadcast(Ipv4Addr::new(10, 1, 2, 3), Ipv4Addr::new(255, 0, 255, 0)),
        None
    );
    assert_eq!(
        directed_broadcast(
            Ipv4Addr::new(10, 1, 2, 3),
            Ipv4Addr::new(255, 255, 255, 255)
        ),
        None
    );
    assert_eq!(
        directed_broadcast(Ipv4Addr::new(10, 1, 2, 3), Ipv4Addr::UNSPECIFIED),
        None
    );

    for virtual_name in [
        "lo",
        "lo0",
        "utun0",
        "tun0",
        "tap0",
        "wg0",
        "ppp0",
        "ipsec0",
        "tailscale0",
        "zt123",
        "docker0",
        "veth12",
        "vEthernet (WSL)",
        "WireGuard Tunnel",
        "OpenVPN TAP-Windows6",
    ] {
        assert!(
            is_virtual_interface_name(virtual_name),
            "{virtual_name} should be virtual"
        );
    }
    for physical_name in ["eth0", "enp3s0", "wlan0", "en0", "Ethernet", "Wi-Fi"] {
        assert!(
            !is_virtual_interface_name(physical_name),
            "{physical_name} should be physical"
        );
    }

    let private = classify_lan_interface(
        "eth0",
        Ipv4Addr::new(192, 168, 1, 10),
        Ipv4Addr::new(255, 255, 255, 0),
    )
    .unwrap();
    assert!(private.is_private);
    assert_eq!(private.broadcast, Some(Ipv4Addr::new(192, 168, 1, 255)));
    assert!(classify_lan_interface(
        "wg0",
        Ipv4Addr::new(192, 168, 1, 11),
        Ipv4Addr::new(255, 255, 255, 0)
    )
    .is_none());
    assert!(
        classify_lan_interface("lo", Ipv4Addr::LOCALHOST, Ipv4Addr::new(255, 0, 0, 0)).is_none()
    );
    assert!(classify_lan_interface(
        "eth1",
        Ipv4Addr::new(169, 254, 1, 2),
        Ipv4Addr::new(255, 255, 0, 0)
    )
    .is_none());

    let public = classify_lan_interface(
        "eth2",
        Ipv4Addr::new(8, 8, 8, 8),
        Ipv4Addr::new(255, 255, 255, 0),
    )
    .unwrap();
    assert!(!public.is_private);
    let ordered = order_lan_interfaces(vec![
        public,
        private,
        LanInterface {
            ip: Ipv4Addr::new(192, 168, 1, 10),
            netmask: Ipv4Addr::new(255, 255, 255, 0),
            broadcast: None,
            is_private: true,
        },
        LanInterface {
            ip: Ipv4Addr::new(10, 0, 0, 5),
            netmask: Ipv4Addr::new(255, 255, 255, 0),
            broadcast: None,
            is_private: true,
        },
    ]);
    assert_eq!(ordered.len(), 3);
    assert_eq!(ordered[0].ip, Ipv4Addr::new(10, 0, 0, 5));
    assert_eq!(ordered[1].ip, Ipv4Addr::new(192, 168, 1, 10));
    assert_eq!(ordered[2].ip, Ipv4Addr::new(8, 8, 8, 8));
}

#[test]
fn loopback_direct_unicast_works_without_multicast_destinations() {
    let (transport_a, addr_a) = test_transport(Vec::new());
    let (transport_b, addr_b) = test_transport(Vec::new());
    let mut a_transport = transport_a;
    a_transport.destinations = vec![addr_b];
    let mut b_transport = transport_b;
    b_transport.destinations = vec![addr_a];
    let id_a = "11111111-1111-4111-8111-111111111111";
    let id_b = "22222222-2222-4222-8222-222222222222";
    let mut a = LanSync::with_transport(
        Identity::test_instance(id_a, "Linux · a", "linux"),
        Some(a_transport),
    );
    let mut b = LanSync::with_transport(
        Identity::test_instance(id_b, "Linux · b", "linux"),
        Some(b_transport),
    );
    let local_a = default_local();
    let local_b = default_local();
    let t0 = Duration::ZERO;

    a.flush(t0, &local_a);
    poll_until(&mut b, t0, &local_b, |b| b.known_peers.contains_key(id_a));
    b.flush(t0, &local_b);
    poll_until(&mut a, t0, &local_a, |a| a.known_peers.contains_key(id_b));
    assert!(a.known_peers.contains_key(id_b));
    assert!(b.known_peers.contains_key(id_a));

    // Simulate absence of multicast/broadcast: only direct unicast remains.
    a.transport.as_mut().unwrap().destinations.clear();
    b.transport.as_mut().unwrap().destinations.clear();

    let mut local_changed = local_a.clone();
    local_changed.volume = 0.33;
    a.note_local_change();
    a.flush(t0 + Duration::from_millis(50), &local_changed);
    let accepted_b = poll_until(&mut b, t0 + Duration::from_millis(50), &local_b, |b| {
        b.peers.get(id_a).is_some_and(|peer| peer.rev == 1)
    });
    assert_eq!(accepted_b.len(), 1);
    assert_eq!(accepted_b[0].device_id, id_a);
    assert_eq!(accepted_b[0].rev, 1);
    assert_eq!(accepted_b[0].volume, 0.33);

    let mut local_b_changed = local_b.clone();
    local_b_changed.volume = 0.66;
    b.note_local_change();
    b.flush(t0 + Duration::from_millis(100), &local_b_changed);
    let accepted_a = poll_until(&mut a, t0 + Duration::from_millis(100), &local_a, |a| {
        a.peers.get(id_b).is_some_and(|peer| peer.rev == 2)
    });
    assert_eq!(accepted_a.len(), 1);
    assert_eq!(accepted_a[0].device_id, id_b);
    assert_eq!(accepted_a[0].rev, 2);
    assert_eq!(accepted_a[0].volume, 0.66);
}

#[test]
fn loopback_direct_unicast_uses_learned_source_and_advertised_port() {
    let (transport_a, _addr_a) = test_transport(Vec::new());
    let (transport_b, addr_b) = test_transport(Vec::new());
    let id_a = "22222222-2222-4222-8222-222222222222";
    let id_b = "11111111-1111-4111-8111-111111111111";
    let mut a = LanSync::with_transport(
        Identity::test_instance(id_a, "Linux · a", "linux"),
        Some(transport_a),
    );
    let mut b = LanSync::with_transport(
        Identity::test_instance(id_b, "Linux · b", "linux"),
        Some(transport_b),
    );
    let local_a = default_local();
    let local_b = default_local();
    let t0 = Duration::ZERO;

    // B's state advertises addr_b.port(); pretend it arrived from a
    // different source port on loopback, as with per-interface senders.
    let mut b_state = state_packet(id_b, 0, 0.8, existing_playback());
    b_state.listen_port = addr_b.port();
    a.handle_packet_from(
        Packet::State(b_state),
        Some("127.0.0.1:9".parse().unwrap()),
        t0,
        &local_a,
    );
    assert!(a.known_peers.contains_key(id_b));

    a.flush(t0, &local_a);
    let accepted_b = poll_until(&mut b, t0, &local_b, |b| b.peers.contains_key(id_a));
    assert_eq!(accepted_b.len(), 1);
    assert_eq!(accepted_b[0].device_id, id_a);
}

#[test]
fn unicast_targets_include_advertised_addresses_and_listen_port() {
    let mut sync = LanSync::without_transport("11111111-1111-4111-8111-111111111111");
    let local = default_local();
    let now = Duration::ZERO;
    let state = decode(
        "{\"v\":2,\"type\":\"state\",\"deviceId\":\"peer-remote\",\"rev\":1,\
         \"addresses\":[\"192.168.1.50\",\"10.0.0.7\"],\"listenPort\":50123}",
    )
    .unwrap();
    sync.handle_packet_from(
        Packet::State(match state {
            Packet::State(state) => state,
            Packet::Bye(_) => unreachable!(),
        }),
        Some("192.168.1.77:45678".parse().unwrap()),
        now,
        &local,
    );
    let targets = sync.unicast_destinations();
    for expected in [
        "192.168.1.50:50123",
        "10.0.0.7:50123",
        "192.168.1.77:50123",
        "192.168.1.77:45678",
    ] {
        let expected: SocketAddr = expected.parse().unwrap();
        assert!(
            targets.contains(&expected),
            "missing {expected} in {targets:?}"
        );
    }
}

fn temp_test_path(name: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!(
        "radio-medved-lan-sync-test-{}-{name}",
        std::process::id()
    ));
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(&dir).unwrap();
    dir.join(PEERS_FILE_NAME)
}

#[test]
fn persisted_peers_roundtrip_prune_and_bounded() {
    let path = temp_test_path("roundtrip");
    let now_ms = 1_800_000_000_000_i64;
    let mut peers = HashMap::new();
    for index in 0..20_i64 {
        let device_id = format!("peer-{index:02}");
        peers.insert(
            device_id.clone(),
            KnownPeer {
                device_id,
                device_name: format!("Peer {index}\u{0007}"),
                addresses: vec![
                    Ipv4Addr::new(192, 168, 1, 10),
                    Ipv4Addr::LOCALHOST,
                    Ipv4Addr::new(192, 168, 1, 10),
                    Ipv4Addr::new(10, 0, 0, 5),
                ],
                port: if index == 0 { 0 } else { 50000 + index as u16 },
                source: None,
                last_seen_ms: now_ms - index * 1000,
            },
        );
    }
    peers.insert(
        "peer-old".to_string(),
        KnownPeer {
            device_id: "peer-old".to_string(),
            device_name: "Old".to_string(),
            addresses: vec![Ipv4Addr::new(192, 168, 1, 99)],
            port: 47820,
            source: None,
            last_seen_ms: now_ms - PEER_RETENTION_MS - 1,
        },
    );

    save_persisted_peers(&path, &peers, now_ms);
    let value: serde_json::Value = serde_json::from_slice(&fs::read(&path).unwrap()).unwrap();
    let records = value.as_array().unwrap();
    assert_eq!(records.len(), MAX_PERSISTED_PEERS);
    assert_eq!(records[0]["deviceId"], "peer-00");
    assert_eq!(records[0]["port"], 47820);
    assert_eq!(records[0]["lastSeen"], now_ms);
    assert_eq!(records[0]["name"], "Peer 0");

    let loaded = load_persisted_peers(&path, now_ms);
    assert_eq!(loaded.len(), MAX_PERSISTED_PEERS);
    assert!(!loaded.contains_key("peer-old"));
    assert!(!loaded.contains_key("peer-19"));
    let newest = loaded.get("peer-00").unwrap();
    assert_eq!(
        newest.addresses,
        vec![Ipv4Addr::new(192, 168, 1, 10), Ipv4Addr::new(10, 0, 0, 5)]
    );
    assert_eq!(newest.port, 47820);
    assert_eq!(newest.device_name, "Peer 0");
    assert_eq!(newest.last_seen_ms, now_ms);

    let bad_path = temp_test_path("bad-json");
    fs::write(&bad_path, b"not json").unwrap();
    assert!(load_persisted_peers(&bad_path, now_ms).is_empty());
    let _ = fs::remove_dir_all(path.parent().unwrap());
    let _ = fs::remove_dir_all(bad_path.parent().unwrap());
}

#[test]
fn persistence_updates_on_packets_loads_peers_and_removes_on_bye() {
    let path = temp_test_path("lifecycle");
    let now_ms = unix_now_ms();
    let mut seed = HashMap::new();
    seed.insert(
        "peer-remote".to_string(),
        KnownPeer {
            device_id: "peer-remote".to_string(),
            device_name: "Remote".to_string(),
            addresses: vec![Ipv4Addr::new(192, 168, 50, 10)],
            port: 50000,
            source: None,
            last_seen_ms: now_ms,
        },
    );
    save_persisted_peers(&path, &seed, now_ms);

    let (transport, _addr) = test_transport(Vec::new());
    let mut sync = LanSync::with_transport_and_store(
        Identity::test_instance(
            "11111111-1111-4111-8111-111111111111",
            "Linux · self",
            "linux",
        ),
        Some(transport),
        path.clone(),
    );
    assert!(sync.known_peers.contains_key("peer-remote"));
    assert!(sync
        .unicast_destinations()
        .contains(&"192.168.50.10:50000".parse().unwrap()));
    let local = default_local();
    let t0 = Duration::ZERO;
    // Startup flush sends hello to persisted peers even with no static
    // destinations/discovery.
    sync.flush(t0, &local);

    let incoming = decode(
        "{\"v\":2,\"type\":\"state\",\"deviceId\":\"peer-remote\",\"rev\":1,\
         \"deviceName\":\"Remote\",\"addresses\":[\"192.168.50.11\"],\
         \"listenPort\":50111}",
    )
    .unwrap();
    sync.handle_packet_from(
        incoming,
        Some("192.168.50.12:44444".parse().unwrap()),
        t0,
        &local,
    );
    let reloaded = load_persisted_peers(&path, unix_now_ms());
    let updated = reloaded.get("peer-remote").unwrap();
    assert_eq!(
        updated.addresses,
        vec![
            Ipv4Addr::new(192, 168, 50, 11),
            Ipv4Addr::new(192, 168, 50, 12),
        ]
    );
    assert_eq!(updated.port, 50111);

    let bye = Packet::Bye(ByePacket {
        v: PROTOCOL_VERSION,
        device_id: "peer-remote".to_string(),
    });
    sync.handle_packet(bye, t0, &local);
    assert!(!sync.known_peers.contains_key("peer-remote"));
    let after_bye = load_persisted_peers(&path, unix_now_ms());
    assert!(!after_bye.contains_key("peer-remote"));
    assert!(!sync.peers.contains_key("peer-remote"));
    let _ = fs::remove_dir_all(path.parent().unwrap());
}
