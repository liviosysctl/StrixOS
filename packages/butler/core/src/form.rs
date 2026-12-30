//! The outlines of the butler, the half left of the middle. They are those of src/logo/butler.json in StrixUI, where he
//! was drawn.

use crate::num::P;
use crate::path::{even, flat};
use crate::sheet::Paint;
use alloc::vec::Vec;

/// The middle of the glass
pub const GLASS: P = (66.0, 129.0);
/// How many points a half has, so that the brim can become a tray
const HALF: usize = 60;

pub struct Piece {
    pub paint: Paint,
    pub line: Vec<P>,
}
pub struct Form {
    pub hat: [Piece; 3],
    /// All of the hat in one line
    pub hat_over: Vec<P>,
    pub moustache: Vec<P>,
    pub tray: Vec<P>,
    /// How high the hat stands at every place from 0 to 200, where rain and snow meet it
    pub roof: Vec<f32>,
}

pub fn mirror(p: P) -> P {
    (200.0 - p.0, p.1)
}

impl Default for Form {
    fn default() -> Self {
        let piece = |paint, line| Piece {
            paint,
            line: even(line, HALF),
        };
        let hat = [
            piece(
                Paint::Ink,
                "M100 72.75C82.5 72.75 65 71.5 50 69C50 33 70 13 100 13",
            ),
            piece(
                Paint::Accent,
                "M100 77.75C82.5 77.75 65 76.5 50 74V83C65 85.5 82.5 86.75 100 86.75",
            ),
            piece(Paint::Ink, "M100 93C58 93 24 85 13 72C8 92 48 107 100 107"),
        ];
        let roof = roof(&hat);
        Self {
            hat,
            hat_over: flat(
                "M50 69C50 33 70 13 100 13C130 13 150 33 150 69L187 72C192 92 152 107 100 107C48 107 8 92 13 72Z",
            ),
            moustache: even(
                "M100 159C95 149 81 148 70 155C59 162 45 160 37 144C31 165 46 180 66 180C83 180 95 174 100 167",
                HALF,
            ),
            // Goes round like the brim, from the middle to the tip and back, so that the brim can become it
            tray: even("M100 1C74 1 50 0 37 -7C37 4 60 8 100 8", HALF),
            roof,
        }
    }
}

fn roof(hat: &[Piece; 3]) -> Vec<f32> {
    let half = |x: f32| {
        let mut top = f32::MAX;
        for piece in [&hat[0], &hat[2]] {
            for pair in piece.line.windows(2) {
                let (a, b) = (pair[0], pair[1]);
                if (a.0 <= x) != (b.0 <= x) {
                    top = top.min(a.1 + (b.1 - a.1) * (x - a.0) / (b.0 - a.0));
                }
            }
        }
        top
    };
    (0..=200)
        .map(|x| half(if x > 100 { 200 - x } else { x } as f32 - 0.01))
        .collect()
}
