//! `sounds OUT_DIR ALBUM...`: writes the sounds of the desktop into OUT_DIR/<album>/<sound>.wav,
//! 48 kHz, 16 bit, mono. Every album has its own key, a note of the pentatonic scale of C, so each
//! one sounds a little different and none clashes with another.
//!
//! They answer what happens on the desktop (desktop.rs lists them): locking, a message, a switch, a
//! device that comes or goes. They are calm, short and quiet on purpose: they confirm, they do not
//! announce.
//!
//! What is heard often comes in several takes, one of which the shell picks at random: such a sound
//! is written as <sound>.wav and <sound>-2.wav and so on (`TAKES`).
//!
//! All of them stand on one scale of loudness (`desktop::loudness`, dB where 0 is full scale,
//! weighed as LUFS are, over the loudest tenth of a second); the shell plays every one at the same
//! volume.

mod desktop;
mod dsp;

use std::fs;
use std::path::Path;
use std::process::ExitCode;

const RATE: u32 = 48_000;

/// How many takes there are of the sounds heard often
pub const TAKES: [(&str, u32); 5] = [
    ("volume", 3),
    ("on", 3),
    ("off", 3),
    ("open", 3),
    ("close", 3),
];

/// How many takes there are of a sound
pub fn takes(name: &str) -> u32 {
    TAKES
        .iter()
        .find(|(known, _)| *known == name)
        .map_or(1, |(_, count)| *count)
}

/// The keys the albums get in their order, in Hz; after the last one it starts again
const KEYS: [f32; 8] = [
    392.00, // G4
    440.00, // A4
    587.33, // D5
    329.63, // E4
    659.26, // E5
    293.66, // D4
    523.25, // C5
    261.63, // C4
];

/// The file of a take: the first is the sound's own name
fn file(name: &str, take: u32) -> String {
    if take == 1 {
        format!("{name}.wav")
    } else {
        format!("{name}-{take}.wav")
    }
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

fn write(dir: &Path, name: &str, samples: &[f32]) -> Result<(), ExitCode> {
    let path = dir.join(name);
    fs::write(&path, wav(samples)).map_err(|e| {
        eprintln!("sounds: {}: {e}", path.display());
        ExitCode::FAILURE
    })
}

fn make(out: &str, albums: &[String]) -> Result<(), ExitCode> {
    let made = |dir: &Path| {
        fs::create_dir_all(dir).map_err(|e| {
            eprintln!("sounds: {}: {e}", dir.display());
            ExitCode::FAILURE
        })
    };
    for (album, pitch) in albums.iter().zip(KEYS.into_iter().cycle()) {
        let dir = Path::new(out).join(album);
        made(&dir)?;
        for sound in desktop::SOUNDS {
            for take in 1..=takes(sound.name) {
                write(
                    &dir,
                    &file(sound.name, take),
                    &desktop::render(sound, pitch, take),
                )?;
            }
        }
    }
    Ok(())
}

fn usage() -> ExitCode {
    eprintln!("Usage: sounds OUT_DIR ALBUM...");
    ExitCode::from(64)
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let [out, albums @ ..] = args.as_slice() else {
        return usage();
    };
    if albums.is_empty() {
        return usage();
    }
    match make(out, albums) {
        Ok(()) => ExitCode::SUCCESS,
        Err(code) => code,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn no_two_sounds_share_a_name() {
        let mut names: Vec<&str> = desktop::SOUNDS.iter().map(|sound| sound.name).collect();
        let count = names.len();
        names.sort_unstable();
        names.dedup();
        assert_eq!(names.len(), count);
        // A sound with takes is one that is made
        for (name, _) in TAKES {
            assert!(names.contains(&name), "{name}");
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
