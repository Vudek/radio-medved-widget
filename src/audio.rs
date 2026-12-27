//! ADTS stream parsing, built-in AAC decoding (`symphonia`) and audio output
//! through `rodio`/`cpal`.

use std::collections::VecDeque;
use std::io::{self, Read};
use std::num::{NonZeroU16, NonZeroU32};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use crossbeam_channel::Sender;
use rodio::source::Source;
use rodio::{ChannelCount, DeviceSinkBuilder, MixerDeviceSink, Player, SampleRate};
use symphonia::core::audio::{Channels, Position};
use symphonia::core::codecs::audio::well_known::CODEC_ID_AAC;
use symphonia::core::codecs::audio::{AudioCodecParameters, AudioDecoder, AudioDecoderOptions};
use symphonia::core::errors::Error as SymphoniaError;
use symphonia::core::packet::PacketRef;
use symphonia::core::units::{Duration as SymDuration, Timestamp};
use symphonia::default::codecs::AacDecoder;

use crate::equalizer::{EqualizerRuntime, EqualizerSettings, SharedEqualizer};
use crate::metadata::make_agent;
use crate::model::{Quality, Station, UiEvent};
use crate::APP_USER_AGENT;

pub const STREAM_SAMPLE_RATE: u32 = 48_000;
pub const STREAM_CHANNELS: u16 = 2;
const MAX_QUEUE_SAMPLES: usize = (STREAM_SAMPLE_RATE as usize) * (STREAM_CHANNELS as usize); // ~1 s

struct QueueSource {
    queue: Arc<Mutex<VecDeque<f32>>>,
    equalizer: SharedEqualizer,
}

impl Iterator for QueueSource {
    type Item = f32;

    fn next(&mut self) -> Option<f32> {
        let sample = {
            let mut queue = self.queue.lock().unwrap_or_else(|e| e.into_inner());
            queue.pop_front().unwrap_or(0.0)
        };
        let mut equalizer = self.equalizer.lock().unwrap_or_else(|e| e.into_inner());
        Some(equalizer.process(sample))
    }
}

impl Source for QueueSource {
    fn current_span_len(&self) -> Option<usize> {
        None
    }

    fn channels(&self) -> ChannelCount {
        NonZeroU16::new(STREAM_CHANNELS).expect("nonzero channels")
    }

    fn sample_rate(&self) -> SampleRate {
        NonZeroU32::new(STREAM_SAMPLE_RATE).expect("nonzero sample rate")
    }

    fn total_duration(&self) -> Option<Duration> {
        None
    }
}

pub struct AudioEngine {
    _sink: Option<MixerDeviceSink>,
    player: Option<Player>,
    queue: Arc<Mutex<VecDeque<f32>>>,
    equalizer: SharedEqualizer,
    generation: Arc<AtomicU64>,
    init_error: Option<String>,
    volume: f32,
}

impl AudioEngine {
    pub fn new(volume: u32) -> Self {
        let mut engine = Self {
            _sink: None,
            player: None,
            queue: Arc::new(Mutex::new(VecDeque::with_capacity(MAX_QUEUE_SAMPLES))),
            equalizer: Arc::new(Mutex::new(EqualizerRuntime::default())),
            generation: Arc::new(AtomicU64::new(0)),
            init_error: None,
            volume: 1.0,
        };
        engine.set_volume(volume);
        match DeviceSinkBuilder::open_default_sink() {
            Ok(mut sink) => {
                sink.log_on_drop(false);
                let player = Player::connect_new(sink.mixer());
                player.set_volume(engine.volume);
                player.append(QueueSource {
                    queue: engine.queue.clone(),
                    equalizer: engine.equalizer.clone(),
                });
                engine._sink = Some(sink);
                engine.player = Some(player);
            }
            Err(err) => {
                engine.init_error = Some(format!("аудиовыход: {err}"));
            }
        }
        engine
    }

    pub fn init_error(&self) -> Option<String> {
        self.init_error.clone()
    }

    pub fn set_equalizer(&mut self, settings: &EqualizerSettings) {
        let mut equalizer = self.equalizer.lock().unwrap_or_else(|e| e.into_inner());
        equalizer.update_settings(settings.clone());
    }

    pub fn set_volume(&mut self, volume: u32) {
        self.volume = volume.min(100) as f32 / 100.0;
        if let Some(player) = &self.player {
            player.set_volume(self.volume);
        }
    }

    pub fn play(&mut self, station: &Station, quality: &Quality, tx: Sender<UiEvent>) {
        self.stop();
        if let Some(error) = &self.init_error {
            let _ = tx.send(UiEvent::AudioStatus {
                station: station.id.to_string(),
                error: Some(error.clone()),
            });
            return;
        }
        if let Some(player) = &self.player {
            player.play();
            player.set_volume(self.volume);
        }
        let generation = self.generation.fetch_add(1, Ordering::SeqCst) + 1;
        let nonce = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_millis())
            .unwrap_or(0);
        let url = format!("{}?t={nonce}", quality.url);
        let station_id = station.id.to_string();
        let queue = self.queue.clone();
        let generation_counter = self.generation.clone();
        thread::spawn(move || {
            decoder_thread(url, station_id, queue, generation_counter, generation, tx);
        });
    }

    pub fn pause(&mut self) {
        self.generation.fetch_add(1, Ordering::SeqCst);
        let mut queue = self.queue.lock().unwrap_or_else(|e| e.into_inner());
        queue.clear();
        self.equalizer
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .reset_state();
        if let Some(player) = &self.player {
            player.pause();
        }
    }

    pub fn stop(&mut self) {
        self.generation.fetch_add(1, Ordering::SeqCst);
        let mut queue = self.queue.lock().unwrap_or_else(|e| e.into_inner());
        queue.clear();
        self.equalizer
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .reset_state();
    }
}

fn decoder_thread(
    url: String,
    station_id: String,
    queue: Arc<Mutex<VecDeque<f32>>>,
    generation: Arc<AtomicU64>,
    my_generation: u64,
    tx: Sender<UiEvent>,
) {
    let agent = make_agent();
    let mut connected = false;
    loop {
        if generation.load(Ordering::SeqCst) != my_generation {
            return;
        }
        match decode_stream_once(
            &agent,
            &url,
            &station_id,
            &queue,
            &generation,
            my_generation,
            &tx,
            &mut connected,
        ) {
            Ok(()) => {
                if generation.load(Ordering::SeqCst) != my_generation {
                    return;
                }
            }
            Err(message) => {
                if generation.load(Ordering::SeqCst) != my_generation {
                    return;
                }
                let _ = tx.send(UiEvent::AudioStatus {
                    station: station_id.clone(),
                    error: Some(message),
                });
                connected = false;
            }
        }
        for _ in 0..10 {
            if generation.load(Ordering::SeqCst) != my_generation {
                return;
            }
            thread::sleep(Duration::from_millis(100));
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn decode_stream_once(
    agent: &ureq::Agent,
    url: &str,
    station_id: &str,
    queue: &Arc<Mutex<VecDeque<f32>>>,
    generation: &Arc<AtomicU64>,
    my_generation: u64,
    tx: &Sender<UiEvent>,
    connected: &mut bool,
) -> Result<(), String> {
    let response = agent
        .get(url)
        .set("User-Agent", APP_USER_AGENT)
        .call()
        .map_err(|err| format!("поток: {err}"))?;
    if response.status() != 200 {
        return Err(format!("поток: HTTP {}", response.status()));
    }
    let reader = response.into_reader();
    let mut adts = AdtsReader::new(reader);
    let mut decoder: Option<AacDecoder> = None;

    loop {
        if generation.load(Ordering::SeqCst) != my_generation {
            return Ok(());
        }
        let frame = match adts.next_frame().map_err(|err| format!("поток: {err}"))? {
            Some(frame) => frame,
            None => return Err("поток завершён".to_string()),
        };
        if decoder.is_none() {
            validate_stream_format(&frame)?;
            let mut params = AudioCodecParameters::new();
            params
                .for_codec(CODEC_ID_AAC)
                .with_sample_rate(frame.sample_rate)
                .with_channels(Channels::Positioned(
                    Position::FRONT_LEFT | Position::FRONT_RIGHT,
                ));
            let mut new_decoder = AacDecoder::try_new(&params, &AudioDecoderOptions::default())
                .map_err(|err| format!("AAC decoder: {err}"))?;
            // Decode the first frame below; keep it mutable from here on.
            let packet =
                PacketRef::new(0, Timestamp::new(0), SymDuration::new(1024), &frame.payload);
            match new_decoder.decode_ref(&packet) {
                Ok(buffer) => {
                    if !*connected {
                        let _ = tx.send(UiEvent::AudioStatus {
                            station: station_id.to_string(),
                            error: None,
                        });
                        *connected = true;
                    }
                    if !push_decoded(queue, generation, my_generation, buffer) {
                        return Ok(());
                    }
                }
                Err(SymphoniaError::DecodeError(_)) => {}
                Err(err) => return Err(format!("AAC: {err}")),
            }
            decoder = Some(new_decoder);
            continue;
        }

        let packet = PacketRef::new(0, Timestamp::new(0), SymDuration::new(1024), &frame.payload);
        let decoded = match decoder.as_mut().unwrap().decode_ref(&packet) {
            Ok(buffer) => buffer,
            Err(SymphoniaError::DecodeError(_)) => continue,
            Err(err) => return Err(format!("AAC: {err}")),
        };
        if !push_decoded(queue, generation, my_generation, decoded) {
            return Ok(());
        }
    }
}

fn validate_stream_format(frame: &AdtsFrame) -> Result<(), String> {
    let object_type = frame.profile + 1;
    if object_type != 2 {
        return Err(format!(
            "неподдерживаемый AAC profile/object type: {object_type}"
        ));
    }
    if frame.sample_rate != STREAM_SAMPLE_RATE {
        return Err(format!(
            "неподдерживаемая частота AAC: {} Hz",
            frame.sample_rate
        ));
    }
    if frame.channels != STREAM_CHANNELS as u8 {
        return Err(format!(
            "неподдерживаемое число каналов AAC: {}",
            frame.channels
        ));
    }
    Ok(())
}

fn push_decoded(
    queue: &Arc<Mutex<VecDeque<f32>>>,
    generation: &Arc<AtomicU64>,
    my_generation: u64,
    buffer: symphonia::core::audio::GenericAudioBufferRef<'_>,
) -> bool {
    let mut samples: Vec<f32> = Vec::new();
    let frames = buffer.frames();
    let channels = buffer.spec().channels().count();
    if frames == 0 || channels == 0 {
        return true;
    }
    samples.resize(buffer.samples_interleaved(), 0.0);
    buffer.copy_to_slice_interleaved(&mut samples);
    // Contract is stereo; drop or duplicate gracefully if a decoder ever differs.
    let stereo = if channels == 2 {
        samples
    } else if channels == 1 {
        let mut out = Vec::with_capacity(frames * 2);
        for sample in samples {
            out.push(sample);
            out.push(sample);
        }
        out
    } else {
        let mut out = Vec::with_capacity(frames * 2);
        for frame in 0..frames {
            out.push(samples[frame * channels]);
            out.push(samples[frame * channels + 1]);
        }
        out
    };

    for chunk in stereo.chunks(128) {
        loop {
            if generation.load(Ordering::SeqCst) != my_generation {
                return false;
            }
            let mut q = queue.lock().unwrap_or_else(|e| e.into_inner());
            if q.len() < MAX_QUEUE_SAMPLES {
                q.extend(chunk.iter().copied());
                break;
            }
            drop(q);
            thread::sleep(Duration::from_millis(5));
        }
    }
    true
}

// ---------------------------------------------------------------------------
// ADTS parsing

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AdtsHeader {
    pub profile: u8,
    pub sample_rate: u32,
    pub channels: u8,
    pub frame_len: usize,
    pub header_len: usize,
}

#[derive(Debug)]
pub struct AdtsFrame {
    pub profile: u8,
    pub sample_rate: u32,
    pub channels: u8,
    pub payload: Vec<u8>,
}

const SAMPLE_RATES: [u32; 13] = [
    96_000, 88_200, 64_000, 48_000, 44_100, 32_000, 24_000, 22_050, 16_000, 12_000, 11_025, 8_000,
    7_350,
];

pub fn parse_adts_header(bytes: &[u8]) -> Option<AdtsHeader> {
    if bytes.len() < 7 {
        return None;
    }
    if bytes[0] != 0xFF || (bytes[1] & 0xF6) != 0xF0 {
        return None;
    }
    let protection_absent = bytes[1] & 1;
    let profile = (bytes[2] & 0xC0) >> 6;
    let sample_rate_index = ((bytes[2] & 0x3C) >> 2) as usize;
    let channels = ((bytes[2] & 1) << 2) | ((bytes[3] & 0xC0) >> 6);
    let frame_len = (((bytes[3] & 0x03) as usize) << 11)
        | ((bytes[4] as usize) << 3)
        | ((bytes[5] as usize) >> 5);
    let raw_blocks = (bytes[6] & 0x03) + 1;
    let header_len = if protection_absent == 1 { 7 } else { 9 };
    if sample_rate_index >= SAMPLE_RATES.len()
        || channels == 0
        || channels > 2
        || raw_blocks != 1
        || frame_len < header_len
        || frame_len > 8192
    {
        return None;
    }
    Some(AdtsHeader {
        profile,
        sample_rate: SAMPLE_RATES[sample_rate_index],
        channels,
        frame_len,
        header_len,
    })
}

pub struct AdtsReader<R: Read> {
    inner: R,
    buf: Vec<u8>,
    pos: usize,
    eof: bool,
}

impl<R: Read> AdtsReader<R> {
    pub fn new(inner: R) -> Self {
        Self {
            inner,
            buf: Vec::with_capacity(16 * 1024),
            pos: 0,
            eof: false,
        }
    }

    pub fn next_frame(&mut self) -> io::Result<Option<AdtsFrame>> {
        loop {
            if let Some(frame) = self.try_parse() {
                return Ok(Some(frame));
            }
            if self.eof {
                return Ok(None);
            }
            if self.pos > 0 {
                let remaining = self.buf.len() - self.pos;
                if remaining == 0 {
                    self.buf.clear();
                } else {
                    self.buf.copy_within(self.pos.., 0);
                    self.buf.truncate(remaining);
                }
                self.pos = 0;
            }
            let mut chunk = [0u8; 8192];
            match self.inner.read(&mut chunk) {
                Ok(0) => self.eof = true,
                Ok(n) => self.buf.extend_from_slice(&chunk[..n]),
                Err(err) if err.kind() == io::ErrorKind::Interrupted => continue,
                Err(err) => return Err(err),
            }
        }
    }

    fn try_parse(&mut self) -> Option<AdtsFrame> {
        loop {
            let available = &self.buf[self.pos..];
            if available.len() < 7 {
                return None;
            }
            if available[0] != 0xFF || (available[1] & 0xF6) != 0xF0 {
                self.pos += 1;
                continue;
            }
            let Some(header) = parse_adts_header(available) else {
                self.pos += 1;
                continue;
            };
            if available.len() < header.frame_len {
                return None;
            }
            let payload = available[header.header_len..header.frame_len].to_vec();
            self.pos += header.frame_len;
            return Some(AdtsFrame {
                profile: header.profile,
                sample_rate: header.sample_rate,
                channels: header.channels,
                payload,
            });
        }
    }
}

// ---------------------------------------------------------------------------
// Standalone decoder probe (used by `--decode-test`)

#[derive(Debug, Default, Clone)]
pub struct DecodeStats {
    pub frames: u64,
    pub samples: u64,
    pub peak: f32,
    pub rms: f32,
}

pub fn decode_probe_quality(
    _station: &Station,
    quality: &Quality,
    seconds: u64,
) -> Result<DecodeStats, String> {
    let agent = make_agent();
    let nonce = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis())
        .unwrap_or(0);
    let url = format!("{}?t={nonce}", quality.url);
    let response = agent
        .get(&url)
        .set("User-Agent", APP_USER_AGENT)
        .call()
        .map_err(|err| format!("поток: {err}"))?;
    if response.status() != 200 {
        return Err(format!("поток: HTTP {}", response.status()));
    }
    let mut adts = AdtsReader::new(response.into_reader());
    let mut decoder: Option<AacDecoder> = None;
    let mut stats = DecodeStats::default();
    let mut sum_sq = 0.0f64;
    let target_samples = seconds.max(1) * STREAM_SAMPLE_RATE as u64 * STREAM_CHANNELS as u64;
    while stats.samples < target_samples {
        let frame = adts
            .next_frame()
            .map_err(|err| format!("поток: {err}"))?
            .ok_or_else(|| "поток завершён".to_string())?;
        if decoder.is_none() {
            validate_stream_format(&frame)?;
            let mut params = AudioCodecParameters::new();
            params
                .for_codec(CODEC_ID_AAC)
                .with_sample_rate(frame.sample_rate)
                .with_channels(Channels::Positioned(
                    Position::FRONT_LEFT | Position::FRONT_RIGHT,
                ));
            decoder = Some(
                AacDecoder::try_new(&params, &AudioDecoderOptions::default())
                    .map_err(|err| format!("AAC decoder: {err}"))?,
            );
        }
        let packet = PacketRef::new(0, Timestamp::new(0), SymDuration::new(1024), &frame.payload);
        let decoded = match decoder.as_mut().unwrap().decode_ref(&packet) {
            Ok(buffer) => buffer,
            Err(SymphoniaError::DecodeError(_)) => continue,
            Err(err) => return Err(format!("AAC: {err}")),
        };
        let mut samples: Vec<f32> = Vec::new();
        samples.resize(decoded.samples_interleaved(), 0.0);
        decoded.copy_to_slice_interleaved(&mut samples);
        for sample in &samples {
            let value = *sample;
            stats.peak = stats.peak.max(value.abs());
            sum_sq += (value as f64) * (value as f64);
        }
        stats.samples += samples.len() as u64;
        stats.frames += 1;
    }
    stats.rms = if stats.samples > 0 {
        (sum_sq / stats.samples as f64).sqrt() as f32
    } else {
        0.0
    };
    Ok(stats)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Cursor;

    fn adts_frame(payload_len: usize, sf_idx: u8, channels: u8) -> Vec<u8> {
        let frame_len = 7 + payload_len;
        let mut h = vec![0u8; 7];
        h[0] = 0xFF;
        h[1] = 0xF1; // MPEG-4, no CRC
        h[2] = 0x40 | ((sf_idx & 0xF) << 2) | ((channels >> 2) & 1); // AAC LC profile=1
        h[3] = ((channels & 3) << 6) | ((frame_len >> 11) as u8 & 0x03);
        h[4] = ((frame_len >> 3) & 0xFF) as u8;
        h[5] = (((frame_len & 0x07) << 5) | 0x1F) as u8;
        h[6] = 0xFC; // fullness low bits + 1 raw_data_block
        h.extend(std::iter::repeat_n(0xA5, payload_len));
        h
    }

    #[test]
    fn parses_header_fields() {
        let frame = adts_frame(100, 3, 2);
        let header = parse_adts_header(&frame).unwrap();
        assert_eq!(header.profile, 1);
        assert_eq!(header.sample_rate, 48_000);
        assert_eq!(header.channels, 2);
        assert_eq!(header.frame_len, 107);
        assert_eq!(header.header_len, 7);
    }

    #[test]
    fn reader_resyncs_garbage_prefix_and_splits_frames() {
        let mut data = vec![0x12, 0x34, 0xFF, 0x00, 0x56];
        data.extend(adts_frame(20, 3, 2));
        data.extend(adts_frame(30, 3, 2));
        let mut reader = AdtsReader::new(Cursor::new(data));
        let first = reader.next_frame().unwrap().unwrap();
        assert_eq!(first.payload.len(), 20);
        assert_eq!(first.payload[0], 0xA5);
        let second = reader.next_frame().unwrap().unwrap();
        assert_eq!(second.payload.len(), 30);
        assert!(reader.next_frame().unwrap().is_none());
    }

    #[test]
    fn reader_handles_chunked_input() {
        struct OneByte<'a>(&'a [u8], usize);
        impl Read for OneByte<'_> {
            fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
                if self.1 >= self.0.len() || buf.is_empty() {
                    return Ok(0);
                }
                buf[0] = self.0[self.1];
                self.1 += 1;
                Ok(1)
            }
        }
        let mut data = vec![0x00; 11];
        data.extend(adts_frame(15, 3, 2));
        let mut reader = AdtsReader::new(OneByte(&data, 0));
        let frame = reader.next_frame().unwrap().unwrap();
        assert_eq!(frame.payload.len(), 15);
    }

    #[test]
    fn adts_rejects_garbage() {
        assert!(parse_adts_header(&[0; 7]).is_none());
        assert!(parse_adts_header(&[0xFF, 0xF1, 0, 0, 0, 0, 0]).is_none());
    }
}
