//! Domain model: stations, broadcast qualities, UI hit targets, tray state and
//! persisted configuration.

use std::fs;
use std::path::PathBuf;
use std::time::{SystemTime, UNIX_EPOCH};

use serde::{Deserialize, Serialize};

use crate::equalizer::EqualizerSettings;
use crate::updater::{UpdateInfo, UpdateUiState};

/// Compact vertical desktop window.
pub const WINDOW_W: u16 = 360;
pub const WINDOW_H: u16 = 432;
pub const VOLUME_MAX: u32 = 100;
pub const API_NOW_PLAYING: &str = "https://www.radiomedved.ru/api/now-playing?channel=";
pub const WEB_BASE: &str = "https://www.radiomedved.ru";
pub const OFFICIAL_SITE: &str = "https://www.radiomedved.ru/";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Quality {
    pub id: &'static str,
    pub label: &'static str,
    pub bitrate: u32,
    pub url: &'static str,
}

pub struct Station {
    pub id: &'static str,
    pub name: &'static str,
    /// Short genre/category label shown at the right edge of a station row.
    pub subtitle: &'static str,
    pub qualities: &'static [Quality],
    pub panel_png: &'static [u8],
    pub panel_ico: &'static [u8],
}

pub const MEDVED_QUALITIES: &[Quality] = &[
    Quality {
        id: "320",
        label: "320 kbps • AAC",
        bitrate: 320,
        url: "https://air.radiomedved.ru/rm320_main",
    },
    Quality {
        id: "128",
        label: "128 kbps • AAC",
        bitrate: 128,
        url: "https://air.radiomedved.ru/rm128_main",
    },
];

pub const ZOOMER_QUALITIES: &[Quality] = &[Quality {
    id: "320",
    label: "320 kbps • AAC",
    bitrate: 320,
    url: "https://air.radiomedved.ru/mzr320_main",
}];

pub const STATIONS: [Station; 2] = [
    Station {
        id: "medved",
        name: "Radio Medved",
        subtitle: "Dance / Hits",
        qualities: MEDVED_QUALITIES,
        panel_png: include_bytes!("../assets/radio/panel-medved.png"),
        panel_ico: include_bytes!("../assets/radio/tray-medved.ico"),
    },
    Station {
        id: "zoomer",
        name: "Zoomer Radio",
        subtitle: "Зумерское радио",
        qualities: ZOOMER_QUALITIES,
        panel_png: include_bytes!("../assets/radio/panel-zoomer.png"),
        panel_ico: include_bytes!("../assets/radio/tray-zoomer.ico"),
    },
];

#[allow(dead_code)]
pub const IDLE_PNG: &[u8] = include_bytes!("../assets/radio/panel-idle.png");
#[allow(dead_code)]
pub const IDLE_ICO: &[u8] = include_bytes!("../assets/radio/tray-idle.ico");

/// Converts days since 1970-01-01 to (year, month, day), proleptic Gregorian.
fn civil_from_days(days: i64) -> (i32, u32, u32) {
    let z = days + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = (z - era * 146_097) as u64;
    let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365;
    let mut year = yoe as i64 + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let day = (doy - (153 * mp + 2) / 5 + 1) as u32;
    let month = if mp < 10 { mp + 3 } else { mp - 9 } as u32;
    if month <= 2 {
        year += 1;
    }
    (year as i32, month, day)
}

/// New Year logo window: December 25 through January 8 inclusive, Moscow time
/// (UTC+3, no daylight saving).
pub fn is_new_year_event_at(unix_secs: u64) -> bool {
    let moscow_secs = unix_secs as i64 + 3 * 3_600;
    let days = moscow_secs.div_euclid(86_400);
    let (_, month, day) = civil_from_days(days);
    (month == 12 && day >= 25) || (month == 1 && day <= 8)
}

pub fn is_new_year_event() -> bool {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| is_new_year_event_at(duration.as_secs()))
        .unwrap_or(false)
}

pub fn station_index(id: &str) -> Option<usize> {
    STATIONS.iter().position(|station| station.id == id)
}

impl Station {
    pub fn quality_by_id(&self, id: &str) -> Option<&'static Quality> {
        self.qualities.iter().find(|quality| quality.id == id)
    }

    pub fn default_quality(&self) -> &'static Quality {
        &self.qualities[0]
    }
}

pub fn normalize_cover_url(raw: &str) -> String {
    let raw = raw.trim();
    if raw.is_empty() {
        return String::new();
    }
    if raw.starts_with("http://") || raw.starts_with("https://") {
        return raw.to_string();
    }
    if raw.starts_with('/') {
        format!("{WEB_BASE}{raw}")
    } else {
        format!("{WEB_BASE}/{raw}")
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Track {
    pub title: String,
    pub artist: String,
    pub cover_url: String,
}

impl Track {
    pub fn display_artist(&self, station_index: usize) -> String {
        if self.artist.trim().is_empty() {
            STATIONS[station_index].name.to_string()
        } else {
            self.artist.clone()
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum UiHit {
    Station(usize),
    PlayPause,
    PrevStation,
    NextStation,
    Quality,
    QualityOption(usize),
    Preset(usize),
    StationsTab,
    EqualizerTab,
    EqualizerPower,
    EqualizerReset,
    EqBand(usize),
    EqPreamp,
    DismissMenu,
    Close,
    VolumeMute,
    VolumeSlider,
    UpdateAction,
    UpdateDismiss,
    UpdateBanner,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum EqDrag {
    Band(usize),
    Preamp,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum TrayAction {
    Show,
    PlayStation(usize),
    Stop,
    SetQuality(&'static str),
    SelectDevice(String),
    OpenWebsite,
    CheckUpdates,
    #[allow(dead_code)]
    InstallUpdate,
    Exit,
}

/// Multimedia key press delivered by the OS.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MediaKey {
    Play,
    Pause,
    PlayPause,
    Stop,
    Next,
    Previous,
}

/// Keyboard shortcut while the compact window has focus.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Shortcut {
    PlayPause,
    Mute,
    VolumeUp,
    VolumeDown,
    PreviousStation,
    NextStation,
    SelectStation(usize),
    CycleQuality,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Playback {
    Stopped,
    Paused,
    Playing,
}

/// What the OS media controls show about the player.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct NowPlaying {
    pub playback: Playback,
    pub title: String,
    pub artist: String,
}

#[derive(Clone, Debug)]
pub enum UiEvent {
    Media {
        station: String,
        track: Track,
    },
    MediaError {
        station: String,
        message: String,
    },
    Cover {
        station: String,
        cover_url: String,
        png: Vec<u8>,
    },
    AudioStatus {
        station: String,
        error: Option<String>,
    },
    MediaKey(MediaKey),
    UpdateChecked(Result<Option<UpdateInfo>, String>),
    UpdateProgress {
        downloaded: u64,
        total: Option<u64>,
    },
    UpdateStaged(Result<(UpdateInfo, PathBuf), String>),
    #[allow(dead_code)]
    TrayAction(TrayAction),
    #[allow(dead_code)]
    TrayClick,
    #[allow(dead_code)]
    TrayContextMenu,
}

#[allow(dead_code)]
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct QualityMenuEntry {
    pub id: &'static str,
    pub label: &'static str,
    pub checked: bool,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TrayDeviceEntry {
    pub device_id: String,
    pub label: String,
    pub checked: bool,
    pub enabled: bool,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TrayState {
    pub icon: TrayIconKind,
    pub tooltip: String,
    pub track_label: String,
    pub qualities: Vec<QualityMenuEntry>,
    /// «Это устройство» + онлайн-peer'ы LAN Sync (заполняется Controller).
    pub devices: Vec<TrayDeviceEntry>,
    pub update_label: String,
    pub update_enabled: bool,
    pub update_install: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TrayIconKind {
    Idle,
    Station(usize),
}

#[allow(dead_code)]
impl TrayIconKind {
    pub fn png_bytes(self) -> &'static [u8] {
        match self {
            TrayIconKind::Idle => IDLE_PNG,
            TrayIconKind::Station(index) => STATIONS[index].panel_png,
        }
    }

    pub fn ico_bytes(self) -> &'static [u8] {
        match self {
            TrayIconKind::Idle => IDLE_ICO,
            TrayIconKind::Station(index) => STATIONS[index].panel_ico,
        }
    }

    pub fn resource_id(self) -> u16 {
        match self {
            TrayIconKind::Idle => 1,
            TrayIconKind::Station(0) => 2,
            TrayIconKind::Station(_) => 3,
        }
    }
}

pub struct AppState {
    pub selected: Option<usize>,
    pub last_station: usize,
    pub paused: bool,
    /// deviceId активного устройства LAN Sync (None — ещё не выбран).
    pub active_device_id: Option<String>,
    pub track: Option<Track>,
    pub cover_png: Option<Vec<u8>>,
    pub cover_version: u64,
    pub volume: u32,
    pub muted: bool,
    pub volume_open: bool,
    pub volume_anim: f32,
    pub dragging_volume: bool,
    pub quality_id: String,
    pub quality_menu_open: bool,
    pub equalizer: EqualizerSettings,
    pub equalizer_open: bool,
    pub eq_drag: Option<EqDrag>,
    pub hover: Option<UiHit>,
    pub error: Option<String>,
    pub update: UpdateUiState,
}

impl AppState {
    pub fn new(volume: u32, quality_id: String) -> Self {
        Self {
            selected: None,
            last_station: 0,
            paused: false,
            active_device_id: None,
            track: None,
            cover_png: None,
            cover_version: 0,
            volume: volume.min(VOLUME_MAX),
            muted: false,
            volume_open: false,
            volume_anim: 0.0,
            dragging_volume: false,
            quality_id: quality_id.trim().to_string(),
            quality_menu_open: false,
            equalizer: EqualizerSettings::default(),
            equalizer_open: false,
            eq_drag: None,
            hover: None,
            error: None,
            update: UpdateUiState::default(),
        }
    }

    /// Volume actually sent to the audio engine (zero while muted).
    pub fn effective_volume(&self) -> u32 {
        if self.muted {
            0
        } else {
            self.volume
        }
    }

    pub fn clear_media(&mut self) {
        self.track = None;
        self.cover_png = None;
        self.cover_version = self.cover_version.wrapping_add(1);
    }

    pub fn active_station_index(&self) -> usize {
        self.selected
            .unwrap_or(self.last_station)
            .min(STATIONS.len() - 1)
    }

    pub fn active_station(&self) -> &'static Station {
        &STATIONS[self.active_station_index()]
    }

    /// Selected quality for a station (falls back to the station's default 320
    /// when the saved quality is not offered by that station).
    pub fn quality_for_station(&self, station_index: usize) -> &'static Quality {
        let station = &STATIONS[station_index.min(STATIONS.len() - 1)];
        station
            .quality_by_id(&self.quality_id)
            .unwrap_or_else(|| station.default_quality())
    }

    pub fn active_qualities(&self) -> &'static [Quality] {
        self.active_station().qualities
    }

    pub fn active_quality(&self) -> &'static Quality {
        self.quality_for_station(self.active_station_index())
    }

    pub fn quality_menu_entries(&self) -> Vec<QualityMenuEntry> {
        let station_index = self.active_station_index();
        let active = self.quality_for_station(station_index).id;
        STATIONS[station_index]
            .qualities
            .iter()
            .map(|quality| QualityMenuEntry {
                id: quality.id,
                label: quality.label,
                checked: quality.id == active,
            })
            .collect()
    }

    pub fn playback(&self) -> Playback {
        match self.selected {
            None => Playback::Stopped,
            Some(_) if self.paused => Playback::Paused,
            Some(_) => Playback::Playing,
        }
    }

    pub fn now_playing(&self) -> NowPlaying {
        let station_index = self.active_station_index();
        let (title, artist) = match &self.track {
            Some(track) => (track.title.clone(), track.display_artist(station_index)),
            None => (STATIONS[station_index].name.to_string(), String::new()),
        };
        NowPlaying {
            playback: self.playback(),
            title,
            artist,
        }
    }

    pub fn tray_state(&self) -> TrayState {
        let icon = self
            .selected
            .map(TrayIconKind::Station)
            .unwrap_or(TrayIconKind::Idle);
        let station_name = self.active_station().name;
        let tooltip = match (self.selected, &self.track) {
            (Some(_), Some(track)) => {
                let state = if self.paused {
                    "пауза"
                } else {
                    station_name
                };
                format!(
                    "Radio Medved — {} — {} — {}",
                    state, track.artist, track.title
                )
            }
            (Some(_), None) => format!(
                "Radio Medved — {} — {}",
                station_name,
                if self.paused {
                    "пауза"
                } else {
                    "подключение…"
                }
            ),
            _ => "Radio Medved — остановлено".to_string(),
        };
        let track_label = match (self.selected, &self.track) {
            (Some(_), Some(track)) => {
                let text = if track.artist.trim().is_empty() {
                    track.title.clone()
                } else {
                    format!("{} — {}", track.artist, track.title)
                };
                format!(
                    "Сейчас: {text}{}",
                    if self.paused { " (пауза)" } else { "" }
                )
            }
            (Some(_), None) => "Сейчас: подключение…".to_string(),
            _ => "Сейчас: эфир остановлен".to_string(),
        };
        TrayState {
            icon,
            tooltip,
            track_label,
            qualities: self.quality_menu_entries(),
            devices: Vec::new(),
            update_label: self.update.tray_label(),
            update_enabled: self.update.tray_enabled(),
            update_install: self.update.tray_installs(),
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Config {
    #[serde(default = "default_volume")]
    pub volume: u32,
    #[serde(default)]
    pub muted: bool,
    #[serde(default = "default_quality")]
    pub quality: String,
    #[serde(default)]
    pub equalizer: EqualizerSettings,
}

fn default_volume() -> u32 {
    100
}

fn default_quality() -> String {
    "320".to_string()
}

impl Default for Config {
    fn default() -> Self {
        Self {
            volume: 100,
            muted: false,
            quality: "320".to_string(),
            equalizer: EqualizerSettings::default(),
        }
    }
}

impl Config {
    pub fn path() -> PathBuf {
        dirs::config_dir()
            .unwrap_or_else(|| PathBuf::from("."))
            .join("radio-medved-widget")
            .join("config.json")
    }

    pub fn load() -> Self {
        fs::read_to_string(Self::path())
            .ok()
            .and_then(|text| serde_json::from_str::<Self>(&text).ok())
            .map(|mut config| {
                config.volume = config.volume.min(VOLUME_MAX);
                if config.quality.trim().is_empty() {
                    config.quality = default_quality();
                }
                config.equalizer = config.equalizer.normalized();
                config
            })
            .unwrap_or_default()
    }

    pub fn save(&self) {
        let path = Self::path();
        if let Some(parent) = path.parent() {
            let _ = fs::create_dir_all(parent);
        }
        let Ok(text) = serde_json::to_string_pretty(self) else {
            return;
        };
        let tmp = path.with_extension(format!("json.tmp.{}", std::process::id()));
        if fs::write(&tmp, text.as_bytes()).is_ok() && fs::rename(&tmp, &path).is_err() {
            let _ = fs::remove_file(&tmp);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn new_year_event_uses_moscow_window() {
        assert!(!is_new_year_event_at(1_798_145_999)); // 24.12.2026 23:59 MSK
        assert!(is_new_year_event_at(1_798_146_000)); // 25.12.2026 00:00 MSK
        assert!(is_new_year_event_at(1_799_441_999)); // 08.01.2027 23:59 MSK
        assert!(!is_new_year_event_at(1_799_442_000)); // 09.01.2027 00:00 MSK
    }

    #[test]
    fn muted_state_sends_zero_to_audio() {
        let mut state = AppState::new(80, "320".into());
        assert_eq!(state.effective_volume(), 80);
        state.muted = true;
        assert_eq!(state.effective_volume(), 0);
        state.volume = 35;
        assert_eq!(state.effective_volume(), 0);
        state.muted = false;
        assert_eq!(state.effective_volume(), 35);
    }

    #[test]
    fn now_playing_follows_playback_and_track() {
        let mut state = AppState::new(80, "320".into());
        assert_eq!(state.now_playing().playback, Playback::Stopped);
        state.selected = Some(1);
        let connecting = state.now_playing();
        assert_eq!(connecting.playback, Playback::Playing);
        assert_eq!(connecting.title, STATIONS[1].name);
        assert_eq!(connecting.artist, "");
        state.track = Some(Track {
            title: "Title".into(),
            artist: " ".into(),
            cover_url: String::new(),
        });
        state.paused = true;
        let paused = state.now_playing();
        assert_eq!(paused.playback, Playback::Paused);
        assert_eq!(paused.title, "Title");
        assert_eq!(paused.artist, STATIONS[1].name);
    }

    #[test]
    fn config_reads_legacy_and_equalizer_settings() {
        let legacy: Config =
            serde_json::from_str(r#"{"volume":42,"muted":true,"quality":"128"}"#).unwrap();
        assert_eq!(legacy.volume, 42);
        assert!(legacy.muted);
        assert_eq!(legacy.quality, "128");
        assert_eq!(legacy.equalizer, EqualizerSettings::default());

        let saved: Config = serde_json::from_str(
            r#"{"volume":80,"muted":false,"quality":"320","equalizer":{"enabled":true,"gains":[7.0,6.0,4.5],"preamp_db":-2.0,"preset":"Bass Boost"}}"#,
        )
        .unwrap();
        assert!(saved.equalizer.enabled);
        let normalized = saved.equalizer.normalized();
        assert_eq!(normalized.gains.len(), 10);
        assert_eq!(normalized.gains[2], 4.5);
        assert_eq!(normalized.preamp_db, -2.0);
        assert_eq!(normalized.preset, "Bass Boost");
    }

    #[test]
    fn cover_url_normalization() {
        assert_eq!(
            normalize_cover_url("/uploads/covers/a.jpg"),
            "https://www.radiomedved.ru/uploads/covers/a.jpg"
        );
        assert_eq!(
            normalize_cover_url("https://example.test/cover.webp"),
            "https://example.test/cover.webp"
        );
        assert_eq!(normalize_cover_url("  "), "");
    }

    #[test]
    fn tray_state_reflects_playback_and_quality() {
        let mut state = AppState::new(80, "128".into());
        let idle = state.tray_state();
        assert_eq!(idle.icon, TrayIconKind::Idle);
        assert!(idle.tooltip.contains("остановлено"));
        assert_eq!(idle.qualities.len(), 2);
        assert!(idle.qualities[1].checked);
        assert_eq!(idle.update_label, "Проверить обновления");
        assert!(idle.update_enabled);
        assert!(!idle.update_install);
        state.selected = Some(1); // Zoomer has only AAC 320
        let zoomer = state.tray_state();
        assert_eq!(zoomer.icon, TrayIconKind::Station(1));
        assert_eq!(zoomer.qualities.len(), 1);
        assert_eq!(zoomer.qualities[0].id, "320");
        assert_eq!(state.active_quality().label, "320 kbps • AAC");
        state.track = Some(Track {
            title: "Title".into(),
            artist: "Artist".into(),
            cover_url: String::new(),
        });
        let playing = state.tray_state();
        assert!(playing.tooltip.contains("Artist"));
        assert!(playing.tooltip.contains("Title"));
        assert_eq!(TrayIconKind::Station(0).resource_id(), 2);
        assert_eq!(TrayIconKind::Station(1).resource_id(), 3);
        assert_eq!(TrayIconKind::Idle.resource_id(), 1);
    }
}
