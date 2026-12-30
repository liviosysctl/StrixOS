//! The parts of the butler, drawn from the outlines.

use crate::form::{Form, GLASS, mirror};
use crate::num::{P, PI, TAU, asin, atan2, between, cos, mix, pow, sin, sqrt, unit};
use crate::path::curve;
use crate::pose::Pose;
use crate::props::Band;
use crate::raster::View;
use crate::sheet::{Paint, Pen, Sheet, Stance};
use alloc::vec::Vec;

pub type Map<'a> = &'a dyn Fn(P) -> P;
pub const SAME: Map<'static> = &|p| p;

/// A line and the same on the other side, going round the same way
pub fn both(pen: &mut Pen, line: impl DoubleEndedIterator<Item = P> + Clone, map: Map) {
    pen.closed(line.clone().map(map));
    pen.closed(line.rev().map(|p| map(mirror(p))));
}
pub fn disc(pen: &mut Pen, x: f32, y: f32, r: f32, map: Map) {
    let count = if r > 12.0 { 44 } else { 24 };
    pen.closed((0..count).map(|i| {
        let a = TAU * i as f32 / count as f32;
        map((x + r * cos(a), y + r * sin(a)))
    }));
}
/// An eye under its lid, a straight line: `off` is how far from the middle it lies, in radii. 1 is a whole disc,
/// below 0 it is nearly shut
pub fn eye(pen: &mut Pen, x: f32, y: f32, r: f32, tilt: f32, off: f32, map: Map) {
    let (o, c, s) = (asin(off.clamp(-0.999, 1.0)), cos(tilt), sin(tilt));
    pen.closed((0..40).map(|i| {
        let a = -o + (PI + 2.0 * o) * i as f32 / 39.0;
        let (u, v) = (r * cos(a), r * sin(a));
        map((x + u * c - v * s, y + u * s + v * c))
    }));
}
/// The head as something round that turns: a place on it, seen from the front
pub fn round(p: P, by: f32) -> P {
    let a = asin(((p.0 - 100.0) / 90.0).clamp(-1.0, 1.0)) + by;
    (100.0 + 90.0 * sin(a.clamp(-PI / 2.0, PI / 2.0)), p.1)
}

/// `curl` rolls its tips up, `up` lifts all of it, `beat` moves the halves like wings
fn moustache(to: &mut Sheet, form: &Form, at: &Pose, map: Map) {
    let (c, s) = (cos(at.beat), sin(at.beat));
    let half: Vec<P> = form
        .moustache
        .iter()
        .map(|&(x, y)| {
            // The tip rolls up, the more the further out
            let (x, y) = if at.curl != 0.0 && x < 66.0 {
                let a = at.curl * pow((66.0 - x) / 29.0, 1.4);
                let (cx, cy, dx, dy) = (62.0, 158.0, x - 62.0, y - 158.0);
                (
                    cx + dx * cos(a) - dy * sin(a),
                    cy + dx * sin(a) + dy * cos(a),
                )
            } else {
                (x, y)
            };
            let (dx, dy) = (x - 100.0, y - 163.0);
            (100.0 + dx * c - dy * s, 163.0 + dx * s + dy * c - at.lip)
        })
        .collect();
    to.fill(Paint::Ink, |pen| both(pen, half.iter().copied(), map));
}

/// What the glass shows while it is a lens, in the units of the head
#[derive(Clone, Copy)]
pub struct Lens {
    pub x: f32,
    pub y: f32,
    pub r: f32,
}

/// The butler as he holds himself. `lids` are those of the left and of the right eye, apart, as the points are mixed
/// from an open eye and a shut one
pub fn butler(
    to: &mut Sheet,
    form: &Form,
    at: &Pose,
    lids: [f32; 2],
    lens: Option<Lens>,
    cards: &Band,
) {
    to.stand(Stance {
        side: at.side,
        down: at.down,
        turn: at.turn,
        high: at.high,
    });
    let (c, s) = (cos(at.hat_turn), sin(at.hat_turn));
    // Tipped, the hat turns on its brim; thrown, around its own middle
    let thrown = unit((at.hat_up - 16.0) / 20.0);
    let pivot = mix(95.0, 62.0, thrown);
    let worn = |p: P| {
        let (x, y) = (p.0 - 100.0, p.1 - pivot);
        (
            100.0 + at.hat_side + x * c - y * s,
            pivot - at.hat_up + x * s + y * c,
        )
    };
    let low = at.hat_up < 0.0;
    let put_on = |to: &mut Sheet| {
        if low {
            to.stroke(Paint::Cut, 8.0, |pen| {
                pen.closed(form.hat_over.iter().map(|p| worn(*p)))
            });
            to.fill(Paint::Cut, |pen| {
                pen.closed(form.hat_over.iter().map(|p| worn(*p)))
            });
        }
        for (i, piece) in form.hat.iter().enumerate() {
            if i == 1 {
                crate::props::tucked(to, cards, &worn);
            }
            to.fill(piece.paint, |pen| {
                both(pen, piece.line.iter().copied(), &worn)
            });
        }
    };
    if !low {
        put_on(to);
    }
    let turned = |p: P| round(p, at.yaw);
    let map: Map = if at.yaw == 0.0 { SAME } else { &turned };
    moustache(to, form, at, map);
    // The glass falls out of his eye on its cord, or goes where he searches
    let (f, w) = (at.glass_out, at.glass_swing);
    let (mut x, mut y, mut r) = (GLASS.0 - 44.0 * f + w, GLASS.1 + 40.0 * f, 19.0 - 3.0 * f);
    let hangs = [
        (x - 19.0 + 12.0 * f, y + 7.0 + 8.0 * f),
        (35.0 - 12.0 * f + w, 152.0 + 42.0 * f),
        (36.0 - 2.0 * f, 172.0 + 26.0 * f),
        (
            mix(50.0, 100.0, at.watch),
            mix(192.0 + 4.0 * f, crate::scene::WATCH.1 - 43.0, at.watch),
        ),
    ];
    let mut line = Vec::with_capacity(24);
    if let Some(lens) = lens {
        (x, y, r) = (lens.x, lens.y, lens.r);
        let a = atan2(192.0 - y, 50.0 - x);
        let from = (x + r * cos(a), y + r * sin(a));
        let e = unit(at.seek);
        let slack = [
            from,
            (mix(from.0, 50.0, 0.3), mix(from.1, 192.0, 0.45) + 14.0),
            (mix(from.0, 50.0, 0.7), 206.0),
            (50.0, 192.0),
        ];
        let p: Vec<P> = hangs
            .iter()
            .zip(&slack)
            .map(|(a, b)| between(*a, *b, e))
            .collect();
        line.push(p[0]);
        curve(&mut line, p[0], p[1], p[2], p[3]);
    } else {
        let end = if at.watch > 0.0 {
            (mix(36.0, 62.0, at.watch), mix(172.0, 196.0, at.watch))
        } else {
            hangs[2]
        };
        line.push(hangs[0]);
        curve(&mut line, hangs[0], hangs[1], end, hangs[3]);
    }
    to.shape(Paint::Ink, 1.0, 2.4, lens.is_some(), |pen| {
        pen.open(line.iter().map(|p| map(*p)))
    });
    let lidded = |to: &mut Sheet, x: f32, y: f32, r: f32, tilt: f32, lid: f32, brow: f32| {
        to.fill(Paint::Ink, |pen| {
            eye(
                pen,
                x + at.look_x,
                y + at.look_y,
                r,
                tilt,
                0.3 + 0.75 * (at.wide + brow) - 1.15 * lid,
                map,
            )
        });
    };
    if f < 0.05 && at.seek < 0.05 {
        to.fill(Paint::Cut, |pen| disc(pen, GLASS.0, GLASS.1, 23.0, map));
    }
    lidded(
        to,
        GLASS.0,
        GLASS.1,
        10.0 + 2.0 * f.max(unit(at.seek)),
        0.1,
        lids[0],
        at.brow,
    );
    if lens.is_none() {
        if at.fog > 0.01 {
            // What is behind it is hardly to be seen
            to.tint(Paint::Cut, 0.85 * at.fog, |pen| {
                disc(pen, x, y, r - 1.0, map)
            });
            to.tint(Paint::Ink, 0.42 * at.fog, |pen| {
                disc(pen, x, y, r - 1.0, map)
            });
        }
        to.stroke(Paint::Ink, 5.0, |pen| disc(pen, x, y, r, map));
    }
    if at.glint > 0.0 && at.glint < 1.0 {
        glint(to, x, y, r, at.glint, map);
    }
    lidded(to, 134.0, 129.0, 12.0, -0.1, lids[1], 0.0);
    if low {
        put_on(to);
    }
    if lens.is_some() {
        to.shape(Paint::Accent, 1.0, 4.6, true, |pen| {
            disc(pen, x, y, r, SAME)
        });
    }
}

/// A streak of light that runs over the glass and stays inside of it
fn glint(to: &mut Sheet, x: f32, y: f32, r: f32, at: f32, map: Map) {
    let inside = r - 4.0;
    let (reach, middle) = (0.998 * inside, -26.0 + 52.0 * at);
    let edge = |i: i32, by: f32| {
        let v = mix(-reach, reach, i as f32 / 16.0);
        let most = sqrt(inside * inside - v * v);
        map((x + (middle - v / 4.0 + by).clamp(-most, most), y + v))
    };
    to.tint(Paint::Ink, sin(at * PI) * 0.75, |pen| {
        pen.closed(
            (0..=16)
                .map(|i| edge(i, -3.09))
                .chain((0..=16).rev().map(|i| edge(i, 3.09))),
        );
    });
}

/// Where things of the head lie on the screen, for the glow and the lens
pub fn on_screen(to: &Sheet, view: View, p: P) -> P {
    let p = to.place(p);
    (p.0 * view.scale + view.left, p.1 * view.scale + view.top)
}
