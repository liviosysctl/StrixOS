//! Outlines written as paths, turned into points once at the start.

use crate::num::{P, hypot, mix};
use alloc::vec::Vec;

/// A path of absolute M, L, H, V, C and Z as one line of points
pub fn flat(path: &str) -> Vec<P> {
    let mut points: Vec<P> = Vec::new();
    let mut command = b'M';
    let mut held: Vec<f32> = Vec::new();
    let mut rest = path;
    while let Some(first) = rest.bytes().next() {
        if first.is_ascii_alphabetic() {
            command = first;
            rest = &rest[1..];
            continue;
        }
        if first == b' ' || first == b',' {
            rest = &rest[1..];
            continue;
        }
        let ends = rest
            .bytes()
            .enumerate()
            .position(|(i, b)| !(b.is_ascii_digit() || b == b'.' || (b == b'-' && i == 0)))
            .unwrap_or(rest.len());
        held.push(rest[..ends].parse().unwrap_or(0.0));
        rest = &rest[ends..];
        let last = points.last().copied().unwrap_or((0.0, 0.0));
        match (command, held.len()) {
            (b'M' | b'L', 2) => points.push((held[0], held[1])),
            (b'H', 1) => points.push((held[0], last.1)),
            (b'V', 1) => points.push((last.0, held[0])),
            (b'C', 6) => curve(
                &mut points,
                last,
                (held[0], held[1]),
                (held[2], held[3]),
                (held[4], held[5]),
            ),
            _ => continue,
        }
        held.clear();
    }
    points
}

/// A curve onto the end of a line
pub fn curve(points: &mut Vec<P>, a: P, b: P, c: P, d: P) {
    const STEPS: u32 = 20;
    for i in 1..=STEPS {
        let t = i as f32 / STEPS as f32;
        let w = 1.0 - t;
        let (p, q, r, s) = (w * w * w, 3.0 * w * w * t, 3.0 * w * t * t, t * t * t);
        points.push((
            p * a.0 + q * b.0 + r * c.0 + s * d.0,
            p * a.1 + q * b.1 + r * c.1 + s * d.1,
        ));
    }
}

/// An open path in `count` points, evenly along it, so that two of them can be mixed point by point
pub fn even(path: &str, count: usize) -> Vec<P> {
    let line = flat(path);
    let mut at = alloc::vec![0.0f32];
    for pair in line.windows(2) {
        at.push(at[at.len() - 1] + hypot(pair[1].0 - pair[0].0, pair[1].1 - pair[0].1));
    }
    let long = at[at.len() - 1];
    let mut k = 0;
    (0..count)
        .map(|i| {
            let s = long * i as f32 / (count - 1) as f32;
            while k < line.len() - 2 && at[k + 1] < s {
                k += 1;
            }
            let t = (s - at[k]) / (at[k + 1] - at[k]).max(1e-6);
            (
                mix(line[k].0, line[k + 1].0, t),
                mix(line[k].1, line[k + 1].1, t),
            )
        })
        .collect()
}
