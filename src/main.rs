//! Radio Medved Widget — standalone tray player for Windows and Linux.
//!
//! The application decodes AAC radio streams in-process and renders its compact
//! UI with `tiny-skia`. Platform backends live in [`platform`].

#![cfg_attr(all(windows, not(debug_assertions)), windows_subsystem = "windows")]

mod audio;
mod controller;
mod metadata;
mod model;
mod platform;
mod ui;

pub const APP_USER_AGENT: &str = concat!("RadioMedvedWidget/", env!("CARGO_PKG_VERSION"));

fn print_help() {
    println!(
        "radio-medved-widget {}\n\n\
         Автономный виджет Radio Medved / Zoomer Radio для системного трея.\n\
         Без mpd/mpv/ffmpeg/curl: поток AAC декодируется встроенным Symphonia и\n\
         выводится через системный аудиовыход (WASAPI на Windows, ALSA/Pulse на Linux).\n\n\
         Использование:\n  \
         radio-medved-widget [--hidden]   запустить виджет (по умолчанию окно показано)\n  \
         radio-medved-widget --decode-test [medved|zoomer] [секунды] [320|128]\n  \
         radio-medved-widget --metadata-test [medved|zoomer]\n  \
         radio-medved-widget --audio-test   проверить открытие системного аудиовыхода\n  \
         radio-medved-widget --play-test [medved|zoomer] [секунды]\n  \
         radio-medved-widget --version\n  \
         radio-medved-widget --help\n\n\
         Управление: клик по названию станции сверху — переключить Medved/Zoomer,\n\
         круг — плей/пауза, AAC 320/128 — качество вещания, radiomedved.ru —\n\
         официальный сайт, крестик/Esc — скрыть в трей; иконка в трее:\n\
         ЛКМ (Windows) — показать/скрыть, ПКМ — меню (включая качество),\n\
         ЛКМ (Linux AppIndicator) — меню трея.",
        env!("CARGO_PKG_VERSION")
    );
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    match args.get(1).map(String::as_str) {
        Some("--help") | Some("-h") => {
            print_help();
            return;
        }
        Some("--version") | Some("-V") => {
            println!("radio-medved-widget {}", env!("CARGO_PKG_VERSION"));
            return;
        }
        Some("--play-test") => {
            let station_id = args.get(2).map(String::as_str).unwrap_or("medved");
            let seconds = args
                .get(3)
                .and_then(|value| value.parse::<u64>().ok())
                .unwrap_or(3);
            let Some(index) = model::station_index(station_id) else {
                eprintln!("неизвестная станция: {station_id}");
                std::process::exit(2);
            };
            let mut engine = audio::AudioEngine::new(100);
            if let Some(err) = engine.init_error() {
                eprintln!("play-test: {err}");
                std::process::exit(1);
            }
            let (tx, rx) = crossbeam_channel::unbounded();
            engine.play(
                &model::STATIONS[index],
                model::STATIONS[index].default_quality(),
                tx,
            );
            let deadline = std::time::Instant::now() + std::time::Duration::from_secs(seconds);
            let mut connected = false;
            while std::time::Instant::now() < deadline {
                while let Ok(event) = rx.try_recv() {
                    if let model::UiEvent::AudioStatus { error, .. } = event {
                        match error {
                            Some(err) => eprintln!("play-test audio: {err}"),
                            None => {
                                connected = true;
                                println!("play-test connected station={station_id}");
                            }
                        }
                    }
                }
                std::thread::sleep(std::time::Duration::from_millis(100));
            }
            engine.stop();
            if !connected {
                eprintln!("play-test: поток не подключился");
                std::process::exit(1);
            }
            return;
        }
        Some("--audio-test") => {
            let engine = audio::AudioEngine::new(100);
            match engine.init_error() {
                Some(err) => {
                    eprintln!("audio-test: {err}");
                    std::process::exit(1);
                }
                None => println!("audio-test: ok (default output sink opened)"),
            }
            return;
        }
        Some("--metadata-test") => {
            let station_id = args.get(2).map(String::as_str).unwrap_or("medved");
            let agent = metadata::make_agent();
            match metadata::fetch_track(&agent, station_id) {
                Ok(track) => {
                    let cover = if track.cover_url.is_empty() {
                        "none".to_string()
                    } else {
                        match metadata::fetch_cover_png(&agent, &track.cover_url) {
                            Ok(png) => format!("png={} bytes", png.len()),
                            Err(err) => format!("cover-error={err}"),
                        }
                    };
                    println!(
                        "metadata-test station={} artist={:?} title={:?} cover_url={:?} {}",
                        station_id, track.artist, track.title, track.cover_url, cover
                    );
                }
                Err(err) => {
                    eprintln!("metadata-test: {err}");
                    std::process::exit(1);
                }
            }
            return;
        }
        Some("--decode-test") => {
            let station_id = args.get(2).map(String::as_str).unwrap_or("medved");
            let seconds = args
                .get(3)
                .and_then(|value| value.parse::<u64>().ok())
                .unwrap_or(3);
            let Some(index) = model::station_index(station_id) else {
                eprintln!("неизвестная станция: {station_id} (ожидается medved или zoomer)");
                std::process::exit(2);
            };
            let station = &model::STATIONS[index];
            let quality = match args.get(4) {
                Some(id) => match station.quality_by_id(id) {
                    Some(quality) => quality,
                    None => {
                        eprintln!("неизвестное качество для {}: {id}", station.id);
                        std::process::exit(2);
                    }
                },
                None => station.default_quality(),
            };
            match audio::decode_probe_quality(station, quality, seconds) {
                Ok(stats) => {
                    println!(
                        "decode-test station={} quality={} frames={} samples={} duration_ms={} peak={:.4} rms={:.4}",
                        station.id,
                        quality.id,
                        stats.frames,
                        stats.samples,
                        stats.samples * 1000 / (audio::STREAM_SAMPLE_RATE as u64 * audio::STREAM_CHANNELS as u64),
                        stats.peak,
                        stats.rms
                    );
                    if stats.frames == 0 || stats.peak == 0.0 {
                        std::process::exit(1);
                    }
                }
                Err(err) => {
                    eprintln!("decode-test: {err}");
                    std::process::exit(1);
                }
            }
            return;
        }
        _ => {}
    }

    let show_initially = !args.iter().any(|arg| arg == "--hidden");
    if let Err(err) = platform::run_platform(show_initially) {
        eprintln!("radio-medved-widget: {err}");
        std::process::exit(1);
    }
}
