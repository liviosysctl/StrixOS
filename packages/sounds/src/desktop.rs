//! The sounds of the desktop, the same set for every god in its own key. They are calm: each one
//! takes 20 ms or more to rise, so none begins with a click; what sounds lies below 2 kHz, so
//! none is bright; and none is as loud as a sound of the stage. They are made of three things:
//! wood struck with felt (a marimba played softly), glass that blooms, and air (a breath, a
//! whistle that slides). All of them stand on two notes of the god's key, its root and the fifth
//! above: what opens or arrives goes up, what closes or leaves goes down, what wants to be seen
//! comes twice.
//!
//!   lock        the fifth, then the root under it, on wood: a door drawn shut
//!   unlock      the root, then the fifth above it, on wood
//!   error       two dull knocks on wood
//!   notify      one note of glass, the fifth over the root
//!   urgent      that note twice
//!   capture     a tick of wood and a page turned
//!   timer       tick, tock, tick, tock on wood, then a bowl that rings out
//!   done        root, fifth and octave in one soft strum
//!   answer      the fifth, the octave and the fifth again on glass: GLaDOS has answered
//!   add         a tap, and its octave of glass out of it: something new stands there
//!   remove      a breath that falls, and a dull tap where it lands
//!   copy        a breath that rises, and a small tap at its top: taken along
//!   record      the fifth twice on wood, then the octave: counted in, it runs
//!   recorded    the octave, then the root far under it: it has stopped
//!   theme       a long breath over the open fifth, as the picture changes
//!   connect     a soft whistle that slides up from the fifth to the octave, and is home
//!   disconnect  the same whistle sliding down from the octave, and left open
//!   volume      one tick of wood
//!   on          two small taps, the second higher: a switch
//!   off         the same taps, the second lower
//!   open        a short breath that rises
//!   close       a short breath that falls
//!
//! The last five are heard often: they are the shortest and the quietest, and each comes in a
//! few takes a hair apart in pitch, so a row of them is not the same sound again and again.
//!
//! None of them is a bare tone: a bar of wood rings with the overtone a real bar has near four
//! times above its note, the felt of the mallet is heard as a soft thump, glass rings a little
//! apart from itself so it wavers, and all of them are heard in a small room, whose short tail
//! follows the sound.
//!
//! A sound is not set by its loudest sample but by how loud it is for the ear (`loudness`), so
//! a low key is as present as a high one and a tick as present as a breath. No sample goes above
//! `CEILING` all the same.

use crate::dsp::{Dice, Filter, Pass, room};
use std::f32::consts::{PI, TAU};

const RATE: f32 = crate::RATE as f32;

/// A sound of the desktop
pub struct Sound {
    pub name: &'static str,
    /// How loud it is for the ear, in dB where 0 is full scale (`loudness`)
    pub loudness: f32,
    /// How long it is, in seconds
    pub seconds: f32,
    /// Writes it in the key of a god: the samples, and the root of the key in Hz
    make: fn(&mut [f32], f32),
}

/// What asks to be seen: the loudest of the desktop
const SEEN: f32 = -25.0;
/// What tells of something
const PLAIN: f32 = -27.0;
/// What answers the hand that did it
const OWN: f32 = -29.0;
/// What is heard often: quieter than all the rest, and a breath quieter still
const SMALL: f32 = -36.0;
const BREATH: f32 = -38.0;
/// No sample of the desktop goes above this. The stage plays at 0.28
pub const CEILING: f32 = 0.2;

/// Every sound of the desktop. A new one is a function like those below and a line here; the
/// shell plays it by its name (shell/qml/Sounds.qml)
pub const SOUNDS: &[Sound] = &[
    Sound {
        name: "lock",
        // Quieter than the other answers: the screen also locks by itself, in a silent room
        loudness: OWN - 2.0,
        seconds: 0.7,
        make: lock,
    },
    Sound {
        name: "unlock",
        loudness: PLAIN,
        seconds: 0.65,
        make: unlock,
    },
    Sound {
        name: "error",
        loudness: OWN,
        seconds: 0.36,
        make: error,
    },
    Sound {
        name: "notify",
        loudness: PLAIN,
        seconds: 0.8,
        make: notify,
    },
    Sound {
        name: "urgent",
        loudness: SEEN,
        seconds: 1.1,
        make: urgent,
    },
    Sound {
        name: "capture",
        loudness: OWN,
        seconds: 0.3,
        make: capture,
    },
    Sound {
        name: "timer",
        loudness: SEEN,
        seconds: 1.5,
        make: timer,
    },
    Sound {
        name: "done",
        loudness: OWN,
        seconds: 0.5,
        make: done,
    },
    Sound {
        name: "answer",
        loudness: PLAIN,
        seconds: 0.75,
        make: answer,
    },
    Sound {
        name: "add",
        loudness: OWN - 2.0,
        seconds: 0.4,
        make: add,
    },
    Sound {
        name: "remove",
        loudness: OWN - 3.0,
        seconds: 0.3,
        make: remove,
    },
    Sound {
        name: "copy",
        loudness: OWN - 3.0,
        seconds: 0.24,
        make: copy,
    },
    Sound {
        name: "record",
        loudness: OWN,
        seconds: 0.7,
        make: record,
    },
    Sound {
        name: "recorded",
        loudness: OWN,
        seconds: 0.6,
        make: recorded,
    },
    Sound {
        name: "theme",
        loudness: OWN - 2.0,
        seconds: 1.0,
        make: theme,
    },
    Sound {
        name: "connect",
        loudness: PLAIN,
        seconds: 0.42,
        make: connect,
    },
    Sound {
        name: "disconnect",
        loudness: PLAIN,
        seconds: 0.42,
        make: disconnect,
    },
    Sound {
        name: "volume",
        loudness: SMALL,
        seconds: 0.09,
        make: volume,
    },
    Sound {
        name: "on",
        loudness: SMALL,
        seconds: 0.11,
        make: on,
    },
    Sound {
        name: "off",
        loudness: SMALL,
        seconds: 0.11,
        make: off,
    },
    Sound {
        name: "open",
        loudness: BREATH,
        seconds: 0.11,
        make: open,
    },
    Sound {
        name: "close",
        loudness: BREATH,
        seconds: 0.11,
        make: close,
    },
];

/// From 0 to 1 over `rise` seconds, as half a cosine: no corner at either end
fn swell(t: f32, rise: f32) -> f32 {
    if t >= rise {
        1.0
    } else {
        0.5 - 0.5 * (PI * t / rise).cos()
    }
}

/// How much is kept of what sounds at `hz`: the higher, the less, as felt takes it from a mallet
fn warm(hz: f32) -> f32 {
    1.0 / (1.0 + (hz / 1400.0).powi(2))
}

/// A partial of a struck note: its ratio to the note, its level, and how much of the note's time
/// it rings
type Partial = (f32, f32, f32);

/// A bar of wood: the note, a little of its octave, and for a moment the bar's own overtone a
/// little short of two octaves up, as a marimba's bar is tuned
const WOOD: [Partial; 3] = [(1.0, 1.0, 1.0), (2.0, 0.18, 0.6), (3.93, 0.16, 0.22)];
/// Glass: the note, a twin of it a hair higher that makes it waver, and two faint overtones
/// that are not in tune with it, as a bowl has
const GLASS: [Partial; 4] = [
    (1.0, 1.0, 1.0),
    (1.0016, 0.5, 1.0),
    (2.76, 0.05, 0.35),
    (5.4, 0.015, 0.2),
];

/// A note that is struck and dies away: it rises over `rise` seconds and falls to about a third
/// in every `decay` seconds
fn struck(
    out: &mut [f32],
    start: f32,
    pitch: f32,
    gain: f32,
    rise: f32,
    decay: f32,
    partials: &[Partial],
) {
    let first = (start * RATE) as usize;
    for (i, sample) in out.iter_mut().enumerate().skip(first) {
        let t = (i - first) as f32 / RATE;
        let mut value = 0.0;
        for &(ratio, level, share) in partials {
            let hz = pitch * ratio;
            value += level * warm(hz) * (TAU * hz * t).sin() * (-t / (decay * share)).exp();
        }
        *sample += gain * swell(t, rise) * value;
    }
}

/// Wood struck with felt: 20 ms to rise, and the soft thump of the felt under the note. With a
/// short `decay` it is a tap more than a note
fn wood(out: &mut [f32], start: f32, pitch: f32, gain: f32, decay: f32) {
    struck(out, start, pitch, gain, 0.02, decay, &WOOD);
    felt(out, start, gain * 0.35);
}

/// The felt of a mallet meeting the bar: a dull puff of noise below 600 Hz, 25 ms long
fn felt(out: &mut [f32], start: f32, gain: f32) {
    let first = (start * RATE) as usize;
    let count = ((0.025 * RATE) as usize).min(out.len().saturating_sub(first));
    let mut dice = Dice::new(first as u32 ^ 0x5eed);
    let mut dull = Filter::new(Pass::Low, 600.0, 0.7);
    let mut puff = vec![0.0f32; count];
    for (i, sample) in puff.iter_mut().enumerate() {
        let t = i as f32 / RATE;
        *sample = dull.run(dice.noise()) * swell(t, 0.008) * (1.0 - t / 0.025).powi(2);
    }
    for (sample, puff) in out.iter_mut().skip(first).zip(puff) {
        *sample += gain * puff;
    }
}

/// Glass that blooms: 30 ms to rise
fn glass(out: &mut [f32], start: f32, pitch: f32, gain: f32, decay: f32) {
    struck(out, start, pitch, gain, 0.03, decay, &GLASS);
}

/// Air through a round opening: noise around a centre that moves from `from` to `to` Hz, loudest
/// at `peak` of its length (0 to 1), where it reaches `gain`
fn breath(out: &mut [f32], start: f32, length: f32, gain: f32, (from, to): (f32, f32), peak: f32) {
    let count = (length * RATE) as usize;
    let mut air = vec![0.0f32; count];
    let mut seed: u32 = 0x9e37_79b9;
    let (mut low, mut band) = (0.0f32, 0.0f32);
    // The time is bent so that the middle of the swell falls on `peak`
    let bend = 0.5f32.ln() / peak.ln();
    for (i, sample) in air.iter_mut().enumerate() {
        seed ^= seed << 13;
        seed ^= seed >> 17;
        seed ^= seed << 5;
        let noise = seed as f32 / u32::MAX as f32 * 2.0 - 1.0;
        let t = i as f32 / count as f32;
        // Only what lies around the centre passes (a state variable filter)
        let turn = 2.0 * (PI * from * (to / from).powf(t) / RATE).sin();
        band += turn * (noise - low - 0.6 * band);
        low += turn * band;
        *sample = (PI * t.powf(bend)).sin().powi(2) * band;
    }
    // Two poles at 2.5 kHz take the hiss away
    pole(&mut air, 2500.0, true);
    pole(&mut air, 2500.0, true);
    let loudest = air.iter().fold(f32::EPSILON, |m, s| m.max(s.abs()));
    let first = (start * RATE) as usize;
    for (sample, air) in out.iter_mut().skip(first).zip(air) {
        *sample += gain * air / loudest;
    }
}

/// A soft whistle that stays on one note for a moment and slides to the next, where it fades
fn slur(out: &mut [f32], start: f32, from: f32, to: f32, gain: f32) {
    let first = (start * RATE) as usize;
    let mut phase = 0.0f32;
    for (i, sample) in out.iter_mut().enumerate().skip(first) {
        let t = (i - first) as f32 / RATE;
        // 90 ms on the first note, 60 ms on the way
        let way = ((t - 0.09) / 0.06).clamp(0.0, 1.0);
        let hz = from * (to / from).powf(way * way * (3.0 - 2.0 * way));
        phase = (phase + TAU * hz / RATE) % TAU;
        // It arrives louder than it set out, then fades
        let held = 0.7 + 0.3 * way;
        let fading = (-(t - 0.17).max(0.0) / 0.06).exp();
        let value = phase.sin() + 0.15 * warm(2.0 * hz) * (2.0 * phase).sin();
        *sample += gain * swell(t, 0.03) * held * fading * value;
    }
}

fn lock(out: &mut [f32], root: f32) {
    wood(out, 0.0, root * 1.5, 0.8, 0.1);
    wood(out, 0.11, root, 1.0, 0.15);
    // The octave under the root: the door has weight
    wood(out, 0.11, root / 2.0, 0.35, 0.15);
}

fn unlock(out: &mut [f32], root: f32) {
    wood(out, 0.0, root, 0.85, 0.1);
    wood(out, 0.11, root * 1.5, 1.0, 0.14);
}

fn error(out: &mut [f32], root: f32) {
    // The same note twice, so short that it is a knock more than a note
    wood(out, 0.0, root, 1.0, 0.045);
    wood(out, 0.15, root, 0.8, 0.045);
}

/// The note of a message: the fifth, and the root quietly under it
fn message(out: &mut [f32], start: f32, root: f32, gain: f32) {
    glass(out, start, root * 1.5, gain, 0.2);
    glass(out, start, root, 0.35 * gain, 0.15);
}

fn notify(out: &mut [f32], root: f32) {
    message(out, 0.0, root, 1.0);
}

fn urgent(out: &mut [f32], root: f32) {
    message(out, 0.0, root, 1.0);
    message(out, 0.3, root, 1.0);
}

fn capture(out: &mut [f32], root: f32) {
    // The shutter, then the page: it falls as it settles
    wood(out, 0.0, root * 1.5, 0.5, 0.02);
    breath(out, 0.02, 0.27, 1.0, (1100.0, 600.0), 0.3);
}

fn timer(out: &mut [f32], root: f32) {
    // A clock: the tick is the fifth, the tock the root
    for (i, at) in [0.0, 0.17, 0.34, 0.51].iter().enumerate() {
        let pitch = if i % 2 == 0 { root * 1.5 } else { root };
        wood(out, *at, pitch, 0.85, 0.04);
    }
    // The bowl: two notes 4 Hz apart, so it wavers gently as it rings out
    glass(out, 0.72, root * 1.5 - 2.0, 0.7, 0.2);
    glass(out, 0.72, root * 1.5 + 2.0, 0.3, 0.2);
    glass(out, 0.72, root, 0.35, 0.18);
}

fn done(out: &mut [f32], root: f32) {
    // So close together that they are one chord, not a tune
    wood(out, 0.0, root, 0.8, 0.11);
    wood(out, 0.03, root * 1.5, 0.8, 0.11);
    wood(out, 0.06, root * 2.0, 0.7, 0.11);
}

fn answer(out: &mut [f32], root: f32) {
    // As calm as a message, but it moves: a message only stands there
    glass(out, 0.0, root * 1.5, 0.7, 0.07);
    glass(out, 0.13, root * 2.0, 0.9, 0.08);
    glass(out, 0.27, root * 1.5, 0.8, 0.13);
}

fn add(out: &mut [f32], root: f32) {
    wood(out, 0.0, root, 0.7, 0.03);
    glass(out, 0.05, root * 2.0, 0.6, 0.1);
}

fn remove(out: &mut [f32], root: f32) {
    breath(out, 0.0, 0.17, 0.9, (950.0, 300.0), 0.4);
    wood(out, 0.13, root, 0.7, 0.03);
}

fn copy(out: &mut [f32], root: f32) {
    breath(out, 0.0, 0.14, 0.8, (450.0, 1000.0), 0.7);
    wood(out, 0.1, root * 2.0, 0.7, 0.025);
}

fn record(out: &mut [f32], root: f32) {
    wood(out, 0.0, root * 1.5, 0.7, 0.03);
    wood(out, 0.13, root * 1.5, 0.7, 0.03);
    glass(out, 0.26, root * 2.0, 1.0, 0.12);
}

fn recorded(out: &mut [f32], root: f32) {
    glass(out, 0.0, root * 2.0, 0.8, 0.08);
    wood(out, 0.17, root, 1.0, 0.1);
}

fn theme(out: &mut [f32], root: f32) {
    breath(out, 0.0, 0.8, 1.0, (300.0, 800.0), 0.45);
    glass(out, 0.2, root, 0.35, 0.18);
    glass(out, 0.26, root * 1.5, 0.35, 0.18);
}

fn connect(out: &mut [f32], root: f32) {
    slur(out, 0.0, root * 1.5, root * 2.0, 1.0);
}

fn disconnect(out: &mut [f32], root: f32) {
    slur(out, 0.0, root * 2.0, root * 1.5, 1.0);
}

fn volume(out: &mut [f32], root: f32) {
    wood(out, 0.0, root * 1.5, 1.0, 0.02);
}

/// A switch: a small tap and a fuller one right after it
fn switch(out: &mut [f32], first: f32, second: f32) {
    wood(out, 0.0, first, 0.6, 0.014);
    wood(out, 0.035, second, 1.0, 0.016);
}

fn on(out: &mut [f32], root: f32) {
    switch(out, root, root * 1.5);
}

fn off(out: &mut [f32], root: f32) {
    switch(out, root * 1.5, root);
}

fn open(out: &mut [f32], _root: f32) {
    // Loudest late, where it is high
    breath(out, 0.0, 0.11, 1.0, (500.0, 1300.0), 0.65);
}

fn close(out: &mut [f32], _root: f32) {
    // Loudest early, and it ends low
    breath(out, 0.0, 0.11, 1.0, (1000.0, 350.0), 0.45);
}

/// One pole that lets pass what lies above `corner` Hz, or with `low` what lies below it
fn pole(samples: &mut [f32], corner: f32, low: bool) {
    let turn = (PI * corner / RATE).tan();
    let keep = (1.0 - turn) / (1.0 + turn);
    let (mut before, mut held) = (0.0f32, 0.0f32);
    for sample in samples.iter_mut() {
        held = if low {
            turn / (1.0 + turn) * (*sample + before) + keep * held
        } else {
            (*sample - before) / (1.0 + turn) + keep * held
        };
        before = *sample;
        *sample = held;
    }
}

/// How loud a sound is for the ear, in dB where 0 is full scale: the mean power of its loudest
/// tenth of a second, weighed as loudness is measured for broadcast (the K curve of ITU-R
/// BS.1770, the scale of LUFS: deep rumble counts a little less, presence a little more). The
/// one scale of all the sounds, of the desktop, the stage and the motors alike; a tenth of a
/// second, not the 400 ms of the standard, so a tick is measured as what it is
pub fn loudness(samples: &[f32]) -> f32 {
    // The two filters of the K curve at 48 kHz, as the standard gives them
    let stages: [([f64; 3], [f64; 2]); 2] = [
        (
            [
                1.535_124_859_586_97,
                -2.691_696_189_406_38,
                1.198_392_810_852_85,
            ],
            [-1.690_659_293_182_41, 0.732_480_774_215_85],
        ),
        (
            [1.0, -2.0, 1.0],
            [-1.990_047_454_833_98, 0.990_072_250_366_21],
        ),
    ];
    let mut heard: Vec<f64> = samples.iter().map(|s| f64::from(*s)).collect();
    for (b, a) in stages {
        let (mut x, mut y) = ([0.0f64; 2], [0.0f64; 2]);
        for sample in heard.iter_mut() {
            let out = b[0] * *sample + b[1] * x[0] + b[2] * x[1] - a[0] * y[0] - a[1] * y[1];
            x = [*sample, x[0]];
            y = [out, y[0]];
            *sample = out;
        }
    }
    let window = (0.1 * RATE) as usize;
    let (mut power, mut most) = (0.0f64, 0.0f64);
    for (i, sample) in heard.iter().enumerate() {
        power += sample.powi(2);
        if i >= window {
            power -= heard[i - window].powi(2);
        }
        most = most.max(power);
    }
    -0.691 + 10.0 * (most / window as f64).max(1e-12).log10() as f32
}

/// How long the room rings on after a sound, in seconds: a short one is in a smaller room
pub fn tail(sound: &Sound) -> f32 {
    if sound.loudness <= SMALL { 0.08 } else { 0.25 }
}

/// A take of a sound in the key of a god, counted from 1: made, heard in its room, faded out
/// over its tail, and set to its loudness. A take after the first stands a hair higher or lower
pub fn render(sound: &Sound, root: f32, take: u32) -> Vec<f32> {
    let length = sound.seconds + tail(sound);
    let mut out = vec![0.0; (length * RATE) as usize];
    let shift = [1.0, 1.009, 0.992, 1.015, 0.986][(take as usize - 1) % 5];
    // What rings on after the sound dies away in its own time, in the room
    (sound.make)(&mut out, root * shift);
    if sound.loudness <= SMALL {
        room(&mut out, 0.25, 0.14, 0.45);
    } else {
        room(&mut out, 0.5, 0.18, 0.4);
    }
    // Then all of it fades over the tail, as half a cosine: nothing is cut off
    let length = out.len();
    let fade = (tail(sound) * RATE) as usize;
    for (i, sample) in out.iter_mut().enumerate().skip(length - fade) {
        *sample *= 1.0 - swell((i + fade - length) as f32, fade as f32);
    }
    let loudest = out
        .iter()
        .fold(0.0f32, |m, s| m.max(s.abs()))
        .max(f32::EPSILON);
    // As loud as it is meant to be, unless that takes a sample above the ceiling
    let gain = 10f32
        .powf((sound.loudness - loudness(&out)) / 20.0)
        .min(CEILING / loudest);
    out.iter().map(|s| s * gain).collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::GODS;

    /// The transform of Fourier, in place: a power of two of values, real and imaginary parts
    fn fourier(re: &mut [f32], im: &mut [f32]) {
        let count = re.len();
        assert!(count.is_power_of_two() && im.len() == count);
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
    }

    /// The power of a sound at every frequency up to half the rate, and how many Hz lie between
    /// two of them
    fn spectrum(samples: &[f32]) -> (Vec<f32>, f32) {
        let count = samples.len().next_power_of_two();
        let mut re = samples.to_vec();
        re.resize(count, 0.0);
        let mut im = vec![0.0; count];
        fourier(&mut re, &mut im);
        let power = (0..count / 2).map(|i| re[i] * re[i] + im[i] * im[i]);
        (power.collect(), RATE / count as f32)
    }

    /// The share of a sound's energy that lies above `hz`
    fn above(samples: &[f32], hz: f32) -> f32 {
        let (power, step) = spectrum(samples);
        let high: f32 = power.iter().skip((hz / step) as usize).sum();
        high / power.iter().sum::<f32>()
    }

    /// How strong a sound is at every sample, without the wave itself: the size of its analytic
    /// signal
    fn strength(samples: &[f32]) -> Vec<f32> {
        let count = samples.len().next_power_of_two();
        let mut re = samples.to_vec();
        re.resize(count, 0.0);
        let mut im = vec![0.0; count];
        fourier(&mut re, &mut im);
        // Only the frequencies that turn one way are kept, doubled; then the transform back,
        // which is the transform itself with the sign of the imaginary part turned before and
        // after
        for i in 1..count {
            let keep = if i < count / 2 { 2.0 } else { 0.0 };
            (re[i], im[i]) = (re[i] * keep, -im[i] * keep);
        }
        fourier(&mut re, &mut im);
        let size = re.iter().zip(&im).map(|(re, im)| re.hypot(*im));
        size.map(|s| s / count as f32).collect()
    }

    /// The seconds a sound takes at its start from a tenth to nine tenths of the strength it has
    /// reached after 30 ms
    fn rise(samples: &[f32]) -> f32 {
        let strength = strength(samples);
        let reached = strength[..(0.03 * RATE) as usize]
            .iter()
            .fold(0.0f32, |m, s| m.max(*s));
        let at = |share: f32| strength.iter().position(|s| *s >= share * reached).unwrap();
        (at(0.9) - at(0.1)) as f32 / RATE
    }

    /// Where the energy of a sound lies: in time, in steps of 40 ms, and in pitch, in thirds of an
    /// octave from 100 Hz to 5 kHz, each as its share of the whole
    fn map(samples: &[f32]) -> Vec<f32> {
        const BANDS: usize = 17;
        let frame = (0.04 * RATE) as usize;
        let mut shares = Vec::new();
        for part in samples.chunks(frame) {
            let (power, step) = spectrum(part);
            let mut bands = [0.0f32; BANDS];
            for (i, power) in power.iter().enumerate().skip(1) {
                let band = (3.0 * (i as f32 * step / 100.0).log2()).floor();
                if (0.0..BANDS as f32).contains(&band) {
                    bands[band as usize] += power;
                }
            }
            shares.extend(bands);
        }
        let whole: f32 = shares.iter().sum();
        shares.iter().map(|share| share / whole).collect()
    }

    /// How much of two sounds lies at another time or at another pitch: 0 when their energy is
    /// spread alike, 1 when they share nothing
    fn apart(a: &[f32], b: &[f32]) -> f32 {
        let longer = a.len().max(b.len());
        let at = |map: &[f32], i: usize| map.get(i).copied().unwrap_or(0.0);
        (0..longer)
            .map(|i| (at(a, i) - at(b, i)).abs())
            .sum::<f32>()
            / 2.0
    }

    fn peak(samples: &[f32]) -> f32 {
        samples.iter().fold(0.0f32, |m, s| m.max(s.abs()))
    }

    #[test]
    fn the_measures_see_what_is_there() {
        // A second of 1 kHz at full scale, rising evenly over `rise` seconds
        let tone = |rise: f32| -> Vec<f32> {
            let sample = |i| {
                let t = i as f32 / RATE;
                (t / rise).min(1.0) * (TAU * 1000.0 * t).sin()
            };
            (0..RATE as usize).map(sample).collect()
        };
        let steady = tone(0.01);
        // All of it lies between 500 Hz and 2 kHz, and a sine at full scale is 3 dB under it
        assert!(above(&steady, 2000.0) < 0.001 && above(&steady, 500.0) > 0.999);
        assert!((loudness(&steady) + 3.0).abs() < 0.1);
        // From a tenth to nine tenths of 10 ms are 8 ms. The 4 ms of the bells that were here
        // before, and a sound that is simply switched on, are caught
        assert!((rise(&steady) - 0.008).abs() < 0.001);
        assert!(rise(&tone(0.004)) < 0.004 && rise(&tone(0.0001)) < 0.001);
        // A sound is not apart from itself, and wholly apart from one that comes later
        let late: Vec<f32> = vec![0.0; RATE as usize]
            .into_iter()
            .chain(tone(0.01))
            .collect();
        assert!(apart(&map(&steady), &map(&steady)) < 1e-6);
        assert!(apart(&map(&steady), &map(&late)) > 0.999);
    }

    #[test]
    fn every_sound_is_quiet() {
        for (god, root) in GODS {
            for sound in SOUNDS {
                let name = sound.name;
                let samples = render(sound, root, 1);
                let (loudest, heard) = (peak(&samples), loudness(&samples));
                assert!(loudest <= CEILING + 1e-4, "{god} {name}: {loudest}");
                // As loud as it is meant to be: only the ceiling holds it back, by 3 dB at most
                let held = (loudest - CEILING).abs() < 1e-4;
                let short = sound.loudness - heard;
                assert!(
                    short.abs() < 0.1 || (held && (0.0..3.0).contains(&short)),
                    "{god} {name}: {heard} dB, meant to be {} dB",
                    sound.loudness
                );
            }
        }
        // Nothing asks louder than what wants to be seen, and what is heard often asks least
        assert!(SOUNDS.iter().all(|sound| sound.loudness <= SEEN));
        assert!(SEEN - SMALL >= 10.0);
    }

    #[test]
    fn every_sound_is_short_and_the_ones_heard_often_shortest() {
        for sound in SOUNDS {
            let longest = if sound.loudness <= SMALL { 0.12 } else { 1.5 };
            assert!(sound.seconds <= longest, "{}", sound.name);
        }
    }

    #[test]
    fn every_sound_begins_and_ends_in_silence() {
        for (god, root) in GODS {
            for sound in SOUNDS {
                let name = sound.name;
                let samples = render(sound, root, 1);
                assert_eq!(
                    samples.len(),
                    ((sound.seconds + tail(sound)) * RATE) as usize
                );
                // The first and the last millisecond stay under a twentieth of the loudest sample
                let edge = (0.001 * RATE) as usize;
                let quiet = 0.05 * peak(&samples);
                assert!(peak(&samples[..edge]) < quiet, "{god} {name} starts loud");
                assert!(
                    peak(&samples[samples.len() - edge..]) < quiet,
                    "{god} {name} is cut off"
                );
                assert!(samples[0].abs() < 1e-4 && samples[samples.len() - 1].abs() < 1e-4);
            }
        }
    }

    #[test]
    fn no_sound_begins_with_a_click() {
        for (god, root) in GODS {
            for sound in SOUNDS {
                let seconds = rise(&render(sound, root, 1));
                assert!(seconds >= 0.008, "{god} {}: {seconds} s", sound.name);
            }
        }
    }

    #[test]
    fn every_way_to_make_a_sound_rises_slowly() {
        let silence = || vec![0.0f32; (0.2 * RATE) as usize];
        for root in [261.63, 988.89] {
            let mut made = [silence(), silence(), silence(), silence()];
            wood(&mut made[0], 0.0, root, 1.0, 0.014);
            glass(&mut made[1], 0.0, root, 1.0, 0.2);
            slur(&mut made[2], 0.0, root, root * 1.5, 1.0);
            breath(&mut made[3], 0.0, 0.11, 1.0, (1000.0, 350.0), 0.45);
            for (way, samples) in ["wood", "glass", "slur", "breath"].iter().zip(&made) {
                let seconds = rise(samples);
                assert!(seconds >= 0.008, "{way} at {root} Hz: {seconds} s");
            }
        }
    }

    #[test]
    fn no_sound_is_bright() {
        for (god, root) in GODS {
            for sound in SOUNDS {
                let name = sound.name;
                let samples = render(sound, root, 1);
                let (hiss, bright) = (above(&samples, 4000.0), above(&samples, 2000.0));
                assert!(hiss < 0.01, "{god} {name}: {hiss} above 4 kHz");
                assert!(bright < 0.1, "{god} {name}: {bright} above 2 kHz");
            }
        }
    }

    #[test]
    fn every_sound_is_told_from_every_other() {
        for (god, root) in GODS {
            let maps: Vec<Vec<f32>> = SOUNDS
                .iter()
                .map(|sound| map(&render(sound, root, 1)))
                .collect();
            for (i, one) in SOUNDS.iter().enumerate() {
                for (j, other) in SOUNDS.iter().enumerate().skip(i + 1) {
                    let apart = apart(&maps[i], &maps[j]);
                    assert!(
                        apart >= 0.3,
                        "{god}: {} and {} are too alike ({apart})",
                        one.name,
                        other.name
                    );
                }
            }
        }
    }

    /// cargo test -- --ignored --nocapture
    #[test]
    #[ignore = "prints what every sound measures: in the key of Saturnus, then over all keys"]
    fn the_table_of_the_sounds() {
        println!(
            "sound       seconds   peak  rms dB  loudness  rise ms  >2 kHz  >4 kHz   peak in all keys  nearest"
        );
        for (i, sound) in SOUNDS.iter().enumerate() {
            let samples = render(sound, 392.0, 1);
            let power: f32 = samples.iter().map(|s| s * s).sum();
            let rms = 10.0 * (power / samples.len() as f32).log10();
            // Over the eight keys: the lowest and the highest peak, and the sound most like it
            let (mut least, mut most, mut nearest) = (1.0f32, 0.0f32, ("", 1.0f32));
            for (_, root) in GODS {
                let own = render(sound, root, 1);
                (least, most) = (least.min(peak(&own)), most.max(peak(&own)));
                for (j, other) in SOUNDS.iter().enumerate() {
                    let apart = apart(&map(&own), &map(&render(other, root, 1)));
                    if j != i && apart < nearest.1 {
                        nearest = (other.name, apart);
                    }
                }
            }
            println!(
                "{:11} {:7.2} {:6.3} {:7.1} {:9.1} {:8.1} {:6.2}% {:6.2}%  {least:.3} to {most:.3}    {} {:.2}",
                sound.name,
                sound.seconds,
                peak(&samples),
                rms,
                loudness(&samples),
                1000.0 * rise(&samples),
                100.0 * above(&samples, 2000.0),
                100.0 * above(&samples, 4000.0),
                nearest.0,
                nearest.1,
            );
        }
    }
}
