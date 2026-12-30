//! His voice: he has no mouth that moves. The glass glows and every row of points carries the word over the edge of
//! his head, by how loud he was a moment ago.

use crate::form::GLASS;
use crate::frame::{COLUMNS, Cell, Marks, PITCH, ROWS, cell};
use crate::num::{chance, floor, unit};
use crate::sheet::Paint;

const KEPT: usize = 32;
#[derive(Default)]
pub struct Voice {
    slots: [f32; KEPT],
    last: i32,
}
impl Voice {
    /// It is t, and he is this loud; 50 times a second are kept
    pub fn hear(&mut self, t: f32, loudness: f32) {
        let now = floor(t * 50.0) as i32;
        for i in (self.last + 1).max(now - KEPT as i32 + 1)..=now {
            self.slots[i as usize % KEPT] = unit(loudness);
        }
        self.last = now;
    }
    /// How loud he was `ago` seconds before t, a little smoothed
    pub fn loud(&self, t: f32, ago: f32) -> f32 {
        let at = |a: f32| {
            let i = floor((t - a) * 50.0) as i32;
            if i < 0 || i > self.last || i <= self.last - KEPT as i32 {
                0.0
            } else {
                self.slots[i as usize % KEPT]
            }
        };
        (2.0 * at(ago) + 2.0 * at(ago + 0.02) + at(ago + 0.04) + at(ago + 0.06)) / 6.0
    }
    /// The points that carry the word on, behind the last point of every row
    /// `edge` is where the display ends: a point that has no room there is left out, never cut
    pub fn rays(&self, cells: &[Cell], t: f32, talk: f32, edge: f32, marks: &mut Marks) {
        for r in 0..ROWS {
            let Some(last) = (0..COLUMNS)
                .rev()
                .find(|c| cells[r * COLUMNS + c].size > 0.12)
            else {
                continue;
            };
            let y = cell(0, r as i32).1;
            let count = 9.0
                * talk
                * self.loud(t, (y - GLASS.1).abs() / 130.0 * 0.4)
                * (0.45 + 0.75 * chance(r as u32 + 3));
            for i in 1..=(count + 0.999) as usize {
                let size = 0.34 * PITCH * unit(count - i as f32 + 1.0) * (1.0 - i as f32 / 12.0);
                let x = cell((last + i) as i32, 0).0;
                if x + size > edge {
                    break;
                }
                marks.dot(x, y, size, Paint::Accent, 1.0);
            }
        }
    }
}
