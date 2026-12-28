//! Shared 10-band equalizer: settings, presets, biquad peaking filters and
//! persistence-friendly normalization. Mirrors the Android and iOS DSP.

use std::f32::consts::PI;
use std::sync::{Arc, Mutex};

use serde::{Deserialize, Serialize};

pub const EQ_BANDS: [f32; 10] = [
    32.0, 64.0, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0, 16000.0,
];
pub const EQ_BAND_LABELS: [&str; 10] = [
    "32", "64", "125", "250", "500", "1K", "2K", "4K", "8K", "16K",
];
pub const EQ_MIN_DB: f32 = -12.0;
pub const EQ_MAX_DB: f32 = 12.0;
pub const EQ_PREAMP_MIN_DB: f32 = -12.0;
pub const EQ_PREAMP_MAX_DB: f32 = 6.0;
const EQ_Q: f32 = 1.41;
const SAMPLE_RATE: f32 = 48_000.0;

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
pub struct EqualizerSettings {
    #[serde(default)]
    pub enabled: bool,
    #[serde(default = "default_gains")]
    pub gains: Vec<f32>,
    #[serde(default)]
    pub preamp_db: f32,
    #[serde(default = "default_preset")]
    pub preset: String,
}

fn default_gains() -> Vec<f32> {
    vec![0.0; EQ_BANDS.len()]
}

fn default_preset() -> String {
    "Flat".to_string()
}

impl Default for EqualizerSettings {
    fn default() -> Self {
        Self {
            enabled: false,
            gains: default_gains(),
            preamp_db: 0.0,
            preset: default_preset(),
        }
    }
}

impl EqualizerSettings {
    /// Returns a normalized copy with exactly 10 bands, clamped slider values
    /// and a non-empty preset name.
    pub fn normalized(&self) -> Self {
        let mut settings = self.clone();
        settings.gains.resize(EQ_BANDS.len(), 0.0);
        settings.gains.truncate(EQ_BANDS.len());
        for gain in &mut settings.gains {
            if !gain.is_finite() {
                *gain = 0.0;
            }
            *gain = gain.clamp(EQ_MIN_DB, EQ_MAX_DB);
        }
        if !settings.preamp_db.is_finite() {
            settings.preamp_db = 0.0;
        }
        settings.preamp_db = settings.preamp_db.clamp(EQ_PREAMP_MIN_DB, EQ_PREAMP_MAX_DB);
        if settings.preset.trim().is_empty() {
            settings.preset = default_preset();
        }
        settings
    }

    pub fn preset(name: &str) -> Self {
        let mut settings = Self::default();
        if let Some(preset) = preset_by_name(name) {
            settings.apply_preset(preset);
        }
        settings
    }

    pub fn set_band(&mut self, index: usize, value: f32) {
        if index >= EQ_BANDS.len() {
            return;
        }
        self.gains.resize(EQ_BANDS.len(), 0.0);
        self.gains[index] = if value.is_finite() {
            value.clamp(EQ_MIN_DB, EQ_MAX_DB)
        } else {
            0.0
        };
        self.preset = "Custom".to_string();
    }

    pub fn set_preamp(&mut self, value: f32) {
        let next = if value.is_finite() {
            value.clamp(EQ_PREAMP_MIN_DB, EQ_PREAMP_MAX_DB)
        } else {
            0.0
        };
        if (next - self.preamp_db).abs() > 0.001 {
            self.preamp_db = next;
            self.preset = "Custom".to_string();
        }
    }

    pub fn apply_preset(&mut self, preset: &EqualizerPreset) {
        self.enabled = true;
        self.gains = preset.gains.to_vec();
        self.preamp_db = preset.preamp_db;
        self.preset = preset.name.to_string();
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct EqualizerPreset {
    pub name: &'static str,
    pub gains: [f32; 10],
    pub preamp_db: f32,
}

pub const EQ_PRESETS: [EqualizerPreset; 9] = [
    EqualizerPreset {
        name: "Flat",
        gains: [0.0; 10],
        preamp_db: 0.0,
    },
    EqualizerPreset {
        name: "Bass Boost",
        gains: [7.0, 6.0, 4.5, 2.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
        preamp_db: -2.0,
    },
    EqualizerPreset {
        name: "Club",
        gains: [4.0, 3.0, 2.0, 0.0, 0.0, 2.0, 3.0, 4.0, 4.0, 3.0],
        preamp_db: -1.0,
    },
    EqualizerPreset {
        name: "Electronic",
        gains: [5.0, 4.0, 1.0, 0.0, -1.0, 1.0, 2.0, 4.0, 5.0, 4.0],
        preamp_db: -1.0,
    },
    EqualizerPreset {
        name: "Pop",
        gains: [-1.0, 1.0, 3.0, 4.0, 2.0, 0.0, -1.0, -1.0, 0.0, 1.0],
        preamp_db: 0.0,
    },
    EqualizerPreset {
        name: "Rock",
        gains: [5.0, 4.0, 2.0, 0.0, -1.0, 1.0, 3.0, 4.0, 5.0, 4.0],
        preamp_db: -1.0,
    },
    EqualizerPreset {
        name: "Vocal",
        gains: [-2.0, -1.0, 0.0, 2.0, 5.0, 5.0, 3.0, 1.0, 0.0, -1.0],
        preamp_db: 0.0,
    },
    EqualizerPreset {
        name: "Acoustic",
        gains: [3.0, 2.0, 1.0, 1.0, 2.0, 2.0, 3.0, 3.0, 2.0, 2.0],
        preamp_db: 0.0,
    },
    EqualizerPreset {
        name: "Lo-fi",
        gains: [2.0, 3.0, 4.0, 2.0, 0.0, -3.0, -4.0, -5.0, -6.0, -7.0],
        preamp_db: 0.0,
    },
];

pub fn preset_by_name(name: &str) -> Option<&'static EqualizerPreset> {
    EQ_PRESETS.iter().find(|preset| preset.name == name)
}

#[derive(Clone, Copy, Default)]
struct Biquad {
    b0: f32,
    b1: f32,
    b2: f32,
    a1: f32,
    a2: f32,
    z1: f32,
    z2: f32,
}

impl Biquad {
    fn set_flat(&mut self) {
        self.b0 = 1.0;
        self.b1 = 0.0;
        self.b2 = 0.0;
        self.a1 = 0.0;
        self.a2 = 0.0;
        self.clear();
    }

    fn set_peaking(&mut self, sample_rate: f32, frequency: f32, gain_db: f32) {
        let a = 10.0f32.powf(gain_db / 40.0);
        let w0 = 2.0 * PI * frequency / sample_rate;
        let alpha = w0.sin() / (2.0 * EQ_Q);
        let cos_w0 = w0.cos();
        let a0 = 1.0 + alpha / a;
        self.b0 = (1.0 + alpha * a) / a0;
        self.b1 = (-2.0 * cos_w0) / a0;
        self.b2 = (1.0 - alpha * a) / a0;
        self.a1 = (-2.0 * cos_w0) / a0;
        self.a2 = (1.0 - alpha / a) / a0;
        self.clear();
    }

    fn clear(&mut self) {
        self.z1 = 0.0;
        self.z2 = 0.0;
    }

    fn process(&mut self, x: f32) -> f32 {
        let y = self.b0 * x + self.z1;
        self.z1 = self.b1 * x - self.a1 * y + self.z2;
        self.z2 = self.b2 * x - self.a2 * y;
        y
    }
}

pub struct EqualizerRuntime {
    settings: EqualizerSettings,
    revision: u64,
    applied_revision: u64,
    filters: [[Biquad; 10]; 2],
    channel: usize,
    preamp_linear: f32,
}

impl Default for EqualizerRuntime {
    fn default() -> Self {
        Self {
            settings: EqualizerSettings::default(),
            revision: 0,
            applied_revision: u64::MAX,
            filters: [[Biquad::default(); 10]; 2],
            channel: 0,
            preamp_linear: 1.0,
        }
    }
}

impl EqualizerRuntime {
    pub fn update_settings(&mut self, settings: EqualizerSettings) {
        let normalized = settings.normalized();
        if normalized != self.settings || self.applied_revision == u64::MAX {
            self.settings = normalized;
            self.revision = self.revision.wrapping_add(1);
        }
    }

    pub fn reset_state(&mut self) {
        for channel in &mut self.filters {
            for filter in channel {
                filter.clear();
            }
        }
        self.channel = 0;
        self.applied_revision = u64::MAX;
    }

    pub fn process(&mut self, sample: f32) -> f32 {
        let channel = self.channel;
        self.channel ^= 1;
        if !self.settings.enabled {
            return sample;
        }
        if self.applied_revision != self.revision {
            for channel_filters in &mut self.filters {
                for (band, &frequency) in EQ_BANDS.iter().enumerate() {
                    let gain = self.settings.gains[band];
                    if gain.abs() < 0.05 {
                        channel_filters[band].set_flat();
                    } else {
                        channel_filters[band].set_peaking(SAMPLE_RATE, frequency, gain);
                    }
                }
            }
            self.preamp_linear = 10.0f32.powf(self.settings.preamp_db / 20.0);
            self.applied_revision = self.revision;
        }
        let mut value = sample;
        for filter in &mut self.filters[channel] {
            value = filter.process(value);
        }
        (value * self.preamp_linear).clamp(-1.0, 1.0)
    }
}

pub type SharedEqualizer = Arc<Mutex<EqualizerRuntime>>;

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn normalization_clamps_and_pads_bands() {
        let raw = EqualizerSettings {
            enabled: true,
            gains: vec![99.0, -99.0, f32::NAN],
            preamp_db: 50.0,
            preset: "  ".to_string(),
        }
        .normalized();
        assert_eq!(raw.gains.len(), 10);
        assert_eq!(raw.gains[0], EQ_MAX_DB);
        assert_eq!(raw.gains[1], EQ_MIN_DB);
        assert_eq!(raw.gains[2], 0.0);
        assert_eq!(raw.preamp_db, EQ_PREAMP_MAX_DB);
        assert_eq!(raw.preset, "Flat");
    }

    #[test]
    fn presets_match_mobile_values() {
        assert_eq!(EQ_PRESETS.len(), 9);
        let bass = EqualizerSettings::preset("Bass Boost");
        assert!(bass.enabled);
        assert_eq!(bass.gains[0], 7.0);
        assert_eq!(bass.preamp_db, -2.0);
        let mut custom = bass.clone();
        custom.set_band(2, 100.0);
        assert_eq!(custom.gains[2], EQ_MAX_DB);
        assert_eq!(custom.preset, "Custom");
    }

    #[test]
    fn flat_chain_passes_signal_unchanged() {
        let mut runtime = EqualizerRuntime::default();
        runtime.update_settings(EqualizerSettings::preset("Flat"));
        for sample in [-0.5, -0.1, 0.0, 0.25, 0.75] {
            assert!((runtime.process(sample) - sample).abs() < 1e-5);
        }
    }

    #[test]
    fn bass_boost_changes_signal_and_clips_safely() {
        let mut flat = EqualizerRuntime::default();
        flat.update_settings(EqualizerSettings::preset("Flat"));
        let mut boosted = EqualizerRuntime::default();
        boosted.update_settings(EqualizerSettings::preset("Bass Boost"));
        let mut max_diff = 0.0f32;
        for n in 0..256 {
            let sample = (2.0 * PI * 32.0 * n as f32 / SAMPLE_RATE).sin() * 0.8;
            let a = flat.process(sample);
            let b = boosted.process(sample);
            assert!(b.is_finite());
            assert!(b.abs() <= 1.0);
            max_diff = max_diff.max((a - b).abs());
        }
        assert!(max_diff > 0.01);
    }
}
