//! What is to be drawn in one frame, as a list of closed shapes and lines, in the units of the head: 200 by 200, with
//! the middle at 100. The order is the order of painting, and Cut takes away what lies below.

use crate::num::{P, cos, sin};
use alloc::vec::Vec;

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Paint {
    Ink,
    Accent,
    Alert,
    Cut,
}

/// One shape: its edges in `Sheet::edges`, and how it is painted
pub struct Shape {
    pub from: usize,
    pub to: usize,
    pub paint: Paint,
    /// 0 to 1
    pub strength: f32,
    /// 0 is filled, else a line this wide
    pub width: f32,
    /// Drawn whole on both sides, over everything else
    pub over: bool,
    pub low: P,
    pub high: P,
}

/// All of him, as he bows: to the side, down, turned, how high
#[derive(Clone, Copy)]
pub struct Stance {
    pub side: f32,
    pub down: f32,
    pub turn: f32,
    pub high: f32,
}
pub const UPRIGHT: Stance = Stance {
    side: 0.0,
    down: 0.0,
    turn: 0.0,
    high: 1.0,
};

pub struct Sheet {
    pub edges: Vec<[f32; 4]>,
    pub shapes: Vec<Shape>,
    stance: Stance,
    turn: (f32, f32),
    line: Vec<P>,
}

/// Takes the outlines of one shape
pub struct Pen<'a> {
    sheet: &'a mut Sheet,
}

impl Default for Sheet {
    fn default() -> Self {
        Self {
            edges: Vec::new(),
            shapes: Vec::new(),
            stance: UPRIGHT,
            turn: (1.0, 0.0),
            line: Vec::new(),
        }
    }
}

impl Sheet {
    pub fn clear(&mut self) {
        self.edges.clear();
        self.shapes.clear();
        self.stand(UPRIGHT);
    }
    /// How he holds himself; it counts for what is drawn from here on
    pub fn stand(&mut self, stance: Stance) {
        self.stance = stance;
        self.turn = (cos(stance.turn), sin(stance.turn));
    }
    pub fn place(&self, p: P) -> P {
        let (x, y, (c, s)) = (p.0 - 100.0, (p.1 - 170.0) * self.stance.high, self.turn);
        (
            100.0 + self.stance.side + x * c - y * s,
            170.0 + self.stance.down + x * s + y * c,
        )
    }
    pub fn fill(&mut self, paint: Paint, draw: impl FnOnce(&mut Pen)) {
        self.shape(paint, 1.0, 0.0, false, draw);
    }
    pub fn tint(&mut self, paint: Paint, strength: f32, draw: impl FnOnce(&mut Pen)) {
        self.shape(paint, strength, 0.0, false, draw);
    }
    pub fn stroke(&mut self, paint: Paint, width: f32, draw: impl FnOnce(&mut Pen)) {
        self.shape(paint, 1.0, width, false, draw);
    }
    pub fn shape(
        &mut self,
        paint: Paint,
        strength: f32,
        width: f32,
        over: bool,
        draw: impl FnOnce(&mut Pen),
    ) {
        let from = self.edges.len();
        draw(&mut Pen { sheet: self });
        let to = self.edges.len();
        if from == to || strength <= 0.0 {
            self.edges.truncate(from);
            return;
        }
        let (mut low, mut high) = ((f32::MAX, f32::MAX), (f32::MIN, f32::MIN));
        for e in &self.edges[from..to] {
            low = (low.0.min(e[0]).min(e[2]), low.1.min(e[1]).min(e[3]));
            high = (high.0.max(e[0]).max(e[2]), high.1.max(e[1]).max(e[3]));
        }
        let half = width / 2.0;
        self.shapes.push(Shape {
            from,
            to,
            paint,
            strength,
            width,
            over,
            low: (low.0 - half, low.1 - half),
            high: (high.0 + half, high.1 + half),
        });
    }
}

impl Sheet {
    /// Between which heights it is another one than this
    pub fn differs(&self, other: &Sheet) -> (f32, f32) {
        if self.shapes.len() != other.shapes.len() {
            return (f32::MIN, f32::MAX);
        }
        let (mut low, mut high) = (f32::MAX, f32::MIN);
        for (a, b) in self.shapes.iter().zip(&other.shapes) {
            let same =
                (a.paint, a.strength, a.width, a.over) == (b.paint, b.strength, b.width, b.over);
            if !same || self.edges[a.from..a.to] != other.edges[b.from..b.to] {
                (low, high) = (
                    low.min(a.low.1).min(b.low.1),
                    high.max(a.high.1).max(b.high.1),
                );
            }
        }
        (low, high)
    }
}

impl Pen<'_> {
    /// A line that ends where it began
    pub fn closed(&mut self, points: impl Iterator<Item = P>) {
        self.line(points, true);
    }
    pub fn open(&mut self, points: impl Iterator<Item = P>) {
        self.line(points, false);
    }
    fn line(&mut self, points: impl Iterator<Item = P>, closed: bool) {
        let sheet = &mut *self.sheet;
        let mut line = core::mem::take(&mut sheet.line);
        line.clear();
        line.extend(points.map(|p| sheet.place(p)));
        for pair in line.windows(2) {
            sheet
                .edges
                .push([pair[0].0, pair[0].1, pair[1].0, pair[1].1]);
        }
        if closed && line.len() > 2 {
            let (a, b) = (line[line.len() - 1], line[0]);
            sheet.edges.push([a.0, a.1, b.0, b.1]);
        }
        sheet.line = line;
    }
}
