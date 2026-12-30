//! He appears: gold dust circles the glass and sits down, every grain on its place. Backwards it is how he leaves.

use crate::form::GLASS;
use crate::frame::{COLUMNS, Cell, Marks, PITCH, ROWS, cell, melted};
use crate::num::{P, PI, atan2, chance, cos, hypot, pow, sin, soft, unit};
use crate::sheet::Paint;
use alloc::vec::Vec;

/// How long it takes; at SITS every grain sits and he is drawn as he stands
pub const APPEARS: f32 = 3.2;
pub const SITS: f32 = 2.35;

/// The place of a grain and the way it flies
pub struct Seat {
    at: P,
    size: f32,
    paint: Paint,
    far: f32,
    from: f32,
    begins: f32,
    turns: f32,
    wide: f32,
}
/// The places of all grains, from the points of the right and of the left side
pub fn seats(right: &[Cell], left: &[Cell]) -> Vec<Seat> {
    let mut seats = Vec::new();
    for (side, cells) in [(0, right), (1, left)] {
        for r in 0..ROWS {
            for c in 0..COLUMNS {
                let held = cells[r * COLUMNS + c];
                if held.size <= 0.12 {
                    continue;
                }
                let at = cell(c as i32 - side * COLUMNS as i32, r as i32);
                let n = seats.len() as u32;
                let (z, far) = (chance(n), hypot(at.0 - GLASS.0, at.1 - GLASS.1));
                seats.push(Seat {
                    at,
                    size: held.size,
                    paint: held.paint,
                    far,
                    from: atan2(at.1 - GLASS.1, at.0 - GLASS.0),
                    begins: far / 170.0 * 0.62 + z * 0.3,
                    turns: 1.9 + chance(n + 5000) * 1.5,
                    wide: 14.0 + z * 34.0,
                });
            }
        }
    }
    seats
}
fn place(g: &Seat, v: f32) -> P {
    let left = pow(1.0 - unit(v), 3.4);
    let (a, r) = (
        g.from - left * g.turns,
        g.far * (1.0 + left * 0.1) + left * g.wide,
    );
    (
        GLASS.0 + r * cos(a),
        GLASS.1 + r * sin(a) * (1.0 - 0.22 * left),
    )
}
/// All grains at the time t, with a trail while they fly
pub fn flight(seats: &[Seat], t: f32, marks: &mut Marks) {
    for g in seats {
        let v = (t - g.begins) / 0.95;
        if v <= 0.0 {
            continue;
        }
        let melts = if g.at.0 < 100.0 {
            1.0 - soft((melted(g.at, t) - 0.5) / 0.5)
        } else {
            1.0
        };
        if melts <= 0.0 {
            continue;
        }
        let sits = v > 0.8;
        let at = if v < 1.0 { place(g, v) } else { g.at };
        let swells = unit((t - g.begins - 0.76) / 0.36);
        let r = melts
            * g.size
            * (v * 3.2).min(1.0)
            * if sits {
                1.0 + 0.32 * sin(swells * PI)
            } else {
                0.72
            };
        if r < 0.1 {
            continue;
        }
        if sits {
            marks.dot(at.0, at.1, r.min(PITCH * 0.56), g.paint, 1.0);
        } else {
            marks.line(place(g, v - 0.03), at, r * 0.8, Paint::Accent, 0.9);
        }
    }
}
