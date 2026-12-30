//! What he does when nobody needs him: he drinks tea, reads, dozes off, and some points of his own head are never quite
//! where they belong. He is noble, old and polite, in no hurry, and bears a mishap with a straight face; only the mishap
//! itself is quick. Every scene ends as it began, and one that is broken off goes back within `MIXES`: all that is
//! out of its place hangs on `own` and `room` of the pose.

use crate::frame::{PITCH, cell};
use crate::moods::{Mood, wink};
use crate::num::{
    P, PI, TAU, between, chance, cos, exp, floor, fract, hypot, mix, out, part, sin, soft, spring,
    unit, visit,
};
use crate::path::curve;
use crate::pose::{Pose, REST};
use crate::props::TRAY;
use crate::sheet::{Paint, Sheet};
use alloc::vec::Vec;

/// The scenes, in the order of the bits of a bag
pub const SCENES: [Mood; 9] = [
    Mood::Tea,
    Mood::Read,
    Mood::Doze,
    Mood::Moth,
    Mood::Juggle,
    Mood::Sneeze,
    Mood::Stars,
    Mood::Rose,
    Mood::Chess,
];
pub const GESTURES: [Mood; 4] = [Mood::Glance, Mood::Polish, Mood::Tidy, Mood::Twirl];

/// Each once before one comes again, and never the same twice in a row
pub struct Bag {
    used: u16,
    last: Option<Mood>,
    /// What comes seldom is only in every second bag
    second: bool,
}
impl Bag {
    pub fn new() -> Self {
        Self {
            used: 0,
            last: None,
            second: false,
        }
    }
    /// `likes` says how much rather one is taken than another, 0 is never; `luck` is 0 to 1
    pub fn draw(&mut self, of: &[Mood], likes: impl Fn(Mood) -> f32, luck: f32) -> Option<Mood> {
        for _ in 0..3 {
            let open = |i: usize| {
                let held = self.used >> i & 1 == 0
                    && self.last != Some(of[i])
                    && (self.second || !seldom(of[i]));
                if held { likes(of[i]) } else { 0.0 }
            };
            let mut at = luck * (0..of.len()).map(open).sum::<f32>();
            let mut found = None;
            for i in (0..of.len()).filter(|i| open(*i) > 0.0) {
                found = Some(i);
                at -= open(i);
                if at < 0.0 {
                    break;
                }
            }
            if let Some(i) = found {
                self.took(of, of[i]);
                return Some(of[i]);
            }
            (self.used, self.second) = (0, !self.second);
        }
        None
    }
    pub fn took(&mut self, of: &[Mood], mood: Mood) {
        self.last = Some(mood);
        if let Some(i) = of.iter().position(|m| *m == mood) {
            self.used |= 1 << i;
        }
    }
}
/// He is only a little vain, and hardly ever plays
fn seldom(mood: Mood) -> bool {
    matches!(mood, Mood::Twirl | Mood::Juggle)
}
/// How much rather he does it at this hour. Only the stars wait for the night
pub fn likes(scene: Mood, hour: Option<u32>) -> f32 {
    let Some(hour) = hour else { return 1.0 };
    let rather = match scene {
        Mood::Tea | Mood::Rose => (7..12).contains(&hour),
        Mood::Read => (18..23).contains(&hour),
        Mood::Doze => (13..15).contains(&hour) || !(5..23).contains(&hour),
        Mood::Moth => (18..24).contains(&hour),
        Mood::Stars if (5..22).contains(&hour) => return 0.0,
        Mood::Stars => true,
        _ => false,
    };
    if rather { 4.0 } else { 1.0 }
}

/// Three times he drinks, and this is when the cup goes up
const SIPS: [f32; 3] = [1.9, 5.9, 9.9];
/// When he turns a page, and when something in the book is amusing
const PAGES: [f32; 3] = [10.0, 20.5, 31.0];
const AMUSED: f32 = 25.0;
/// When he starts out of his doze
const STARTS: f32 = 8.6;
/// When one of the balls falls, and when all three go home
const DROPS: f32 = 5.1;
const HOME: f32 = 6.7;
/// The moth lands on his brim, is ready again, and flies home
const LANDS: f32 = 6.4;
const READY: f32 = 9.9;
const GOES: f32 = 10.9;
/// When he sneezes
const SNEEZES: f32 = 2.7;
/// When one of the stars falls
const FALLS: f32 = 7.4;

pub fn pose(mood: Mood, u: f32, t: f32) -> Pose {
    match mood {
        Mood::Tea => {
            let sum = |f: &dyn Fn(f32) -> f32| SIPS.iter().map(|s| f(u - s)).sum::<f32>();
            let sip = sum(&|v| visit(v, 0.75, 1.05, 1.9, 2.3));
            let watches = visit(u, 0.5, 0.9, 1.5, 1.9)
                + sum(&|v| visit(v, 0.0, 0.2, 0.7, 0.9) + visit(v, 2.3, 2.6, 3.0, 3.3));
            // The steam sits on the glass, goes away a little, and at the end he sees clearly again
            let fog = SIPS
                .iter()
                .map(|s| {
                    soft(part(u, s + 0.8, s + 1.5)) * (1.0 - 0.7 * soft(part(u, s + 2.3, s + 3.9)))
                })
                .fold(0.0, f32::max)
                * (1.0 - soft(part(u, 13.0, 13.7)));
            let pleased = sum(&|v| visit(v, 2.4, 2.7, 3.2, 3.6));
            Pose {
                own: 1.0,
                room: visit(u, 0.0, 0.7, 14.5, 15.3),
                breath: 1.0,
                look_y: 5.0 * watches,
                lid: (0.8 * sip + 0.55 * pleased)
                    .max(wink(t) * (1.0 - sip))
                    .min(1.0),
                lip: 5.0 * sip,
                down: -3.0 * sip,
                turn: -0.03 * sip,
                hat_turn: -0.02 * sip,
                curl: 0.3 * pleased,
                fog,
                glint: fract(part(u, 13.5, 14.3)),
                ..REST
            }
        }
        Mood::Read => {
            let n = floor(u / LINE);
            let along = fract(u / LINE);
            let turns: f32 = PAGES
                .iter()
                .map(|p| visit(u, p - 0.1, p + 0.2, p + 0.8, p + 1.1))
                .sum();
            // He reads on after it as if nothing had been
            let amused = visit(u, AMUSED, AMUSED + 0.35, AMUSED + 1.7, AMUSED + 2.3);
            let there = visit(u, 0.3, 0.8, 38.2, 38.8);
            let eyes = mix(
                -3.2,
                3.2,
                soft(part(along, 0.0, 0.88)) - soft(part(along, 0.9, 1.0)),
            );
            Pose {
                own: 1.0,
                room: visit(u, 0.0, 0.8, 38.6, 39.5),
                breath: 1.0,
                look_x: (eyes * (1.0 - turns).min(1.0 - amused) - turns) * there,
                look_y: (4.0 + 0.35 * (n - 6.0 * floor(n / 6.0)) - 1.5 * turns) * there,
                lid: (0.22 * there * (1.0 - amused)).max(wink(t) * (1.0 - amused)),
                turn: 0.02 * there,
                brow: amused,
                ..REST
            }
        }
        Mood::Doze => {
            // Lower every time, and every time not quite back up
            let mut sinks = 0.0;
            for (i, deep) in [5.0, 9.0, 15.0].into_iter().enumerate() {
                let v = u - 1.9 - 2.2 * i as f32;
                sinks += deep * visit(v, 0.0, 1.75, 1.8, if i == 2 { 9.0 } else { 2.3 });
            }
            let v = u - STARTS;
            let asleep = soft(part(u, 0.4, 2.8)) * (1.0 - soft(v / 0.1));
            let nods = sinks * (1.0 - soft(v / 0.12));
            let start = visit(v, 0.0, 0.09, 0.15, 0.6);
            let (l, r) = (visit(v, 1.2, 1.6, 2.2, 2.6), visit(v, 2.4, 2.8, 3.4, 3.8));
            Pose {
                own: 1.0,
                breath: 1.0 + 0.5 * asleep,
                lid: (asleep * (0.7 + 0.3 * soft(part(u, 2.4, 4.4))))
                    .max(visit(v, 4.2, 4.4, 4.5, 4.8)),
                down: nods - 4.0 * start,
                turn: 0.05 * nods / 15.0,
                high: 1.0 - 0.04 * nods / 15.0 + 0.03 * start,
                hat_up: 6.0 * visit(v, 0.03, 0.14, 0.18, 0.5),
                wide: 0.8 * visit(v, 0.0, 0.09, 0.7, 1.2),
                yaw: 0.15 * (r - l),
                look_x: 5.0 * (r - l),
                glass_swing: if v > 0.0 {
                    1.4 * sin(v * 28.0) * exp(-5.0 * v)
                } else {
                    0.0
                },
                ..REST
            }
        }
        Mood::Moth => {
            let p = moth(u);
            let (x, y) = (p.0 - 100.0, p.1 - 125.0);
            let far = hypot(x, y).max(40.0);
            let e = visit(u, 0.6, 1.1, GOES + 1.1, GOES + 1.8);
            // While it rests he keeps quite still for it
            let still = visit(u, LANDS - 0.3, LANDS + 0.3, GOES, GOES + 1.0);
            Pose {
                own: 1.0,
                breath: 1.0 - still,
                look_x: 6.0 * x / far * e,
                look_y: 6.0 * y / far * e,
                yaw: 0.09 * x / far * e,
                brow: 0.4 * e,
                lid: visit(u, 12.7, 12.95, 13.1, 13.5),
                hat_up: lifts(u),
                hat_turn: -0.006 * lifts(u),
                ..REST
            }
        }
        Mood::Juggle => {
            // With a perfectly straight face
            let e = visit(u, 0.1, 0.8, 7.0, 7.7);
            let after = visit(u, DROPS + 0.1, DROPS + 0.35, 6.0, 6.3);
            Pose {
                own: 1.0,
                down: 9.0 * e,
                look_x: 5.0 * after,
                look_y: 4.5 * after,
                lid: visit(u, 6.35, 6.5, 6.6, 6.8),
                ..REST
            }
        }
        Mood::Sneeze => {
            // He turns aside, it is hardly to be heard, and he bows by way of excuse
            let v = u - SNEEZES;
            let tickles = visit(u, 1.0, 1.4, 2.5, 2.7);
            let aside = visit(u, 1.7, 2.3, 3.3, 4.0);
            let back = visit(u, 1.9, 2.5, 2.6, 2.72);
            let burst = visit(v, 0.0, 0.08, 0.2, 0.7);
            let bows = visit(v, 1.4, 1.9, 2.2, 2.9);
            Pose {
                own: 1.0,
                look_x: 3.5 * visit(u, 0.3, 0.7, 1.7, 2.1) - 4.0 * aside,
                look_y: 3.0 * visit(u, 0.7, 1.1, 1.8, 2.2),
                lid: (0.5 * tickles + burst).min(1.0).max(0.8 * bows),
                lip: 1.6 * tickles * (0.5 + 0.5 * sin(u * 19.0)),
                yaw: -0.3 * aside,
                down: -4.0 * back + 7.0 * burst + 9.0 * bows,
                high: 1.0 + 0.02 * back - 0.04 * burst - 0.05 * bows,
                turn: -0.03 * back + 0.02 * burst - 0.05 * bows,
                hat_up: 5.0 * visit(v, 0.03, 0.14, 0.18, 0.5),
                glass_swing: if v > 0.0 {
                    1.5 * sin(v * 22.0) * exp(-4.0 * v)
                } else {
                    0.0
                },
                ..REST
            }
        }
        Mood::Stars => {
            let e = visit(u, 0.5, 1.2, 12.4, 13.2);
            let follows = visit(u, FALLS, FALLS + 0.15, FALLS + 0.9, FALLS + 1.3);
            let greets = visit(u, FALLS + 1.1, FALLS + 1.8, FALLS + 2.5, FALLS + 3.3);
            Pose {
                own: 1.0,
                breath: 1.0,
                look_x: (4.5 * sin(u * 0.75 + 2.6) * (1.0 - follows) + 5.0 * follows)
                    * e
                    * (1.0 - greets),
                look_y: -5.5 * e * (1.0 - greets) * (1.0 - 0.7 * follows),
                brow: 0.5 * follows,
                turn: -0.02 * e,
                lid: (0.6 * greets).max(wink(t) * (1.0 - follows)),
                hat_up: 13.0 * greets,
                hat_side: 9.0 * greets,
                hat_turn: 0.17 * greets,
                down: 4.0 * greets,
                ..REST
            }
        }
        Mood::Tidy => {
            let stares = visit(u, 0.7, 0.9, 1.9, 2.15);
            let nods = visit(u, 2.15, 2.4, 2.5, 2.85);
            Pose {
                own: 1.0,
                breath: 1.0 - stares,
                look_x: 4.2 * stares,
                look_y: -3.2 * stares,
                brow: 0.45 * stares,
                down: 5.0 * nods,
                turn: -0.02 * nods,
                lid: 0.6 * nods,
                ..REST
            }
        }
        // At your service, as if there had never been a cup
        _ => {
            let bows = visit(u, 0.35, 0.7, 0.85, 1.35);
            Pose {
                down: 9.0 * bows,
                turn: -0.045 * bows,
                high: 1.0 - 0.05 * bows,
                lid: 0.7 * bows,
                ..REST
            }
        }
    }
}
/// One line of the book, in seconds
const LINE: f32 = 1.75;

/// He lifts the hat when the moth is ready, and it flies home
fn lifts(u: f32) -> f32 {
    10.0 * visit(u, READY, READY + 0.8, GOES + 1.1, GOES + 1.8)
}

// ------------------------------------------------------------ points that are out of their place

/// A point of the head that is somewhere else: which one, where, how large if not as at home, and what it looks like
#[derive(Clone, Copy)]
pub struct Loose {
    pub cell: (usize, usize),
    pub at: P,
    pub size: Option<f32>,
    /// How far it flaps, and how strong it sparkles
    pub wings: f32,
    pub spark: f32,
    /// Where it was a moment ago, when it falls
    pub from: Option<P>,
}
fn loose(cell: (usize, usize), at: P) -> Loose {
    Loose {
        cell,
        at,
        size: None,
        wings: 0.0,
        spark: 0.0,
        from: None,
    }
}
fn home(at: (usize, usize)) -> P {
    cell(at.0 as i32, at.1 as i32)
}
const MOTH: (usize, usize) = (5, 24);
const ODD: (usize, usize) = (7, 26);
const BALLS: [(usize, usize); 3] = [(2, 22), (4, 25), (6, 27)];
const STARS: [(usize, usize); 7] = [
    (1, 24),
    (3, 21),
    (4, 28),
    (6, 25),
    (7, 28),
    (5, 46),
    (8, 47),
];
/// Where they stand: a share of the width of the sky, and of the way from its top down to his brim
const SKY: [P; 7] = [
    (0.07, 0.62),
    (0.155, 0.16),
    (0.27, 0.3),
    (0.73, 0.14),
    (0.815, 0.64),
    (0.9, 0.24),
    (0.965, 0.8),
];

/// The points that are out of their place. `sky` is where the display begins and ends, `top` its upper edge
pub fn strays(mood: Mood, u: f32, own: f32, t: f32, sky: P, top: f32) -> Vec<Loose> {
    let mut all: Vec<Loose> = match mood {
        Mood::Tidy => {
            let e =
                spring(part(u, 0.0, 0.5), 2.0, 5.0) * (1.0 - spring(part(u, 1.85, 2.2), 2.0, 6.0));
            let p = home(ODD);
            alloc::vec![loose(ODD, (p.0 + 8.0 * e, p.1 - 3.0 * e))]
        }
        Mood::Moth => {
            let p = moth(u);
            let flies = visit(u, 0.4, 0.8, LANDS - 0.1, LANDS + 0.3)
                + visit(u, GOES - 0.3, GOES, GOES + 0.8, GOES + 1.2);
            let rests = visit(u, LANDS - 0.1, LANDS + 0.3, GOES - 0.3, GOES);
            let (beat, slow) = (0.35 + 0.65 * sin(u * 34.0).abs(), 0.45 + 0.3 * sin(u * 2.2));
            alloc::vec![Loose {
                size: Some(mix(2.6, 1.5, (flies + rests).min(1.0))),
                wings: beat * flies + slow * rests,
                ..loose(MOTH, p)
            }]
        }
        Mood::Juggle => (0..3)
            .map(|i| Loose {
                size: Some(3.4),
                ..loose(BALLS[i], ball(i, u))
            })
            .collect(),
        Mood::Stars => (0..7)
            .map(|i| {
                let k = i as f32;
                let (at, from) = (
                    home(STARS[i]),
                    (mix(sky.0, sky.1, SKY[i].0), mix(top + 5.0, 62.0, SKY[i].1)),
                );
                let up = soft(part(u, 0.4 + 0.22 * k, 1.5 + 0.22 * k));
                // One of them comes down before the others
                let (back, falls) = if i == 3 {
                    (part(u, FALLS, FALLS + 0.75), true)
                } else {
                    (soft(part(u, 11.6 + 0.12 * k, 12.7 + 0.12 * k)), false)
                };
                let way = |e: f32| {
                    if falls {
                        let e = e * e;
                        (
                            mix(from.0, at.0, e),
                            mix(from.1, at.1, e) - 10.0 * sin(e * PI),
                        )
                    } else {
                        between(from, at, e)
                    }
                };
                let there = up * (1.0 - soft(part(back, 0.8, 1.0)));
                let twinkles = 0.5 + 0.5 * sin(t * (1.7 + 0.4 * chance(i as u32)) + k * 2.0);
                let place = if up < 1.0 {
                    between(at, from, up)
                } else {
                    way(back)
                };
                Loose {
                    size: Some(mix(2.5, 1.3 + 0.7 * twinkles, there)),
                    spark: there * twinkles * twinkles * (1.0 - unit(back * 4.0)),
                    from: (falls && back > 0.0 && back < 1.0).then(|| way((back - 0.24).max(0.0))),
                    ..loose(STARS[i], place)
                }
            })
            .collect(),
        _ => Vec::new(),
    };
    for one in &mut all {
        // Broken off, they are home at once
        one.at = between(home(one.cell), one.at, own);
        (one.wings, one.spark) = (one.wings * own, one.spark * own);
        one.from = one.from.filter(|_| own > 0.9);
    }
    all
}
/// It comes loose, goes round him once, sits down on his hat, and flies home as he lifts it
fn moth(u: f32) -> P {
    let at = home(MOTH);
    let shakes = 1.6 * visit(u, 0.0, 0.2, 0.4, 0.5);
    let start = (at.0 + shakes * sin(u * 47.0), at.1);
    // The right end of his brim, which goes up with the hat
    let sits = (174.0, 71.0 - lifts(u));
    let v = part(u, 0.5, LANDS);
    let a = -0.75 + (TAU + 0.5) * v - 0.35 * sin(v * TAU * 2.0);
    let wide = 1.0 + 0.07 * sin(u * 2.3);
    let round = (
        100.0 + 122.0 * wide * cos(a) + 5.0 * sin(u * 9.0),
        94.0 + 104.0 * wide * sin(a) + 6.0 * sin(u * 7.0 + 1.0),
    );
    let flies = between(
        between(start, round, soft(part(u, 0.5, 1.5))),
        sits,
        soft(part(u, LANDS - 1.2, LANDS)),
    );
    let e = soft(part(u, GOES, GOES + 1.2));
    (
        mix(flies.0, at.0, e) + 7.0 * sin(e * PI) * sin(u * 8.0),
        mix(flies.1, at.1, e) - 16.0 * sin(e * PI),
    )
}
/// How far the balls have gone round: faster and faster, and slowly once one is lost
fn turned(u: f32) -> f32 {
    let v = u.min(DROPS);
    3.2 * v + 0.95 * v * v + 3.0 * (u - DROPS).max(0.0)
}
fn ball(i: usize, u: f32) -> P {
    let k = i as f32;
    let round = |u: f32| {
        let a = turned(u) + k * TAU / 3.0;
        (100.0 + 37.0 * sin(a), -1.0 - 12.0 * cos(a))
    };
    let e = soft(part(u, 0.35 + 0.25 * k, 0.95 + 0.25 * k));
    let mut p = between(home(BALLS[i]), round(u), e);
    if i == 2 && u > DROPS {
        // Over the brim and down to the ground, where it hops once
        let (from, v) = (round(DROPS), u - DROPS);
        let (x, y) = (
            from.0 + (196.0 - from.0) * out(unit(v / 0.75)),
            from.1 - 70.0 * v + 420.0 * v * v,
        );
        let hop = part(v, 0.79, 1.1);
        p = (
            x + 4.0 * hop,
            if v < 0.79 {
                y.min(204.0)
            } else {
                204.0 - 40.0 * hop * (1.0 - hop)
            },
        );
    }
    between(
        p,
        home(BALLS[i]),
        soft(part(u, HOME + 0.1 * k, HOME + 0.4 + 0.1 * k)),
    )
}

/// The points of the right side as he sneezes: where the one at `p` is, and how large it is there
pub fn blown(u: f32, own: f32, p: P, i: u32) -> (P, f32) {
    let v = u - SNEEZES;
    let back = soft(part(
        v,
        0.6 + 1.0 * chance(i + 11),
        1.2 + 1.0 * chance(i + 11),
    ));
    let e = out(unit(v / 0.55)) * (1.0 - back) * own;
    // Only a few come loose
    if v <= 0.0 || e <= 0.0 || chance(i + 23) > 0.05 {
        return (p, 1.0);
    }
    let (a, far) = (
        mix(-0.75, 0.55, chance(i)) + (p.1 - 110.0) * 0.004,
        12.0 + 26.0 * chance(i + 5),
    );
    (
        (
            p.0 + far * cos(a) * e,
            p.1 + (far * sin(a) + 16.0 * unit(v) * unit(v)) * e,
        ),
        1.0 - 0.3 * e,
    )
}
/// The grain of dust that is to blame
pub fn grain(u: f32) -> Option<(P, f32)> {
    let e = soft(part(u, 0.1, 1.15));
    let at = (
        mix(178.0, 100.0, e) + 9.0 * sin(u * 5.0) * (1.0 - e),
        mix(108.0, 152.0, e * e),
    );
    (u < SNEEZES + 0.05).then(|| (at, soft(part(u, 0.0, 0.25))))
}

// ------------------------------------------------------------ what stands beside him

/// The cup: how far it is on its way to his moustache, how much is in it, and how much it steams
pub fn cup(u: f32) -> (f32, f32, f32) {
    let up = SIPS
        .iter()
        .map(|s| visit(u, *s, s + 0.95, s + 2.0, s + 2.95))
        .sum();
    let left = 1.0
        - SIPS
            .iter()
            .map(|s| soft(part(u, s + 1.0, s + 1.9)))
            .sum::<f32>()
            / 3.0;
    (up, left, unit(1.4 * left) * soft(part(u, 0.8, 1.4)))
}
/// Its way there, from the tray that hangs so far away from him
pub fn cup_at(up: f32, off: P) -> P {
    let from = (100.0 + off.0, TRAY + 1.0 + off.1);
    let to = (100.0, 199.0);
    if off.0 < 1.0 {
        return between(from, to, up);
    }
    // Below his moustache through, not across his face
    let e = up;
    let (a, b) = ((from.0 - 26.0, 212.0), (150.0, 209.0));
    let (p, q, r) = (between(from, a, e), between(a, b, e), between(b, to, e));
    between(between(p, q, e), between(q, r, e), e)
}

/// The book lies open: whole pages on the left, points on the right, and now and then one is turned
pub fn book(to: &mut Sheet, room: f32, u: f32) {
    let e = soft(room);
    if e < 0.02 {
        return;
    }
    let wide = 43.0 * e;
    let (x, y) = (100.0, 222.0);
    // A page from the middle to its edge; `up` is how high it stands while it is turned
    let page = |by: f32, up: f32| {
        let mut line = alloc::vec![(x, y - 21.0)];
        curve(
            &mut line,
            (x, y - 21.0),
            (x + by * 0.25, y - 29.0 - up * 0.6),
            (x + by * 0.6, y - 28.0 - up),
            (x + by, y - 23.0 - up),
        );
        line.push((x + by, y + 17.0 - up));
        curve(
            &mut line,
            (x + by, y + 17.0 - up),
            (x + by * 0.6, y + 12.0 - up),
            (x + by * 0.25, y + 11.0 - up * 0.6),
            (x, y + 19.0),
        );
        line
    };
    for side in [-1.0, 1.0] {
        let cover: Vec<P> = page(side * (wide + 3.0), 0.0)
            .into_iter()
            .map(|p| (p.0, p.1 + 4.0))
            .collect();
        to.tint(Paint::Accent, e, |pen| pen.closed(cover.iter().copied()));
        let leaf = page(side * wide, 0.0);
        to.stroke(Paint::Cut, 2.0, |pen| pen.closed(leaf.iter().copied()));
        to.tint(Paint::Ink, e, |pen| pen.closed(leaf.iter().copied()));
        for k in 0..5 {
            // On the right a line of the book is a row of smaller points
            let high = y - 16.5 + 5.7037 * k as f32 * if side < 0.0 { 1.05 } else { 1.0 };
            let long = if (k * 3 + if side < 0.0 { 0 } else { 2 }) % 5 == 4 {
                0.55
            } else {
                0.84
            };
            let ends = [
                (x + side * wide * 0.15, high + 0.5),
                (x + side * wide * 0.5, high - 2.6),
                (x + side * wide * long, high - 1.0),
            ];
            to.stroke(Paint::Cut, 1.7, |pen| pen.open(ends.iter().copied()));
        }
    }
    to.stroke(Paint::Cut, 1.8, |pen| {
        pen.open([(x, y - 21.0), (x, y + 19.0)].into_iter())
    });
    for turns in PAGES {
        let v = soft(part(u, turns, turns + 0.95));
        if v > 0.0 && v < 1.0 {
            let leaf = page(wide * cos(v * PI), 15.0 * sin(v * PI));
            to.stroke(Paint::Cut, 3.4, |pen| pen.closed(leaf.iter().copied()));
            to.tint(Paint::Ink, e, |pen| pen.closed(leaf.iter().copied()));
        }
    }
    // The ribbon
    to.tint(Paint::Accent, e, |pen| {
        pen.closed(
            [
                (x - 9.0, y + 16.0),
                (x - 4.0, y + 17.5),
                (x - 4.5, y + 30.0),
                (x - 7.0, y + 27.0),
                (x - 10.0, y + 30.0),
            ]
            .into_iter(),
        )
    });
}
/// How large the moth's wings are
pub const WING: f32 = PITCH;
