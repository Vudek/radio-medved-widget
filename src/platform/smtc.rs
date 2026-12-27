//! Windows media keys: System Media Transport Controls. Windows routes
//! multimedia keys to the session and shows it in the media overlay.

use std::ffi::c_void;

use crossbeam_channel::Sender;
use souvlaki::{MediaControlEvent, MediaControls, MediaMetadata, MediaPlayback, PlatformConfig};

use crate::model::{AppState, MediaKey, NowPlaying, Playback, UiEvent};

pub struct MediaKeys {
    controls: MediaControls,
    last: Option<NowPlaying>,
}

impl MediaKeys {
    /// `hwnd` must be a top-level window of this process.
    pub fn new(tx: Sender<UiEvent>, hwnd: *mut c_void) -> Result<Self, String> {
        let mut controls = MediaControls::new(PlatformConfig {
            display_name: "Radio Medved",
            dbus_name: "radio_medved_widget",
            hwnd: Some(hwnd),
        })
        .map_err(|err| format!("медиа-кнопки: {err}"))?;
        // The handler runs on a system thread, so it only forwards events to the UI loop.
        controls
            .attach(move |event| {
                if let Some(event) = ui_event(event) {
                    let _ = tx.send(event);
                }
            })
            .map_err(|err| format!("медиа-кнопки: {err}"))?;
        Ok(Self {
            controls,
            last: None,
        })
    }

    /// Publishes playback status and track to the OS when they change. Windows
    /// relies on the status to decide whether the key means "play" or "pause".
    pub fn update(&mut self, state: &AppState) {
        let now = state.now_playing();
        if self.last.as_ref() == Some(&now) {
            return;
        }
        let _ = self.controls.set_metadata(MediaMetadata {
            title: Some(&now.title),
            artist: Some(&now.artist),
            ..MediaMetadata::default()
        });
        let _ = self.controls.set_playback(match now.playback {
            Playback::Stopped => MediaPlayback::Stopped,
            Playback::Paused => MediaPlayback::Paused { progress: None },
            Playback::Playing => MediaPlayback::Playing { progress: None },
        });
        self.last = Some(now);
    }
}

fn ui_event(event: MediaControlEvent) -> Option<UiEvent> {
    Some(match event {
        MediaControlEvent::Play => UiEvent::MediaKey(MediaKey::Play),
        MediaControlEvent::Pause => UiEvent::MediaKey(MediaKey::Pause),
        MediaControlEvent::Toggle => UiEvent::MediaKey(MediaKey::PlayPause),
        MediaControlEvent::Stop => UiEvent::MediaKey(MediaKey::Stop),
        MediaControlEvent::Next => UiEvent::MediaKey(MediaKey::Next),
        MediaControlEvent::Previous => UiEvent::MediaKey(MediaKey::Previous),
        // A live stream cannot be seeked.
        _ => return None,
    })
}
