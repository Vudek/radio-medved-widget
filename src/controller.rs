//! Application controller: station/quality selection, playback state, volume,
//! mute handling, metadata events and configuration persistence.

use std::path::PathBuf;
use std::time::{Duration, Instant};

use crossbeam_channel::Sender;

use crate::audio::AudioEngine;
use crate::equalizer::{EqualizerSettings, EQ_PRESETS};
use crate::lan_sync::{
    EqualizerPacket, LanSync, LocalState, NowPlayingPacket, PeerInfo, PlaybackPacket, StatePacket,
};
use crate::metadata::{
    new_shared_station, set_shared_station, spawn_metadata_worker, SharedStation,
};
use crate::model::{
    station_index, AppState, Config, EqDrag, MediaKey, Playback, Shortcut, TrayDeviceEntry,
    TrayState, UiEvent, UiHit, OFFICIAL_SITE, STATIONS, VOLUME_MAX,
};
use crate::ui;
use crate::updater::{self, UpdateInfo, UpdateStatus};

pub struct Controller {
    pub state: AppState,
    audio: AudioEngine,
    shared_station: SharedStation,
    tx: Sender<UiEvent>,
    lan: LanSync,
    lan_clock_origin: Instant,
    exit_requested: bool,
    update_reveal_requested: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
enum PlaybackAction {
    Ignore,
    Stop,
    Pause {
        station_index: usize,
        station_changed: bool,
        was_playing: bool,
    },
    Play {
        station_index: usize,
        clear_media: bool,
    },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum LocalOwnershipDecision {
    PlayLocal { assign_self: bool },
    RemotePeer,
}

/// Решение для локальной команды эфира: если активно онлайн-peer-устройство,
/// команда уходит ему без запуска локального звука; если active пуст/self/оффлайн,
/// эфир играет локально, а при необходимости active назначается self.
fn decide_local_live_ownership(
    active_device_id: Option<&str>,
    self_id: &str,
    online_peer_ids: &[&str],
) -> LocalOwnershipDecision {
    if let Some(active) = active_device_id {
        if active == self_id {
            return LocalOwnershipDecision::PlayLocal { assign_self: false };
        }
        if online_peer_ids.contains(&active) {
            return LocalOwnershipDecision::RemotePeer;
        }
    }
    LocalOwnershipDecision::PlayLocal { assign_self: true }
}

fn playback_quality_id(playback: &PlaybackPacket) -> Option<&'static str> {
    match playback.station.as_deref()? {
        "zoomer" => Some("320"),
        "medved" => {
            if playback.quality == "128" {
                Some("128")
            } else {
                Some("320")
            }
        }
        _ => None,
    }
}

fn plan_remote_playback(state: &AppState, remote: Option<&PlaybackPacket>) -> PlaybackAction {
    // В desktop-виджете нет подкастов/превью, поэтому playback:null всегда
    // означает «не менять текущее воспроизведение».
    let Some(remote) = remote else {
        return PlaybackAction::Ignore;
    };
    let remote = remote.clone().normalized();
    let Some(station_id) = remote.station.as_deref() else {
        return if state.selected.is_some() || state.paused || state.track.is_some() {
            PlaybackAction::Stop
        } else {
            PlaybackAction::Ignore
        };
    };
    let Some(index) = station_index(station_id) else {
        return PlaybackAction::Ignore;
    };
    let target_quality = if STATIONS[index].id == "zoomer" {
        "320"
    } else {
        remote.quality.as_str()
    };
    if remote.playing {
        let already_playing = state.selected == Some(index)
            && !state.paused
            && state.quality_for_station(index).id == target_quality;
        if already_playing {
            PlaybackAction::Ignore
        } else {
            PlaybackAction::Play {
                station_index: index,
                clear_media: state.selected != Some(index),
            }
        }
    } else {
        let already_paused = state.selected == Some(index)
            && state.paused
            && state.quality_for_station(index).id == target_quality;
        if already_paused {
            PlaybackAction::Ignore
        } else {
            PlaybackAction::Pause {
                station_index: index,
                station_changed: state.selected != Some(index),
                was_playing: state.selected.is_some() && !state.paused,
            }
        }
    }
}

fn equalizer_equivalent(a: &EqualizerSettings, b: &EqualizerSettings) -> bool {
    let a = a.normalized();
    let b = b.normalized();
    a.enabled == b.enabled
        && a.preset == b.preset
        && (a.preamp_db - b.preamp_db).abs() <= 0.001
        && a.gains.len() == b.gains.len()
        && a.gains
            .iter()
            .zip(b.gains.iter())
            .all(|(left, right)| (left - right).abs() <= 0.001)
}

fn build_tray_devices(
    active_device_id: Option<&str>,
    self_id: &str,
    peers: &[PeerInfo],
) -> Vec<TrayDeviceEntry> {
    let mut sorted_peers: Vec<&PeerInfo> = peers.iter().collect();
    sorted_peers.sort_by(|a, b| {
        a.device_name
            .to_lowercase()
            .cmp(&b.device_name.to_lowercase())
            .then_with(|| a.device_id.cmp(&b.device_id))
    });
    let mut devices = vec![TrayDeviceEntry {
        device_id: self_id.to_string(),
        label: "Это устройство".to_string(),
        checked: active_device_id == Some(self_id),
        enabled: true,
    }];
    for peer in &sorted_peers {
        let label = if peer.device_name.trim().is_empty() {
            if peer.platform.trim().is_empty() {
                "Устройство Radio Medved".to_string()
            } else {
                peer.platform.clone()
            }
        } else {
            peer.device_name.clone()
        };
        devices.push(TrayDeviceEntry {
            device_id: peer.device_id.clone(),
            label,
            checked: active_device_id == Some(peer.device_id.as_str()),
            enabled: true,
        });
    }
    if let Some(active) = active_device_id {
        if active != self_id && !sorted_peers.iter().any(|peer| peer.device_id == active) {
            devices.push(TrayDeviceEntry {
                device_id: active.to_string(),
                label: "Устройство недоступно".to_string(),
                checked: true,
                enabled: false,
            });
        }
    }
    devices
}

fn open_url(url: &str) {
    #[cfg(target_os = "linux")]
    {
        let _ = std::process::Command::new("xdg-open").arg(url).spawn();
    }
    #[cfg(target_os = "windows")]
    {
        let _ = std::process::Command::new("rundll32")
            .args(["url.dll,FileProtocolHandler", url])
            .spawn();
    }
    #[cfg(not(any(target_os = "linux", target_os = "windows")))]
    {
        let _ = url;
    }
}

fn lan_snapshot_for(state: &AppState) -> LocalState {
    let playback = match state
        .selected
        .and_then(|index| STATIONS.get(index).map(|station| (index, station)))
    {
        Some((index, station)) => Some(
            PlaybackPacket {
                station: Some(station.id.to_string()),
                quality: state.quality_for_station(index).id.to_string(),
                playing: !state.paused,
            }
            .normalized(),
        ),
        None => Some(PlaybackPacket::stopped()),
    };
    LocalState {
        active_device_id: state.active_device_id.clone(),
        volume: state.volume.min(VOLUME_MAX) as f32 / VOLUME_MAX as f32,
        muted: state.muted,
        playback,
        equalizer: EqualizerPacket::from_settings(&state.equalizer),
        now_playing: state.track.as_ref().map(|track| NowPlayingPacket {
            title: track.title.clone(),
            artist: track.display_artist(state.active_station_index()),
        }),
    }
    .normalized()
}

impl Controller {
    pub fn new(tx: Sender<UiEvent>) -> Self {
        let config = Config::load();
        let initial_volume = if config.muted { 0 } else { config.volume };
        let mut audio = AudioEngine::new(initial_volume);
        let shared_station = new_shared_station();
        spawn_metadata_worker(tx.clone(), shared_station.clone());
        let mut state = AppState::new(config.volume, config.quality);
        state.muted = config.muted;
        state.equalizer = config.equalizer.clone();
        state.error = audio.init_error();
        audio.set_equalizer(&state.equalizer);
        let mut controller = Self {
            state,
            audio,
            shared_station,
            tx,
            lan: LanSync::new(),
            lan_clock_origin: Instant::now(),
            exit_requested: false,
            update_reveal_requested: false,
        };
        let snapshot = lan_snapshot_for(&controller.state);
        controller.lan.flush(Duration::ZERO, &snapshot);
        controller
    }

    fn save_config(&self) {
        Config {
            volume: self.state.volume,
            muted: self.state.muted,
            quality: self.state.quality_id.clone(),
            equalizer: self.state.equalizer.clone(),
        }
        .save();
    }

    fn note_local_change(&mut self) {
        self.lan.note_local_change();
    }

    fn ownership_decision(&self) -> LocalOwnershipDecision {
        let peers = self.lan.online_peers();
        let peer_ids: Vec<&str> = peers.iter().map(|peer| peer.device_id.as_str()).collect();
        decide_local_live_ownership(
            self.state.active_device_id.as_deref(),
            self.lan.device_id(),
            &peer_ids,
        )
    }

    /// Возвращает true, если локальная команда эфира должна реально играть
    /// звук на этом устройстве. При active == null/offline назначает self.
    fn ensure_live_owner_for_command(&mut self) -> bool {
        match self.ownership_decision() {
            LocalOwnershipDecision::RemotePeer => false,
            LocalOwnershipDecision::PlayLocal { assign_self } => {
                if assign_self {
                    self.state.active_device_id = Some(self.lan.device_id().to_string());
                }
                true
            }
        }
    }

    fn release_local_live_audio(&mut self) {
        // Останавливаем звук, но сохраняем зеркальное UI-состояние сессии.
        self.audio.pause();
    }

    /// Опрашивает LAN Sync: принимает удалённые состояния, обновляет peer'ы,
    /// отправляет heartbeat/грязное состояние. Возвращает true, если UI
    /// требуется перерисовка.
    pub fn lan_tick(&mut self) -> bool {
        let now = self.lan_clock_origin.elapsed();
        let snapshot = lan_snapshot_for(&self.state);
        let accepted = self.lan.poll(now, &snapshot);
        let mut changed = false;
        for remote in accepted {
            if self.apply_remote_state(&remote) {
                changed = true;
            }
        }
        let snapshot = lan_snapshot_for(&self.state);
        self.lan.flush(now, &snapshot);
        changed
    }

    fn apply_remote_start(&mut self, index: usize, clear_media: bool) {
        let Some(station) = STATIONS.get(index) else {
            return;
        };
        self.state.selected = Some(index);
        self.state.last_station = index;
        self.state.paused = false;
        self.state.error = self.audio.init_error();
        if clear_media {
            self.state.clear_media();
        }
        let quality = self.state.quality_for_station(index);
        self.audio.play(station, quality, self.tx.clone());
        set_shared_station(&self.shared_station, Some(station.id.to_string()));
    }

    fn apply_remote_stop(&mut self) -> bool {
        let had_playback = self.state.selected.is_some() || self.state.paused;
        let had_media = self.state.track.is_some() || self.state.cover_png.is_some();
        if !had_playback && !had_media {
            return false;
        }
        self.audio.stop();
        set_shared_station(&self.shared_station, None);
        self.state.selected = None;
        self.state.paused = false;
        self.state.clear_media();
        self.state.error = None;
        true
    }

    /// Принудительный план при передаче владения этому устройству: даже если
    /// зеркальное UI-состояние уже совпадало, локальный звук нужно запустить.
    fn forced_playback_action(state: &AppState, playback: &PlaybackPacket) -> PlaybackAction {
        let remote = playback.clone().normalized();
        let Some(station_id) = remote.station.as_deref() else {
            return if state.selected.is_some()
                || state.paused
                || state.track.is_some()
                || state.cover_png.is_some()
            {
                PlaybackAction::Stop
            } else {
                PlaybackAction::Ignore
            };
        };
        let Some(index) = station_index(station_id) else {
            return PlaybackAction::Ignore;
        };
        let station_changed = state.selected != Some(index);
        if remote.playing {
            PlaybackAction::Play {
                station_index: index,
                clear_media: station_changed,
            }
        } else {
            PlaybackAction::Pause {
                station_index: index,
                station_changed,
                was_playing: false,
            }
        }
    }

    /// Применяет удалённый эфир в режиме пульта: локальный звук не играет,
    /// но UI показывает общую сессию (станция/качество/play-pause).
    fn apply_mirror_playback(&mut self, playback: &PlaybackPacket) -> bool {
        let playback = playback.clone().normalized();
        self.audio.pause();
        let Some(station_id) = playback.station.as_deref() else {
            return self.apply_remote_stop();
        };
        let Some(index) = station_index(station_id) else {
            return false;
        };
        let station = &STATIONS[index];
        let mut changed = false;
        let station_changed = self.state.selected != Some(index);
        if station_changed {
            self.state.clear_media();
            changed = true;
        }
        let target_paused = !playback.playing;
        if station_changed || self.state.paused != target_paused || self.state.last_station != index
        {
            self.state.selected = Some(index);
            self.state.last_station = index;
            self.state.paused = target_paused;
            changed = true;
        }
        if self.state.error.is_some() {
            self.state.error = None;
            changed = true;
        }
        self.state.quality_menu_open = false;
        set_shared_station(&self.shared_station, Some(station.id.to_string()));
        changed
    }

    fn apply_remote_state(&mut self, remote: &StatePacket) -> bool {
        let Some(remote) = remote.clone().normalized() else {
            return false;
        };
        let self_id = self.lan.device_id().to_string();
        let previous_active = self.state.active_device_id.clone();
        let mut changed = false;
        let mut config_changed = false;

        let new_volume = ((remote.volume.clamp(0.0, 1.0) * VOLUME_MAX as f32).round() as i64)
            .clamp(0, VOLUME_MAX as i64) as u32;
        if self.state.volume != new_volume || self.state.muted != remote.muted {
            self.state.volume = new_volume;
            self.state.muted = remote.muted;
            self.audio.set_volume(self.state.effective_volume());
            changed = true;
            config_changed = true;
        }

        let new_eq = remote.equalizer.to_settings();
        if !equalizer_equivalent(&self.state.equalizer, &new_eq) {
            self.state.equalizer = new_eq;
            self.audio.set_equalizer(&self.state.equalizer);
            changed = true;
            config_changed = true;
        }

        match &remote.playback {
            None => {
                // Пакет подкаста/превью: не меняем ни воспроизведение, ни
                // activeDeviceId (уже применены громкость/mute/эквалайзер).
            }
            Some(playback) => {
                let was_self_active = previous_active.as_deref() == Some(self_id.as_str());
                let is_self_active = remote.active_device_id.as_deref() == Some(self_id.as_str());
                if previous_active != remote.active_device_id {
                    self.state.active_device_id = remote.active_device_id.clone();
                    changed = true;
                }
                let owner_action = if is_self_active {
                    Some(if was_self_active {
                        plan_remote_playback(&self.state, Some(playback))
                    } else {
                        Self::forced_playback_action(&self.state, playback)
                    })
                } else {
                    None
                };
                if let Some(target_quality) = playback_quality_id(playback) {
                    if self.state.quality_id != target_quality {
                        self.state.quality_id = target_quality.to_string();
                        changed = true;
                        config_changed = true;
                    }
                }
                if let Some(action) = owner_action {
                    match action {
                        PlaybackAction::Ignore => {}
                        PlaybackAction::Stop => {
                            if self.apply_remote_stop() {
                                changed = true;
                            }
                        }
                        PlaybackAction::Pause {
                            station_index,
                            station_changed,
                            was_playing,
                        } => {
                            if was_playing {
                                self.audio.pause();
                            }
                            if was_playing || station_changed {
                                set_shared_station(&self.shared_station, None);
                            }
                            if station_changed {
                                self.state.clear_media();
                            }
                            self.state.selected = Some(station_index);
                            self.state.last_station = station_index;
                            self.state.paused = true;
                            self.state.error = None;
                            self.state.quality_menu_open = false;
                            changed = true;
                        }
                        PlaybackAction::Play {
                            station_index,
                            clear_media,
                        } => {
                            self.apply_remote_start(station_index, clear_media);
                            changed = true;
                        }
                    }
                } else if self.apply_mirror_playback(playback) {
                    changed = true;
                }
            }
        }

        if config_changed {
            self.save_config();
        }
        changed
    }

    fn start_station(&mut self, index: usize, clear_media: bool) {
        let Some(station) = STATIONS.get(index) else {
            return;
        };
        self.state.selected = Some(index);
        self.state.last_station = index;
        self.state.paused = false;
        self.state.quality_menu_open = false;
        self.state.error = self.audio.init_error();
        if clear_media {
            self.state.track = None;
            self.state.clear_media();
        }
        let quality = self.state.quality_for_station(index);
        self.audio.play(station, quality, self.tx.clone());
        set_shared_station(&self.shared_station, Some(station.id.to_string()));
    }

    /// Обновляет только зеркальное состояние эфира, не запуская локальный звук.
    fn mirror_station(&mut self, index: usize, clear_media: bool) {
        let Some(station) = STATIONS.get(index) else {
            return;
        };
        let station_changed = self.state.selected != Some(index);
        self.state.selected = Some(index);
        self.state.last_station = index;
        self.state.paused = false;
        self.state.quality_menu_open = false;
        self.state.error = None;
        if clear_media || station_changed {
            self.state.track = None;
            self.state.clear_media();
        }
        set_shared_station(&self.shared_station, Some(station.id.to_string()));
    }

    pub fn play_station(&mut self, index: usize) {
        if index >= STATIONS.len() {
            return;
        }
        if self.ensure_live_owner_for_command() {
            self.start_station(index, true);
        } else {
            self.mirror_station(index, true);
        }
        self.note_local_change();
    }

    pub fn select_station_from_header(&mut self, index: usize) {
        if index >= STATIONS.len() {
            return;
        }
        if self.state.selected == Some(index) {
            if self.state.paused {
                if self.ensure_live_owner_for_command() {
                    self.start_station(index, false);
                } else {
                    self.mirror_station(index, false);
                }
                self.note_local_change();
            }
        } else {
            self.play_station(index);
        }
    }

    pub fn toggle_play_pause(&mut self) {
        match self.state.selected {
            Some(index) if self.state.paused => {
                if self.ensure_live_owner_for_command() {
                    self.start_station(index, false);
                } else {
                    self.mirror_station(index, false);
                }
                self.note_local_change();
            }
            Some(_) => {
                if self.ensure_live_owner_for_command() {
                    self.audio.pause();
                }
                self.state.paused = true;
                self.state.quality_menu_open = false;
                self.note_local_change();
            }
            None => self.play_station(self.state.last_station),
        }
    }

    pub fn handle_media_key(&mut self, key: MediaKey) {
        let playback = self.state.playback();
        match key {
            MediaKey::PlayPause => self.toggle_play_pause(),
            MediaKey::Play if playback != Playback::Playing => self.toggle_play_pause(),
            MediaKey::Pause if playback == Playback::Playing => self.toggle_play_pause(),
            MediaKey::Stop if playback != Playback::Stopped => self.stop(),
            MediaKey::Next => self.switch_station(1),
            MediaKey::Previous => self.switch_station(STATIONS.len() - 1),
            MediaKey::Play | MediaKey::Pause | MediaKey::Stop => {}
        }
    }

    /// Moves `offset` stations forward (wrapping); does nothing while stopped.
    fn switch_station(&mut self, offset: usize) {
        if let Some(index) = self.state.selected {
            self.play_station((index + offset) % STATIONS.len());
        }
    }

    /// Previous/next station from the window controls. When playback is
    /// stopped, both buttons start the last selected station.
    pub fn step_station(&mut self, offset: isize) {
        let Some(current) = self.state.selected else {
            self.play_station(self.state.last_station);
            return;
        };
        let count = STATIONS.len() as isize;
        let next = (current as isize + offset).rem_euclid(count) as usize;
        self.play_station(next);
    }

    pub fn stop(&mut self) {
        self.audio.stop();
        set_shared_station(&self.shared_station, None);
        self.state.selected = None;
        self.state.paused = false;
        self.state.quality_menu_open = false;
        self.state.eq_drag = None;
        self.state.dragging_volume = false;
        self.state.volume_open = false;
        self.state.clear_media();
        self.state.error = None;
        self.state.hover = None;
        self.note_local_change();
    }

    /// Выбирает устройство воспроизведения эфира (self или онлайн-peer).
    /// Возвращает true, если выбор изменился и состояние отправлено.
    pub fn select_active_device(&mut self, device_id: &str) -> bool {
        let self_id = self.lan.device_id().to_string();
        let is_self = device_id == self_id;
        if !is_self {
            let peers = self.lan.online_peers();
            if !peers.iter().any(|peer| peer.device_id == device_id) {
                return false;
            }
        }
        if self.state.active_device_id.as_deref() == Some(device_id) {
            return false;
        }
        self.state.active_device_id = Some(device_id.to_string());
        if is_self {
            if let Some(index) = self.state.selected {
                if self.state.paused {
                    // Пауза без подключения к потоку.
                    self.audio.pause();
                    set_shared_station(&self.shared_station, Some(STATIONS[index].id.to_string()));
                } else {
                    self.start_station(index, false);
                }
            } else {
                self.audio.stop();
                set_shared_station(&self.shared_station, None);
            }
        } else {
            self.release_local_live_audio();
        }
        self.note_local_change();
        true
    }

    pub fn set_quality_id(&mut self, quality_id: &str) {
        if self.state.quality_id == quality_id {
            self.state.quality_menu_open = false;
            return;
        }
        self.state.quality_id = quality_id.to_string();
        self.state.quality_menu_open = false;
        self.save_config();
        if let Some(index) = self.state.selected {
            let station = &STATIONS[index];
            if station.quality_by_id(quality_id).is_some() {
                if self.ensure_live_owner_for_command() {
                    self.start_station(index, false);
                } else {
                    self.mirror_station(index, false);
                }
            }
        }
        self.note_local_change();
    }

    pub fn select_quality_index(&mut self, index: usize) {
        let station_index = self.state.active_station_index();
        let quality = STATIONS[station_index].qualities.get(index).copied();
        if let Some(quality) = quality {
            self.set_quality_id(quality.id);
        }
    }

    pub fn toggle_quality_menu(&mut self) {
        if self.state.active_qualities().len() > 1 {
            self.state.quality_menu_open = !self.state.quality_menu_open;
        } else {
            self.state.quality_menu_open = false;
        }
    }

    pub fn close_menus(&mut self) {
        self.state.quality_menu_open = false;
    }

    pub fn show_stations_tab(&mut self) {
        self.state.equalizer_open = false;
        self.close_menus();
        self.state.eq_drag = None;
    }

    pub fn show_equalizer_tab(&mut self) {
        self.state.equalizer_open = true;
        self.close_menus();
    }

    pub fn toggle_equalizer_power(&mut self) {
        self.state.equalizer.enabled = !self.state.equalizer.enabled;
        self.equalizer_changed(true);
    }

    pub fn reset_equalizer(&mut self) {
        self.state.equalizer = EqualizerSettings::default();
        self.state.eq_drag = None;
        self.equalizer_changed(true);
    }

    pub fn apply_equalizer_preset(&mut self, index: usize) {
        let Some(preset) = EQ_PRESETS.get(index) else {
            return;
        };
        self.state.equalizer.apply_preset(preset);
        self.state.quality_menu_open = false;
        self.equalizer_changed(true);
    }

    pub fn begin_eq_band_drag(&mut self, index: usize, y: f32) {
        if index >= crate::equalizer::EQ_BANDS.len() {
            return;
        }
        self.state.eq_drag = Some(EqDrag::Band(index));
        self.set_eq_band_from_y(index, y, false);
    }

    pub fn begin_eq_preamp_drag(&mut self, x: f32) {
        self.state.eq_drag = Some(EqDrag::Preamp);
        self.set_eq_preamp_from_x(x, false);
    }

    pub fn drag_equalizer(&mut self, x: f32, y: f32) {
        match self.state.eq_drag {
            Some(EqDrag::Band(index)) => self.set_eq_band_from_y(index, y, false),
            Some(EqDrag::Preamp) => self.set_eq_preamp_from_x(x, false),
            None => {}
        }
    }

    pub fn end_equalizer_drag(&mut self) {
        if self.state.eq_drag.take().is_some() {
            self.equalizer_changed(true);
        }
    }

    fn set_eq_band_from_y(&mut self, index: usize, y: f32, persist: bool) {
        let value = ui::eq_band_db_from_y(y);
        self.state.equalizer.set_band(index, value);
        self.equalizer_changed(persist);
    }

    fn set_eq_preamp_from_x(&mut self, x: f32, persist: bool) {
        let value = ui::eq_preamp_from_x(x);
        self.state.equalizer.set_preamp(value);
        self.equalizer_changed(persist);
    }

    fn equalizer_changed(&mut self, persist: bool) {
        self.audio.set_equalizer(&self.state.equalizer);
        if persist {
            self.save_config();
        }
        self.note_local_change();
    }

    pub fn set_hover(&mut self, hover: Option<UiHit>) -> bool {
        let mut changed = false;
        if self.state.hover != hover {
            self.state.hover = hover;
            changed = true;
        }
        let was_open = self.state.volume_open;
        self.sync_volume_open();
        if self.state.volume_open != was_open {
            changed = true;
        }
        changed
    }

    fn sync_volume_open(&mut self) {
        let over_volume = matches!(
            self.state.hover,
            Some(UiHit::VolumeMute) | Some(UiHit::VolumeSlider)
        );
        self.state.volume_open = over_volume || self.state.dragging_volume;
    }

    pub fn toggle_mute(&mut self) {
        self.state.muted = !self.state.muted;
        self.audio.set_volume(self.state.effective_volume());
        self.save_config();
        self.note_local_change();
    }

    pub fn begin_volume_drag(&mut self, x: f32) {
        self.state.dragging_volume = true;
        self.state.volume_open = true;
        self.set_volume_from_x(x, false);
    }

    pub fn drag_volume(&mut self, x: f32) {
        if self.state.dragging_volume {
            self.set_volume_from_x(x, false);
        }
    }

    pub fn end_volume_drag(&mut self) {
        if self.state.dragging_volume {
            self.state.dragging_volume = false;
            self.sync_volume_open();
            self.save_config();
        }
    }

    fn set_volume_from_x(&mut self, x: f32, persist: bool) {
        let volume = ui::volume_from_x(x).min(VOLUME_MAX);
        self.state.volume = volume;
        self.state.muted = false;
        self.audio.set_volume(self.state.effective_volume());
        if persist {
            self.save_config();
        }
        self.note_local_change();
    }

    /// Advances the hover slide-out animation; returns true when a redraw is needed.
    pub fn tick_animation(&mut self, dt: f32) -> bool {
        let target = if self.state.volume_open || self.state.dragging_volume {
            1.0
        } else {
            0.0
        };
        let diff = self.state.volume_anim - target;
        if diff.abs() <= 0.001 {
            if self.state.volume_anim == target {
                return false;
            }
            self.state.volume_anim = target;
            return true;
        }
        let step = (dt / 0.14).max(0.0);
        self.state.volume_anim = if diff < 0.0 {
            (self.state.volume_anim + step).min(target)
        } else {
            (self.state.volume_anim - step).max(target)
        };
        true
    }

    /// Applies a keyboard shortcut from the desktop window.
    pub fn handle_shortcut(&mut self, shortcut: Shortcut) {
        match shortcut {
            Shortcut::PlayPause => self.toggle_play_pause(),
            Shortcut::Mute => self.toggle_mute(),
            Shortcut::VolumeUp => self.nudge_volume(5),
            Shortcut::VolumeDown => self.nudge_volume(-5),
            Shortcut::PreviousStation => self.step_station(-1),
            Shortcut::NextStation => self.step_station(1),
            Shortcut::SelectStation(index) => self.select_station_from_header(index),
            Shortcut::CycleQuality => self.cycle_quality(),
        }
    }

    fn nudge_volume(&mut self, delta: i32) {
        let next = (self.state.volume as i32 + delta).clamp(0, VOLUME_MAX as i32) as u32;
        self.state.volume = next;
        self.state.muted = false;
        self.audio.set_volume(self.state.effective_volume());
        self.save_config();
        self.note_local_change();
    }

    fn cycle_quality(&mut self) {
        let qualities = self.state.active_qualities();
        if qualities.len() < 2 {
            return;
        }
        let current_id = self.state.active_quality().id;
        let current_index = qualities
            .iter()
            .position(|quality| quality.id == current_id)
            .unwrap_or(0);
        self.select_quality_index((current_index + 1) % qualities.len());
    }

    pub fn tray_state(&self) -> TrayState {
        let mut tray = self.state.tray_state();
        let peers = self.lan.online_peers();
        tray.devices = build_tray_devices(
            self.state.active_device_id.as_deref(),
            self.lan.device_id(),
            &peers,
        );
        tray
    }

    pub fn open_website(&mut self) {
        open_url(OFFICIAL_SITE);
    }

    pub fn dismiss_update_banner(&mut self) {
        self.state.update.dismissed = true;
    }

    /// Tray menu action: installs an already-found update, otherwise checks.
    pub fn handle_update_menu_action(&mut self) {
        match &self.state.update.status {
            UpdateStatus::Available(_) => self.install_update(),
            UpdateStatus::Checking
            | UpdateStatus::Downloading { .. }
            | UpdateStatus::ReadyToRestart { .. } => {}
            UpdateStatus::Idle | UpdateStatus::UpToDate { .. } | UpdateStatus::Error(_) => {
                self.check_for_updates();
            }
        }
    }

    pub fn activate_update_banner_action(&mut self) {
        match &self.state.update.status {
            UpdateStatus::Available(_) => self.install_update(),
            UpdateStatus::Error(_) => self.check_for_updates(),
            _ => {}
        }
    }

    pub fn check_for_updates(&mut self) {
        if self.state.update.busy() {
            return;
        }
        self.state.update.status = UpdateStatus::Checking;
        self.state.update.dismissed = false;
        let tx = self.tx.clone();
        let spawn = std::thread::Builder::new()
            .name("update-check".to_string())
            .spawn(move || {
                let result =
                    updater::check_latest(env!("CARGO_PKG_VERSION"), crate::APP_USER_AGENT);
                let _ = tx.send(UiEvent::UpdateChecked(result));
            });
        if let Err(error) = spawn {
            self.state.update.status =
                UpdateStatus::Error(format!("не удалось запустить проверку обновлений: {error}"));
        }
    }

    pub fn install_update(&mut self) {
        if self.state.update.busy() {
            return;
        }
        let UpdateStatus::Available(info) = self.state.update.status.clone() else {
            return;
        };
        self.state.update.status = UpdateStatus::Downloading {
            version: info.version.clone(),
            downloaded: 0,
            total: None,
        };
        self.state.update.dismissed = false;
        let tx = self.tx.clone();
        let spawn = std::thread::Builder::new()
            .name("update-download".to_string())
            .spawn(move || {
                let result = download_and_stage(&info, &tx);
                let _ = tx.send(UiEvent::UpdateStaged(result));
            });
        if let Err(error) = spawn {
            self.state.update.status =
                UpdateStatus::Error(format!("не удалось запустить загрузку обновления: {error}"));
        }
    }

    /// Returns true once when a staged update has been applied and the app
    /// must shut down cleanly so the helper can replace and relaunch it.
    pub fn take_exit_request(&mut self) -> bool {
        std::mem::take(&mut self.exit_requested)
    }

    /// Returns true once when the window should be shown to reveal an update
    /// check/download result (available version, up-to-date or error).
    pub fn take_update_reveal_request(&mut self) -> bool {
        std::mem::take(&mut self.update_reveal_requested)
    }

    pub fn process_event(&mut self, event: UiEvent) -> bool {
        match event {
            UiEvent::Media { station, track } => {
                if self.selected_station_id() != Some(station.as_str()) {
                    return false;
                }
                let cover_changed = self
                    .state
                    .track
                    .as_ref()
                    .map(|current| current.cover_url != track.cover_url)
                    .unwrap_or(true);
                self.state.track = Some(track);
                if cover_changed {
                    self.state.cover_png = None;
                    self.state.cover_version = self.state.cover_version.wrapping_add(1);
                }
                self.state.error = None;
                true
            }
            UiEvent::MediaError { station, message } => {
                if self.selected_station_id() != Some(station.as_str()) {
                    return false;
                }
                if self.state.track.is_none()
                    && self.state.error.as_deref() != Some(message.as_str())
                {
                    self.state.error = Some(message);
                    return true;
                }
                false
            }
            UiEvent::Cover {
                station,
                cover_url,
                png,
            } => {
                if self.selected_station_id() != Some(station.as_str()) {
                    return false;
                }
                let matches_track = self
                    .state
                    .track
                    .as_ref()
                    .map(|track| track.cover_url == cover_url)
                    .unwrap_or(false);
                if !matches_track {
                    return false;
                }
                self.state.cover_png = Some(png);
                self.state.cover_version = self.state.cover_version.wrapping_add(1);
                true
            }
            UiEvent::AudioStatus { station, error } => {
                if self.selected_station_id() != Some(station.as_str()) {
                    return false;
                }
                match error {
                    Some(message) => {
                        if self.state.error.as_deref() != Some(message.as_str()) {
                            self.state.error = Some(message);
                            true
                        } else {
                            false
                        }
                    }
                    None => self.state.error.take().is_some(),
                }
            }
            UiEvent::MediaKey(key) => {
                self.handle_media_key(key);
                true
            }
            UiEvent::UpdateChecked(result) => {
                self.state.update.dismissed = false;
                self.state.update.status = match result {
                    Ok(Some(info)) => UpdateStatus::Available(info),
                    Ok(None) => UpdateStatus::UpToDate {
                        version: updater::display_version(env!("CARGO_PKG_VERSION")),
                    },
                    Err(message) => UpdateStatus::Error(message),
                };
                self.update_reveal_requested = true;
                true
            }
            UiEvent::UpdateProgress { downloaded, total } => {
                if let UpdateStatus::Downloading { version, .. } = &self.state.update.status {
                    let version = version.clone();
                    self.state.update.status = UpdateStatus::Downloading {
                        version,
                        downloaded,
                        total,
                    };
                    true
                } else {
                    false
                }
            }
            UiEvent::UpdateStaged(result) => {
                match result {
                    Ok((info, staged)) => match updater::apply_update(&staged) {
                        Ok(()) => {
                            self.state.update.status = UpdateStatus::ReadyToRestart {
                                version: info.version,
                            };
                            self.state.update.dismissed = false;
                            self.exit_requested = true;
                        }
                        Err(message) => {
                            self.state.update.status = UpdateStatus::Error(message);
                            self.state.update.dismissed = false;
                            self.update_reveal_requested = true;
                        }
                    },
                    Err(message) => {
                        self.state.update.status = UpdateStatus::Error(message);
                        self.state.update.dismissed = false;
                        self.update_reveal_requested = true;
                    }
                }
                true
            }
            UiEvent::TrayAction(_) | UiEvent::TrayClick | UiEvent::TrayContextMenu => false,
        }
    }

    fn selected_station_id(&self) -> Option<&'static str> {
        self.state
            .selected
            .and_then(|index| STATIONS.get(index))
            .map(|station| station.id)
    }

    pub fn shutdown(&mut self) {
        self.lan.shutdown();
        self.audio.stop();
        set_shared_station(&self.shared_station, None);
    }
}

fn download_and_stage(
    info: &UpdateInfo,
    tx: &Sender<UiEvent>,
) -> Result<(UpdateInfo, PathBuf), String> {
    let exe = updater::current_exe_path()?;
    let staged = updater::staging_path(&exe)?;
    let mut last_percent: Option<u64> = None;
    let mut last_bytes = 0u64;
    updater::download_update(info, &staged, crate::APP_USER_AGENT, |downloaded, total| {
        let percent = updater::download_percent(downloaded, total);
        let should_send = match (percent, last_percent) {
            (Some(current), Some(previous)) => current != previous,
            (Some(_), None) => true,
            (None, _) => last_bytes == 0 || downloaded.saturating_sub(last_bytes) >= 256 * 1024,
        };
        if should_send {
            last_percent = percent;
            last_bytes = downloaded;
            let _ = tx.send(UiEvent::UpdateProgress { downloaded, total });
        }
    })?;
    Ok((info.clone(), staged))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn snapshot_maps_desktop_fields_and_always_has_playback() {
        let mut state = AppState::new(80, "320".to_string());
        state.active_device_id = Some("self-device".to_string());
        state.muted = true;
        state.equalizer = EqualizerSettings::preset("Bass Boost");
        let snapshot = lan_snapshot_for(&state);
        assert_eq!(snapshot.active_device_id.as_deref(), Some("self-device"));
        assert_eq!(snapshot.volume, 0.8);
        assert!(snapshot.muted);
        assert_eq!(snapshot.equalizer.preset, "Bass Boost");
        assert_eq!(snapshot.equalizer.gains.len(), 10);
        let stopped = snapshot.playback.unwrap();
        assert_eq!(stopped.station, None);
        assert_eq!(stopped.quality, "320");
        assert!(!stopped.playing);

        state.selected = Some(1);
        state.paused = true;
        let paused = lan_snapshot_for(&state).playback.unwrap();
        assert_eq!(paused.station.as_deref(), Some("zoomer"));
        assert_eq!(paused.quality, "320");
        assert!(!paused.playing);

        state.selected = Some(0);
        state.paused = false;
        state.quality_id = "128".to_string();
        let playing = lan_snapshot_for(&state).playback.unwrap();
        assert_eq!(playing.station.as_deref(), Some("medved"));
        assert_eq!(playing.quality, "128");
        assert!(playing.playing);
    }

    #[test]
    fn playback_null_is_ignored_and_playback_plans_are_idempotent() {
        let mut state = AppState::new(80, "320".to_string());
        state.selected = Some(0);
        assert_eq!(plan_remote_playback(&state, None), PlaybackAction::Ignore);
        state.paused = true;
        assert_eq!(plan_remote_playback(&state, None), PlaybackAction::Ignore);
        state.selected = None;
        state.paused = false;
        assert_eq!(plan_remote_playback(&state, None), PlaybackAction::Ignore);

        state.selected = Some(0);
        let same_playing = PlaybackPacket {
            station: Some("medved".to_string()),
            quality: "320".to_string(),
            playing: true,
        };
        assert_eq!(
            plan_remote_playback(&state, Some(&same_playing)),
            PlaybackAction::Ignore
        );
        let other_quality = PlaybackPacket {
            quality: "128".to_string(),
            ..same_playing.clone()
        };
        assert_eq!(
            plan_remote_playback(&state, Some(&other_quality)),
            PlaybackAction::Play {
                station_index: 0,
                clear_media: false,
            }
        );
        let paused = PlaybackPacket {
            station: Some("medved".to_string()),
            quality: "320".to_string(),
            playing: false,
        };
        assert_eq!(
            plan_remote_playback(&state, Some(&paused)),
            PlaybackAction::Pause {
                station_index: 0,
                station_changed: false,
                was_playing: true,
            }
        );
        assert_eq!(
            plan_remote_playback(&state, Some(&PlaybackPacket::stopped())),
            PlaybackAction::Stop
        );

        state.selected = None;
        state.paused = false;
        assert_eq!(
            plan_remote_playback(&state, Some(&paused)),
            PlaybackAction::Pause {
                station_index: 0,
                station_changed: true,
                was_playing: false,
            }
        );
        let zoomer = PlaybackPacket {
            station: Some("zoomer".to_string()),
            quality: "128".to_string(),
            playing: true,
        }
        .normalized();
        assert_eq!(
            plan_remote_playback(&state, Some(&zoomer)),
            PlaybackAction::Play {
                station_index: 1,
                clear_media: true,
            }
        );
        state.selected = Some(1);
        state.paused = true;
        state.quality_id = "320".to_string();
        assert_eq!(
            plan_remote_playback(&state, Some(&zoomer)),
            PlaybackAction::Play {
                station_index: 1,
                clear_media: false,
            }
        );
        state.paused = false;
        assert_eq!(
            plan_remote_playback(&state, Some(&zoomer)),
            PlaybackAction::Ignore
        );
    }

    #[test]
    fn local_live_ownership_autoassigns_self_or_targets_online_peer() {
        assert_eq!(
            decide_local_live_ownership(None, "self", &[]),
            LocalOwnershipDecision::PlayLocal { assign_self: true }
        );
        assert_eq!(
            decide_local_live_ownership(Some("self"), "self", &["peer"]),
            LocalOwnershipDecision::PlayLocal { assign_self: false }
        );
        assert_eq!(
            decide_local_live_ownership(Some("peer"), "self", &["peer"]),
            LocalOwnershipDecision::RemotePeer
        );
        // Активный peer оффлайн (его нет среди онлайн-peer'ов) → self забирает эфир.
        assert_eq!(
            decide_local_live_ownership(Some("offline"), "self", &["peer"]),
            LocalOwnershipDecision::PlayLocal { assign_self: true }
        );
        // Регистр deviceId существенен (непрозрачная строка).
        assert_eq!(
            decide_local_live_ownership(Some("Peer"), "self", &["peer"]),
            LocalOwnershipDecision::PlayLocal { assign_self: true }
        );
    }

    #[test]
    fn forced_transfer_plan_starts_even_when_mirror_state_matches() {
        let mut state = AppState::new(80, "320".to_string());
        state.selected = Some(0);
        state.paused = false;
        let live = PlaybackPacket {
            station: Some("medved".to_string()),
            quality: "320".to_string(),
            playing: true,
        };
        assert_eq!(
            Controller::forced_playback_action(&state, &live),
            PlaybackAction::Play {
                station_index: 0,
                clear_media: false,
            }
        );
        let paused = PlaybackPacket {
            playing: false,
            ..live
        };
        assert_eq!(
            Controller::forced_playback_action(&state, &paused),
            PlaybackAction::Pause {
                station_index: 0,
                station_changed: false,
                was_playing: false,
            }
        );
        let stopped = PlaybackPacket::stopped();
        assert_eq!(
            Controller::forced_playback_action(&state, &stopped),
            PlaybackAction::Stop
        );
    }

    #[test]
    fn tray_device_entries_mark_active_peer_and_offline_active() {
        let peers = vec![
            PeerInfo {
                device_id: "peer-b".to_string(),
                device_name: "Android · Pixel".to_string(),
                platform: "android".to_string(),
                rev: 1,
                now_playing: None,
            },
            PeerInfo {
                device_id: "peer-a".to_string(),
                device_name: "macOS · Mac".to_string(),
                platform: "macos".to_string(),
                rev: 1,
                now_playing: None,
            },
        ];
        let devices = build_tray_devices(Some("peer-b"), "self-id", &peers);
        assert_eq!(devices.len(), 3);
        assert_eq!(devices[0].label, "Это устройство");
        assert_eq!(devices[0].device_id, "self-id");
        assert!(!devices[0].checked);
        assert_eq!(devices[1].label, "Android · Pixel");
        assert!(devices[1].checked);
        assert!(devices[1].enabled);
        let self_selected = build_tray_devices(Some("self-id"), "self-id", &peers);
        assert!(self_selected[0].checked);
        let offline = build_tray_devices(Some("gone"), "self-id", &peers);
        let unavailable = offline.last().unwrap();
        assert_eq!(unavailable.label, "Устройство недоступно");
        assert!(unavailable.checked);
        assert!(!unavailable.enabled);
    }
}
