//! Application controller: station/quality selection, playback state, volume,
//! mute handling, metadata events and configuration persistence.

use std::time::Instant;

use crossbeam_channel::Sender;

use crate::audio::AudioEngine;
use crate::equalizer::{EqualizerSettings, EQ_PRESETS};
use crate::lan_sync::{
    EqualizerPacket, LanSync, LocalState, NowPlayingPacket, PlaybackPacket, StatePacket,
};
use crate::metadata::{
    new_shared_station, set_shared_station, spawn_metadata_worker, SharedStation,
};
use crate::model::{
    station_index, AppState, Config, EqDrag, MediaKey, Playback, Shortcut, TrayState, UiEvent,
    UiHit, OFFICIAL_SITE, STATIONS, VOLUME_MAX,
};
use crate::platform;
use crate::ui;

pub struct Controller {
    pub state: AppState,
    audio: AudioEngine,
    shared_station: SharedStation,
    tx: Sender<UiEvent>,
    lan: LanSync,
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
        };
        let now = Instant::now();
        let snapshot = lan_snapshot_for(&controller.state);
        controller.lan.flush(now, &snapshot);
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

    /// Опрашивает LAN Sync: принимает удалённые состояния, обновляет peer'ы,
    /// отправляет heartbeat/грязное состояние. Возвращает true, если UI
    /// требуется перерисовка.
    pub fn lan_tick(&mut self) -> bool {
        let now = Instant::now();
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

    fn apply_remote_state(&mut self, remote: &StatePacket) -> bool {
        let Some(remote) = remote.clone().normalized() else {
            return false;
        };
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

        if let Some(playback) = &remote.playback {
            let action = plan_remote_playback(&self.state, Some(playback));
            if let Some(target_quality) = playback_quality_id(playback) {
                if self.state.quality_id != target_quality {
                    self.state.quality_id = target_quality.to_string();
                    config_changed = true;
                }
            }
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

    pub fn play_station(&mut self, index: usize) {
        self.start_station(index, true);
        self.note_local_change();
    }

    pub fn select_station_from_header(&mut self, index: usize) {
        if index >= STATIONS.len() {
            return;
        }
        if self.state.selected == Some(index) {
            if self.state.paused {
                self.start_station(index, false);
                self.note_local_change();
            }
        } else {
            self.play_station(index);
        }
    }

    pub fn toggle_play_pause(&mut self) {
        match self.state.selected {
            Some(index) if self.state.paused => {
                self.start_station(index, false);
                self.note_local_change();
            }
            Some(_) => {
                self.audio.pause();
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
                self.start_station(index, false);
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
        self.state.tray_state()
    }

    pub fn open_website(&mut self) {
        platform::open_url(OFFICIAL_SITE);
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn snapshot_maps_desktop_fields_and_always_has_playback() {
        let mut state = AppState::new(80, "320".to_string());
        state.muted = true;
        state.equalizer = EqualizerSettings::preset("Bass Boost");
        let snapshot = lan_snapshot_for(&state);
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
}
