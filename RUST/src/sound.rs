//! Dual-Mode Procedural Sound System for Acornsoft THE SENTINEL (1986).
//!
//! Supports:
//!   1. Authentic 1986 BBC Micro SN76489 Bank (square waves + 15-bit LFSR noise)
//!   2. Modern Hi-Res Polyphonic Synth Bank (warm sine harmonics + raised-cosine envelopes)
//!   - macOS: AVFAudio (`macos_bridge.m`)
//!   - Windows: WinMM `PlaySoundW` in-memory WAV playback

use std::collections::HashMap;
use std::f64::consts::PI;

pub const SAMPLE_RATE: u32 = 22050;

#[cfg(target_os = "macos")]
extern "C" {
    fn bbc_audio_register(sound_id: i32, wav_data: *const u8, wav_len: i32, looping: i32);
    fn bbc_audio_play(sound_id: i32, volume: f32);
}

#[cfg(target_os = "windows")]
mod win_audio {
    use std::ffi::c_void;
    const SND_MEMORY: u32 = 0x0004;
    const SND_ASYNC: u32 = 0x0001;
    const SND_NODEFAULT: u32 = 0x0002;

    #[link(name = "winmm")]
    extern "system" {
        fn PlaySoundW(pszSound: *const u8, hmod: *mut c_void, fdwSound: u32) -> i32;
    }

    pub unsafe fn play_wav_memory(wav_bytes: &[u8]) {
        PlaySoundW(
            wav_bytes.as_ptr(),
            std::ptr::null_mut(),
            SND_MEMORY | SND_ASYNC | SND_NODEFAULT,
        );
    }
}

fn pcm_to_wav(samples: &[i16], sample_rate: u32) -> Vec<u8> {
    let data_len = (samples.len() * 2) as u32;
    let riff_size = 36 + data_len;
    let mut wav = Vec::with_capacity(44 + data_len as usize);
    wav.extend_from_slice(b"RIFF");
    wav.extend_from_slice(&riff_size.to_le_bytes());
    wav.extend_from_slice(b"WAVE");
    wav.extend_from_slice(b"fmt ");
    wav.extend_from_slice(&16u32.to_le_bytes());
    wav.extend_from_slice(&1u16.to_le_bytes()); // PCM
    wav.extend_from_slice(&1u16.to_le_bytes()); // Mono
    wav.extend_from_slice(&sample_rate.to_le_bytes());
    wav.extend_from_slice(&(sample_rate * 2).to_le_bytes());
    wav.extend_from_slice(&2u16.to_le_bytes());
    wav.extend_from_slice(&16u16.to_le_bytes());
    wav.extend_from_slice(b"data");
    wav.extend_from_slice(&data_len.to_le_bytes());
    for &s in samples {
        wav.extend_from_slice(&s.to_le_bytes());
    }
    wav
}

fn make_bbc_sequence(notes: &[(f64, f64, f64)], volume: f64) -> Vec<u8> {
    let mut samples = Vec::new();
    let mut lfsr: u32 = 0x4000;
    let mut phase = 0.0f64;

    for &(freq, dur, noise_mix) in notes {
        let num_samples = ((SAMPLE_RATE as f64) * dur) as usize;
        let num_samples = num_samples.max(1);
        for i in 0..num_samples {
            let env = 1.0 - 0.35 * (i as f64 / num_samples as f64);
            let sq = if freq > 0.0 {
                phase = (phase + freq / SAMPLE_RATE as f64).rem_euclid(1.0);
                if phase < 0.5 { 1.0 } else { -1.0 }
            } else {
                0.0
            };

            if (i & 3) == 0 {
                let bit = ((lfsr >> 0) ^ (lfsr >> 1)) & 1;
                lfsr = (lfsr >> 1) | (bit << 14);
            }
            let nz = if (lfsr & 1) != 0 { 1.0 } else { -1.0 };
            let val = ((1.0 - noise_mix) * sq + noise_mix * nz) * volume * env;
            let pcm = (val * 32000.0).clamp(-32000.0, 32000.0) as i16;
            samples.push(pcm);
        }
    }
    pcm_to_wav(&samples, SAMPLE_RATE)
}

fn make_modern_chords(segments: &[(&[f64], f64, f64)], volume: f64, warmth: f64) -> Vec<u8> {
    let mut samples = Vec::new();
    let two_pi = 2.0 * PI;

    for &(freqs, dur, glide) in segments {
        let num_samples = (((SAMPLE_RATE as f64) * dur) as usize).max(1);
        let attack_samples = (((SAMPLE_RATE as f64) * 0.018) as usize).min(num_samples / 3).max(1);
        let release_samples = (((SAMPLE_RATE as f64) * 0.045) as usize).min(num_samples / 2).max(1);
        let n_voices = freqs.len().max(1) as f64;

        for i in 0..num_samples {
            let t = i as f64 / SAMPLE_RATE as f64;
            let frac = i as f64 / num_samples as f64;

            let mut env = if i < attack_samples {
                0.5 * (1.0 - (PI * i as f64 / attack_samples as f64).cos())
            } else if i > num_samples - release_samples {
                let rem = num_samples - i;
                0.5 * (1.0 - (PI * rem as f64 / release_samples as f64).cos())
            } else {
                1.0
            };
            env *= (-1.6 * frac).exp();

            let mut sig = 0.0;
            for &f0 in freqs {
                if f0 <= 0.0 {
                    continue;
                }
                let f_inst = f0 * (1.0 + (glide - 1.0) * frac);
                let ph = two_pi * f_inst * t;
                sig += ph.sin() + warmth * (2.0 * ph).sin() * 0.5;
            }
            sig /= n_voices * (1.0 + warmth * 0.5);

            let pcm = (sig * volume * env * 32000.0).clamp(-32000.0, 32000.0) as i16;
            samples.push(pcm);
        }
    }
    pcm_to_wav(&samples, SAMPLE_RATE)
}

const SOUND_NAMES: [&str; 14] = [
    "enemy_step",
    "sights_on",
    "sights_off",
    "u_turn",
    "absorb",
    "create",
    "transfer",
    "hyperspace",
    "meanie",
    "meanie_step",
    "drain",
    "error",
    "victory",
    "game_over",
];

pub struct SentinelSound {
    pub enabled: bool,
    pub modern_mode: bool,
    name_to_id: HashMap<&'static str, usize>,
    #[allow(dead_code)]
    wav_bank_bbc: Vec<Vec<u8>>,
    #[allow(dead_code)]
    wav_bank_modern: Vec<Vec<u8>>,
}

impl SentinelSound {
    pub fn new(enabled: bool, modern_mode: bool) -> Self {
        let mut name_to_id = HashMap::new();
        for (i, &n) in SOUND_NAMES.iter().enumerate() {
            name_to_id.insert(n, i);
        }

        let absorb_bbc: Vec<(f64, f64, f64)> = (0..10).map(|i| (260.0 + (i as f64) * 55.0, 0.024, 0.25)).collect();
        let create_bbc: Vec<(f64, f64, f64)> = (0..10).map(|i| (780.0 - (i as f64) * 48.0, 0.024, 0.25)).collect();
        let hyper_bbc: Vec<(f64, f64, f64)> = (0..16).map(|i| (920.0 - (i as f64) * 42.0, 0.028, 0.45)).collect();

        let wav_bank_bbc = vec![
            make_bbc_sequence(&[(110.0, 0.032, 0.35), (75.0, 0.025, 0.50)], 0.16),
            make_bbc_sequence(&[(880.0, 0.035, 0.0), (1320.0, 0.045, 0.0)], 0.20),
            make_bbc_sequence(&[(1320.0, 0.035, 0.0), (880.0, 0.045, 0.0)], 0.18),
            make_bbc_sequence(&[(440.0, 0.04, 0.1), (660.0, 0.05, 0.1)], 0.22),
            make_bbc_sequence(&absorb_bbc, 0.25),
            make_bbc_sequence(&create_bbc, 0.25),
            make_bbc_sequence(&[(523.25, 0.06, 0.05), (659.25, 0.06, 0.05), (783.99, 0.08, 0.05), (1046.5, 0.12, 0.05)], 0.26),
            make_bbc_sequence(&hyper_bbc, 0.28),
            make_bbc_sequence(&[(980.0, 0.05, 0.15), (620.0, 0.05, 0.15), (980.0, 0.05, 0.15), (620.0, 0.06, 0.15)], 0.24),
            make_bbc_sequence(&[(740.0, 0.03, 0.20), (540.0, 0.03, 0.20)], 0.20),
            make_bbc_sequence(&[(310.0, 0.08, 0.40), (195.0, 0.10, 0.45), (310.0, 0.08, 0.40)], 0.28),
            make_bbc_sequence(&[(145.0, 0.09, 0.20), (110.0, 0.11, 0.25)], 0.22),
            make_bbc_sequence(
                &[(523.25, 0.10, 0.0), (659.25, 0.10, 0.0), (783.99, 0.10, 0.0), (1046.5, 0.16, 0.0), (783.99, 0.10, 0.0), (1046.5, 0.30, 0.0)],
                0.28,
            ),
            make_bbc_sequence(
                &[(293.66, 0.16, 0.30), (246.94, 0.16, 0.35), (196.0, 0.18, 0.40), (146.83, 0.22, 0.45), (98.0, 0.38, 0.55)],
                0.28,
            ),
        ];

        let absorb_notes = [261.63, 293.66, 329.63, 392.0, 440.0, 523.25, 659.25];
        let absorb_pairs: Vec<[f64; 2]> = absorb_notes.iter().map(|&f| [f, f * 1.5]).collect();
        let absorb_segs: Vec<(&[f64], f64, f64)> = absorb_pairs.iter().map(|p| (p.as_slice(), 0.042, 1.02)).collect();

        let create_notes = [523.25, 440.0, 392.0, 329.63, 293.66, 261.63];
        let create_pairs: Vec<[f64; 2]> = create_notes.iter().map(|&f| [f, f * 1.25]).collect();
        let create_segs: Vec<(&[f64], f64, f64)> = create_pairs.iter().map(|p| (p.as_slice(), 0.046, 0.98)).collect();

        let wav_bank_modern = vec![
            make_modern_chords(&[(&[62.0, 93.0], 0.085, 0.82)], 0.065, 0.15),
            make_modern_chords(&[(&[523.25, 783.99], 0.055, 1.0), (&[659.25, 1046.5], 0.085, 1.0)], 0.13, 0.20),
            make_modern_chords(&[(&[659.25, 1046.5], 0.055, 1.0), (&[523.25, 783.99], 0.085, 1.0)], 0.12, 0.20),
            make_modern_chords(&[(&[220.0, 330.0], 0.07, 1.15), (&[293.66, 440.0], 0.09, 1.0)], 0.14, 0.25),
            make_modern_chords(&absorb_segs, 0.16, 0.20),
            make_modern_chords(&create_segs, 0.16, 0.30),
            make_modern_chords(&[(&[261.63, 392.0, 493.88], 0.09, 1.0), (&[293.66, 440.0, 587.33, 659.25], 0.18, 1.01)], 0.18, 0.25),
            make_modern_chords(
                &[(&[220.0, 330.0, 440.0], 0.14, 0.65), (&[146.83, 220.0, 293.66], 0.18, 0.60), (&[98.0, 147.0, 196.0], 0.22, 0.85)],
                0.20,
                0.30,
            ),
            make_modern_chords(&[(&[329.63, 493.88], 0.08, 0.96), (&[293.66, 440.0], 0.10, 0.96)], 0.13, 0.15),
            make_modern_chords(&[(&[293.66, 440.0], 0.055, 0.95)], 0.09, 0.15),
            make_modern_chords(&[(&[98.0, 146.83, 196.0], 0.14, 0.92), (&[87.31, 130.81, 174.61], 0.16, 0.92)], 0.17, 0.25),
            make_modern_chords(&[(&[174.61, 261.63], 0.075, 0.88), (&[146.83, 220.0], 0.095, 0.88)], 0.12, 0.15),
            make_modern_chords(
                &[
                    (&[261.63, 329.63, 392.0], 0.12, 1.0),
                    (&[329.63, 392.0, 523.25], 0.12, 1.0),
                    (&[392.0, 493.88, 587.33], 0.14, 1.0),
                    (&[261.63, 392.0, 523.25, 659.25], 0.36, 1.0),
                ],
                0.20,
                0.30,
            ),
            make_modern_chords(
                &[
                    (&[220.0, 261.63, 329.63], 0.20, 0.98),
                    (&[196.0, 246.94, 293.66], 0.22, 0.98),
                    (&[146.83, 220.0, 261.63], 0.26, 0.96),
                    (&[110.0, 164.81, 220.0], 0.45, 0.94),
                ],
                0.19,
                0.30,
            ),
        ];

        #[cfg(target_os = "macos")]
        {
            for (i, wav) in wav_bank_bbc.iter().enumerate() {
                unsafe { bbc_audio_register(i as i32, wav.as_ptr(), wav.len() as i32, 0) };
            }
            for (i, wav) in wav_bank_modern.iter().enumerate() {
                unsafe { bbc_audio_register((20 + i) as i32, wav.as_ptr(), wav.len() as i32, 0) };
            }
        }

        Self {
            enabled,
            modern_mode,
            name_to_id,
            wav_bank_bbc,
            wav_bank_modern,
        }
    }

    pub fn toggle(&mut self) -> bool {
        self.enabled = !self.enabled;
        self.enabled
    }

    pub fn play(&self, name: &str) {
        if !self.enabled {
            return;
        }
        let Some(&idx) = self.name_to_id.get(name) else {
            return;
        };
        #[cfg(target_os = "macos")]
        {
            let sound_id = if self.modern_mode { 20 + idx } else { idx };
            unsafe { bbc_audio_play(sound_id as i32, 0.65) };
        }
        #[cfg(target_os = "windows")]
        {
            let wav = if self.modern_mode {
                &self.wav_bank_modern[idx]
            } else {
                &self.wav_bank_bbc[idx]
            };
            unsafe { win_audio::play_wav_memory(wav) };
        }
        #[cfg(not(any(target_os = "macos", target_os = "windows")))]
        let _ = idx;
    }

    pub fn flush_events(&self, events: &mut Vec<String>) {
        for ev in events.drain(..) {
            self.play(&ev);
        }
    }
}
