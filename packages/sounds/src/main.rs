//! `sounds OUT_DIR`: writes the sounds of the desktop into OUT_DIR/<god>/<sound>.wav, 48 kHz,
//! 16 bit, mono. Every god has its own key, a note of the pentatonic scale of C, so each one sounds
//! a little different and none clashes with another.
//!
//! There are three sets. The sounds of the desktop (desktop.rs lists them) answer what happens on
//! it: locking, a message, a switch, a device that comes or goes. They are calm, short and quiet
//! on purpose: they confirm, they do not announce.
//!
//! The sounds of the stage are for what GLaDOS and the staff show on Aperture's sheet
//! (shell/qml/ApStage.qml). They may take longer than a second:
//!
//!   chime     the gong before an announcement, as in a train: three soft struck notes going
//!             up, the last ringing out in the hall
//!   lower     hydraulics that let something down, and the end stop when it arrives
//!   raise     the pressure let off, and the same hydraulics pulling it up again
//!   type      a short patter of keys, while a line is written
//!   place     something set down: a soft knock of wood on a table
//!   hatch     the two small metal leaves of the shaft at the end of the conveyor meeting their
//!             stop, as they drop open and as they are pushed shut: a dull double knock
//!   tick      a tile being dragged enters the next cell of the grid: the detent of a good
//!             knob, the softest and shortest of all, up to 14 times a second
//!
//! The third are the motors of the figures on that sheet (motion.rs lists them): what is heard
//! when a core blinks or turns and when GLaDOS moves. They have no key and go to
//! OUT_DIR/motors/<sound>-<take>.wav.
//!
//! What is heard often comes in several takes, one of which the shell picks at random: a sound
//! of the stage or of the desktop that has them is written as <sound>.wav and <sound>-2.wav and
//! so on (`TAKES`).
//!
//! All of them stand on one scale of loudness (`desktop::loudness`, dB where 0 is full scale,
//! weighed as LUFS are, over the loudest tenth of a second), from the gong at -19.5 down to a
//! blink at -50; the shell plays every one at the same volume. `lower` and `raise` are
//! recordings (recordings/README.md says of what); everything else is made here.

mod desktop;
mod dsp;
mod motion;

use dsp::{Dice, Filter, Pass, ends, peak, room};
use std::f32::consts::TAU;
use std::fs;
use std::path::Path;
use std::process::ExitCode;

const RATE: u32 = 48_000;
/// No sample of the stage goes above this: these sit under the voices
const PEAK: f32 = 0.28;

/// How many takes there are of the sounds heard often, of the stage and of the desktop
pub const TAKES: [(&str, u32); 9] = [
    ("tick", 5),
    ("type", 3),
    ("place", 3),
    ("hatch", 3),
    ("volume", 3),
    ("on", 3),
    ("off", 3),
    ("open", 3),
    ("close", 3),
];

/// How many takes there are of a sound of the stage or the desktop
pub fn takes(name: &str) -> u32 {
    TAKES
        .iter()
        .find(|(known, _)| *known == name)
        .map_or(1, |(_, count)| *count)
}

/// The themes of StrixUI and their notes, in Hz
const GODS: [(&str, f32); 8] = [
    ("saturnus", 392.00), // G4
    ("janus", 440.00),    // A4
    ("apollo", 659.26),   // E5
    ("mars", 587.33),     // D5
    ("vulcanus", 329.63), // E4
    ("neptunus", 293.66), // D4
    ("pluto", 261.63),    // C4
    ("bacchus", 523.25),  // C5
];

/// A tuned bar of metal struck with a soft mallet, as in the gongs of a station: the note, the
/// bar's own overtone near four times above it, and the note doubled a hair apart, so it wavers
/// slowly as it rings. `ring` is how many seconds it takes to fall by 60 dB
fn bar(out: &mut [f32], start: f32, pitch: f32, gain: f32, ring: f32, dice: &mut Dice) {
    let first = (start * RATE as f32) as usize;
    let twin = dice.between(0.5, 0.9);
    let partials: [(f32, f32, f32); 5] = [
        (pitch, 1.0, 1.0),
        (pitch + twin, 0.45, 1.0),
        (pitch * 2.0, 0.3, 0.45),
        (pitch * 3.98, 0.12, 0.18),
        (pitch * 9.8, 0.015, 0.06),
    ];
    let mut felt = Filter::new(Pass::Low, 900.0, 0.7);
    for (i, sample) in out.iter_mut().enumerate().skip(first) {
        let t = (i - first) as f32 / RATE as f32;
        // The mallet is felt: 12 ms to rise, and a soft thump in it
        let attack = dsp::swell(t, 0.012);
        let mut value = 0.0;
        for (hz, level, share) in partials {
            value += level * (TAU * hz * t).sin() * 10f32.powf(-3.0 * t / (ring * share));
        }
        let thump = if t < 0.02 {
            felt.run(dice.noise()) * dsp::swell(t, 0.004) * (1.0 - t / 0.02)
        } else {
            0.0
        };
        *sample += gain * (attack * value + 0.25 * thump);
    }
}

/// The hydraulics of the stage, recorded: 48 kHz, 16 bit, mono (recordings/README.md)
const LOWER: &[u8] = include_bytes!("../recordings/lower.wav");
const RAISE: &[u8] = include_bytes!("../recordings/raise.wav");

/// The samples of a recording: what follows the header of its `data` chunk
fn recording(bytes: &[u8]) -> Vec<f32> {
    let mut at = 12;
    while at + 8 <= bytes.len() {
        let size = u32::from_le_bytes([bytes[at + 4], bytes[at + 5], bytes[at + 6], bytes[at + 7]]);
        let end = (at + 8 + size as usize).min(bytes.len());
        if &bytes[at..at + 4] == b"data" {
            return bytes[at + 8..end]
                .as_chunks::<2>()
                .0
                .iter()
                .map(|pair| f32::from(i16::from_le_bytes(*pair)) / 32_768.0)
                .collect();
        }
        // Chunks are padded to an even length
        at = end + (size as usize & 1);
    }
    Vec::new()
}

/// One key going down: the click of its cap and a hollow knock of the case under it
fn key(out: &mut [f32], start: f32, gain: f32, dice: &mut Dice) {
    let first = (start * RATE as f32) as usize;
    let count = ((0.06 * RATE as f32) as usize).min(out.len().saturating_sub(first));
    let mut cap = Filter::new(Pass::Band, dice.between(1700.0, 2600.0), 2.5);
    let mut case = Filter::new(Pass::Band, dice.between(260.0, 380.0), 4.0);
    let mut dull = Filter::new(Pass::Low, 4500.0, 0.7);
    for (i, sample) in out.iter_mut().skip(first).take(count).enumerate() {
        let t = i as f32 / RATE as f32;
        let noise = dice.noise();
        let click = cap.run(noise) * (-t / 0.004).exp();
        let knock = case.run(noise) * (-t / 0.014).exp();
        *sample += gain * (t / 0.0015).min(1.0) * dull.run(0.6 * click + 1.4 * knock);
    }
}

/// A sound of the stage: its name, how loud it is on the scale of all the sounds, and what makes
/// it in the key of a god (with its own dice, for its takes)
struct Stage {
    name: &'static str,
    loudness: f32,
    make: fn(f32, &mut Dice) -> Vec<f32>,
}

/// Every sound of the stage. A new one is a function like those below and a line here;
/// shell/qml/ApStage.qml plays it by its name
const STAGE: &[Stage] = &[
    Stage {
        name: "chime",
        loudness: -19.5,
        make: chime,
    },
    Stage {
        name: "lower",
        loudness: -30.0,
        make: lower,
    },
    Stage {
        name: "raise",
        loudness: -30.0,
        make: raise,
    },
    Stage {
        name: "type",
        loudness: -34.0,
        make: typing,
    },
    Stage {
        name: "place",
        loudness: -31.0,
        make: place,
    },
    Stage {
        name: "hatch",
        loudness: -35.0,
        make: hatch,
    },
    Stage {
        name: "tick",
        loudness: -47.0,
        make: tick,
    },
];

/// Silence of so many seconds, for a sound to be written into
fn silence(seconds: f32) -> Vec<f32> {
    vec![0.0; (seconds * RATE as f32) as usize]
}

fn chime(pitch: f32, dice: &mut Dice) -> Vec<f32> {
    // A gong of a station is low and soft: the key of the god, an octave down while it is high
    let mut root = pitch;
    while root > 400.0 {
        root /= 2.0;
    }
    let mut out = silence(2.9);
    // The root, its third and its fifth, each ringing into the next, the last the longest
    bar(&mut out, 0.0, root, 0.8, 1.3, dice);
    bar(&mut out, 0.36, root * 1.25, 0.75, 1.3, dice);
    bar(&mut out, 0.72, root * 1.5, 0.85, 2.6, dice);
    room(&mut out, 1.6, 0.3, 0.35);
    out
}

/// What is recorded, with its brightest air taken off and the hall it is heard in
fn recorded(bytes: &[u8]) -> Vec<f32> {
    let mut out = recording(bytes);
    out.extend(silence(0.5));
    Filter::new(Pass::Low, 7000.0, 0.7).all(&mut out);
    room(&mut out, 1.2, 0.22, 0.3);
    out
}

fn lower(_pitch: f32, _dice: &mut Dice) -> Vec<f32> {
    recorded(LOWER)
}

fn raise(_pitch: f32, _dice: &mut Dice) -> Vec<f32> {
    recorded(RAISE)
}

fn typing(_pitch: f32, dice: &mut Dice) -> Vec<f32> {
    let mut out = silence(0.95);
    // Keys at an uneven pace, as a hand would hit them, each a little different
    let mut at = dice.between(0.0, 0.02);
    while at < 0.66 {
        let gain = dice.between(0.55, 1.0);
        key(&mut out, at, gain, dice);
        at += dice.between(0.05, 0.11);
    }
    room(&mut out, 0.5, 0.15, 0.4);
    out
}

fn place(pitch: f32, dice: &mut Dice) -> Vec<f32> {
    let mut out = silence(0.7);
    // Wood on wood: a dull knock far down, the hollow tock of the board, and what it settles on
    let low = dice.between(95.0, 120.0);
    let tock = pitch.max(330.0) * dice.between(0.98, 1.02);
    let mut grain = Filter::new(Pass::Band, dice.between(500.0, 800.0), 1.5);
    for (i, sample) in out.iter_mut().enumerate() {
        let t = i as f32 / RATE as f32;
        let rise = (t / 0.003).min(1.0);
        let knock = (TAU * low * t).sin() * (-t / 0.05).exp();
        let board = (TAU * tock * t).sin() * (-t / 0.025).exp();
        let settle = grain.run(dice.noise()) * (-t / 0.02).exp();
        *sample += rise * (knock + 0.35 * board + 0.5 * settle);
    }
    room(&mut out, 0.6, 0.18, 0.4);
    out
}

/// One leaf of sheet metal striking its stop: a low thump of the frame, a few plate modes that
/// are damped at once by the stop, and a little rattle. Nothing rings on: a soft impact on
/// metal in the game lasts 0.3 to 0.55 s, half its energy below 0.4 to 0.8 kHz
fn leaf(out: &mut [f32], start: f32, gain: f32, dice: &mut Dice) {
    let first = (start * RATE as f32) as usize;
    let count = ((0.16 * RATE as f32) as usize).min(out.len().saturating_sub(first));
    let thump = dice.between(105.0, 135.0);
    let modes = [
        (dice.between(360.0, 420.0), 0.045, 0.5),
        (dice.between(600.0, 680.0), 0.035, 0.35),
        (dice.between(920.0, 1020.0), 0.025, 0.22),
        (dice.between(1400.0, 1550.0), 0.018, 0.12),
    ];
    let mut rattle = Filter::new(Pass::Band, dice.between(1100.0, 1500.0), 1.2);
    for (i, sample) in out.iter_mut().skip(first).take(count).enumerate() {
        let t = i as f32 / RATE as f32;
        let rise = (t / 0.0015).min(1.0);
        let low = (TAU * thump * t).sin() * (-t / 0.028).exp();
        let plate: f32 = modes
            .iter()
            .map(|(hz, decay, level)| level * (TAU * hz * t).sin() * (-t / decay).exp())
            .sum();
        let grit = rattle.run(dice.noise()) * (-t / 0.012).exp();
        *sample += gain * rise * (0.4 * low + 1.3 * plate + 0.6 * grit);
    }
}

fn hatch(_pitch: f32, dice: &mut Dice) -> Vec<f32> {
    let mut out = silence(0.5);
    // The leaf strikes, bounces off the stop and strikes again, softer and sooner after
    let bounce = dice.between(0.07, 0.11);
    leaf(&mut out, 0.0, 1.0, dice);
    leaf(&mut out, bounce, dice.between(0.35, 0.5), dice);
    room(&mut out, 0.35, 0.1, 0.45);
    out
}

/// A detent: the ball drops into its notch with a dry snap and settles a few milliseconds
/// later. Noise, not a tone, so there is no pitch to hum, and no room, so nothing rings on
fn tick(_pitch: f32, dice: &mut Dice) -> Vec<f32> {
    let mut out = silence(0.035);
    let snaps = [
        (0.002, 1.0, dice.between(2600.0, 3400.0)),
        (
            0.002 + dice.between(0.004, 0.007),
            dice.between(0.3, 0.45),
            dice.between(1800.0, 2400.0),
        ),
    ];
    let mut body = Filter::new(Pass::Band, dice.between(700.0, 900.0), 1.5);
    for (start, gain, pitch) in snaps {
        let first = (start * RATE as f32) as usize;
        let mut snap = Filter::new(Pass::Band, pitch, 0.9);
        for (i, sample) in out.iter_mut().skip(first).enumerate() {
            let t = i as f32 / RATE as f32;
            let noise = dice.noise();
            let rise = (t / 0.0004).min(1.0);
            *sample += gain
                * rise
                * (snap.run(noise) * (-t / 0.0012).exp()
                    + 0.6 * body.run(noise) * (-t / 0.003).exp());
        }
    }
    out
}

/// A take of a sound of the stage in the key of a god, counted from 1: made, faded in and out at
/// its ends, and set to its loudness (but no sample above `PEAK`)
fn stage(sound: &Stage, pitch: f32, take: u32) -> Vec<f32> {
    let seed = sound
        .name
        .bytes()
        .fold(0u32, |sum, byte| sum.wrapping_mul(31) + u32::from(byte));
    let mut dice = Dice::new(seed.wrapping_add(take.wrapping_mul(104_729)));
    let mut out = (sound.make)(pitch, &mut dice);
    ends(&mut out, 0.002, 0.04);
    let loudest = peak(&out).max(f32::EPSILON);
    let gain = 10f32
        .powf((sound.loudness - desktop::loudness(&out)) / 20.0)
        .min(PEAK / loudest);
    out.iter().map(|s| s * gain).collect()
}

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

fn make(out: &str) -> Result<(), ExitCode> {
    let made = |dir: &Path| {
        fs::create_dir_all(dir).map_err(|e| {
            eprintln!("sounds: {}: {e}", dir.display());
            ExitCode::FAILURE
        })
    };
    for (god, pitch) in GODS {
        let dir = Path::new(out).join(god);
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
        for sound in STAGE {
            for take in 1..=takes(sound.name) {
                write(&dir, &file(sound.name, take), &stage(sound, pitch, take))?;
            }
        }
    }
    // The motors of the figures are the same under every god
    let dir = Path::new(out).join("motors");
    made(&dir)?;
    for motor in &motion::MOTORS {
        for take in 1..=motor.takes {
            write(
                &dir,
                &format!("{}-{take}.wav", motor.name),
                &motion::render(motor, take),
            )?;
        }
    }
    Ok(())
}

fn main() -> ExitCode {
    let Some(out) = std::env::args().nth(1) else {
        eprintln!("Usage: sounds OUT_DIR");
        return ExitCode::from(64);
    };
    match make(&out) {
        Ok(()) => ExitCode::SUCCESS,
        Err(code) => code,
    }
}

#[cfg(test)]
pub mod tests {
    use super::*;

    /// The power of a sound at every frequency up to half the rate, and how many Hz lie between
    /// two of them (a plain transform of Fourier of the whole sound)
    fn spectrum(samples: &[f32]) -> (Vec<f32>, f32) {
        let count = samples.len().next_power_of_two();
        let mut re = samples.to_vec();
        re.resize(count, 0.0);
        let mut im = vec![0.0; count];
        let mut j = 0;
        for i in 1..count {
            let mut bit = count >> 1;
            while j & bit != 0 {
                j ^= bit;
                bit >>= 1;
            }
            j |= bit;
            if i < j {
                re.swap(i, j);
                im.swap(i, j);
            }
        }
        let mut span = 2;
        while span <= count {
            let step = -TAU / span as f32;
            for start in (0..count).step_by(span) {
                for k in 0..span / 2 {
                    let (sin, cos) = (step * k as f32).sin_cos();
                    let (a, b) = (start + k, start + k + span / 2);
                    let (x, y) = (re[b] * cos - im[b] * sin, re[b] * sin + im[b] * cos);
                    (re[b], im[b]) = (re[a] - x, im[a] - y);
                    (re[a], im[a]) = (re[a] + x, im[a] + y);
                }
            }
            span *= 2;
        }
        let power = (0..count / 2).map(|i| re[i] * re[i] + im[i] * im[i]);
        (power.collect(), RATE as f32 / count as f32)
    }

    /// The share of a sound's energy that lies above `hz`
    pub fn above(samples: &[f32], hz: f32) -> f32 {
        1.0 - below(samples, hz)
    }

    /// The share of a sound's energy that lies below `hz`
    pub fn below(samples: &[f32], hz: f32) -> f32 {
        let (power, step) = spectrum(samples);
        let low: f32 = power.iter().take((hz / step) as usize).sum();
        low / power.iter().sum::<f32>()
    }

    fn staged(name: &str) -> Vec<f32> {
        let sound = STAGE.iter().find(|sound| sound.name == name).unwrap();
        stage(sound, 392.0, 1)
    }

    #[test]
    fn the_sounds_of_the_stage_are_as_loud_as_meant_and_end_in_silence() {
        for sound in STAGE {
            let name = sound.name;
            for (_, pitch) in GODS {
                for take in 1..=takes(name) {
                    let samples = stage(sound, pitch, take);
                    let heard = desktop::loudness(&samples);
                    assert!(peak(&samples) <= PEAK + 1e-4, "{name}");
                    assert!(
                        (heard - sound.loudness).abs() < 0.2
                            || (peak(&samples) - PEAK).abs() < 1e-3,
                        "{name}: {heard} dB"
                    );
                    assert!(samples.len() <= 3 * RATE as usize, "{name} is too long");
                    assert!(
                        samples[0].abs() < 0.01 && samples[samples.len() - 1].abs() < 0.01,
                        "{name} clicks"
                    );
                }
            }
        }
    }

    #[test]
    fn the_gong_is_the_loudest_and_the_desktop_quieter() {
        let gong = STAGE.iter().find(|sound| sound.name == "chime").unwrap();
        assert!(STAGE.iter().all(|sound| sound.loudness <= gong.loudness));
        assert!(
            motion::MOTORS
                .iter()
                .all(|motor| motor.loudness < gong.loudness - 8.0)
        );
        for (god, pitch) in GODS {
            let gong = desktop::loudness(&stage(gong, pitch, 1));
            for sound in desktop::SOUNDS {
                let heard = desktop::loudness(&desktop::render(sound, pitch, 1));
                assert!(
                    heard < gong - 1.0,
                    "{god} {}: {heard} dB, the gong {gong} dB",
                    sound.name
                );
            }
        }
    }

    #[test]
    fn the_gong_is_soft_struck_low_and_rings_out() {
        for (god, pitch) in GODS {
            let gong = stage(STAGE.iter().find(|s| s.name == "chime").unwrap(), pitch, 1);
            // Most of it below 1.2 kHz, as the gong of the game's announcer
            assert!(below(&gong, 1200.0) > 0.85, "{god}");
            // The last note still rings a second after it was struck
            let late = &gong[(1.9 * RATE as f32) as usize..(2.0 * RATE as f32) as usize];
            assert!(peak(late) > 0.03 * peak(&gong), "{god}: no tail");
        }
    }

    #[test]
    fn no_two_sounds_share_a_name() {
        let mut names: Vec<&str> = desktop::SOUNDS
            .iter()
            .map(|sound| sound.name)
            .chain(STAGE.iter().map(|sound| sound.name))
            .chain(motion::MOTORS.iter().map(|motor| motor.name))
            .collect();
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
    fn the_takes_differ() {
        for (name, count) in TAKES {
            if let Some(sound) = STAGE.iter().find(|sound| sound.name == name) {
                for take in 2..=count {
                    assert_ne!(stage(sound, 392.0, 1), stage(sound, 392.0, take), "{name}");
                }
            }
        }
    }

    #[test]
    fn the_hydraulics_are_recordings_of_about_a_second() {
        for (name, bytes) in [("lower", LOWER), ("raise", RAISE)] {
            assert_eq!(&bytes[..4], b"RIFF", "{name}");
            // 16 bit, mono, at the rate of everything else
            assert_eq!(u16::from_le_bytes([bytes[22], bytes[23]]), 1, "{name}");
            assert_eq!(
                u32::from_le_bytes(bytes[24..28].try_into().unwrap()),
                RATE,
                "{name}"
            );
            assert_eq!(u16::from_le_bytes([bytes[34], bytes[35]]), 16, "{name}");
            let seconds = recording(bytes).len() as f32 / RATE as f32;
            assert!((0.6..1.5).contains(&seconds), "{name}: {seconds} s");
        }
        // What is let down arrives with a stop: the loudest moment of `lower` is late, that of
        // `raise` is the start
        let late = |samples: &[f32]| {
            let loudest = peak(samples);
            samples.iter().position(|s| s.abs() >= loudest).unwrap() as f32 / RATE as f32
        };
        assert!(late(&staged("lower")) > 0.7);
        assert!(late(&staged("raise")) < 0.5);
    }

    #[test]
    fn the_wav_header_says_what_follows() {
        let bytes = wav(&[0.0, 0.5, -0.5]);
        assert_eq!(&bytes[..4], b"RIFF");
        assert_eq!(&bytes[8..16], b"WAVEfmt ");
        assert_eq!(u32::from_le_bytes(bytes[40..44].try_into().unwrap()), 6);
        assert_eq!(bytes.len(), 44 + 6);
    }

    /// cargo test -- --ignored --nocapture
    #[test]
    #[ignore = "prints the loudness and length of every sound of the stage and every motor"]
    fn the_scale() {
        for sound in STAGE {
            let samples = stage(sound, 392.0, 1);
            println!(
                "{:10} {:6.1} dB  peak {:.3}  {:.2} s",
                sound.name,
                desktop::loudness(&samples),
                peak(&samples),
                samples.len() as f32 / RATE as f32
            );
        }
        for motor in &motion::MOTORS {
            let samples = motion::render(motor, 1);
            println!(
                "{:10} {:6.1} dB  peak {:.3}  {:.2} s",
                motor.name,
                desktop::loudness(&samples),
                peak(&samples),
                samples.len() as f32 / RATE as f32
            );
        }
    }
}
