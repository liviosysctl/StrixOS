//! Two things he does beside himself when nobody needs him: he waits for a rose to open, and he plays chess against the
//! only opponent of his rank. All of it hangs on `own` and `room` of the pose, so that it can be broken off.

use crate::moods::{Mood, wink};
use crate::num::{P, PI, chance, cos, mix, out, part, pow, sin, soft, spring, visit};
use crate::parts::disc;
use crate::path::curve;
use crate::pose::{Pose, REST};
use crate::sheet::{Paint, Pen, Sheet};
use alloc::vec::Vec;

/// When the bud begins to open, and how long it takes
const OPENS: f32 = 5.4;
const OPENING: f32 = 3.2;
/// When the whole piece moves, and when the one of points answers
const MOVE: f32 = 5.4;
const ANSWER: f32 = 11.6;
const HOP: f32 = 0.8;

pub fn pose(mood: Mood, u: f32, t: f32) -> Pose {
    match mood {
        Mood::Rose => {
            let there = visit(u, 0.6, 1.1, 12.6, 13.2);
            // It is not polite to stare at somebody who is not ready yet
            let aside = visit(u, 3.6, 3.9, 4.7, 5.0);
            let glad = visit(u, OPENS + 0.9, OPENS + 2.2, 12.0, 12.8);
            let nods = visit(u, 9.6, 10.1, 10.3, 11.0);
            Pose {
                own: 1.0,
                room: visit(u, 0.0, 0.8, 12.9, 13.8),
                breath: 1.0,
                look_x: 5.5 * there * (1.0 - 1.3 * aside),
                look_y: (-2.0 - 1.5 * glad) * there * (1.0 - aside),
                turn: 0.025 * there * (1.0 - aside),
                wide: 0.35 * visit(u, OPENS + 0.3, OPENS + 1.2, OPENS + 2.6, OPENS + 3.6),
                curl: 0.3 * glad,
                down: 7.0 * nods,
                high: 1.0 - 0.04 * nods,
                lid: (0.12 * there + 0.6 * nods).max(wink(t)),
                hat_turn: 0.015 * glad,
                ..REST
            }
        }
        _ => {
            let there = visit(u, 0.8, 1.3, 18.0, 18.6);
            // First he is the one, then he is the other
            let other = soft(part(u, MOVE + HOP + 0.2, MOVE + HOP + 0.7))
                * (1.0 - visit(u, 8.9, 9.2, 10.2, 10.5))
                * (1.0 - soft(part(u, 13.4, 13.7)));
            let follows = visit(u, MOVE, MOVE + 0.2, MOVE + HOP, MOVE + HOP + 0.3)
                + visit(u, ANSWER, ANSWER + 0.2, ANSWER + HOP, ANSWER + HOP + 0.3);
            let weighs =
                visit(u, 2.4, 3.0, MOVE - 0.3, MOVE) + visit(u, 7.4, 8.0, ANSWER - 0.3, ANSWER);
            // He did not see that coming, although it was his own move
            let struck = visit(u, ANSWER + HOP + 0.15, ANSWER + HOP + 0.3, 13.9, 14.5);
            let bows = visit(u, 14.8, 15.4, 15.9, 16.7);
            Pose {
                own: 1.0,
                room: visit(u, 0.0, 0.8, 18.6, 19.5),
                breath: 1.0 - 0.6 * struck,
                look_x: mix(3.4, 6.6, other) * there * (1.0 - bows),
                look_y: (4.2 - 2.4 * follows) * there * (1.0 - bows),
                yaw: 0.09 * other * there,
                turn: 0.02 * there + 0.018 * weighs * (1.0 - 2.0 * other),
                wide: 0.85 * struck,
                lid: (0.34 * weighs + 0.7 * bows).max(wink(t) * (1.0 - struck)),
                hat_up: 8.0 * bows
                    + 3.0
                        * visit(
                            u,
                            ANSWER + HOP + 0.15,
                            ANSWER + HOP + 0.25,
                            ANSWER + HOP + 0.3,
                            ANSWER + HOP + 0.6,
                        ),
                hat_side: 5.0 * bows,
                hat_turn: 0.12 * bows,
                down: 7.0 * bows,
                curl: 0.25 * visit(u, 16.2, 16.9, 17.8, 18.4),
                ..REST
            }
        }
    }
}

/// Where both of them stand
const FLOOR: f32 = 262.0;
fn grown(room: f32, size: f32) -> impl Fn(P) -> P {
    let e = soft(room) * size;
    move |p| (100.0 + (p.0 - 100.0) * e, FLOOR + (p.1 - FLOOR) * e)
}

/// One petal, or a leaf: it stands on `at`, leans by `lean`, and is as long and half as wide as told. The larger `round`,
/// the further out it is the widest
fn petal(pen: &mut Pen, at: P, lean: f32, long: f32, wide: f32, round: f32, map: &dyn Fn(P) -> P) {
    let (c, s) = (cos(lean), sin(lean));
    let edge = |i: i32, side: f32| {
        let v = i as f32 / 14.0;
        let (x, y) = (side * wide * sin(PI * pow(v, round)), -long * v);
        map((at.0 + x * c - y * s, at.1 + x * s + y * c))
    };
    pen.closed(
        (0..=14)
            .map(|i| edge(i, 1.0))
            .chain((1..14).rev().map(|i| edge(i, -1.0))),
    );
}

const LARGE: f32 = 1.28;
/// A bud in a narrow vase. It opens when it is ready
pub fn rose(to: &mut Sheet, room: f32, u: f32) {
    if room < 0.02 {
        return;
    }
    let map = grown(room, LARGE);
    // Lets one wait, then opens slower and slower
    let open = out(part(u, OPENS, OPENS + OPENING)) * soft(part(u, OPENS, OPENS + 0.9));
    let sways = 1.2 * sin(u * 0.9);
    let up = soft(part(u, 0.6, 2.1));
    let top = (99.0 + sways, mix(236.0, 205.0, up));
    let mut stem = alloc::vec![(99.5, 236.0)];
    curve(
        &mut stem,
        (99.5, 236.0),
        (98.0, 226.0),
        (94.0 + 0.5 * sways, 216.0),
        top,
    );
    to.stroke(Paint::Ink, 3.2 * soft(room), |pen| {
        pen.open(stem.iter().map(|p| map(*p)))
    });
    for (side, high, from) in [(-1.0, 224.0, 1.5), (1.0, 219.0, 1.8)] {
        let e = spring(part(u, from, from + 0.8), 1.6, 5.0);
        if e > 0.02 {
            to.fill(Paint::Ink, |pen| {
                petal(
                    pen,
                    (96.5, high),
                    side * (1.02 - 0.03 * sways),
                    29.0 * e,
                    6.2 * e,
                    0.72,
                    &map,
                )
            });
        }
    }
    // The vase stands in front of the stem
    let mut half = alloc::vec![(-6.5, -30.0)];
    curve(
        &mut half,
        (-6.5, -30.0),
        (-4.0, -22.0),
        (-14.0, -19.0),
        (-14.0, -9.0),
    );
    curve(
        &mut half,
        (-14.0, -9.0),
        (-14.0, -3.0),
        (-10.0, 0.0),
        (-7.0, 0.0),
    );
    let glass = |to: &mut Sheet, paint, width| {
        to.shape(paint, 1.0, width, false, |pen| {
            pen.closed(
                half.iter()
                    .copied()
                    .chain(half.iter().rev().map(|p| (-p.0, p.1)))
                    .map(|p| map((100.0 + p.0, FLOOR + p.1))),
            )
        })
    };
    glass(to, Paint::Cut, 3.0);
    glass(to, Paint::Ink, 0.0);
    to.stroke(Paint::Cut, 2.0, |pen| {
        pen.open(
            [(88.0, FLOOR - 13.0), (112.0, FLOOR - 13.0)]
                .iter()
                .map(|p| map(*p)),
        )
    });
    let bud = spring(part(u, 1.9, 2.7), 1.6, 5.0);
    if bud < 0.02 {
        return;
    }
    // From behind to the front: how far a petal leans when it is open, how long and how wide it is
    let at = (top.0, top.1 + 1.0);
    for (lean, long, wide) in [
        (0.0, 41.0, 14.0),
        (-0.6, 40.0, 13.0),
        (0.6, 40.0, 13.0),
        (-1.2, 33.0, 12.0),
        (1.2, 33.0, 12.0),
        (-0.36, 30.0, 12.0),
        (0.36, 30.0, 12.0),
        (0.0, 25.0, 11.5),
    ] {
        let (lean, long, wide) = (
            lean * mix(0.16, 1.0, open),
            long * mix(0.74, 1.0, open) * bud,
            wide * mix(0.5, 1.0, open) * bud,
        );
        to.stroke(Paint::Cut, 2.6, |pen| {
            petal(pen, at, lean, long, wide, 1.45, &map)
        });
        to.fill(Paint::Accent, |pen| {
            petal(pen, at, lean, long, wide, 1.45, &map)
        });
    }
    // The heart of it, rolled up
    if open > 0.3 {
        let heart = (0..=26).map(|i| {
            let (a, d) = (i as f32 * 0.42 - 1.2, 1.2 + 0.27 * i as f32);
            map((at.0 + d * cos(a), at.1 - 16.5 + 0.8 * d * sin(a)))
        });
        to.shape(Paint::Cut, soft((open - 0.3) / 0.4), 1.9, false, |pen| {
            pen.open(heart)
        });
    }
    // What holds the bud together folds down
    for side in [-1.0, 1.0] {
        to.fill(Paint::Ink, |pen| {
            petal(
                pen,
                (at.0, at.1 + 1.5),
                side * mix(0.42, 1.9, open),
                13.0 * bud,
                3.2 * bud,
                0.72,
                &map,
            )
        });
    }
}
/// A little gold dust once it is open
pub fn scent(u: f32, room: f32, mut give: impl FnMut(f32, f32, f32, f32)) {
    for i in 0..26u32 {
        let c = |n: u32| chance(i * 16 + n + 1500);
        let v = (u - OPENS - 1.0 - 1.6 * c(0)) / (1.5 + 1.2 * c(1));
        if (0.0..1.0).contains(&v) {
            let (a, d) = (
                -PI * (0.12 + 0.76 * c(2)),
                16.0 + 34.0 * out(v) * (0.5 + 0.5 * c(3)),
            );
            give(
                100.0 + cos(a) * d * 1.2 + 3.0 * sin(u * 2.0 + 6.0 * c(4)),
                172.0 + sin(a) * d * 1.1 - 7.0 * v,
                0.6 + 1.0 * c(5),
                room * sin(v * PI) * 0.9,
            );
        }
    }
}

/// How a piece goes from one square to the next: how far, how high, how much it gives as it lands
fn hop(u: f32, at: f32, high: f32) -> (f32, f32, f32) {
    let v = part(u, at, at + HOP);
    let lands = u - at - HOP;
    let gives = if (0.0..0.4).contains(&lands) {
        0.08 * sin(lands / 0.4 * PI)
    } else {
        0.0
    };
    (soft(v), high * sin(v * PI), gives)
}
/// The knight looks to the right. He stands on (0, 0)
fn knight(to: &mut Sheet, map: &dyn Fn(P) -> P) {
    let mut line = alloc::vec![(-13.0, -11.0)];
    curve(
        &mut line,
        (-13.0, -11.0),
        (-18.0, -30.0),
        (-14.0, -45.0),
        (-3.0, -50.0),
    );
    line.extend([(-3.5, -57.0), (3.5, -50.5)]);
    curve(
        &mut line,
        (3.5, -50.5),
        (10.0, -47.0),
        (15.0, -40.0),
        (19.5, -34.0),
    );
    curve(
        &mut line,
        (19.5, -34.0),
        (21.0, -30.0),
        (17.0, -26.5),
        (13.0, -28.0),
    );
    curve(
        &mut line,
        (13.0, -28.0),
        (8.0, -31.0),
        (4.0, -30.0),
        (2.5, -28.5),
    );
    curve(
        &mut line,
        (2.5, -28.5),
        (5.0, -22.0),
        (12.0, -18.0),
        (13.0, -11.0),
    );
    let foot = [
        (-17.0, 0.0),
        (-17.0, -5.0),
        (-14.0, -8.5),
        (14.0, -8.5),
        (17.0, -5.0),
        (17.0, 0.0),
    ];
    to.stroke(Paint::Cut, 3.0, |pen| {
        pen.closed(line.iter().map(|p| map(*p)))
    });
    to.fill(Paint::Ink, |pen| pen.closed(line.iter().map(|p| map(*p))));
    to.fill(Paint::Ink, |pen| pen.closed(foot.iter().map(|p| map(*p))));
    to.fill(Paint::Cut, |pen| disc(pen, 5.5, -41.0, 2.0, map));
    let mut mane = Vec::new();
    curve(
        &mut mane,
        (-5.0, -45.0),
        (-11.5, -40.0),
        (-12.5, -28.0),
        (-9.0, -15.0),
    );
    to.stroke(Paint::Cut, 1.8, |pen| {
        pen.open(mane.iter().map(|p| map(*p)))
    });
}
fn pawn(to: &mut Sheet, map: &dyn Fn(P) -> P) {
    let mut half = alloc::vec![(0.0, -23.0), (-6.5, -23.0), (-6.5, -20.0), (-4.0, -19.0)];
    curve(
        &mut half,
        (-4.0, -19.0),
        (-4.5, -11.0),
        (-9.0, -9.0),
        (-11.0, -4.0),
    );
    half.extend([(-11.0, 0.0), (0.0, 0.0)]);
    to.fill(Paint::Ink, |pen| {
        pen.closed(
            half.iter()
                .copied()
                .chain(half.iter().rev().map(|p| (-p.0, p.1)))
                .map(map),
        )
    });
    to.fill(Paint::Ink, |pen| disc(pen, 0.0, -28.0, 6.8, map));
}
/// The edge of a board. One side is whole, the other of points, and both are his
pub fn chess(to: &mut Sheet, room: f32, u: f32) {
    if room < 0.02 {
        return;
    }
    let map = grown(room, 1.0);
    const BOARD: f32 = 250.0;
    const SQUARE: f32 = 17.1111;
    // The board spreads from the middle to both ends
    let wide = 4.0 * SQUARE * soft(part(u, 0.4, 1.3));
    for i in 0..8 {
        let (from, till) = ((i as f32 - 4.0) * SQUARE, (i as f32 - 3.0) * SQUARE);
        let (from, till) = (from.clamp(-wide, wide), till.clamp(-wide, wide));
        if till - from > 0.2 && i % 2 == 0 {
            let four = [
                (from, BOARD),
                (till, BOARD),
                (till, BOARD + 9.5),
                (from, BOARD + 9.5),
            ];
            to.fill(Paint::Ink, |pen| {
                pen.closed(four.iter().map(|p| map((100.0 + p.0, p.1))))
            });
        }
    }
    to.fill(Paint::Accent, |pen| {
        pen.closed(
            [
                (-wide, FLOOR - 1.4),
                (wide, FLOOR - 1.4),
                (wide, FLOOR + 1.8),
                (-wide, FLOOR + 1.8),
            ]
            .iter()
            .map(|p| map((100.0 + p.0, p.1))),
        )
    });
    // Both step towards the middle, the second one higher: he is sure of it
    for (side, at, from, high) in [(-1.0, MOVE, 1.0, 15.0), (1.0, ANSWER, 1.25, 24.0)] {
        let stands = spring(part(u, from, from + 0.7), 1.8, 5.0);
        if stands < 0.02 {
            continue;
        }
        let (gone, lifted, gives) = hop(u, at, high);
        let knight_at = side * SQUARE * mix(2.12, 1.25, gone);
        let nods = 0.1 * sin(part(u, at, at + HOP) * PI);
        // The one on the right looks to the left
        let place = |x: f32, lean: f32, up: f32, flat: f32| {
            let (c, s) = (cos(lean), sin(lean));
            move |p: P| {
                let (px, py) = (
                    -side * p.0 * (1.0 + 0.6 * flat),
                    p.1 * stands * (1.0 - flat),
                );
                (
                    100.0 + x + px * c - py * s,
                    BOARD - 0.6 - up + px * s + py * c,
                )
            }
        };
        let (behind, front) = (
            place(side * SQUARE * 3.75, 0.0, 0.0, 0.0),
            place(knight_at, -side * nods, lifted, gives),
        );
        pawn(to, &|p| map(behind(p)));
        knight(to, &|p| map(front(p)));
    }
}
