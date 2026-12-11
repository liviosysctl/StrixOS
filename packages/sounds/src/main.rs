//! `sounds OUT_DIR`: writes the sounds of the desktop into OUT_DIR/<god>/<sound>.wav, 48 kHz,
//! 16 bit, mono. Every god has its own key, a note of the pentatonic scale of C, so each one sounds
//! a little different and none clashes with another. The sounds are short and quiet on purpose:
//! they confirm, they do not announce.
//!
//!   lock      a low bell and a soft knock under it
//!   unlock    two notes going up a fifth
//!   notify    one bell, an octave up
//!   capture   the rustle of a page turned, with a faint tick
//!   error     two notes going down, soft

use std::f32::consts::TAU;
use std::fs;
use std::path::Path;
use std::process::ExitCode;

const RATE: u32 = 48_000;
/// The loudest sample, well below full scale: these sit under music and voices
const PEAK: f32 = 0.28;

/// The themes of StrixUI and their notes, in Hz: the owls hoot low
const GODS: [(&str, f32); 10] = [
    ("saturnus", 392.00), // G4
    ("janus", 440.00),    // A4
    ("apollo", 659.26),   // E5
    ("mars", 587.33),     // D5
    ("vulcanus", 329.63), // E4
    ("neptunus", 293.66), // D4
    ("pluto", 261.63),    // C4
    ("bacchus", 523.25),  // C5
    ("bubo", 220.00),     // A3
    ("nebulosa", 196.00), // G3
];

/// A struck bell: partials of a real bell's ratios, each dying away at its own pace
fn bell(out: &mut [f32], start: f32, pitch: f32, gain: f32, decay: f32) {
    const PARTIALS: [(f32, f32, f32); 4] = [
        (1.0, 1.0, 1.0),
        (2.0, 0.35, 1.6),
        (2.76, 0.2, 2.4),
        (5.4, 0.06, 4.0),
    ];
    let first = (start * RATE as f32) as usize;
    for (i, sample) in out.iter_mut().enumerate().skip(first) {
        let t = (i - first) as f32 / RATE as f32;
        // 4 ms to rise: no click at the start
        let attack = (t / 0.004).min(1.0);
        let mut value = 0.0;
        for (ratio, level, speed) in PARTIALS {
            value += level * (TAU * pitch * ratio * t).sin() * (-t * speed / decay).exp();
        }
        *sample += gain * attack * value;
    }
}

/// Noise between two corners, rising and falling: paper, breath
fn rustle(out: &mut [f32], start: f32, length: f32, gain: f32) {
    let mut seed: u32 = 0x9e37_79b9;
    let (mut low, mut high_in, mut high_out) = (0.0f32, 0.0f32, 0.0f32);
    let first = (start * RATE as f32) as usize;
    let count = (length * RATE as f32) as usize;
    for (i, sample) in out.iter_mut().enumerate().skip(first).take(count) {
        seed ^= seed << 13;
        seed ^= seed >> 17;
        seed ^= seed << 5;
        let noise = seed as f32 / u32::MAX as f32 * 2.0 - 1.0;
        // One pole each way: above about 900 Hz, below about 5 kHz
        low += 0.48 * (noise - low);
        high_out = 0.89 * (high_out + low - high_in);
        high_in = low;
        let t = (i - first) as f32 / count as f32;
        // Up fast, down slower, with a second, smaller swell: a page that settles
        let shape =
            (t * 12.0).min(1.0) * (1.0 - t).powi(2) + 0.35 * (-((t - 0.55) * 9.0).powi(2)).exp();
        *sample += gain * shape * high_out;
    }
}

fn render(name: &str, pitch: f32) -> Vec<f32> {
    let seconds = match name {
        "capture" => 0.35,
        "notify" => 0.9,
        _ => 0.7,
    };
    let mut out = vec![0.0; (seconds * RATE as f32) as usize];
    match name {
        "lock" => {
            bell(&mut out, 0.0, pitch / 2.0, 0.8, 0.35);
            bell(&mut out, 0.0, pitch / 4.0, 0.5, 0.08);
        }
        "unlock" => {
            bell(&mut out, 0.0, pitch, 0.55, 0.25);
            bell(&mut out, 0.09, pitch * 1.5, 0.6, 0.35);
        }
        "notify" => bell(&mut out, 0.0, pitch * 2.0, 0.6, 0.5),
        "capture" => {
            rustle(&mut out, 0.0, 0.32, 1.0);
            bell(&mut out, 0.0, pitch * 4.0, 0.08, 0.03);
        }
        "error" => {
            bell(&mut out, 0.0, pitch, 0.5, 0.2);
            bell(&mut out, 0.12, pitch * 0.75, 0.55, 0.3);
        }
        _ => {}
    }
    // The end fades out over 30 ms, so nothing is cut off with a click
    let fade = (0.03 * RATE as f32) as usize;
    let length = out.len();
    for (i, sample) in out.iter_mut().enumerate().skip(length - fade) {
        *sample *= (length - i) as f32 / fade as f32;
    }
    let loudest = out
        .iter()
        .fold(0.0f32, |m, s| m.max(s.abs()))
        .max(f32::EPSILON);
    out.iter().map(|s| s / loudest * PEAK).collect()
}

/// A WAV file of 16 bit mono
fn wav(samples: &[f32]) -> Vec<u8> {
    let data = (samples.len() * 2) as u32;
    let mut bytes = Vec::with_capacity(44 + data as usize);
    bytes.extend(b"RIFF");
    bytes.extend((36 + data).to_le_bytes());
    bytes.extend(b"WAVEfmt ");
    bytes.extend(16u32.to_le_bytes());
    bytes.extend(1u16.to_le_bytes()); // PCM
    bytes.extend(1u16.to_le_bytes()); // mono
    bytes.extend(RATE.to_le_bytes());
    bytes.extend((RATE * 2).to_le_bytes());
    bytes.extend(2u16.to_le_bytes());
    bytes.extend(16u16.to_le_bytes());
    bytes.extend(b"data");
    bytes.extend(data.to_le_bytes());
    for sample in samples {
        bytes.extend(((sample.clamp(-1.0, 1.0) * 32767.0) as i16).to_le_bytes());
    }
    bytes
}

fn main() -> ExitCode {
    let Some(out) = std::env::args().nth(1) else {
        eprintln!("Usage: sounds OUT_DIR");
        return ExitCode::from(64);
    };
    for (god, pitch) in GODS {
        let dir = Path::new(&out).join(god);
        if let Err(e) = fs::create_dir_all(&dir) {
            eprintln!("sounds: {}: {e}", dir.display());
            return ExitCode::FAILURE;
        }
        for name in ["lock", "unlock", "notify", "capture", "error"] {
            let path = dir.join(format!("{name}.wav"));
            if let Err(e) = fs::write(&path, wav(&render(name, pitch))) {
                eprintln!("sounds: {}: {e}", path.display());
                return ExitCode::FAILURE;
            }
        }
    }
    ExitCode::SUCCESS
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_sound_is_quiet_short_and_starts_and_ends_in_silence() {
        for name in ["lock", "unlock", "notify", "capture", "error"] {
            let samples = render(name, 392.0);
            let loudest = samples.iter().fold(0.0f32, |m, s| m.max(s.abs()));
            assert!((loudest - PEAK).abs() < 1e-3, "{name}: {loudest}");
            assert!(
                samples.len() < RATE as usize,
                "{name} is longer than a second"
            );
            assert!(
                samples[0].abs() < 0.01 && samples[samples.len() - 1].abs() < 0.01,
                "{name} clicks"
            );
        }
    }

    #[test]
    fn the_wav_header_says_what_follows() {
        let bytes = wav(&[0.0, 0.5, -0.5]);
        assert_eq!(&bytes[..4], b"RIFF");
        assert_eq!(&bytes[8..16], b"WAVEfmt ");
        assert_eq!(u32::from_le_bytes(bytes[40..44].try_into().unwrap()), 6);
        assert_eq!(bytes.len(), 44 + 6);
    }
}
