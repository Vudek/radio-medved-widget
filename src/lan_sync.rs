//! LAN Sync v2: синхронизация состояния и выбор активного устройства
//! воспроизведения между экземплярами Radio Medved в локальной сети
//! (UDP multicast/broadcast на порту 47820).
//!
//! Протокол описан в `docs/LAN_SYNC.md`. Модуль отвечает за транспорт,
//! идентификацию устройства, нормализацию пакетов, таблицу peer'ов и
//! Lamport-часы; применение состояния к плееру живёт в `Controller`.

use std::collections::HashMap;
use std::fs;
use std::hash::{BuildHasher, Hash, Hasher};
use std::io;
use std::net::{Ipv4Addr, SocketAddr, SocketAddrV4, UdpSocket};
use std::path::PathBuf;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use serde::{Deserialize, Deserializer, Serialize};
use socket2::{Domain, Protocol, Socket, Type};

use crate::equalizer::{
    EqualizerSettings, EQ_MAX_DB, EQ_MIN_DB, EQ_PREAMP_MAX_DB, EQ_PREAMP_MIN_DB,
};

pub const SYNC_PORT: u16 = 47820;
pub const MULTICAST_GROUP: Ipv4Addr = Ipv4Addr::new(239, 255, 77, 77);
pub const BROADCAST_ADDR: Ipv4Addr = Ipv4Addr::new(255, 255, 255, 255);
pub const PROTOCOL_VERSION: u32 = 2;
pub const PEER_TIMEOUT: Duration = Duration::from_secs(6);
pub const HEARTBEAT_INTERVAL: Duration = Duration::from_secs(2);
pub const DIRTY_THROTTLE: Duration = Duration::from_millis(40);
const DEVICE_NAME_MAX: usize = 48;
const PACKET_BUF_SIZE: usize = 4096;
const KNOWN_PRESETS: [&str; 10] = [
    "Flat",
    "Bass Boost",
    "Club",
    "Electronic",
    "Pop",
    "Rock",
    "Vocal",
    "Acoustic",
    "Lo-fi",
    "Custom",
];

/// Один UDP-пакет протокола LAN Sync v2.
#[allow(clippy::large_enum_variant)]
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "type")]
pub enum Packet {
    #[serde(rename = "state")]
    State(StatePacket),
    #[serde(rename = "bye")]
    Bye(ByePacket),
}

/// Полезная нагрузка state-пакета (поля соответствуют `docs/LAN_SYNC.md`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StatePacket {
    #[serde(default)]
    pub v: u32,
    pub device_id: String,
    #[serde(default)]
    pub device_name: String,
    #[serde(default)]
    pub platform: String,
    #[serde(default)]
    pub rev: u64,
    #[serde(default)]
    pub sent_at: i64,
    /// `deviceId` устройства, которое сейчас отвечает за звук эфира, либо
    /// `None` (JSON `null`). Сравнивается как непрозрачная строка.
    #[serde(default)]
    pub active_device_id: Option<String>,
    #[serde(default = "default_volume")]
    pub volume: f32,
    #[serde(default)]
    pub muted: bool,
    #[serde(default)]
    pub playback: Option<PlaybackPacket>,
    #[serde(default, deserialize_with = "deserialize_null_default")]
    pub equalizer: EqualizerPacket,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub now_playing: Option<NowPlayingPacket>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PlaybackPacket {
    #[serde(default)]
    pub station: Option<String>,
    #[serde(default = "default_quality")]
    pub quality: String,
    #[serde(default)]
    pub playing: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct EqualizerPacket {
    #[serde(default)]
    pub enabled: bool,
    #[serde(default)]
    pub gains: Vec<f32>,
    #[serde(default)]
    pub preamp_db: f32,
    #[serde(default = "default_preset")]
    pub preset: String,
}

impl Default for EqualizerPacket {
    fn default() -> Self {
        Self {
            enabled: false,
            gains: vec![0.0; 10],
            preamp_db: 0.0,
            preset: default_preset(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct NowPlayingPacket {
    #[serde(default)]
    pub title: String,
    #[serde(default)]
    pub artist: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ByePacket {
    #[serde(default)]
    pub v: u32,
    pub device_id: String,
}

/// Локальный снимок синхронизируемого состояния (то, что уходит в эфир).
#[derive(Debug, Clone, PartialEq)]
pub struct LocalState {
    pub active_device_id: Option<String>,
    pub volume: f32,
    pub muted: bool,
    pub playback: Option<PlaybackPacket>,
    pub equalizer: EqualizerPacket,
    pub now_playing: Option<NowPlayingPacket>,
}

impl LocalState {
    pub fn normalized(&self) -> Self {
        Self {
            active_device_id: normalize_active_device_id(self.active_device_id.as_deref()),
            volume: normalize_volume(self.volume),
            muted: self.muted,
            playback: self.playback.clone().map(PlaybackPacket::normalized),
            equalizer: self.equalizer.clone().normalized(),
            now_playing: self.now_playing.clone().map(NowPlayingPacket::sanitized),
        }
    }
}

/// Информация о найденном устройстве для списка устройств в UI.
#[derive(Debug, Clone, PartialEq)]
pub struct PeerInfo {
    pub device_id: String,
    pub device_name: String,
    pub platform: String,
    pub rev: u64,
    pub now_playing: Option<NowPlayingPacket>,
    pub last_seen: Instant,
}

fn default_volume() -> f32 {
    1.0
}

fn default_quality() -> String {
    "320".to_string()
}

fn default_preset() -> String {
    "Flat".to_string()
}

fn deserialize_null_default<'de, D, T>(deserializer: D) -> Result<T, D::Error>
where
    D: Deserializer<'de>,
    T: Default + Deserialize<'de>,
{
    let value = Option::<T>::deserialize(deserializer)?;
    Ok(value.unwrap_or_default())
}

/// Убирает управляющие символы, схлопывает пробелы и ограничивает длину.
fn sanitize_text(raw: &str, max_chars: usize) -> String {
    let mut out = String::new();
    let mut count = 0usize;
    let mut last_space = false;
    for ch in raw.chars() {
        if ch.is_control() {
            continue;
        }
        if ch.is_whitespace() {
            if !out.is_empty() && !last_space {
                if count >= max_chars {
                    break;
                }
                out.push(' ');
                count += 1;
                last_space = true;
            }
            continue;
        }
        if count >= max_chars {
            break;
        }
        out.push(ch);
        count += 1;
        last_space = false;
    }
    out.trim().to_string()
}

fn normalize_volume(volume: f32) -> f32 {
    if volume.is_finite() {
        volume.clamp(0.0, 1.0)
    } else {
        0.0
    }
}

/// Непустой идентификатор активного устройства (до 128 символов без
/// управляющих символов) или `None`. Регистр сохраняется.
fn normalize_active_device_id(raw: Option<&str>) -> Option<String> {
    let trimmed = raw?.trim();
    if trimmed.is_empty() || trimmed.chars().count() > 128 || trimmed.chars().any(char::is_control)
    {
        return None;
    }
    Some(trimmed.to_string())
}

impl PlaybackPacket {
    /// Нормализует станцию/качество: неизвестная станция → null (стоп),
    /// Zoomer всегда `320`, неизвестное качество → `320`.
    pub fn normalized(mut self) -> Self {
        let station = self.station.as_deref().map(str::trim).and_then(|raw| {
            match raw.to_ascii_lowercase().as_str() {
                "medved" => Some("medved".to_string()),
                "zoomer" => Some("zoomer".to_string()),
                _ => None,
            }
        });
        match station {
            None => Self {
                station: None,
                quality: "320".to_string(),
                playing: false,
            },
            Some(station) => {
                let quality = if station == "zoomer" {
                    "320".to_string()
                } else if self.quality.trim() == "128" {
                    "128".to_string()
                } else {
                    "320".to_string()
                };
                self.station = Some(station);
                self.quality = quality;
                self
            }
        }
    }

    pub fn stopped() -> Self {
        Self {
            station: None,
            quality: "320".to_string(),
            playing: false,
        }
    }
}

impl EqualizerPacket {
    /// Зажимает значения в допустимые диапазоны, приводит `gains` к ровно 10
    /// полосам и нормализует пресет (`Custom` для неизвестного/несовпавшего).
    pub fn normalized(mut self) -> Self {
        let mut gains = [0.0f32; 10];
        for (index, slot) in gains.iter_mut().enumerate() {
            let value = self.gains.get(index).copied().unwrap_or(0.0);
            *slot = if value.is_finite() {
                value.clamp(EQ_MIN_DB, EQ_MAX_DB)
            } else {
                0.0
            };
        }
        self.gains = gains.to_vec();
        self.preamp_db = if self.preamp_db.is_finite() {
            self.preamp_db.clamp(EQ_PREAMP_MIN_DB, EQ_PREAMP_MAX_DB)
        } else {
            0.0
        };
        let raw_preset = self.preset.trim();
        self.preset = KNOWN_PRESETS
            .iter()
            .find(|name| name.eq_ignore_ascii_case(raw_preset))
            .map(|name| (*name).to_string())
            .unwrap_or_else(|| "Custom".to_string());
        self
    }

    pub fn from_settings(settings: &EqualizerSettings) -> Self {
        let settings = settings.normalized();
        Self {
            enabled: settings.enabled,
            gains: settings.gains,
            preamp_db: settings.preamp_db,
            preset: settings.preset,
        }
        .normalized()
    }

    pub fn to_settings(&self) -> EqualizerSettings {
        let normalized = self.clone().normalized();
        EqualizerSettings {
            enabled: normalized.enabled,
            gains: normalized.gains,
            preamp_db: normalized.preamp_db,
            preset: normalized.preset,
        }
        .normalized()
    }
}

impl NowPlayingPacket {
    fn sanitized(mut self) -> Self {
        self.title = sanitize_text(&self.title, 160);
        self.artist = sanitize_text(&self.artist, 160);
        self
    }
}

impl StatePacket {
    /// Проверяет версию/идентификатор и нормализует все поля пакета.
    pub fn normalized(mut self) -> Option<Self> {
        if self.v != PROTOCOL_VERSION {
            return None;
        }
        self.device_id = self.device_id.trim().to_string();
        if self.device_id.is_empty() || self.device_id.len() > 128 {
            return None;
        }
        self.device_name = sanitize_text(&self.device_name, DEVICE_NAME_MAX);
        self.active_device_id = normalize_active_device_id(self.active_device_id.as_deref());
        let platform = self.platform.trim().to_ascii_lowercase();
        self.platform = match platform.as_str() {
            "android" | "windows" | "linux" | "ios" | "macos" => platform,
            _ => "unknown".to_string(),
        };
        self.volume = normalize_volume(self.volume);
        self.playback = self.playback.map(PlaybackPacket::normalized);
        self.equalizer = self.equalizer.normalized();
        self.now_playing = self.now_playing.map(NowPlayingPacket::sanitized);
        if let Some(now) = &self.now_playing {
            if now.title.is_empty() && now.artist.is_empty() {
                self.now_playing = None;
            }
        }
        Some(self)
    }
}

impl ByePacket {
    pub fn normalized(mut self) -> Option<Self> {
        if self.v != PROTOCOL_VERSION {
            return None;
        }
        self.device_id = self.device_id.trim().to_string();
        if self.device_id.is_empty() || self.device_id.len() > 128 {
            return None;
        }
        Some(self)
    }
}

impl Packet {
    pub fn normalized(self) -> Option<Self> {
        match self {
            Packet::State(state) => state.normalized().map(Packet::State),
            Packet::Bye(bye) => bye.normalized().map(Packet::Bye),
        }
    }
}

/// Кодирует пакет в компактный UTF-8 JSON без переносов строк.
pub fn encode_packet(packet: &Packet) -> Vec<u8> {
    serde_json::to_vec(packet).unwrap_or_default()
}

/// Разбирает и нормализует входящий пакет; битые/чужие версии → `None`.
pub fn decode_packet(bytes: &[u8]) -> Option<Packet> {
    let packet: Packet = serde_json::from_slice(bytes).ok()?;
    packet.normalized()
}

/// Генерирует UUID v4: `/dev/urandom` на Unix, иначе хеш RandomState/времени/pid.
fn generate_uuid_v4() -> String {
    let mut bytes = [0u8; 16];
    if !fill_os_random(&mut bytes) {
        fill_fallback_random(&mut bytes);
    }
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    format_uuid(&bytes)
}

fn fill_os_random(bytes: &mut [u8]) -> bool {
    #[cfg(unix)]
    {
        use std::io::Read;
        if let Ok(mut file) = fs::File::open("/dev/urandom") {
            if file.read_exact(bytes).is_ok() {
                return true;
            }
        }
    }
    let _ = bytes;
    false
}

static FALLBACK_COUNTER: AtomicU64 = AtomicU64::new(0);

fn fill_fallback_random(bytes: &mut [u8]) {
    let mut hasher = std::collections::hash_map::RandomState::new().build_hasher();
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| duration.as_nanos())
        .unwrap_or(0);
    let counter = FALLBACK_COUNTER.fetch_add(1, Ordering::Relaxed);
    now.hash(&mut hasher);
    std::process::id().hash(&mut hasher);
    counter.hash(&mut hasher);
    std::thread::current().id().hash(&mut hasher);
    "lan-sync-v2".hash(&mut hasher);
    let mut state = hasher.finish() ^ 0x9e37_79b9_7f4a_7c15;
    for chunk in bytes.chunks_mut(8) {
        state = state.wrapping_add(0x9e37_79b9_7f4a_7c15);
        let mut z = state;
        z = (z ^ (z >> 30)).wrapping_mul(0xbf58_476d_1ce4_e5b9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94d0_49bb_1331_11eb);
        z ^= z >> 31;
        for (dst, src) in chunk.iter_mut().zip(z.to_le_bytes().iter()) {
            *dst = *src;
        }
    }
}

fn format_uuid(bytes: &[u8; 16]) -> String {
    let mut hex = String::with_capacity(32);
    for byte in bytes {
        use std::fmt::Write as _;
        let _ = write!(hex, "{byte:02x}");
    }
    format!(
        "{}-{}-{}-{}-{}",
        &hex[0..8],
        &hex[8..12],
        &hex[12..16],
        &hex[16..20],
        &hex[20..32]
    )
}

fn is_valid_uuid_v4(text: &str) -> bool {
    let bytes = text.as_bytes();
    if bytes.len() != 36 {
        return false;
    }
    for (index, byte) in bytes.iter().enumerate() {
        match index {
            8 | 13 | 18 | 23 => {
                if *byte != b'-' {
                    return false;
                }
            }
            _ => {
                if !byte.is_ascii_hexdigit() {
                    return false;
                }
            }
        }
    }
    bytes[14].eq_ignore_ascii_case(&b'4')
        && matches!(bytes[19].to_ascii_lowercase(), b'8' | b'9' | b'a' | b'b')
}

fn device_id_path() -> PathBuf {
    dirs::config_dir()
        .unwrap_or_else(|| PathBuf::from("."))
        .join("radio-medved-widget")
        .join("device_id")
}

fn save_device_id(path: &PathBuf, id: &str) {
    if let Some(parent) = path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    let tmp = path.with_extension(format!("tmp.{}", std::process::id()));
    if fs::write(&tmp, id.as_bytes()).is_ok() && fs::rename(&tmp, path).is_err() {
        let _ = fs::remove_file(&tmp);
    }
}

fn load_or_generate_device_id() -> String {
    let path = device_id_path();
    if let Ok(text) = fs::read_to_string(&path) {
        let trimmed = text.trim();
        if is_valid_uuid_v4(trimmed) {
            return trimmed.to_string();
        }
    }
    let id = generate_uuid_v4();
    save_device_id(&path, &id);
    id
}

fn detect_hostname() -> String {
    for key in ["COMPUTERNAME", "HOSTNAME"] {
        if let Ok(value) = std::env::var(key) {
            let trimmed = value.trim();
            if !trimmed.is_empty() {
                return trimmed.to_string();
            }
        }
    }
    if let Ok(text) = fs::read_to_string("/etc/hostname") {
        let trimmed = text.trim();
        if !trimmed.is_empty() {
            return trimmed.to_string();
        }
    }
    if cfg!(target_os = "windows") {
        "PC".to_string()
    } else {
        "host".to_string()
    }
}

/// Формирует человекочитаемое имя вида `Linux · host` (не длиннее 48 символов).
fn make_device_name(label: &str, host: &str) -> String {
    let label = sanitize_text(label, DEVICE_NAME_MAX);
    let max_host = DEVICE_NAME_MAX
        .saturating_sub(label.chars().count() + 3)
        .max(4);
    let host = sanitize_text(host, max_host);
    let host = if host.is_empty() {
        if cfg!(target_os = "windows") {
            "PC".to_string()
        } else {
            "host".to_string()
        }
    } else {
        host
    };
    sanitize_text(&format!("{label} · {host}"), DEVICE_NAME_MAX)
}

fn platform_identity() -> (&'static str, &'static str) {
    if cfg!(target_os = "windows") {
        ("windows", "Windows")
    } else {
        ("linux", "Linux")
    }
}

#[derive(Debug)]
struct Identity {
    device_id: String,
    device_name: String,
    platform: String,
}

impl Identity {
    fn load() -> Self {
        let (platform, label) = platform_identity();
        let host = detect_hostname();
        Self {
            device_id: load_or_generate_device_id(),
            device_name: make_device_name(label, &host),
            platform: platform.to_string(),
        }
    }

    #[cfg(test)]
    fn test_instance(device_id: &str, device_name: &str, platform: &str) -> Self {
        Self {
            device_id: device_id.to_string(),
            device_name: device_name.to_string(),
            platform: platform.to_string(),
        }
    }
}

struct Transport {
    socket: UdpSocket,
    destinations: Vec<SocketAddr>,
}

impl Transport {
    fn open_production() -> io::Result<Self> {
        let socket = Socket::new(Domain::IPV4, Type::DGRAM, Some(Protocol::UDP))?;
        socket.set_reuse_address(true)?;
        #[cfg(unix)]
        {
            let _ = socket.set_reuse_port(true);
        }
        socket.set_broadcast(true)?;
        socket.set_multicast_loop_v4(true)?;
        socket.set_multicast_ttl_v4(1)?;
        let bind_addr = SocketAddr::from(SocketAddrV4::new(Ipv4Addr::UNSPECIFIED, SYNC_PORT));
        socket.bind(&bind_addr.into())?;
        socket.join_multicast_v4(&MULTICAST_GROUP, &Ipv4Addr::UNSPECIFIED)?;
        socket.set_nonblocking(true)?;
        let socket: UdpSocket = socket.into();
        let destinations = vec![
            SocketAddr::from(SocketAddrV4::new(MULTICAST_GROUP, SYNC_PORT)),
            SocketAddr::from(SocketAddrV4::new(BROADCAST_ADDR, SYNC_PORT)),
        ];
        Ok(Self {
            socket,
            destinations,
        })
    }

    fn send(&self, bytes: &[u8]) {
        if bytes.is_empty() {
            return;
        }
        for destination in &self.destinations {
            let _ = self.socket.send_to(bytes, destination);
        }
    }

    fn recv_all(&self) -> Vec<Vec<u8>> {
        let mut packets = Vec::new();
        let mut buf = [0u8; PACKET_BUF_SIZE];
        loop {
            match self.socket.recv_from(&mut buf) {
                Ok((len, _addr)) => {
                    if len > 0 {
                        packets.push(buf[..len].to_vec());
                    }
                }
                Err(err) if err.kind() == io::ErrorKind::WouldBlock => break,
                Err(err) if err.kind() == io::ErrorKind::Interrupted => continue,
                Err(_) => break,
            }
        }
        packets
    }
}

struct Peer {
    device_name: String,
    platform: String,
    rev: u64,
    now_playing: Option<NowPlayingPacket>,
    last_seen: Instant,
}

pub struct LanSync {
    identity: Identity,
    transport: Option<Transport>,
    local_rev: u64,
    max_seen_rev: u64,
    peers: HashMap<String, Peer>,
    dirty: bool,
    immediate_send: bool,
    startup_sent: bool,
    last_sent: Option<Instant>,
    last_dirty_send: Option<Instant>,
    last_now: Option<Instant>,
    shutdown_sent: bool,
}

impl Default for LanSync {
    fn default() -> Self {
        Self::new()
    }
}

impl LanSync {
    pub fn new() -> Self {
        let identity = Identity::load();
        let transport = match Transport::open_production() {
            Ok(transport) => Some(transport),
            Err(err) => {
                eprintln!(
                    "radio-medved-widget: LAN-синхронизация отключена (UDP {}): {err}",
                    SYNC_PORT
                );
                None
            }
        };
        Self {
            identity,
            transport,
            local_rev: 0,
            max_seen_rev: 0,
            peers: HashMap::new(),
            dirty: false,
            immediate_send: false,
            startup_sent: false,
            last_sent: None,
            last_dirty_send: None,
            last_now: None,
            shutdown_sent: false,
        }
    }

    #[cfg(test)]
    fn with_transport(identity: Identity, transport: Option<Transport>) -> Self {
        Self {
            identity,
            transport,
            local_rev: 0,
            max_seen_rev: 0,
            peers: HashMap::new(),
            dirty: false,
            immediate_send: false,
            startup_sent: false,
            last_sent: None,
            last_dirty_send: None,
            last_now: None,
            shutdown_sent: false,
        }
    }

    #[cfg(test)]
    fn without_transport(device_id: &str) -> Self {
        Self::with_transport(
            Identity::test_instance(device_id, "Test · host", "linux"),
            None,
        )
    }

    /// Локальное изменение: `localRev = max(localRev, maxSeenRev) + 1`,
    /// `maxSeenRev = localRev`, состояние помечается грязным.
    pub fn note_local_change(&mut self) {
        self.local_rev = self.local_rev.max(self.max_seen_rev).saturating_add(1);
        self.max_seen_rev = self.local_rev;
        self.dirty = true;
    }

    pub fn device_id(&self) -> &str {
        &self.identity.device_id
    }

    pub fn online_peers(&self) -> Vec<PeerInfo> {
        let now = self.last_now.unwrap_or_else(Instant::now);
        let mut peers: Vec<PeerInfo> = self
            .peers
            .iter()
            .filter(|(_, peer)| now.saturating_duration_since(peer.last_seen) <= PEER_TIMEOUT)
            .map(|(device_id, peer)| PeerInfo {
                device_id: device_id.clone(),
                device_name: peer.device_name.clone(),
                platform: peer.platform.clone(),
                rev: peer.rev,
                now_playing: peer.now_playing.clone(),
                last_seen: peer.last_seen,
            })
            .collect();
        peers.sort_by(|a, b| a.device_id.cmp(&b.device_id));
        peers
    }

    fn prune_peers(&mut self, now: Instant) {
        self.peers
            .retain(|_, peer| now.saturating_duration_since(peer.last_seen) <= PEER_TIMEOUT);
        self.last_now = Some(now);
    }

    fn build_state(&self, local: &LocalState) -> StatePacket {
        let local = local.normalized();
        StatePacket {
            v: PROTOCOL_VERSION,
            device_id: self.identity.device_id.clone(),
            device_name: self.identity.device_name.clone(),
            platform: self.identity.platform.clone(),
            rev: self.local_rev,
            sent_at: unix_now_ms(),
            active_device_id: local.active_device_id,
            volume: local.volume,
            muted: local.muted,
            playback: local.playback,
            equalizer: local.equalizer,
            now_playing: local.now_playing,
        }
    }

    fn handle_packet(
        &mut self,
        packet: Packet,
        now: Instant,
        local: &LocalState,
    ) -> Option<StatePacket> {
        match packet {
            Packet::Bye(bye) => {
                if bye.device_id == self.identity.device_id {
                    return None;
                }
                self.peers.remove(&bye.device_id);
                None
            }
            Packet::State(state) => {
                if state.device_id == self.identity.device_id {
                    return None;
                }
                let is_new_peer = !self.peers.contains_key(&state.device_id);
                self.max_seen_rev = self.max_seen_rev.max(state.rev);
                let accept = state.rev > self.local_rev
                    || (state.rev == self.local_rev && state.device_id > self.identity.device_id);
                self.local_rev = self.local_rev.max(state.rev);
                self.peers.insert(
                    state.device_id.clone(),
                    Peer {
                        device_name: state.device_name.clone(),
                        platform: state.platform.clone(),
                        rev: state.rev,
                        now_playing: state.now_playing.clone(),
                        last_seen: now,
                    },
                );
                if is_new_peer {
                    self.immediate_send = true;
                }
                if accept {
                    Some(state)
                } else {
                    if !state_matches_local(&state, local) {
                        self.immediate_send = true;
                    }
                    None
                }
            }
        }
    }

    /// Принимает все накопившиеся UDP-пакеты, обновляет peer'ы и Lamport-часы
    /// и возвращает принятые удалённые состояния (в порядке получения).
    pub fn poll(&mut self, now: Instant, local: &LocalState) -> Vec<StatePacket> {
        self.prune_peers(now);
        let Some(transport) = &self.transport else {
            return Vec::new();
        };
        let packets = transport.recv_all();
        let mut accepted = Vec::new();
        for bytes in packets {
            let Some(packet) = decode_packet(&bytes) else {
                continue;
            };
            if let Some(state) = self.handle_packet(packet, now, local) {
                accepted.push(state);
            }
        }
        self.last_now = Some(now);
        accepted
    }

    /// Отправляет state с учётом startup/immediate/heartbeat/грязного состояния.
    /// Отправка при перетаскивании ползунков ограничена ~25 Гц с trailing edge.
    pub fn flush(&mut self, now: Instant, local: &LocalState) {
        self.prune_peers(now);
        let due_immediate = !self.startup_sent || self.immediate_send;
        let due_dirty = self.dirty
            && self
                .last_dirty_send
                .is_none_or(|last| now.saturating_duration_since(last) >= DIRTY_THROTTLE);
        let due_heartbeat = self
            .last_sent
            .is_none_or(|last| now.saturating_duration_since(last) >= HEARTBEAT_INTERVAL);
        if !(due_immediate || due_dirty || due_heartbeat) {
            return;
        }
        let Some(transport) = &self.transport else {
            self.startup_sent = true;
            self.immediate_send = false;
            self.dirty = false;
            return;
        };
        let packet = Packet::State(self.build_state(local));
        let bytes = encode_packet(&packet);
        transport.send(&bytes);
        self.startup_sent = true;
        self.immediate_send = false;
        self.dirty = false;
        self.last_sent = Some(now);
        self.last_dirty_send = Some(now);
    }

    /// Рассылает `bye` и прекращает синхронизацию (без паники при отключённой сети).
    pub fn shutdown(&mut self) {
        if self.shutdown_sent {
            return;
        }
        self.shutdown_sent = true;
        if let Some(transport) = &self.transport {
            let bye = Packet::Bye(ByePacket {
                v: PROTOCOL_VERSION,
                device_id: self.identity.device_id.clone(),
            });
            transport.send(&encode_packet(&bye));
        }
    }
}

fn unix_now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| duration.as_millis() as i64)
        .unwrap_or(0)
}

fn volume_matches(a: f32, b: f32) -> bool {
    let a = normalize_volume(a);
    let b = normalize_volume(b);
    ((a * 100.0).round() as i32) == ((b * 100.0).round() as i32)
}

fn equalizer_matches(a: &EqualizerPacket, b: &EqualizerPacket) -> bool {
    if a.enabled != b.enabled
        || a.preset != b.preset
        || (a.preamp_db - b.preamp_db).abs() > 0.01
        || a.gains.len() != b.gains.len()
    {
        return false;
    }
    a.gains
        .iter()
        .zip(b.gains.iter())
        .all(|(left, right)| (left - right).abs() <= 0.01)
}

fn state_matches_local(state: &StatePacket, local: &LocalState) -> bool {
    let local = local.normalized();
    state_matches_normalized_local(state, &local)
}

fn state_matches_normalized_local(state: &StatePacket, local: &LocalState) -> bool {
    state.active_device_id == local.active_device_id
        && volume_matches(state.volume, local.volume)
        && state.muted == local.muted
        && state.playback == local.playback
        && equalizer_matches(&state.equalizer, &local.equalizer)
}

#[cfg(test)]
mod tests {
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
        assert_eq!(decode(text), Some(Packet::State(state)));

        // Explicit null activeDeviceId is serialized and decodes to None.
        let mut null_state = match decode(text).unwrap() {
            Packet::State(state) => state,
            Packet::Bye(_) => unreachable!(),
        };
        null_state.active_device_id = None;
        let null_text =
            String::from_utf8(encode_packet(&Packet::State(null_state.clone()))).unwrap();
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
        let now = Instant::now();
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
        let now = Instant::now();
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
        let t0 = Instant::now();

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
        let t0 = Instant::now();

        // Startup: A отправляет rev 0; B видит нового peer и тоже отвечает.
        a.flush(t0, &local_a);
        std::thread::sleep(Duration::from_millis(5));
        let accepted_b = b.poll(t0, &local_b);
        assert!(b.peers.contains_key(id_a));
        assert!(accepted_b.is_empty()); // id_b > id_a при равном rev
        b.flush(t0, &local_b);
        std::thread::sleep(Duration::from_millis(5));
        let accepted_a = a.poll(t0, &local_a);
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
        std::thread::sleep(Duration::from_millis(5));
        let accepted_b = b.poll(t0 + Duration::from_millis(50), &local_b);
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
        std::thread::sleep(Duration::from_millis(5));
        let accepted_a = a.poll(t0 + Duration::from_millis(100), &local_a);
        assert_eq!(accepted_a.len(), 1);
        let remote = &accepted_a[0];
        assert_eq!(remote.device_id, id_b);
        assert_eq!(remote.rev, 2);
        assert_eq!(remote.volume, 0.35);
        assert_eq!(remote.equalizer.gains[0], 3.0);
        assert_eq!(remote.equalizer.preset, "Custom");

        // Bye удаляет peer сразу, таймаут >6 с тоже.
        b.shutdown();
        std::thread::sleep(Duration::from_millis(5));
        assert!(a.poll(t0 + Duration::from_millis(120), &local_a).is_empty());
        assert!(a.online_peers().is_empty());
        assert!(b.peers.contains_key(id_a));

        a.flush(t0 + Duration::from_millis(130), &local_a);
        std::thread::sleep(Duration::from_millis(5));
        b.poll(t0 + Duration::from_millis(130), &local_b);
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
        let t0 = Instant::now();

        // Знакомство и начальный state: A — активное устройство.
        a.flush(t0, &local_a);
        std::thread::sleep(Duration::from_millis(5));
        b.poll(t0, &local_b);
        b.flush(t0, &local_b);
        std::thread::sleep(Duration::from_millis(5));
        let accepted_a = a.poll(t0, &local_a);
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
        std::thread::sleep(Duration::from_millis(5));
        let accepted_a = a.poll(t0 + Duration::from_millis(50), &local_a);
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
        std::thread::sleep(Duration::from_millis(5));
        let accepted_b = b.poll(t0 + Duration::from_millis(100), &local_b);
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
        std::thread::sleep(Duration::from_millis(5));
        let accepted_a = a.poll(t0 + Duration::from_millis(150), &local_a);
        assert_eq!(accepted_a.len(), 1);
        let remote_a = &accepted_a[0];
        assert_eq!(remote_a.active_device_id, active_b);
        assert_eq!(
            remote_a.playback.as_ref().map(|playback| playback.playing),
            Some(false)
        );
        assert_eq!(remote_a.rev, 3);
    }
}
