//! What the device feels: a finger on the glass, on which side it stands, and that somebody shakes it.

use crate::panel::{HEIGHT, WIDTH};
use esp_hal::{Blocking, i2c::master::I2c, time::Instant};

const TOUCH: u8 = 0x38;
const MOTION: u8 = 0x6b;
/// What the motion sensor gives for the weight of the earth
const G: f32 = 16384.0;

pub enum Felt {
    /// A finger was on the glass and is gone again; where it was, in the picture as it is seen
    Tap(f32, f32),
    Shaken,
    /// It stands on its other side now
    Turned(bool),
}

pub struct Senses {
    bus: I2c<'static, Blocking>,
    motion: bool,
    finger: Option<(Instant, f32, f32)>,
    last: Option<[f32; 3]>,
    shaken: f32,
    calm: u32,
    turned: bool,
    leans: u32,
    round: u32,
}

impl Senses {
    /// To be made before the panel: one of its two select pins is an output of the motion sensor until that is told off
    pub fn new(mut bus: I2c<'static, Blocking>) -> Self {
        let mut who = [0];
        let motion = bus.write_read(MOTION, &[0x00], &mut who).is_ok() && who[0] == 0x05;
        if motion {
            // Outputs off, 2 g at 62.5 Hz, no gyroscope, a soft filter, and on
            for (register, value) in [
                (0x08, 0x00),
                (0x02, 0x40),
                (0x03, 0x07),
                (0x04, 0x00),
                (0x06, 0x07),
                (0x08, 0x01),
            ] {
                let _ = bus.write(MOTION, &[register, value]);
            }
        }
        let _ = bus.write(TOUCH, &[0x00, 0x00]);
        Self {
            bus,
            motion,
            finger: None,
            last: None,
            shaken: 0.0,
            calm: 0,
            turned: false,
            leans: 0,
            round: 0,
        }
    }
    /// Once a frame. The finger and the motion take turns
    pub fn feel(&mut self) -> Option<Felt> {
        self.round += 1;
        if self.round % 2 == 0 {
            self.touch()
        } else {
            self.motion()
        }
    }
    fn touch(&mut self) -> Option<Felt> {
        let mut read = [0u8; 5];
        let down = self.bus.write_read(TOUCH, &[0x02], &mut read).is_ok()
            && matches!(read[0] & 0x0f, 1..=2);
        if down {
            let at = |high: u8, low: u8| (((high as u16) & 0x0f) << 8 | low as u16) as usize;
            // In the panel, which stands upright, and from there into the picture
            let (mut x, mut y) = (
                at(read[1], read[2]).min(HEIGHT - 1),
                at(read[3], read[4]).min(WIDTH - 1),
            );
            if self.turned {
                (x, y) = (HEIGHT - 1 - x, WIDTH - 1 - y);
            }
            let since = self.finger.map_or_else(Instant::now, |f| f.0);
            self.finger = Some((since, y as f32, (HEIGHT - 1 - x) as f32));
            return None;
        }
        // Longer than a tap is a hand that carries it or wipes it
        self.finger
            .take()
            .filter(|f| f.0.elapsed().as_millis() < 900)
            .map(|f| Felt::Tap(f.1, f.2))
    }
    fn motion(&mut self) -> Option<Felt> {
        let mut raw = [0u8; 6];
        if !self.motion || self.bus.write_read(MOTION, &[0x35], &mut raw).is_err() {
            return None;
        }
        let now = [0, 2, 4].map(|i| i16::from_le_bytes([raw[i], raw[i + 1]]) as f32 / G);
        let jolt = self.last.map_or(0.0, |last| {
            last.iter()
                .zip(&now)
                .map(|(a, b)| (a - b).abs())
                .sum::<f32>()
        });
        self.last = Some(now);
        self.shaken = self.shaken * 0.85 + (jolt - 0.5).max(0.0);
        self.calm = self.calm.saturating_sub(1);
        if self.shaken > 2.4 && self.calm == 0 {
            (self.shaken, self.calm) = (0.0, 90);
            return Some(Felt::Shaken);
        }
        // Down is along the short side; it has to lie still like that for a while
        let leans = jolt < 0.1
            && now[1].abs() > 0.5
            && now[1].abs() > now[0].abs()
            && (now[1] > 0.0) != self.turned;
        self.leans = if leans { self.leans + 1 } else { 0 };
        if self.leans > 12 {
            (self.turned, self.leans) = (!self.turned, 0);
            return Some(Felt::Turned(self.turned));
        }
        None
    }
}
