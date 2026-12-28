//! LAN Sync v2: синхронизация состояния и выбор активного устройства
//! воспроизведения между экземплярами Radio Medved в локальной сети
//! (UDP multicast/broadcast + прямой unicast на порту 47820).
//!
//! Протокол описан в `docs/LAN_SYNC.md`. Модуль отвечает за транспорт,
//! идентификацию устройства, нормализацию пакетов, таблицу peer'ов,
//! обмен адресами/портами для прямого unicast (в обход VPN), сохранение
//! известных peer'ов и Lamport-часы; применение состояния к плееру живёт
//! в `Controller`.

use std::collections::HashMap;
use std::fs;
use std::hash::{BuildHasher, Hash, Hasher};
use std::io;
use std::net::{Ipv4Addr, SocketAddr, SocketAddrV4, UdpSocket};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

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
const MAX_ADVERTISED_ADDRESSES: usize = 8;
const MAX_PERSISTED_PEERS: usize = 16;
const PEER_RETENTION_MS: i64 = 30 * 24 * 60 * 60 * 1000;
const PEER_PERSIST_INTERVAL: Duration = Duration::from_secs(30);
const PEERS_FILE_NAME: &str = "lan_peers.json";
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
    /// IPv4-адреса для прямого unicast. Транспортные метаданные: не
    /// участвуют в сравнении полезной нагрузки, dirty-эхо и Lamport-спорах.
    #[serde(default, deserialize_with = "deserialize_addresses")]
    pub addresses: Vec<String>,
    /// UDP-порт приёма LAN Sync (1..65535, по умолчанию 47820).
    #[serde(
        default = "default_sync_port",
        deserialize_with = "deserialize_listen_port"
    )]
    pub listen_port: u16,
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

fn default_sync_port() -> u16 {
    SYNC_PORT
}

fn deserialize_addresses<'de, D>(deserializer: D) -> Result<Vec<String>, D::Error>
where
    D: Deserializer<'de>,
{
    let value = Option::<serde_json::Value>::deserialize(deserializer)?;
    let Some(items) = value.as_ref().and_then(serde_json::Value::as_array) else {
        return Ok(Vec::new());
    };
    Ok(items
        .iter()
        .filter_map(|item| item.as_str().map(str::to_string))
        .collect())
}

fn deserialize_listen_port<'de, D>(deserializer: D) -> Result<u16, D::Error>
where
    D: Deserializer<'de>,
{
    let value = Option::<serde_json::Value>::deserialize(deserializer)?;
    let port = match value {
        Some(serde_json::Value::Number(number)) => number
            .as_u64()
            .and_then(|raw| u16::try_from(raw).ok())
            .filter(|port| *port >= 1)
            .unwrap_or(SYNC_PORT),
        _ => SYNC_PORT,
    };
    Ok(port)
}

fn normalize_listen_port(port: u16) -> u16 {
    if port >= 1 {
        port
    } else {
        SYNC_PORT
    }
}

/// Допустимый unicast IPv4 для транспортных метаданных: отбрасывает
/// loopback (127/8), unspecified (0/8), multicast (224/4) и broadcast.
fn is_usable_unicast_ipv4(ip: Ipv4Addr) -> bool {
    let octets = ip.octets();
    !(octets[0] == 0 || ip.is_loopback() || ip.is_multicast() || ip == Ipv4Addr::BROADCAST)
}

/// Trim/validate IPv4, убирает недопустимые адреса, дедуплицирует с
/// сохранением порядка и ограничивает список 8 адресами.
fn normalize_addresses(raw: &[String]) -> Vec<String> {
    let mut normalized = Vec::new();
    for entry in raw {
        let Ok(ip) = entry.trim().parse::<Ipv4Addr>() else {
            continue;
        };
        if !is_usable_unicast_ipv4(ip) {
            continue;
        }
        let text = ip.to_string();
        if normalized.contains(&text) {
            continue;
        }
        normalized.push(text);
        if normalized.len() >= MAX_ADVERTISED_ADDRESSES {
            break;
        }
    }
    normalized
}

fn normalized_ipv4_addresses(raw: &[String]) -> Vec<Ipv4Addr> {
    normalize_addresses(raw)
        .into_iter()
        .filter_map(|text| text.parse().ok())
        .collect()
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
        self.addresses = normalize_addresses(&self.addresses);
        self.listen_port = normalize_listen_port(self.listen_port);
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

fn config_dir() -> PathBuf {
    dirs::config_dir()
        .unwrap_or_else(|| PathBuf::from("."))
        .join("radio-medved-widget")
}

fn device_id_path() -> PathBuf {
    config_dir().join("device_id")
}

fn peers_path() -> PathBuf {
    config_dir().join(PEERS_FILE_NAME)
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

/// Известный peer с адресами/портом для прямого unicast. Хранится дольше
/// онлайн-таблицы (до 30 дней), чтобы после включения VPN можно было
/// разослать hello без multicast-обнаружения.
#[derive(Debug, Clone, PartialEq, Eq)]
struct KnownPeer {
    device_id: String,
    device_name: String,
    addresses: Vec<Ipv4Addr>,
    port: u16,
    source: Option<SocketAddr>,
    last_seen_ms: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct PersistedPeer {
    device_id: String,
    #[serde(default)]
    addresses: Vec<String>,
    #[serde(
        default = "default_sync_port",
        deserialize_with = "deserialize_listen_port"
    )]
    port: u16,
    #[serde(default)]
    last_seen: i64,
    #[serde(default)]
    name: String,
}

fn prune_known_peers(peers: &mut HashMap<String, KnownPeer>, now_ms: i64) {
    peers.retain(|_, peer| now_ms.saturating_sub(peer.last_seen_ms) <= PEER_RETENTION_MS);
    if peers.len() <= MAX_PERSISTED_PEERS {
        return;
    }
    let mut ordered: Vec<(i64, String)> = peers
        .iter()
        .map(|(device_id, peer)| (peer.last_seen_ms, device_id.clone()))
        .collect();
    ordered.sort_by(|left, right| right.0.cmp(&left.0).then_with(|| left.1.cmp(&right.1)));
    for (_, device_id) in ordered.into_iter().skip(MAX_PERSISTED_PEERS) {
        peers.remove(&device_id);
    }
}

fn load_persisted_peers(path: &Path, now_ms: i64) -> HashMap<String, KnownPeer> {
    let mut peers = HashMap::new();
    let Ok(bytes) = fs::read(path) else {
        return peers;
    };
    let Ok(raw_peers) = serde_json::from_slice::<Vec<PersistedPeer>>(&bytes) else {
        return peers;
    };
    for raw in raw_peers {
        let device_id = raw.device_id.trim().to_string();
        if device_id.is_empty() || device_id.len() > 128 || device_id.chars().any(char::is_control)
        {
            continue;
        }
        if raw.last_seen <= 0 || now_ms.saturating_sub(raw.last_seen) > PEER_RETENTION_MS {
            continue;
        }
        let entry = KnownPeer {
            device_id: device_id.clone(),
            device_name: sanitize_text(&raw.name, DEVICE_NAME_MAX),
            addresses: normalized_ipv4_addresses(&raw.addresses),
            port: normalize_listen_port(raw.port),
            source: None,
            last_seen_ms: raw.last_seen,
        };
        let replace = peers
            .get(&device_id)
            .is_none_or(|existing: &KnownPeer| entry.last_seen_ms > existing.last_seen_ms);
        if replace {
            peers.insert(device_id, entry);
        }
    }
    prune_known_peers(&mut peers, now_ms);
    peers
}

fn save_persisted_peers(path: &Path, peers: &HashMap<String, KnownPeer>, now_ms: i64) {
    let mut bounded = peers.clone();
    prune_known_peers(&mut bounded, now_ms);
    let mut ordered: Vec<&KnownPeer> = bounded.values().collect();
    ordered.sort_by(|left, right| {
        right
            .last_seen_ms
            .cmp(&left.last_seen_ms)
            .then_with(|| left.device_id.cmp(&right.device_id))
    });
    let records: Vec<PersistedPeer> = ordered
        .into_iter()
        .map(|peer| PersistedPeer {
            device_id: peer.device_id.clone(),
            addresses: peer
                .addresses
                .iter()
                .filter(|ip| is_usable_unicast_ipv4(**ip))
                .map(ToString::to_string)
                .collect(),
            port: normalize_listen_port(peer.port),
            last_seen: peer.last_seen_ms,
            name: sanitize_text(&peer.device_name, DEVICE_NAME_MAX),
        })
        .collect();
    let Ok(bytes) = serde_json::to_vec(&records) else {
        return;
    };
    if let Some(parent) = path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    let tmp = path.with_extension(format!("tmp.{}", std::process::id()));
    if fs::write(&tmp, &bytes).is_ok() && fs::rename(&tmp, path).is_err() {
        let _ = fs::remove_file(&tmp);
    }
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

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct LanInterface {
    ip: Ipv4Addr,
    netmask: Ipv4Addr,
    broadcast: Option<Ipv4Addr>,
    is_private: bool,
}

fn is_virtual_interface_name(name: &str) -> bool {
    let lower = name.trim().to_ascii_lowercase();
    if lower.is_empty() {
        return false;
    }
    if lower == "lo"
        || lower == "loopback"
        || (lower.starts_with("lo") && lower[2..].chars().all(|ch| ch.is_ascii_digit()))
    {
        return true;
    }
    const PREFIXES: &[&str] = &[
        "utun",
        "tun",
        "tap",
        "wg",
        "ppp",
        "ipsec",
        "tailscale",
        "zerotier",
        "zt",
        "docker",
        "veth",
        "virbr",
        "br-",
        "vmnet",
        "vboxnet",
        "awdl",
        "llw",
        "anpi",
        "vethernet",
        "hyper-v",
        "teredo",
        "isatap",
        "wireguard",
        "openvpn",
        "wintun",
    ];
    if PREFIXES.iter().any(|prefix| lower.starts_with(prefix)) {
        return true;
    }
    const CONTAINS: &[&str] = &[
        "virtual",
        "vmware",
        "virtualbox",
        "vpn",
        "tunnel",
        "tailscale",
        "zerotier",
        "wireguard",
        "openvpn",
        "hyper-v",
        "vethernet",
        "loopback",
        "tap-windows",
    ];
    CONTAINS.iter().any(|needle| lower.contains(needle))
}

fn is_private_lan_ipv4(ip: Ipv4Addr) -> bool {
    if ip.is_private() {
        return true;
    }
    let octets = ip.octets();
    octets[0] == 100 && (octets[1] & 0xc0) == 64
}

fn valid_netmask(netmask: Ipv4Addr) -> Option<u32> {
    let mask = u32::from(netmask);
    let prefix = mask.leading_ones();
    if prefix == 0 || prefix >= 31 {
        return None;
    }
    if mask != u32::MAX << (32 - prefix) {
        return None;
    }
    Some(mask)
}

fn directed_broadcast(ip: Ipv4Addr, netmask: Ipv4Addr) -> Option<Ipv4Addr> {
    let mask = valid_netmask(netmask)?;
    let broadcast = Ipv4Addr::from(u32::from(ip) | !mask);
    if broadcast == Ipv4Addr::BROADCAST || broadcast == ip {
        None
    } else {
        Some(broadcast)
    }
}

fn classify_lan_interface(name: &str, ip: Ipv4Addr, netmask: Ipv4Addr) -> Option<LanInterface> {
    if is_virtual_interface_name(name) {
        return None;
    }
    if !is_usable_unicast_ipv4(ip) || ip.is_link_local() {
        return None;
    }
    Some(LanInterface {
        ip,
        netmask,
        broadcast: directed_broadcast(ip, netmask),
        is_private: is_private_lan_ipv4(ip),
    })
}

/// Находит физические LAN IPv4-интерфейсы, игнорируя VPN/virtual, loopback,
/// down и link-local. RFC1918/private LAN идут первыми.
fn order_lan_interfaces(mut interfaces: Vec<LanInterface>) -> Vec<LanInterface> {
    interfaces.sort_by_key(|iface| (!iface.is_private, iface.ip));
    interfaces.dedup_by_key(|iface| iface.ip);
    interfaces
}

fn discover_lan_interfaces() -> Vec<LanInterface> {
    let Ok(entries) = if_addrs::get_if_addrs() else {
        return Vec::new();
    };
    let mut interfaces = Vec::new();
    for entry in entries {
        if !entry.is_oper_up() || entry.is_p2p() {
            continue;
        }
        let if_addrs::IfAddr::V4(v4) = &entry.addr else {
            continue;
        };
        if let Some(iface) = classify_lan_interface(&entry.name, v4.ip, v4.netmask) {
            interfaces.push(iface);
        }
    }
    order_lan_interfaces(interfaces)
}

fn open_interface_sender(iface: &LanInterface) -> io::Result<UdpSocket> {
    let socket = Socket::new(Domain::IPV4, Type::DGRAM, Some(Protocol::UDP))?;
    socket.set_reuse_address(true)?;
    #[cfg(unix)]
    {
        let _ = socket.set_reuse_port(true);
    }
    socket.set_broadcast(true)?;
    socket.set_multicast_loop_v4(true)?;
    socket.set_multicast_ttl_v4(1)?;
    socket.bind(&SocketAddr::from(SocketAddrV4::new(iface.ip, 0)).into())?;
    socket.set_multicast_if_v4(&iface.ip)?;
    socket.set_nonblocking(true)?;
    Ok(socket.into())
}

struct InterfaceBinding {
    ip: Ipv4Addr,
    netmask: Ipv4Addr,
    broadcast: Option<Ipv4Addr>,
    sender: UdpSocket,
}

impl InterfaceBinding {
    fn contains(&self, ip: Ipv4Addr) -> bool {
        let Some(mask) = valid_netmask(self.netmask) else {
            return false;
        };
        (u32::from(ip) & mask) == (u32::from(self.ip) & mask)
    }
}

struct Transport {
    /// Общий receiver (0.0.0.0:47820 в production, loopback:0 в тестах).
    socket: UdpSocket,
    /// Статические multicast/broadcast (или тестовые) направления.
    destinations: Vec<SocketAddr>,
    /// Отдельные sender-сокеты, привязанные к IP физических интерфейсов.
    interfaces: Vec<InterfaceBinding>,
    /// Локальные IPv4-адреса для рекламы в state-пакете.
    local_addresses: Vec<Ipv4Addr>,
    /// Порт, на котором слушает LAN Sync (рекламируется как listenPort).
    listen_port: u16,
}

impl Transport {
    fn open_production() -> io::Result<Self> {
        let receiver = Socket::new(Domain::IPV4, Type::DGRAM, Some(Protocol::UDP))?;
        receiver.set_reuse_address(true)?;
        #[cfg(unix)]
        {
            let _ = receiver.set_reuse_port(true);
        }
        receiver.set_broadcast(true)?;
        receiver.set_multicast_loop_v4(true)?;
        receiver.set_multicast_ttl_v4(1)?;
        let bind_addr = SocketAddr::from(SocketAddrV4::new(Ipv4Addr::UNSPECIFIED, SYNC_PORT));
        receiver.bind(&bind_addr.into())?;
        let discovered = discover_lan_interfaces();
        let mut joined = false;
        for iface in &discovered {
            if receiver
                .join_multicast_v4(&MULTICAST_GROUP, &iface.ip)
                .is_ok()
            {
                joined = true;
            }
        }
        if !joined {
            let _ = receiver.join_multicast_v4(&MULTICAST_GROUP, &Ipv4Addr::UNSPECIFIED);
        }
        receiver.set_nonblocking(true)?;
        let socket: UdpSocket = receiver.into();
        let mut interfaces = Vec::new();
        for iface in &discovered {
            if let Ok(sender) = open_interface_sender(iface) {
                interfaces.push(InterfaceBinding {
                    ip: iface.ip,
                    netmask: iface.netmask,
                    broadcast: iface.broadcast,
                    sender,
                });
            }
        }
        let local_addresses: Vec<Ipv4Addr> = discovered
            .iter()
            .map(|iface| iface.ip)
            .take(MAX_ADVERTISED_ADDRESSES)
            .collect();
        let destinations = vec![
            SocketAddr::from(SocketAddrV4::new(MULTICAST_GROUP, SYNC_PORT)),
            SocketAddr::from(SocketAddrV4::new(BROADCAST_ADDR, SYNC_PORT)),
        ];
        Ok(Self {
            socket,
            destinations,
            interfaces,
            local_addresses,
            listen_port: SYNC_PORT,
        })
    }

    fn advertised_addresses(&self) -> Vec<String> {
        self.local_addresses
            .iter()
            .map(ToString::to_string)
            .collect()
    }

    fn interface_for_destination(&self, destination: SocketAddr) -> Option<&InterfaceBinding> {
        let SocketAddr::V4(v4) = destination else {
            return None;
        };
        self.interfaces
            .iter()
            .find(|binding| binding.contains(*v4.ip()))
    }

    fn send(&self, bytes: &[u8], unicast: &[SocketAddr]) {
        if bytes.is_empty() {
            return;
        }
        if self.interfaces.is_empty() {
            let mut sent: Vec<SocketAddr> = Vec::new();
            for destination in self.destinations.iter().chain(unicast.iter()) {
                if sent.contains(destination) {
                    continue;
                }
                sent.push(*destination);
                let _ = self.socket.send_to(bytes, destination);
            }
            return;
        }
        let multicast = SocketAddr::from(SocketAddrV4::new(MULTICAST_GROUP, self.listen_port));
        let global_broadcast =
            SocketAddr::from(SocketAddrV4::new(BROADCAST_ADDR, self.listen_port));
        for binding in &self.interfaces {
            let _ = binding.sender.send_to(bytes, multicast);
            let _ = binding.sender.send_to(bytes, global_broadcast);
            if let Some(broadcast) = binding.broadcast {
                let destination = SocketAddr::from(SocketAddrV4::new(broadcast, self.listen_port));
                let _ = binding.sender.send_to(bytes, destination);
            }
        }
        for destination in unicast {
            if let Some(binding) = self.interface_for_destination(*destination) {
                let _ = binding.sender.send_to(bytes, destination);
            } else {
                let _ = self.socket.send_to(bytes, destination);
            }
        }
    }

    fn recv_all(&self) -> Vec<(Vec<u8>, SocketAddr)> {
        let mut packets = Vec::new();
        let mut buf = [0u8; PACKET_BUF_SIZE];
        loop {
            match self.socket.recv_from(&mut buf) {
                Ok((len, addr)) => {
                    if len > 0 {
                        packets.push((buf[..len].to_vec(), addr));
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
    last_seen: Duration,
}

pub struct LanSync {
    identity: Identity,
    transport: Option<Transport>,
    local_rev: u64,
    max_seen_rev: u64,
    peers: HashMap<String, Peer>,
    known_peers: HashMap<String, KnownPeer>,
    peers_path: Option<PathBuf>,
    persist_pending: bool,
    last_persist: Option<Duration>,
    dirty: bool,
    immediate_send: bool,
    startup_sent: bool,
    last_sent: Option<Duration>,
    last_dirty_send: Option<Duration>,
    last_now: Option<Duration>,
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
        let store_path = Some(peers_path());
        let mut known_peers = store_path
            .as_ref()
            .map(|path| load_persisted_peers(path, unix_now_ms()))
            .unwrap_or_default();
        known_peers.remove(&identity.device_id);
        Self {
            identity,
            transport,
            local_rev: 0,
            max_seen_rev: 0,
            peers: HashMap::new(),
            known_peers,
            peers_path: store_path,
            persist_pending: false,
            last_persist: None,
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
            known_peers: HashMap::new(),
            peers_path: None,
            persist_pending: false,
            last_persist: None,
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
    fn with_transport_and_store(
        identity: Identity,
        transport: Option<Transport>,
        path: PathBuf,
    ) -> Self {
        let mut sync = Self::with_transport(identity, transport);
        sync.known_peers = load_persisted_peers(&path, unix_now_ms());
        sync.known_peers.remove(&sync.identity.device_id);
        sync.peers_path = Some(path);
        sync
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
        let now = self.last_now.unwrap_or_default();
        let mut peers: Vec<PeerInfo> = self
            .peers
            .iter()
            .filter(|(_, peer)| now.saturating_sub(peer.last_seen) <= PEER_TIMEOUT)
            .map(|(device_id, peer)| PeerInfo {
                device_id: device_id.clone(),
                device_name: peer.device_name.clone(),
                platform: peer.platform.clone(),
                rev: peer.rev,
                now_playing: peer.now_playing.clone(),
            })
            .collect();
        peers.sort_by(|a, b| a.device_id.cmp(&b.device_id));
        peers
    }

    fn prune_peers(&mut self, now: Duration) {
        self.peers
            .retain(|_, peer| now.saturating_sub(peer.last_seen) <= PEER_TIMEOUT);
        self.last_now = Some(now);
    }

    fn build_state(&self, local: &LocalState) -> StatePacket {
        let local = local.normalized();
        let (addresses, listen_port) = self
            .transport
            .as_ref()
            .map(|transport| (transport.advertised_addresses(), transport.listen_port))
            .unwrap_or((Vec::new(), SYNC_PORT));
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
            addresses,
            listen_port,
        }
    }

    fn learn_peer(&mut self, state: &StatePacket, source: Option<SocketAddr>, now: Duration) {
        let source_v4 = match source {
            Some(SocketAddr::V4(v4)) => Some(*v4.ip()),
            _ => None,
        };
        let mut addresses = normalized_ipv4_addresses(&state.addresses);
        if let Some(ip) = source_v4 {
            if is_usable_unicast_ipv4(ip)
                && !ip.is_link_local()
                && !addresses.contains(&ip)
                && addresses.len() < MAX_ADVERTISED_ADDRESSES
            {
                addresses.push(ip);
            }
        }
        addresses.truncate(MAX_ADVERTISED_ADDRESSES);
        let port = normalize_listen_port(state.listen_port);
        let last_seen_ms = unix_now_ms();
        let source_endpoint = source.filter(SocketAddr::is_ipv4);
        let previous = self.known_peers.get(&state.device_id);
        let persisted_changed = match previous {
            Some(previous) => {
                previous.addresses != addresses
                    || previous.port != port
                    || previous.device_name != state.device_name
            }
            None => true,
        };
        let preserved_addresses = match previous {
            Some(previous) if addresses.is_empty() => previous.addresses.clone(),
            _ => addresses,
        };
        self.known_peers.insert(
            state.device_id.clone(),
            KnownPeer {
                device_id: state.device_id.clone(),
                device_name: state.device_name.clone(),
                addresses: preserved_addresses,
                port,
                source: source_endpoint,
                last_seen_ms,
            },
        );
        prune_known_peers(&mut self.known_peers, last_seen_ms);
        self.persist_pending = true;
        if persisted_changed {
            self.persist_known_peers_now(now);
        }
    }

    fn unicast_destinations(&self) -> Vec<SocketAddr> {
        let mut destinations = Vec::new();
        let mut ids: Vec<&String> = self.known_peers.keys().collect();
        ids.sort();
        for device_id in ids {
            if device_id == &self.identity.device_id {
                continue;
            }
            let Some(peer) = self.known_peers.get(device_id) else {
                continue;
            };
            for address in &peer.addresses {
                let destination = SocketAddr::from(SocketAddrV4::new(*address, peer.port));
                if !destinations.contains(&destination) {
                    destinations.push(destination);
                }
            }
            if let Some(SocketAddr::V4(source_v4)) = peer.source {
                let source_destination = SocketAddr::V4(source_v4);
                if !destinations.contains(&source_destination) {
                    destinations.push(source_destination);
                }
                let via_port = SocketAddr::from(SocketAddrV4::new(*source_v4.ip(), peer.port));
                if !destinations.contains(&via_port) {
                    destinations.push(via_port);
                }
            }
        }
        destinations
    }

    fn persist_known_peers_now(&mut self, now: Duration) {
        let Some(path) = self.peers_path.clone() else {
            self.persist_pending = false;
            return;
        };
        let now_ms = unix_now_ms();
        self.known_peers.remove(&self.identity.device_id);
        prune_known_peers(&mut self.known_peers, now_ms);
        save_persisted_peers(&path, &self.known_peers, now_ms);
        self.persist_pending = false;
        self.last_persist = Some(now);
    }

    fn persist_if_due(&mut self, now: Duration) {
        if !self.persist_pending || self.peers_path.is_none() {
            return;
        }
        if self
            .last_persist
            .is_none_or(|last| now.saturating_sub(last) >= PEER_PERSIST_INTERVAL)
        {
            self.persist_known_peers_now(now);
        }
    }

    #[cfg(test)]
    fn handle_packet(
        &mut self,
        packet: Packet,
        now: Duration,
        local: &LocalState,
    ) -> Option<StatePacket> {
        self.handle_packet_from(packet, None, now, local)
    }

    fn handle_packet_from(
        &mut self,
        packet: Packet,
        source: Option<SocketAddr>,
        now: Duration,
        local: &LocalState,
    ) -> Option<StatePacket> {
        match packet {
            Packet::Bye(bye) => {
                if bye.device_id == self.identity.device_id {
                    return None;
                }
                self.peers.remove(&bye.device_id);
                if self.known_peers.remove(&bye.device_id).is_some() {
                    self.persist_pending = true;
                    self.persist_known_peers_now(now);
                }
                None
            }
            Packet::State(state) => {
                if state.device_id == self.identity.device_id {
                    return None;
                }
                let is_new_peer = !self.peers.contains_key(&state.device_id);
                self.learn_peer(&state, source, now);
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
    pub fn poll(&mut self, now: Duration, local: &LocalState) -> Vec<StatePacket> {
        self.prune_peers(now);
        let packets = match &self.transport {
            Some(transport) => transport.recv_all(),
            None => Vec::new(),
        };
        let mut accepted = Vec::new();
        for (bytes, source) in packets {
            let Some(packet) = decode_packet(&bytes) else {
                continue;
            };
            if let Some(state) = self.handle_packet_from(packet, Some(source), now, local) {
                accepted.push(state);
            }
        }
        self.last_now = Some(now);
        self.persist_if_due(now);
        accepted
    }

    /// Отправляет state с учётом startup/immediate/heartbeat/грязного состояния.
    /// Отправка при перетаскивании ползунков ограничена ~25 Гц с trailing edge.
    pub fn flush(&mut self, now: Duration, local: &LocalState) {
        self.prune_peers(now);
        let due_immediate = !self.startup_sent || self.immediate_send;
        let due_dirty = self.dirty
            && self
                .last_dirty_send
                .is_none_or(|last| now.saturating_sub(last) >= DIRTY_THROTTLE);
        let due_heartbeat = self
            .last_sent
            .is_none_or(|last| now.saturating_sub(last) >= HEARTBEAT_INTERVAL);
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
        let unicast = self.unicast_destinations();
        transport.send(&bytes, &unicast);
        self.startup_sent = true;
        self.immediate_send = false;
        self.dirty = false;
        self.last_sent = Some(now);
        self.last_dirty_send = Some(now);
        self.persist_if_due(now);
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
            let unicast = self.unicast_destinations();
            transport.send(&encode_packet(&bye), &unicast);
        }
        if self.persist_pending || self.peers_path.is_some() {
            self.persist_known_peers_now(self.last_now.unwrap_or_default());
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
mod tests;
