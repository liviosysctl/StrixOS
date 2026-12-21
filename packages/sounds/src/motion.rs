//! The motors of the figures on Aperture's sheet: what is heard when a core blinks, nods or turns
//! in its hanger, and when GLaDOS moves (shell/qml/ApCore3D.qml and ApGlados.qml say which move
//! makes which sound; shell/qml/ApMotors.qml whether it is heard). They are written to
//! OUT_DIR/motors/<name>-<take>.wav.
//!
//! All of them are made here, none is a recording. What they are made to was measured from the
//! sounds of the machines of Portal 2, so the numbers below are not guesses:
//!
//! GLaDOS is a machine the size of a room hanging from the ceiling, and her moves are mass moved
//! by hydraulics. The heavy machines of the game (the large motors and the pistons of her
//! chamber, the pistons that carry a panel) keep 70 to 95 % of their energy below 600 Hz, half of
//! it below 60 to 200 Hz; they take 0.1 to 0.3 s to get going, run as long as the move and end
//! in a stop with a tail of 0.2 to 0.5 s; hardly anything lies above 2.5 kHz. So hers are a pump
//! and a motor far down (40 to 70 Hz and what rings above it up to 400 Hz), oil pressed through
//! a valve, the frame that carries the load, and a stop where the weight comes to rest, all in a
//! large hall. Nothing in them whines or whirs.
//!
//! The cores are small and light. Their servos in the game last 0.17 to 0.3 s for a nod or a
//! twitch, 0.4 to 0.6 s for a longer nod, about a second for a shimmy; their energy lies between
//! 0.6 and 6 kHz, a buzz ringing in the shell, and a blink is a tiny shutter some 20 dB below
//! them. Theirs are a small motor whose gear buzzes at about 100 Hz in a shell that rings, and a
//! tick for a lid.
//!
//! Every motor has several takes, each a little different, and the shell picks one at random:
//! something that moves all the time must not make the same sound twice in a row. Each is set to
//! its loudness on the one scale of all the sounds (`crate::desktop::loudness`).
//!
//!   blink     a lid shuts and opens: a tick and a softer one
//!   servo-s   a small turn: a glance, a lid, a handle
//!   servo-m   a larger one: a bow, a look up
//!   servo-l   the whole core leans or swings round
//!   nod       down and up again
//!   shimmy    to and fro, several times
//!   twitch    a start: quick and bright
//!   spin      once round its own axis
//!   arm-s     GLaDOS moves her head: a short heave of the hydraulics
//!   arm-m     she turns: the hydraulics, and the weight settling
//!   arm-l     she rears up or leans in: all of her moves, and stops with a thud
//!   shutter   the plates over her eye slide
//!   click     her pointer presses something on the sheet

use crate::RATE;
use crate::desktop::loudness;
use crate::dsp::{Dice, Filter, Pass, ends, peak, room};
use std::f32::consts::TAU;

/// A motor: its name, how many takes of it there are, how loud it is on the scale of all the
/// sounds (dB, `crate::desktop::loudness`), and what makes a take
pub struct Motor {
    pub name: &'static str,
    pub takes: u32,
    pub loudness: f32,
    make: fn(&mut Dice) -> Vec<f32>,
}

/// No sample of a motor goes above this
pub const CEILING: f32 = 0.2;

/// Every motor. A new one is a function like those below and a line here; the figure names it in
/// its `moved` signal, and shell/qml/Sounds.qml has to know how many takes there are
pub const MOTORS: [Motor; 13] = [
    Motor {
        name: "blink",
        takes: 4,
        loudness: -50.0,
        make: blink,
    },
    Motor {
        name: "servo-s",
        takes: 5,
        loudness: -38.0,
        make: servo_small,
    },
    Motor {
        name: "servo-m",
        takes: 4,
        loudness: -36.0,
        make: servo_medium,
    },
    Motor {
        name: "servo-l",
        takes: 3,
        loudness: -35.0,
        make: servo_large,
    },
    Motor {
        name: "nod",
        takes: 4,
        loudness: -37.0,
        make: nod,
    },
    Motor {
        name: "shimmy",
        takes: 3,
        loudness: -36.0,
        make: shimmy,
    },
    Motor {
        name: "twitch",
        takes: 4,
        loudness: -36.0,
        make: twitch,
    },
    Motor {
        name: "spin",
        takes: 3,
        loudness: -35.0,
        make: spin,
    },
    Motor {
        name: "arm-s",
        takes: 4,
        loudness: -38.0,
        make: arm_small,
    },
    Motor {
        name: "arm-m",
        takes: 4,
        loudness: -34.0,
        make: arm_medium,
    },
    Motor {
        name: "arm-l",
        takes: 4,
        loudness: -31.0,
        make: arm_large,
    },
    Motor {
        name: "shutter",
        takes: 4,
        loudness: -44.0,
        make: shutter,
    },
    Motor {
        name: "click",
        takes: 3,
        loudness: -40.0,
        make: click,
    },
];

/// Up from nothing within `rise` seconds, down to nothing within `fall` at the end of `length`:
/// how fast a motor runs that starts, turns and stops
fn run(t: f32, length: f32, rise: f32, fall: f32) -> f32 {
    let ease = |x: f32| {
        let x = x.clamp(0.0, 1.0);
        x * x * (3.0 - 2.0 * x)
    };
    ease(t / rise) * ease((length - t) / fall)
}

fn silence(seconds: f32) -> Vec<f32> {
    vec![0.0; (seconds * RATE as f32) as usize]
}

/// The hydraulics of GLaDOS moving her for `length` seconds from `start`: `rise` and `fall` are
/// how long they take to get going and to stop, `weight` (0 to 1) how much of her moves. Four
/// things are heard together, all far down:
///   the pump, rumbling noise below 200 Hz that throbs with its pistons, faster as it runs;
///   the motor that drives it, a low hum of 38 to 64 Hz with what rings above it up to 400 Hz;
///   the oil pressed through a valve, a breath around 0.6 to 1 kHz;
///   the frame that carries the load, which groans at two pitches of its own.
fn heave(
    out: &mut [f32],
    start: f32,
    length: f32,
    (rise, fall): (f32, f32),
    weight: f32,
    dice: &mut Dice,
) {
    let first = (start * RATE as f32) as usize;
    let count = ((length * RATE as f32) as usize).min(out.len().saturating_sub(first));
    let mut rumble = [
        Filter::new(Pass::Low, 190.0, 0.7),
        Filter::new(Pass::Low, 190.0, 0.7),
    ];
    let mut belly = Filter::new(Pass::Band, dice.between(52.0, 64.0), 2.2);
    let mut valve = Filter::new(Pass::Band, 700.0, 1.6);
    let mut valve_low = Filter::new(Pass::Low, 1400.0, 0.7);
    let groans = [dice.between(140.0, 175.0), dice.between(225.0, 290.0)];
    let mut frame = groans.map(|pitch| Filter::new(Pass::Band, pitch, 28.0));
    let hum = dice.between(48.0, 56.0);
    let pump = dice.between(11.0, 15.0);
    // Each partial of the hum drifts a little on its own, so it never stands as a clean tone
    let mut phases: Vec<f32> = (0..12).map(|_| dice.between(0.0, 1.0)).collect();
    let (mut beat, mut drift, mut sway) = (0.0f32, 0.0f32, 0.0f32);
    let lean = dice.between(-0.05, 0.08);
    for i in 0..count {
        let t = i as f32 / RATE as f32;
        let s = run(t, length, rise, fall);
        drift += 0.0015 * (dice.noise() - drift);
        sway += 0.0004 * (dice.noise() - sway);
        let noise = dice.noise();
        // The pump: its pistons are heard as a throb, a little faster as it runs
        beat = (beat + pump * (0.75 + 0.5 * s) / RATE as f32).fract();
        let throb = 1.0 - 0.45 * (0.5 + 0.5 * (TAU * beat).cos()).powi(2);
        let low = rumble[0].run(noise);
        let low = rumble[1].run(low);
        let pump_part = (0.6 * low + 0.7 * belly.run(noise)) * throb;
        // The motor: partials of a hum that climbs as it gets going, dark above 300 Hz
        let pitch = hum * (1.0 + (0.5 + lean) * s) * (1.0 + 6.0 * drift);
        let mut motor = 0.0;
        for (k, phase) in phases.iter_mut().enumerate() {
            let partial = pitch * (k + 1) as f32 * (1.0 + 0.004 * k as f32 * sway);
            *phase = (*phase + partial / RATE as f32).fract();
            let dark = 1.0 / (1.0 + (partial / 480.0).powi(4)) * (partial / 130.0).powi(2)
                / (1.0 + (partial / 130.0).powi(2));
            motor += dark * (TAU * *phase).sin() / ((k + 1) as f32).sqrt();
        }
        // The oil: a breath whose pitch follows the speed
        if i % 32 == 0 {
            valve.tune(Pass::Band, 560.0 + 420.0 * s, 1.6);
        }
        let oil = valve_low.run(valve.run(noise));
        // The frame: two narrow pitches that the load makes ring, loudest in the middle
        let load = s * (1.0 + 0.6 * sway);
        let groan: f32 = frame.iter_mut().map(|f| f.run(noise)).sum();
        let value = 1.0 * pump_part
            + 0.6 * motor * (0.4 + 0.6 * s)
            + 1.6 * oil * s
            + 4.0 * groan * load * weight;
        out[first + i] += s.powf(0.8) * (0.6 + 0.4 * weight) * value;
    }
}

/// Where her weight comes to rest: a dull thud far down, the knock of the stop, and the frame
/// ringing out at a few low pitches of its own
fn stop(out: &mut [f32], start: f32, weight: f32, dice: &mut Dice) {
    let first = (start * RATE as f32) as usize;
    let count = ((0.9 * RATE as f32) as usize).min(out.len().saturating_sub(first));
    let pitch = dice.between(44.0, 54.0);
    let modes = [
        (dice.between(160.0, 185.0), 0.28, 0.07),
        (dice.between(250.0, 280.0), 0.22, 0.05),
        (dice.between(370.0, 410.0), 0.16, 0.035),
        (dice.between(530.0, 580.0), 0.1, 0.02),
    ];
    let mut knock = [
        Filter::new(Pass::Low, 520.0, 0.7),
        Filter::new(Pass::Low, 520.0, 0.7),
    ];
    let mut phase = 0.0f32;
    for i in 0..count {
        let t = i as f32 / RATE as f32;
        let rise = (t / 0.008).min(1.0);
        // The thud sinks as it dies
        let hz = pitch * (1.0 + 0.5 * (-t / 0.04).exp());
        phase = (phase + hz / RATE as f32).fract();
        let thud = (TAU * phase).sin() * (-t / 0.16).exp();
        let blow = knock[0].run(dice.noise());
        let blow = knock[1].run(blow) * (-t / 0.035).exp();
        let ring: f32 = modes
            .iter()
            .map(|(hz, decay, level)| level * (TAU * hz * t).sin() * (-t / decay).exp())
            .sum();
        out[first + i] += weight * rise * (1.1 * thud + 0.9 * blow + ring);
    }
}

/// A move of GLaDOS: the hydraulics for `length` seconds and, where she is heavy enough, the stop
/// as they come to rest, all in the hall she hangs in
fn arm(dice: &mut Dice, length: f32, rise: f32, fall: f32, weight: f32) -> Vec<f32> {
    let mut out = silence(length + 1.0);
    heave(&mut out, 0.0, length, (rise, fall), weight, dice);
    if weight > 0.4 {
        stop(&mut out, length - fall * 0.55, weight - 0.25, dice);
    }
    // Her chamber is a hall: a dark tail of over a second
    room(&mut out, 1.4, 0.35, 0.3);
    out
}

fn arm_small(dice: &mut Dice) -> Vec<f32> {
    let length = dice.between(0.62, 0.8);
    arm(dice, length, 0.2, 0.28, 0.3)
}

fn arm_medium(dice: &mut Dice) -> Vec<f32> {
    let length = dice.between(1.05, 1.3);
    arm(dice, length, 0.28, 0.36, 0.65)
}

fn arm_large(dice: &mut Dice) -> Vec<f32> {
    let length = dice.between(1.55, 1.9);
    arm(dice, length, 0.34, 0.42, 1.0)
}

/// The plates over her eye: a short slide in the bearing, and a soft stop
fn shutter(dice: &mut Dice) -> Vec<f32> {
    let length = dice.between(0.14, 0.2);
    let mut out = silence(length + 0.5);
    let mut slide = Filter::new(Pass::Band, dice.between(700.0, 950.0), 2.0);
    let mut dull = Filter::new(Pass::Low, 1600.0, 0.7);
    for (i, sample) in out.iter_mut().enumerate() {
        let t = i as f32 / RATE as f32;
        *sample += run(t, length, 0.05, 0.07) * dull.run(slide.run(dice.noise()));
    }
    let end = length - 0.03;
    tick(
        &mut out,
        end,
        dice.between(1100.0, 1400.0),
        0.008,
        0.25,
        dice,
    );
    tick(&mut out, end, dice.between(180.0, 230.0), 0.03, 0.5, dice);
    room(&mut out, 1.2, 0.3, 0.3);
    out
}

/// A motor and what it sits in: how fast its gear buzzes at rest and at full speed, in Hz, and
/// the pitches its housing rings at, each with how loud it is at rest and at full speed
struct Voice {
    slow: f32,
    fast: f32,
    housing: &'static [(f32, f32, f32)],
    /// How narrow the housing rings
    sharp: f32,
    /// How unsteady the motor runs
    rough: f32,
    /// How much of what drives the housing is noise rather than the buzz: brushes and bearings
    grit: f32,
}

/// The small motors of a core: the buzz rings mostly between 0.6 and 6 kHz, as the spheres' do
const CORE: Voice = Voice {
    slow: 88.0,
    fast: 128.0,
    housing: &[
        (640.0, 0.55, 0.4),
        (1350.0, 0.9, 0.7),
        (2350.0, 0.8, 1.1),
        (3900.0, 0.6, 2.0),
    ],
    sharp: 4.5,
    rough: 0.02,
    grit: 0.12,
};

/// A motor running into `out` from `start` for `length` seconds. `speed` says how fast it runs
/// at each moment, from 0 (it stands) to 1
fn motor(
    out: &mut [f32],
    start: f32,
    length: f32,
    voice: &Voice,
    gain: f32,
    dice: &mut Dice,
    speed: impl Fn(f32) -> f32,
) {
    let first = (start * RATE as f32) as usize;
    let count = ((length * RATE as f32) as usize).min(out.len().saturating_sub(first));
    // No two housings are the same
    let mut rings: Vec<Filter> = voice
        .housing
        .iter()
        .map(|(pitch, _, _)| Filter::new(Pass::Band, pitch * dice.between(0.94, 1.06), voice.sharp))
        .collect();
    let detune = dice.between(0.93, 1.07);
    // The buzz itself is not heard through the shell, only what it makes ring
    let mut shell = Filter::new(Pass::High, 480.0, 0.7);
    let (mut phase, mut teeth, mut drift) = (0.0f32, 0.0f32, 0.0f32);
    for i in 0..count {
        let t = i as f32 / RATE as f32;
        let s = speed(t).clamp(0.0, 1.2);
        drift += 0.004 * (dice.noise() - drift);
        let pitch = (voice.slow + (voice.fast - voice.slow) * s)
            * detune
            * (1.0 + voice.rough * 14.0 * drift);
        let step = pitch / RATE as f32;
        phase += step;
        if phase >= 1.0 {
            phase -= 1.0;
        }
        // A sawtooth with its corner rounded, so nothing folds back from above
        let mut saw = 2.0 * phase - 1.0;
        if phase < step {
            let x = phase / step;
            saw -= x + x - x * x - 1.0;
        } else if phase > 1.0 - step {
            let x = (phase - 1.0) / step;
            saw -= x * x + x + x + 1.0;
        }
        // The gear behind the motor turns an eighth as fast and is never quite round
        teeth += step / 8.0;
        if teeth >= 1.0 {
            teeth -= 1.0;
        }
        let ripple = 1.0 - 0.25 * (0.5 + 0.5 * (TAU * teeth).sin());
        let drive = (1.0 - voice.grit) * saw + voice.grit * 1.7 * dice.noise();
        let mut value = 0.0;
        for (ring, (_, rest, full)) in rings.iter_mut().zip(voice.housing) {
            value += ring.run(drive) * (rest + (full - rest) * s.min(1.0));
        }
        // It is heard as it gets going and fades as it stops
        out[first + i] += gain * s.min(1.0).powf(0.6) * ripple * shell.run(value);
    }
}

/// Something small that meets a stop: a short burst that rings at `pitch` and dies in `decay`
fn tick(out: &mut [f32], start: f32, pitch: f32, decay: f32, gain: f32, dice: &mut Dice) {
    let first = (start * RATE as f32) as usize;
    let count = ((decay * 8.0 * RATE as f32) as usize).min(out.len().saturating_sub(first));
    let mut ring = Filter::new(Pass::Band, pitch, 3.0);
    for i in 0..count {
        let t = i as f32 / RATE as f32;
        // The blow itself is over in a millisecond; what is heard is what it leaves ringing
        let blow = if t < 0.001 { dice.noise() } else { 0.0 };
        let rise = (t / 0.0006).min(1.0);
        out[first + i] += gain * rise * (-t / decay).exp() * (ring.run(blow) * 9.0 + 0.2 * blow);
    }
}

/// A core's small motors, in the little room around the hanger
fn core_room(out: &mut [f32]) {
    room(out, 0.45, 0.12, 0.45);
}

fn blink(dice: &mut Dice) -> Vec<f32> {
    let mut out = silence(0.24);
    let pitch = dice.between(6000.0, 8200.0);
    let back = dice.between(0.07, 0.1);
    // The lid shuts with a tick and the small knock of its stop, and opens again softer
    tick(&mut out, 0.004, pitch, 0.003, 1.0, dice);
    tick(
        &mut out,
        0.004,
        dice.between(150.0, 190.0),
        0.02,
        0.35,
        dice,
    );
    tick(&mut out, 0.004 + back, pitch * 0.85, 0.003, 0.45, dice);
    core_room(&mut out);
    out
}

fn servo_small(dice: &mut Dice) -> Vec<f32> {
    let length = dice.between(0.18, 0.26);
    let top = dice.between(0.75, 1.0);
    let mut out = silence(length + 0.2);
    motor(&mut out, 0.0, length, &CORE, 1.0, dice, |t| {
        top * run(t, length, 0.04, 0.09)
    });
    core_room(&mut out);
    out
}

fn servo_medium(dice: &mut Dice) -> Vec<f32> {
    let length = dice.between(0.38, 0.55);
    let top = dice.between(0.8, 1.0);
    let mut out = silence(length + 0.2);
    motor(&mut out, 0.0, length, &CORE, 1.0, dice, |t| {
        top * run(t, length, 0.08, 0.16)
    });
    tick(
        &mut out,
        length - 0.03,
        dice.between(300.0, 380.0),
        0.015,
        0.2,
        dice,
    );
    core_room(&mut out);
    out
}

fn servo_large(dice: &mut Dice) -> Vec<f32> {
    let length = dice.between(0.78, 0.96);
    let sag = dice.between(0.15, 0.3);
    let mut out = silence(length + 0.22);
    // It takes a breath in the middle: the load swings
    motor(&mut out, 0.0, length, &CORE, 1.0, dice, |t| {
        let middle = (-((t / length - 0.55) * 7.0).powi(2)).exp();
        run(t, length, 0.18, 0.3) * (1.0 - sag * middle)
    });
    tick(
        &mut out,
        length - 0.04,
        dice.between(260.0, 340.0),
        0.02,
        0.3,
        dice,
    );
    tick(&mut out, length - 0.04, 1900.0, 0.005, 0.1, dice);
    core_room(&mut out);
    out
}

fn nod(dice: &mut Dice) -> Vec<f32> {
    let down = dice.between(0.1, 0.13);
    let up = dice.between(0.12, 0.17);
    let mut out = silence(down + up + 0.22);
    motor(&mut out, 0.0, down, &CORE, 1.0, dice, |t| {
        run(t, down, 0.03, 0.05)
    });
    motor(&mut out, down + 0.02, up, &CORE, 0.8, dice, |t| {
        0.8 * run(t, up, 0.04, 0.08)
    });
    core_room(&mut out);
    out
}

fn shimmy(dice: &mut Dice) -> Vec<f32> {
    let length = dice.between(0.85, 1.05);
    let pace = dice.between(5.8, 7.2);
    let mut out = silence(length + 0.2);
    motor(&mut out, 0.0, length, &CORE, 1.0, dice, |t| {
        (std::f32::consts::PI * pace * t).sin().abs().powf(0.7) * run(t, length, 0.04, 0.3)
    });
    core_room(&mut out);
    out
}

fn twitch(dice: &mut Dice) -> Vec<f32> {
    let length = dice.between(0.18, 0.26);
    let mut out = silence(length + 0.2);
    tick(
        &mut out,
        0.0,
        dice.between(2800.0, 3600.0),
        0.004,
        0.3,
        dice,
    );
    motor(&mut out, 0.0, length, &CORE, 1.0, dice, |t| {
        1.12 * run(t, length, 0.012, 0.09)
    });
    core_room(&mut out);
    out
}

/// Once round: the motor gets going, runs, and slows, its pitch following
fn spin(dice: &mut Dice) -> Vec<f32> {
    let length = dice.between(0.88, 1.05);
    let mut out = silence(length + 0.22);
    motor(&mut out, 0.0, length, &CORE, 1.0, dice, |t| {
        1.2 * run(t, length, 0.2, 0.42)
    });
    core_room(&mut out);
    out
}

fn click(dice: &mut Dice) -> Vec<f32> {
    let pitch = dice.between(2100.0, 2700.0);
    let mut out = silence(0.25);
    // A key that goes down, and the small thud of what it sits in
    tick(&mut out, 0.003, pitch, 0.004, 1.0, dice);
    tick(&mut out, 0.003, 520.0, 0.014, 0.45, dice);
    tick(&mut out, 0.05, pitch * 1.18, 0.003, 0.35, dice);
    core_room(&mut out);
    out
}

/// One take of a motor, counted from 1: made, faded in and out at its ends, and set to its
/// loudness (but no sample above `CEILING`)
pub fn render(motor: &Motor, take: u32) -> Vec<f32> {
    let name = motor
        .name
        .bytes()
        .fold(0u32, |sum, byte| sum.wrapping_mul(31) + u32::from(byte));
    let mut dice = Dice::new(name.wrapping_add(take.wrapping_mul(7919)));
    let mut out = (motor.make)(&mut dice);
    ends(&mut out, 0.002, 0.03);
    let loudest = peak(&out).max(f32::EPSILON);
    let gain = 10f32
        .powf((motor.loudness - loudness(&out)) / 20.0)
        .min(CEILING / loudest);
    out.iter().map(|s| s * gain).collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::tests::{above, below};

    fn named(name: &str) -> &'static Motor {
        MOTORS.iter().find(|motor| motor.name == name).unwrap()
    }

    fn seconds(samples: &[f32]) -> f32 {
        samples.len() as f32 / RATE as f32
    }

    #[test]
    fn the_motors_are_quiet_and_do_not_click() {
        for motor in &MOTORS {
            for take in 1..=motor.takes {
                let name = motor.name;
                let samples = render(motor, take);
                assert!(peak(&samples) <= CEILING + 1e-4, "{name}");
                // As loud as meant, unless the ceiling holds it back
                let heard = loudness(&samples);
                assert!(
                    (heard - motor.loudness).abs() < 0.2 || (peak(&samples) - CEILING).abs() < 1e-3,
                    "{name} {take}: {heard} dB"
                );
                assert!(seconds(&samples) <= 3.0, "{name} is too long");
                assert!(
                    samples[0].abs() < 0.002 && samples[samples.len() - 1].abs() < 0.002,
                    "{name} clicks"
                );
            }
        }
    }

    #[test]
    fn no_two_takes_of_a_motor_are_the_same() {
        for motor in &MOTORS {
            assert!(motor.takes >= 3, "{} has too few takes", motor.name);
            let first = render(motor, 1);
            for take in 2..=motor.takes {
                assert_ne!(first, render(motor, take), "{} take {take}", motor.name);
            }
            // And the same take is the same on every build
            assert_eq!(first, render(motor, 1));
        }
    }

    #[test]
    fn a_larger_move_takes_longer() {
        let length = |name: &str| seconds(&render(named(name), 1));
        assert!(length("blink") <= 0.25);
        assert!(length("servo-s") < length("servo-m"));
        assert!(length("servo-m") < length("servo-l"));
        assert!(length("arm-s") < length("arm-m"));
        assert!(length("arm-m") < length("arm-l"));
    }

    #[test]
    fn glados_is_heavy_and_nothing_of_her_whines() {
        // As her chamber's machines: most of the energy below 600 Hz, much of it below 250 Hz,
        // next to nothing above 2.5 kHz
        for name in ["arm-s", "arm-m", "arm-l"] {
            for take in 1..=named(name).takes {
                let samples = render(named(name), take);
                let (low, deep) = (below(&samples, 600.0), below(&samples, 250.0));
                let high = above(&samples, 2500.0);
                assert!(low > 0.8, "{name} {take}: {low} below 600 Hz");
                assert!(deep > 0.4, "{name} {take}: {deep} below 250 Hz");
                assert!(high < 0.02, "{name} {take}: {high} above 2.5 kHz");
            }
        }
    }

    #[test]
    fn a_core_buzzes_where_the_spheres_do_and_a_lid_ticks() {
        // The spheres of the game keep most of their energy between 0.6 and 6 kHz
        for name in [
            "servo-s", "servo-m", "servo-l", "nod", "shimmy", "twitch", "spin",
        ] {
            let samples = render(named(name), 1);
            let band = below(&samples, 6000.0) - below(&samples, 600.0);
            assert!(band > 0.75, "{name}: {band} between 0.6 and 6 kHz");
        }
        // A blink is a tick, far above a servo and far quieter
        let lid = render(named("blink"), 1);
        assert!(above(&lid, 3000.0) > 0.5);
        assert!(named("blink").loudness < named("servo-s").loudness - 10.0);
    }

    #[test]
    fn every_motor_has_a_name_of_its_own() {
        let mut names: Vec<&str> = MOTORS.iter().map(|motor| motor.name).collect();
        let count = names.len();
        names.sort_unstable();
        names.dedup();
        assert_eq!(names.len(), count);
    }
}
