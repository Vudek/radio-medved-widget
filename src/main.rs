//! Radio Medved Widget — standalone tray player for Windows and Linux.
//!
//! The application decodes AAC radio streams in-process and renders its compact
//! UI with `tiny-skia`. Platform backends live in [`platform`].

#![cfg_attr(all(windows, not(debug_assertions)), windows_subsystem = "windows")]

mod audio;
mod controller;
mod equalizer;
mod lan_sync;
mod metadata;
mod model;
mod platform;
mod ui;
mod updater;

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
         radio-medved-widget --render-preview <каталог>  сохранить PNG-превью\n  \
         radio-medved-widget --check-update  проверить обновление на GitHub\n  \
         radio-medved-widget --version\n  \
         radio-medved-widget --help\n\n\
         Управление: квадратные кнопки Play/Pause, Prev, Next, Mute и ползунок\n\
         громкости; клик по строке станции — запуск эфира, по статусу\n\
         «320 kbps • AAC» — выбор качества; вкладка «Эквалайзер» — 10-полосный\n\
         эквалайзер, пресеты, предусилитель, включение и сброс; крестик/Esc —\n\
         скрыть в трей (Esc также закрывает меню и вкладку эквалайзера).\n\
         Иконка в трее: ЛКМ (Windows) — показать/скрыть, ПКМ — меню\n\
         (включая качество и «Проверить обновления»), ЛКМ (Linux\n\
         AppIndicator) — меню трея. Обновление скачивается с GitHub,\n\
         проверяется по SHA-256, заменяет исполняемый файл и перезапускает\n\
         виджет.\n\n\
         LAN-синхронизация: находит другие Radio Medved в локальной сети\n\
         (UDP 47820, multicast/broadcast + обмен адресами и прямым unicast\n\
         в обход VPN-интерфейсов, без шифрования), синхронизирует станцию,\n\
         качество, плей/паузу, громкость, mute и эквалайзер, а в подменю\n\
         трея «Устройство воспроизведения» можно выбрать, на каком из\n\
         устройств реально звучит эфир.\n\n\
         Клавиши окна: Пробел — плей/пауза, M — mute, ←/→ — станции,\n\
         1/2 — станция, ↑/↓ — громкость, Q — качество, Esc — закрыть меню/\n\
         эквалайзер или скрыть окно (Linux: Ctrl+Q — выход).",
        env!("CARGO_PKG_VERSION")
    );
}

fn render_previews(dir: &str) -> Result<(), String> {
    let target = std::path::Path::new(dir);
    std::fs::create_dir_all(target).map_err(|err| format!("каталог {dir}: {err}"))?;

    let agent = metadata::make_agent();
    let (track, cover) = match metadata::fetch_track(&agent, "medved") {
        Ok(track) => {
            let cover = if track.cover_url.is_empty() {
                None
            } else {
                metadata::fetch_cover_png(&agent, &track.cover_url).ok()
            };
            (track, cover)
        }
        Err(_) => (
            model::Track {
                title: "Love Out Loud".to_string(),
                artist: "DASH BERLIN".to_string(),
                cover_url: String::new(),
            },
            None,
        ),
    };

    let playing = |paused: bool| {
        let mut state = model::AppState::new(80, "320".to_string());
        state.selected = Some(0);
        state.last_station = 0;
        state.paused = paused;
        state.track = Some(track.clone());
        state.cover_png = cover.clone();
        state.cover_version = 1;
        state
    };

    let idle = model::AppState::new(80, "320".to_string());
    let main = playing(false);
    let paused = playing(true);
    let mut volume = playing(false);
    volume.volume = 35;
    volume.hover = Some(model::UiHit::VolumeSlider);
    let mut quality = playing(false);
    quality.quality_menu_open = true;
    quality.hover = Some(model::UiHit::QualityOption(1));
    let mut hover = playing(false);
    hover.hover = Some(model::UiHit::Station(1));
    let mut equalizer_view = playing(false);
    equalizer_view.equalizer = equalizer::EqualizerSettings::preset("Bass Boost");
    equalizer_view.equalizer_open = true;

    let mut renderer = ui::Renderer::new()?;
    let previews = [
        ("desktop-idle.png", &idle),
        ("desktop-main.png", &main),
        ("desktop-hover.png", &hover),
        ("desktop-paused.png", &paused),
        ("desktop-volume.png", &volume),
        ("desktop-quality.png", &quality),
        ("desktop-equalizer.png", &equalizer_view),
    ];
    for (name, state) in previews {
        let png = renderer.render_png(state)?;
        let path = target.join(name);
        std::fs::write(&path, png).map_err(|err| format!("{}: {err}", path.display()))?;
        println!("preview {}", path.display());
    }
    Ok(())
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
        Some("--check-update") => {
            match updater::check_latest(env!("CARGO_PKG_VERSION"), APP_USER_AGENT) {
                Ok(Some(info)) => println!(
                    "check-update: доступно обновление {} ({}) {}",
                    updater::version_label(&info.version),
                    info.asset_name,
                    info.html_url
                ),
                Ok(None) => println!(
                    "check-update: установлена последняя версия {}",
                    env!("CARGO_PKG_VERSION")
                ),
                Err(err) => {
                    eprintln!("check-update: {err}");
                    std::process::exit(1);
                }
            }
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
        Some("--render-preview") => {
            let Some(dir) = args.get(2) else {
                eprintln!("использование: radio-medved-widget --render-preview <каталог>");
                std::process::exit(2);
            };
            if let Err(err) = render_previews(dir) {
                eprintln!("render-preview: {err}");
                std::process::exit(1);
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
