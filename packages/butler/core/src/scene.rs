//! What is around him: the pen that writes, the watch on his cord, the rings of an alarm, rain and snow.

use crate::form::Form;
use crate::frame::Marks;
use crate::num::{
    P, PI, TAU, chance, cos, floor, fract, hypot, mix, out, part, pow, sin, soft, unit, visit,
};
use crate::parts::disc;
use crate::path::curve;
use crate::pose::Pose;
use crate::sheet::{Paint, Sheet, UPRIGHT};
use alloc::vec::Vec;

/// One written line, in seconds
pub const LINE: f32 = 3.6;
/// The middle of the watch
pub const WATCH: P = (100.0, 238.0);
/// The middle of the rings of an alarm
const RINGS: P = (100.0, 104.0);

/// Behind him
pub fn behind(to: &mut Sheet, at: &Pose, t: f32) {
    if at.rings > 0.0 {
        for ring in rings(t) {
            // Whole on the left; the points take it on, see `ringed`
            to.shape(
                Paint::Alert,
                at.rings * ring.1,
                1.4 + 3.0 * ring.1,
                false,
                |pen| {
                    pen.open((0..=26).map(|i| {
                        let a = PI / 2.0 + PI * i as f32 / 26.0;
                        (RINGS.0 + ring.0 * cos(a), RINGS.1 + ring.0 * sin(a))
                    }));
                },
            );
        }
    }
}
/// Two rings on their way out: how large, how strong
pub type Rings = [(f32, f32); 2];
pub fn rings(t: f32) -> Rings {
    [0.0, 0.5].map(|off| {
        let v = fract(t / 1.6 + off);
        (
            84.0 + 96.0 * out(v) * 0.6 + 96.0 * v * 0.4,
            soft(v * 6.0) * pow(1.0 - v, 1.3),
        )
    })
}
/// How large the point at a place is because a ring passes, as a share of the largest
pub fn ringed(p: P, rings: &Rings) -> f32 {
    let far = hypot(p.0 - RINGS.0, p.1 - RINGS.1);
    rings
        .iter()
        .map(|r| unit(1.0 - (far - r.0).abs() * (1.0 / 4.6)) * r.1)
        .fold(0.0, f32::max)
}

/// In front of him, all but the weather.
/// The watch hangs on the cord of his glass, or, when it stands beside him, on `brim`, the end of his hat
pub fn before(
    to: &mut Sheet,
    marks: &mut Marks,
    at: &Pose,
    u: f32,
    t: f32,
    left: f32,
    brim: Option<P>,
) {
    to.stand(UPRIGHT);
    if at.pen > 0.0 {
        pen(to, marks, unit(at.pen), u);
    }
    if at.watch > 0.0 {
        if let Some((x, y)) = brim {
            let e = unit(at.watch);
            let mut cord = alloc::vec![(x, y)];
            let end = (WATCH.0, mix(y + 20.0, WATCH.1 - 42.0, e));
            curve(
                &mut cord,
                (x, y),
                (mix(x, x + 18.0, e), y + 34.0),
                (WATCH.0 - 34.0, end.1 - 4.0),
                end,
            );
            to.shape(Paint::Ink, soft(e), 2.4, false, |pen| {
                pen.open(cord.iter().copied())
            });
        }
        watch(to, marks, at.watch, t, left);
    }
}

/// The pen writes a line that nobody can read, lifts off, and the line goes up and away
fn pen(to: &mut Sheet, marks: &mut Marks, e: f32, u: f32) {
    let (w, n) = (fract(u / LINE) * LINE, floor(u / LINE) as u32);
    let done = part(w, 0.25, 2.7);
    let gone = soft(part(w, 2.85, 3.45));
    // Letters of all heights, some below the line, and between the words the pen hardly leaves it
    const LETTERS: f32 = 15.0;
    let high = |i: u32| match (i * 7 + n * 3) % 6 {
        5 => 0.5,
        2 => -9.0 - 4.0 * chance(i + n * 31),
        4 => 15.0 + 7.0 * chance(i + n * 31),
        _ => 5.0 + 3.5 * chance(i + n * 31),
    };
    let place = |p: f32| {
        let (i, f) = (floor(p * LETTERS), fract(p * LETTERS));
        let h = mix(high(i as u32), high(i as u32 + 1), soft(f));
        let a = f * TAU;
        (
            34.0 + 132.0 * p + 3.4 * sin(a) * (h.abs() / 7.0).min(1.25),
            232.0 - h * (0.5 - 0.5 * cos(a)) - 9.0 * gone,
        )
    };
    let ink = e * (1.0 - gone);
    if done > 0.0 && ink > 0.0 {
        let end = done.min(0.5);
        let steps = (end * 300.0) as usize + 1;
        to.shape(Paint::Ink, ink, 2.5, false, |pen| {
            pen.open((0..=steps).map(|i| place(end * i as f32 / steps as f32)))
        });
        // Right of the middle the line is a row of points
        let (mut p, mut last) = (0.5, place(0.5));
        while p < done {
            let at = place(p);
            if hypot(at.0 - last.0, at.1 - last.1) >= 4.1 {
                marks.dot(at.0, at.1, 1.35, Paint::Ink, ink);
                last = at;
            }
            p += 0.002;
        }
    }
    // Between two lines the pen goes back in a bow
    let back = soft(part(w, 2.75, LINE + 0.2));
    let start = (34.0, 232.0);
    let end = place(done);
    let tip = if done < 1.0 {
        if w < 0.25 {
            let q = soft(part(w, -0.05, 0.25));
            (mix(44.0, start.0, q), mix(224.0, start.1, q))
        } else {
            end
        }
    } else {
        (
            mix(164.0, 44.0, back),
            mix(end.1 + 9.0 * gone, 224.0, back) - 20.0 * sin(back * PI),
        )
    };
    let writes = if done > 0.0 && done < 1.0 { 1.0 } else { 0.0 };
    let lean = 0.62 + 0.07 * sin(w * 21.0) * writes + 0.16 * sin(back * PI);
    let (c, s, k) = (cos(lean), sin(lean), 0.35 + 0.65 * e);
    let far = (1.0 - e) * 70.0;
    let feather = |p: P| {
        (
            tip.0 + far + k * (p.0 * c - p.1 * s),
            tip.1 - far * 0.4 + k * (p.0 * s + p.1 * c),
        )
    };
    let mut vane: Vec<P> = alloc::vec![(0.0, -17.0)];
    curve(
        &mut vane,
        (0.0, -17.0),
        (-13.0, -24.0),
        (-16.0, -56.0),
        (6.0, -90.0),
    );
    curve(
        &mut vane,
        (6.0, -90.0),
        (16.0, -66.0),
        (13.0, -32.0),
        (0.0, -17.0),
    );
    to.stroke(Paint::Cut, 6.0, |pen| {
        pen.closed(vane.iter().map(|p| feather(*p)))
    });
    to.tint(Paint::Ink, e, |pen| {
        pen.closed(vane.iter().map(|p| feather(*p)))
    });
    // The quill itself, cut free, and two notches in the vane
    to.stroke(Paint::Cut, 1.7, |pen| {
        pen.open(
            [(0.0, -17.0), (0.4, -48.0), (4.0, -80.0)]
                .iter()
                .map(|p| feather(*p)),
        )
    });
    for notch in [
        [(-15.0, -46.0), (-5.0, -39.0)],
        [(14.0, -56.0), (5.0, -47.0)],
    ] {
        to.stroke(Paint::Cut, 1.9, |pen| {
            pen.open(notch.iter().map(|p| feather(*p)))
        });
    }
    to.shape(Paint::Accent, e, 2.6, true, |pen| {
        pen.open([(0.0, 0.0), (0.0, -19.0)].iter().map(|p| feather(*p)))
    });
}

/// The watch hangs on the cord of his glass. What is left stands around it: points on the right, which go out one after
/// the other, then the arc on the left, which grows shorter
fn watch(to: &mut Sheet, marks: &mut Marks, e: f32, t: f32, left: f32) {
    let swing = 0.05 * sin(t * 2.1) + 0.5 * (1.0 - unit(e));
    let (c, s) = (cos(swing), sin(swing));
    let k = e.max(0.05);
    let hung = |p: P| {
        let (x, y) = (p.0 * k, (p.1 + 42.0) * k);
        (WATCH.0 + x * c - y * s, WATCH.1 - 42.0 + x * s + y * c)
    };
    let gone = (1.0 - unit(left)) * TAU;
    let on = |a: f32, r: f32| hung((r * sin(a), -r * cos(a)));
    to.shape(Paint::Ink, 1.0, 0.0, true, |pen| {
        disc(pen, 0.0, -39.0, 4.0, &hung)
    });
    if gone < TAU - 0.02 {
        let from = gone.max(PI + 0.03);
        to.stroke(Paint::Ink, 5.8 * k, |pen| {
            pen.open((0..=30).map(|i| on(mix(from, TAU - 0.03, i as f32 / 30.0), 31.0)))
        });
    }
    for i in 0..11 {
        let a = PI * (i as f32 + 0.5) / 11.0;
        let r = 3.0 * k * soft((a - gone) / 0.2 + 0.5);
        if r > 0.2 {
            let p = on(a, 31.0);
            marks.dot(p.0, p.1, r, Paint::Ink, 1.0);
        }
    }
    to.shape(Paint::Accent, unit(e), 3.2 * k, true, |pen| {
        pen.open([on(gone, 0.0), on(gone, 20.0)].into_iter())
    });
    to.shape(Paint::Accent, unit(e), 0.0, true, |pen| {
        disc(pen, 0.0, 0.0, 3.2, &hung)
    });
}

/// How high his hat stands at a place, if it does
fn roof(form: &Form, x: f32) -> Option<f32> {
    if x < 0.0 {
        None
    } else {
        form.roof.get(x as usize).copied().filter(|y| *y < 200.0)
    }
}
/// Rain on his hat: it runs along the brim and drips from both ends.
/// `sky` is where the display begins and ends
pub fn rain(marks: &mut Marks, form: &Form, e: f32, u: f32, sky: (f32, f32)) {
    for i in 0..((sky.1 - sky.0) * 0.13) as u32 {
        let lasts = 0.95 + 0.4 * chance(i + 40);
        let n = u / lasts + chance(i);
        let (tt, turn) = (fract(n) * lasts, floor(n) as u32);
        let x = mix(sky.0, sky.1, chance(i * 97 + turn * 13 + 5));
        let ground = roof(form, x).unwrap_or(310.0);
        let y = -98.0 + 470.0 * tt;
        let strong = e * 0.75;
        if y < ground {
            if x < 100.0 {
                marks.line((x, y - 13.0), (x, y), 0.75, Paint::Ink, strong);
            } else {
                for k in 0..3 {
                    marks.dot(
                        x,
                        y - 5.7 * k as f32,
                        1.25 - 0.3 * k as f32,
                        Paint::Ink,
                        strong,
                    );
                }
            }
        } else if ground < 200.0 {
            let v = (tt - (ground + 98.0) / 470.0) / 0.26;
            if v < 1.0 {
                for side in [-1.0, 1.0] {
                    marks.dot(
                        x + side * 8.0 * v,
                        ground - 9.0 * sin(v * 2.4) + 2.0 * v,
                        1.2 * (1.0 - 0.6 * v),
                        Paint::Ink,
                        strong * (1.0 - v * v),
                    );
                }
            }
        }
    }
    for (x, off) in [(14.5, 0.0), (185.5, 0.43)] {
        let v = fract(u / 1.25 + off) * 1.25;
        let falls = (v - 0.62).max(0.0);
        marks.dot(
            x,
            76.0 + 330.0 * falls * falls + 1.5 * soft(v / 0.6),
            2.1 * soft(v / 0.6),
            Paint::Ink,
            e,
        );
    }
}

/// How high the snow lies after so many seconds; every 16 seconds he shakes it off
fn lies(u: f32) -> f32 {
    let v = fract(u / 16.0) * 16.0;
    9.0 * soft(v / 12.0) * (1.0 - soft(part(v, 13.7, 14.0)))
}
pub fn snow(
    to: &mut Sheet,
    marks: &mut Marks,
    form: &Form,
    e: f32,
    u: f32,
    sky: (f32, f32),
    worn: &dyn Fn(P) -> P,
) {
    let deep = lies(u) * e;
    if deep > 0.3 {
        for (from, till, share, bumps) in [
            (63.0, 137.0, 1.0, 0.21),
            (17.0, 48.0, 0.55, 0.3),
            (152.0, 183.0, 0.55, 0.3),
        ] {
            let top = |x: f32, more: f32| {
                let v = (x - from) / (till - from);
                let round = pow(4.0 * v * (1.0 - v), 0.6);
                let y = form.roof.get(x as usize).copied().unwrap_or(70.0);
                worn((
                    x,
                    y - (deep * share * (1.0 + 0.1 * sin(x * bumps + 1.0))) * round - more * round,
                ))
            };
            let low = |x: f32| worn((x, form.roof.get(x as usize).copied().unwrap_or(70.0) + 0.6));
            let steps = 30;
            let x = |i: i32| mix(from, till, i as f32 / steps as f32);
            // A thin dark line keeps it apart from the hat
            to.fill(Paint::Cut, |pen| {
                pen.closed(
                    (0..=steps)
                        .map(|i| top(x(i), 0.0))
                        .chain((0..=steps).rev().map(|i| low(x(i))))
                        .map(|p| (p.0, p.1 + 1.6)),
                )
            });
            to.fill(Paint::Ink, |pen| {
                pen.closed(
                    (0..=steps).map(|i| top(x(i), 1.0)).chain(
                        (0..=steps)
                            .rev()
                            .map(|i| top(x(i), 1.0 - (deep * share).min(3.0 + deep * share * 0.7))),
                    ),
                )
            });
        }
    }
    for i in 0..((sky.1 - sky.0) * 0.175) as u32 {
        let lasts = 5.5 + 4.0 * chance(i + 80);
        let n = u / lasts + chance(i + 3);
        let (v, turn) = (fract(n), floor(n) as u32);
        let x = mix(sky.0, sky.1, chance(i * 53 + turn * 7 + 9)) + 7.0 * sin(u * 1.1 + i as f32);
        let y = -98.0 + 410.0 * v;
        let ground = roof(form, x).unwrap_or(400.0);
        if y < ground {
            marks.dot(
                x,
                y,
                0.9 + 1.5 * chance(i + 20),
                Paint::Ink,
                e * 0.85 * soft((312.0 - y) / 40.0),
            );
        }
    }
    // What he shakes off
    let v = fract(u / 16.0) * 16.0 - 13.7;
    if (0.0..1.2).contains(&v) {
        for i in 0..46u32 {
            let c = |n: u32| chance(i * 8 + n + 700);
            let x = 20.0 + 160.0 * c(0);
            let y = form.roof.get(x as usize).copied().unwrap_or(70.0) - 5.0;
            let side = (x - 100.0) * 0.55 * v * (0.6 + c(1));
            marks.dot(
                x + side,
                y - 26.0 * c(2) * v + 190.0 * v * v,
                (0.8 + 1.7 * c(3)) * (1.0 - 0.5 * v),
                Paint::Ink,
                e * (1.0 - v / 1.2),
            );
        }
    }
}

/// How full the points are at a height while something long runs
pub fn filled(y: f32, x: f32, t: f32, progress: f32) -> (f32, bool) {
    let far = if progress < 0.0 {
        0.5 - 0.46 * cos(t * 0.9)
    } else {
        progress
    };
    let level = mix(186.0, 10.0, unit(far)) + 2.6 * sin(t * 2.4 + x * 0.075);
    let below = y - level;
    // The rim of it is gold
    (mix(0.34, 1.0, soft(below / 7.0 + 0.5)), below.abs() < 3.4)
}

/// Where a point goes as all of them fall: how far on the way at `fallen`, for a point of this row
pub fn falls(fallen: f32, y: f32, x: u32, up: bool) -> f32 {
    let waits = unit((186.0 - y) / 190.0) * 0.55 + 0.1 * chance(x * 7 + y as u32);
    let v = unit((fallen - waits) / 0.34);
    if up {
        soft(v)
    } else {
        let w = v * v;
        if v >= 1.0 { 1.0 } else { w }
    }
}
/// The ground, if the display goes down that far
pub const GROUND: f32 = 212.0;
/// The place of a grain in the heap that is left of him: the lowest row is the widest
pub fn heap(n: u32, ground: f32) -> P {
    let (mut left, mut row, mut wide) = (n, 0, 32);
    while left >= wide {
        left -= wide;
        row += 1;
        wide = (wide - 2).max(2);
    }
    let slips = 2.4 * (chance(n + 60) - 0.5);
    (
        144.0 + (left as f32 - (wide - 1) as f32 / 2.0) * 2.8 + slips,
        ground - 2.2 * row as f32 + 0.5 * slips,
    )
}
/// The one point that goes on looking for the homelab
pub fn beacon(marks: &mut Marks, e: f32, t: f32) {
    let v = fract(t / 2.4);
    marks.dot(
        138.0,
        128.0,
        1.6 + 2.2 * visit(v, 0.0, 0.15, 0.2, 0.7),
        Paint::Accent,
        e * (0.35 + 0.65 * visit(v, 0.0, 0.15, 0.2, 0.7)),
    );
}
