//! Now-playing metadata and cover-art loading from the Radio Medved HTTP API.

use std::io::{Cursor, Read};
use std::sync::{Arc, Condvar, Mutex};
use std::thread;
use std::time::Duration;

use crossbeam_channel::Sender;
use image::imageops::FilterType;
use image::ImageFormat;
use serde::Deserialize;

use crate::model::{normalize_cover_url, Track, UiEvent, API_NOW_PLAYING};
use crate::APP_USER_AGENT;

const TRACK_REFRESH: Duration = Duration::from_secs(7);
const COVER_SIZE: u32 = 82;

pub type SharedStation = Arc<(Mutex<Option<String>>, Condvar)>;

pub fn new_shared_station() -> SharedStation {
    Arc::new((Mutex::new(None), Condvar::new()))
}

pub fn set_shared_station(shared: &SharedStation, station: Option<String>) {
    let (lock, cvar) = &**shared;
    let mut guard = lock.lock().unwrap_or_else(|e| e.into_inner());
    *guard = station;
    cvar.notify_all();
}

#[derive(Debug, Deserialize)]
struct ApiNowPlaying {
    #[serde(default)]
    title: String,
    #[serde(default)]
    artist: String,
    #[serde(default)]
    cover: String,
}

pub fn make_agent() -> ureq::Agent {
    ureq::AgentBuilder::new()
        .user_agent(APP_USER_AGENT)
        .timeout_connect(Duration::from_secs(10))
        .timeout_read(Duration::from_secs(10))
        .timeout_write(Duration::from_secs(10))
        .build()
}

pub fn fetch_track(agent: &ureq::Agent, station: &str) -> Result<Track, String> {
    let url = format!("{API_NOW_PLAYING}{station}");
    let body = agent
        .get(&url)
        .call()
        .map_err(|err| format!("now-playing: {err}"))?
        .into_string()
        .map_err(|err| format!("now-playing response: {err}"))?;
    let parsed: ApiNowPlaying =
        serde_json::from_str(&body).map_err(|err| format!("now-playing JSON: {err}"))?;
    let title = parsed.title.trim().to_string();
    if title.is_empty() {
        return Err("now-playing: пустое название трека".to_string());
    }
    let artist = parsed.artist.trim().to_string();
    let cover_url = normalize_cover_url(&parsed.cover);
    Ok(Track {
        title,
        artist,
        cover_url,
    })
}

pub fn fetch_cover_png(agent: &ureq::Agent, cover_url: &str) -> Result<Vec<u8>, String> {
    if cover_url.is_empty() {
        return Err("cover: пустой URL".to_string());
    }
    let resp = agent
        .get(cover_url)
        .call()
        .map_err(|err| format!("cover: {err}"))?;
    let mut bytes = Vec::new();
    resp.into_reader()
        .read_to_end(&mut bytes)
        .map_err(|err| format!("cover read: {err}"))?;
    let image = image::load_from_memory(&bytes).map_err(|err| format!("cover decode: {err}"))?;
    let resized = image.resize_exact(COVER_SIZE, COVER_SIZE, FilterType::Triangle);
    let mut cursor = Cursor::new(Vec::new());
    resized
        .write_to(&mut cursor, ImageFormat::Png)
        .map_err(|err| format!("cover encode: {err}"))?;
    Ok(cursor.into_inner())
}

pub fn spawn_metadata_worker(tx: Sender<UiEvent>, shared: SharedStation) {
    thread::spawn(move || {
        let agent = make_agent();
        let mut last_station: Option<String> = None;
        let mut last_cover_url = String::new();

        loop {
            let station = {
                let (lock, cvar) = &*shared;
                let mut guard = lock.lock().unwrap_or_else(|e| e.into_inner());
                while guard.is_none() {
                    guard = cvar.wait(guard).unwrap_or_else(|e| e.into_inner());
                }
                guard.clone().unwrap_or_default()
            };

            if last_station.as_deref() != Some(station.as_str()) {
                last_station = Some(station.clone());
                last_cover_url.clear();
            }

            match fetch_track(&agent, &station) {
                Ok(track) => {
                    let cover_url = track.cover_url.clone();
                    let _ = tx.send(UiEvent::Media {
                        station: station.clone(),
                        track,
                    });
                    if !cover_url.is_empty() && cover_url != last_cover_url {
                        match fetch_cover_png(&agent, &cover_url) {
                            Ok(png) => {
                                let _ = tx.send(UiEvent::Cover {
                                    station: station.clone(),
                                    cover_url: cover_url.clone(),
                                    png,
                                });
                                last_cover_url = cover_url;
                            }
                            Err(_) => {
                                // Retry on the next 7 s refresh.
                            }
                        }
                    }
                }
                Err(message) => {
                    let _ = tx.send(UiEvent::MediaError {
                        station: station.clone(),
                        message,
                    });
                }
            }

            let (lock, cvar) = &*shared;
            let guard = lock.lock().unwrap_or_else(|e| e.into_inner());
            let _ = cvar
                .wait_timeout_while(guard, TRACK_REFRESH, |current| {
                    current.as_deref() == Some(station.as_str())
                })
                .unwrap_or_else(|e| e.into_inner());
        }
    });
}
