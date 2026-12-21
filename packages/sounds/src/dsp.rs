//! What every sound is built with: noise, filters and a room. Nothing here makes a sound by
//! itself; desktop.rs, motion.rs and the stage in main.rs do.

use std::f32::consts::{PI, TAU};

const RATE: f32 = crate::RATE as f32;

/// Numbers that look random and are the same on every build
pub struct Dice(u32);

impl Dice {
    pub fn new(seed: u32) -> Self {
        Self(seed.wrapping_mul(0x9e37_79b9) | 1)
    }

    /// The next one, from -1 to 1
    pub fn noise(&mut self) -> f32 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 17;
        self.0 ^= self.0 << 5;
        self.0 as f32 / u32::MAX as f32 * 2.0 - 1.0
    }

    pub fn between(&mut self, low: f32, high: f32) -> f32 {
        low + (high - low) * (self.noise() * 0.5 + 0.5)
    }
}

/// A filter of two poles (the cookbook of Robert Bristow-Johnson): what it lets pass is set by
/// its kind, its pitch and how sharp it is
pub struct Filter {
    b: [f32; 3],
    a: [f32; 2],
    x: [f32; 2],
    y: [f32; 2],
}

#[derive(Clone, Copy)]
pub enum Pass {
    /// What lies below the pitch
    Low,
    /// What lies above it
    High,
    /// What lies around it, as loud as it was at the pitch itself
    Band,
}

impl Filter {
    pub fn new(pass: Pass, pitch: f32, sharp: f32) -> Self {
        let mut filter = Self {
            b: [0.0; 3],
            a: [0.0; 2],
            x: [0.0; 2],
            y: [0.0; 2],
        };
        filter.tune(pass, pitch, sharp);
        filter
    }

    pub fn tune(&mut self, pass: Pass, pitch: f32, sharp: f32) {
        let turn = TAU * pitch.clamp(10.0, RATE * 0.45) / RATE;
        let (sin, cos) = turn.sin_cos();
        let alpha = sin / (2.0 * sharp);
        let a0 = 1.0 + alpha;
        self.b = match pass {
            Pass::Low => [(1.0 - cos) / 2.0, 1.0 - cos, (1.0 - cos) / 2.0],
            Pass::High => [(1.0 + cos) / 2.0, -(1.0 + cos), (1.0 + cos) / 2.0],
            Pass::Band => [alpha, 0.0, -alpha],
        }
        .map(|b| b / a0);
        self.a = [-2.0 * cos / a0, (1.0 - alpha) / a0];
    }

    pub fn run(&mut self, x: f32) -> f32 {
        let y = self.b[0] * x + self.b[1] * self.x[0] + self.b[2] * self.x[1]
            - self.a[0] * self.y[0]
            - self.a[1] * self.y[1];
        self.x = [x, self.x[0]];
        self.y = [y, self.y[0]];
        y
    }

    /// Every sample of `samples`, in place
    pub fn all(&mut self, samples: &mut [f32]) {
        for sample in samples {
            *sample = self.run(*sample);
        }
    }
}

/// A room the sound is heard in: four delays that feed back into themselves, as the walls
/// throw it back, two that smear the echoes into a tail, and the walls take the highs. `size`
/// is how long the tail is, in seconds to fall by 60 dB; `wet` how much of the room is heard
/// beside the sound itself. The tail stays inside `samples`: leave room for it at the end
pub fn room(samples: &mut [f32], size: f32, wet: f32, dark: f32) {
    // Lengths in samples, prime to one another, as in a room that is not a box
    const COMBS: [usize; 4] = [1_557, 1_617, 1_491, 1_422];
    const SMEARS: [usize; 2] = [556, 441];
    let dry = samples.to_vec();
    let mut tail = vec![0.0f32; samples.len()];
    for (k, length) in COMBS.iter().enumerate() {
        let length = *length + 23 * k;
        let keep = 10f32.powf(-3.0 * length as f32 / RATE / size);
        let mut line = vec![0.0f32; length];
        let mut held = 0.0f32;
        let mut at = 0;
        for (i, sample) in dry.iter().enumerate() {
            let out = line[at];
            held += dark * (out - held);
            line[at] = sample + keep * held;
            at = (at + 1) % length;
            tail[i] += out * 0.25;
        }
    }
    for length in SMEARS {
        let mut line = vec![0.0f32; length];
        let mut at = 0;
        for sample in tail.iter_mut() {
            let held = line[at];
            let out = held - 0.5 * *sample;
            line[at] = *sample + 0.5 * out;
            at = (at + 1) % length;
            *sample = out;
        }
    }
    for (sample, wet_part) in samples.iter_mut().zip(tail) {
        *sample += wet * wet_part;
    }
}

/// From 0 to 1 over `rise` seconds, as half a cosine: no corner at either end
pub fn swell(t: f32, rise: f32) -> f32 {
    if t >= rise {
        1.0
    } else if t <= 0.0 {
        0.0
    } else {
        0.5 - 0.5 * (PI * t / rise).cos()
    }
}

/// The ends of a sound: in over `lead` seconds and out over `fade`, as half a cosine
pub fn ends(samples: &mut [f32], lead: f32, fade: f32) {
    let length = samples.len();
    let lead = ((lead * RATE) as usize).min(length / 2);
    let fade = ((fade * RATE) as usize).min(length / 2);
    for (i, sample) in samples.iter_mut().enumerate().take(lead) {
        *sample *= swell(i as f32, lead as f32);
    }
    for (i, sample) in samples.iter_mut().enumerate().skip(length - fade) {
        *sample *= 1.0 - swell((i + fade - length) as f32, fade as f32);
    }
    if let Some(last) = samples.last_mut() {
        *last = 0.0;
    }
}

/// The loudest sample
pub fn peak(samples: &[f32]) -> f32 {
    samples.iter().fold(0.0f32, |m, s| m.max(s.abs()))
}
