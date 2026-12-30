//! One frame: the shapes, the points of the right side, the marks over them, and the light. It is made ready once and
//! then given out row by row.

use crate::form::GLASS;
use crate::num::{P, atan2, floor, fract, hypot, per, sin, sqrt, unit};
use crate::parts::Lens;
pub use crate::raster::Screen;
use crate::raster::{Colour, Row, Slice, View, dimmed, over, steps};
use crate::sheet::{Paint, Sheet};
use alloc::vec::Vec;

/// The net of the points: how far one is from the next, and where it begins
pub const PITCH: f32 = 5.7037;
const NET_Y: f32 = 84.1352;
pub const COLUMNS: usize = 21;
const FIRST: i32 = -32;
pub const ROWS: usize = 72;
/// Every point is measured on this many places to each side
const GRAIN: usize = 4;

pub fn cell(column: i32, row: i32) -> P {
    (
        100.0 + (column as f32 + 0.5) * PITCH,
        NET_Y + ((row + FIRST) as f32 + 0.5) * PITCH,
    )
}

/// A point of the net: how large, 0 for none, and in which paint
#[derive(Clone, Copy)]
pub struct Cell {
    pub size: f32,
    pub paint: Paint,
}
pub const NOTHING: Cell = Cell {
    size: 0.0,
    paint: Paint::Ink,
};

/// Paints that are only counted, each in a place of its own
const APART: [Colour; 4] = [0xff, 0xff00, 0xff_0000, 0];

/// Measures how much of every cell the shapes cover; `side` is 0 for the right of the middle, 1 for the left
pub fn measure(row: &mut Row, band: &mut Slice, sheet: &Sheet, cells: &mut Vec<Cell>, side: i32) {
    cells.clear();
    cells.resize(COLUMNS * ROWS, NOTHING);
    again(row, band, sheet, cells, side, (f32::MIN, f32::MAX));
}
/// The same for a sheet that is another one only between two heights
pub fn measure_from(
    row: &mut Row,
    band: &mut Slice,
    sheet: &Sheet,
    cells: &mut Vec<Cell>,
    other: &Sheet,
    others: &[Cell],
) {
    cells.clear();
    cells.extend_from_slice(others);
    again(row, band, sheet, cells, 0, sheet.differs(other));
}
fn again(
    row: &mut Row,
    band: &mut Slice,
    sheet: &Sheet,
    cells: &mut [Cell],
    side: i32,
    between: (f32, f32),
) {
    let scale = GRAIN as f32 / PITCH;
    let begin = 100.0 - side as f32 * COLUMNS as f32 * PITCH;
    let view = View {
        scale,
        left: -begin * scale,
        top: -(NET_Y + FIRST as f32 * PITCH) * scale,
    };
    let mut gathered = usize::MAX;
    for r in 0..ROWS {
        let (top, bottom) = (cell(0, r as i32).1 - PITCH, cell(0, r as i32).1 + PITCH);
        if bottom < between.0 || top > between.1 {
            continue;
        }
        cells[r * COLUMNS..(r + 1) * COLUMNS].fill(NOTHING);
        if !sheet
            .shapes
            .iter()
            .any(|s| s.low.1 < bottom && s.high.1 > top && s.paint != Paint::Cut)
        {
            continue;
        }
        // Two rows of cells at once
        if gathered != r / 2 {
            gathered = r / 2;
            band.gather(sheet, view, gathered * 2 * GRAIN, 2 * GRAIN);
        }
        // Two paints share a number: a cell has 16 places of 255 at most, which leaves room for both
        let mut sums = [[0u32; 2]; COLUMNS];
        for k in 0..GRAIN {
            row.clear();
            row.draw(band, &APART, r * GRAIN + k, COLUMNS * GRAIN, false);
            let (from, to) = (row.lit.0 / GRAIN, row.lit.1.div_ceil(GRAIN));
            for c in from..to.min(COLUMNS) {
                for pixel in &row.pixels[c * GRAIN..(c + 1) * GRAIN] {
                    sums[c][0] += pixel & 0x00ff_00ff;
                    sums[c][1] += (pixel >> 8) & 0xff;
                }
            }
        }
        for (c, [two, accent]) in sums.into_iter().enumerate() {
            let (mut most, mut paint) = (two & 0xffff, Paint::Ink);
            for (sum, other) in [(accent, Paint::Accent), (two >> 16, Paint::Alert)] {
                if sum > most {
                    (most, paint) = (sum, other);
                }
            }
            let share = most as f32 * (1.0 / (255 * GRAIN * GRAIN) as f32);
            if share <= 0.1 {
                continue;
            }
            // Smaller towards the right, as if the light stood on the left; what is not ink stays as it is
            let x = cell(c as i32 - side * COLUMNS as i32, 0).0;
            let fades = if paint == Paint::Ink {
                1.04 - 0.6 * unit((x - 104.67) * (1.0 / 93.33))
            } else {
                1.0
            };
            cells[r * COLUMNS + c] = Cell {
                size: PITCH * 0.47 * sqrt(share) * unit((share - 0.1) * (1.0 / 0.14)) * fades,
                paint,
            };
        }
    }
}

/// Something small and round, or a short line with round ends, in pixels
pub struct Mark {
    from: P,
    to: P,
    r: f32,
    paint: Paint,
    light: f32,
    top: f32,
    /// One by twice its reach
    rim: f32,
}
/// Takes marks in the units of the head
pub struct Marks {
    pub all: Vec<Mark>,
    /// Their places in the list from the top to the bottom, and where in there each row of pixels begins
    order: Vec<u16>,
    begins: Vec<u16>,
    /// So many rows the tallest of them reaches down
    tallest: usize,
    view: View,
    high: f32,
}
impl Default for Marks {
    fn default() -> Self {
        Self {
            all: Vec::new(),
            order: Vec::new(),
            begins: Vec::new(),
            tallest: 0,
            view: View {
                scale: 1.0,
                left: 0.0,
                top: 0.0,
            },
            high: 0.0,
        }
    }
}
impl Marks {
    pub fn begin(&mut self, view: View, high: f32) {
        self.all.clear();
        // Nobody is there, nothing is drawn, and nothing of the last picture is looked for
        self.order.clear();
        self.begins.clear();
        self.view = view;
        self.high = high;
    }
    fn row(&self, mark: &Mark) -> usize {
        mark.top.clamp(0.0, self.high) as i32 as usize
    }
    /// Puts them in order. Counting how many begin in each row is much less work than comparing them
    pub fn sort(&mut self) {
        let mut begins = core::mem::take(&mut self.begins);
        begins.clear();
        begins.resize(self.high as usize + 2, 0);
        let mut tallest = 0.0f32;
        for mark in &self.all {
            tallest = tallest.max(mark.from.1.max(mark.to.1) + mark.r - mark.top);
            begins[self.row(mark) + 1] += 1;
        }
        for i in 1..begins.len() {
            begins[i] += begins[i - 1];
        }
        self.tallest = tallest as usize + 3;
        self.order.clear();
        self.order.resize(self.all.len(), 0);
        for (i, mark) in self.all.iter().enumerate() {
            let place = &mut begins[self.row(mark)];
            self.order[*place as usize] = i as u16;
            *place += 1;
        }
        // Each place has moved on to where the next row begins
        begins.insert(0, 0);
        self.begins = begins;
    }
    /// Those that may be seen between two rows
    fn near(&self, above: usize, below: usize) -> &[u16] {
        let place = |row: usize| {
            self.begins
                .get(row)
                .map_or(self.order.len(), |at| *at as usize)
        };
        &self.order[place(above.saturating_sub(self.tallest))..place(below + 1)]
    }
    /// From now on in the units of something else
    pub fn turn_to(&mut self, view: View) {
        self.view = view;
    }
    pub fn dot(&mut self, x: f32, y: f32, r: f32, paint: Paint, light: f32) {
        self.line((x, y), (x, y), r, paint, light);
    }
    pub fn line(&mut self, a: P, b: P, r: f32, paint: Paint, light: f32) {
        let v = self.view;
        let at = |p: P| (p.0 * v.scale + v.left, p.1 * v.scale + v.top);
        let (from, to, r) = (at(a), at(b), r * v.scale);
        // One smaller than a pixel keeps its weight
        let weight = if r < 0.5 {
            3.0 * r * r / ((r + 0.5) * (r + 0.5) * (r + 0.5))
        } else {
            r * r / (r * r + 0.0833)
        };
        let (top, light) = (from.1.min(to.1) - r - 1.0, light * weight);
        if light < 0.01 || top > self.high || from.1.max(to.1) + r < 0.0 {
            return;
        }
        self.all.push(Mark {
            from,
            to,
            r,
            paint,
            light,
            top,
            rim: per(2.0 * r + 1.0),
        });
    }
}

/// The colours on the screen, 0 to 1 for red, green and blue
#[derive(Clone, Copy)]
pub struct Colours {
    pub ink: [f32; 3],
    pub accent: [f32; 3],
    pub alert: [f32; 3],
}
pub const NOCTURNE: Colours = Colours {
    ink: [0.953, 0.914, 0.875],
    accent: [0.757, 0.624, 0.4],
    alert: [0.769, 0.227, 0.141],
};

/// Light that glows behind everything, in the units of the head
#[derive(Clone, Copy, Default)]
pub struct Glow {
    pub strong: f32,
    pub reach: f32,
}

/// What a row needs to know besides the shapes and marks
pub struct Light {
    pub view: View,
    pub width: usize,
    pub glow: Glow,
    /// The middle of the glass, in pixels
    pub glass: P,
    pub lens: Option<Lens>,
    pub dark: f32,
    pub colours: Colours,
    /// While he appears: how the whole side has melted together, by time
    pub melt: Option<f32>,
}

/// How far the whole side has melted together at a place, from the glass outwards
pub fn melted(p: P, t: f32) -> f32 {
    let from =
        1.15 + hypot(p.0 - GLASS.0, p.1 - GLASS.1) * (0.62 / 170.0) + (100.0 - p.0).abs() * 0.0012;
    crate::num::soft((t - from) * (1.0 / 0.35))
}

/// What stands beside him with a middle of its own: whole left of it, points right of it
pub struct Aside<'a> {
    pub sheet: &'a Sheet,
    pub view: View,
}

/// So many rows are painted with what was gathered once for all of them
pub const BAND: usize = 8;

/// What one hand needs to paint rows of a frame; several can paint the same one at once
pub struct Brush {
    row: Row,
    sheet: Slice,
    asides: [Slice; 2],
    /// The marks near these rows, by their places in the list
    marks: Vec<u16>,
    grown: Grown,
}
impl Brush {
    pub fn new(width: usize) -> Self {
        Self {
            row: Row::new(width),
            sheet: Slice::default(),
            asides: [Slice::default(), Slice::default()],
            marks: Vec::new(),
            grown: Grown::default(),
        }
    }
    /// Paints rows from `top` on. The marks are in their order
    pub fn paint<S: Screen>(
        &mut self,
        sheet: &Sheet,
        asides: &[Aside; 2],
        marks: &Marks,
        light: &Light,
        top: usize,
        out: &mut [S],
    ) {
        let paints = light.paints(S::MOST);
        for (i, out) in out.chunks_mut(light.width * BAND).enumerate() {
            let (y, rows) = (top + i * BAND, out.len() / light.width);
            self.sheet.gather(sheet, light.view, y, rows);
            for (band, aside) in self.asides.iter_mut().zip(asides) {
                band.gather(aside.sheet, aside.view, y, rows);
            }
            let above = y as f32;
            self.marks.clear();
            self.marks
                .extend(marks.near(y, y + rows).iter().filter(|i| {
                    let mark = &marks.all[**i as usize];
                    mark.from.1.max(mark.to.1) + mark.r + 0.5 >= above
                }));
            for (k, out) in out.chunks_mut(light.width).enumerate() {
                self.one(asides, &marks.all, light, &paints, y + k, out);
            }
        }
    }
    /// Draws one row
    fn one<S: Screen>(
        &mut self,
        asides: &[Aside; 2],
        marks: &[Mark],
        light: &Light,
        paints: &[Colour; 4],
        y: usize,
        out: &mut [S],
    ) {
        let (row, view) = (&mut self.row, light.view);
        let middle = (100.0 * view.scale + view.left + 0.5) as usize;
        let mid = y as f32 + 0.5;
        row.clear();
        // Under the glass that searches the points are the whole form again
        let glass = light.lens.and_then(|l| {
            let (dy, r) = ((mid - l.y).abs(), l.r);
            (dy < r + 0.5).then(|| (l, sqrt((r * r - dy * dy).max(0.0))))
        });
        let end = glass
            .map_or(middle, |(l, half)| {
                middle.max(((l.x + half + 2.0).max(0.0)) as usize)
            })
            .min(light.width);
        row.draw(&self.sheet, paints, y, end, false);
        if let Some(t) = light.melt {
            self.grown.melt(row, view, mid, middle, t);
        }
        let inside = |x: usize| {
            glass.map_or(0.0, |(l, _)| {
                let far = hypot(x as f32 + 0.5 - l.x, mid - l.y);
                unit(l.r - far + 0.5)
            })
        };
        for x in middle..end {
            row.pixels[x] = dimmed(row.pixels[x], steps(inside(x)));
        }
        for (band, aside) in self.asides.iter().zip(asides) {
            let beside = ((100.0 * aside.view.scale + aside.view.left + 0.5).max(0.0) as usize)
                .min(light.width);
            row.draw(band, paints, y, beside, false);
        }
        for mark in self.marks.iter().map(|i| &marks[*i as usize]) {
            let colour = paints[mark.paint as usize];
            if glass.is_some() {
                mark.lay(row, mid, light.width, colour, |x| {
                    if x >= middle { 1.0 - inside(x) } else { 1.0 }
                });
            } else {
                mark.lay(row, mid, light.width, colour, |_| 1.0);
            }
        }
        row.draw(&self.sheet, paints, y, light.width, true);
        for band in &self.asides {
            row.draw(band, paints, y, light.width, true);
        }
        light.shine(row, paints[Paint::Accent as usize], y, out);
    }
}
impl Mark {
    /// Lays it into a row
    fn lay(
        &self,
        row: &mut Row,
        mid: f32,
        width: usize,
        colour: Colour,
        seen: impl Fn(usize) -> f32,
    ) {
        let reach = self.r + 0.5;
        if self.top > mid || self.from.1.max(self.to.1) + reach < mid {
            return;
        }
        let (dx, dy) = (self.to.0 - self.from.0, self.to.1 - self.from.1);
        let (far, long) = (reach * reach, dx * dx + dy * dy);
        let py = mid - self.from.1;
        let dot = long < 1e-6;
        // Most of them are dots, and of those only the chord counts
        let (left, right) = if dot {
            if py * py >= far {
                return;
            }
            let half = sqrt(far - py * py);
            (self.from.0 - half - 0.5, self.from.0 + half - 0.5)
        } else {
            (
                self.from.0.min(self.to.0) - reach,
                self.from.0.max(self.to.0) + reach,
            )
        };
        let (from, to) = (
            left.max(0.0) as i32 as usize,
            ((right + 1.0).max(0.0) as i32 as usize).min(width),
        );
        if from >= to {
            return;
        }
        row.touch(from, to);
        let begins = from as f32 + 0.5 - self.from.0;
        let lay = |pixel: &mut Colour, x: usize, share: f32| {
            *pixel = over(*pixel, colour, steps(share.min(1.0) * self.light * seen(x)));
        };
        if dot && self.r > 1.8 {
            // Over the pixel at its rim a few terms of the square of the way are as good as the way itself, without a root
            let (rim, mut px) = (self.rim, begins);
            let room = far - py * py;
            for (i, pixel) in row.pixels[from..to].iter_mut().enumerate() {
                let share = (room - px * px) * rim;
                if share > 0.0 {
                    let more = share * rim;
                    lay(pixel, from + i, share * (1.0 + more + 2.0 * more * more));
                }
                px += 1.0;
            }
            return;
        }
        let long = if dot { 0.0 } else { per(long) };
        for (i, pixel) in row.pixels[from..to].iter_mut().enumerate() {
            let px = begins + i as f32;
            let t = ((px * dx + py * dy) * long).clamp(0.0, 1.0);
            let (qx, qy) = (px - t * dx, py - t * dy);
            let away = qx * qx + qy * qy;
            if away < far {
                lay(pixel, from + i, reach - sqrt(away));
            }
        }
    }
}
impl Light {
    /// The four paints as they shine in this light, and how much they cover
    fn paints(&self, most: [f32; 3]) -> [Colour; 4] {
        let bright = 1.0 - self.dark;
        let one = |c: [f32; 3]| {
            let part = |v: f32, most: f32| (unit(v * bright) * most + 0.5) as u32;
            part(1.0, 255.0) << 24
                | part(c[0], most[0]) << 16
                | part(c[1], most[1]) << 8
                | part(c[2], most[2])
        };
        [
            one(self.colours.ink),
            one(self.colours.accent),
            one(self.colours.alert),
            0,
        ]
    }
    /// Out of a row become colours of the screen
    fn shine<S: Screen>(&self, row: &Row, accent: Colour, y: usize, out: &mut [S]) {
        out.fill(S::default());
        let (from, to) = row.lit;
        if from < to {
            // Mostly the next one is the same again
            let (mut last, mut colour) = (0, S::default());
            for (out, pixel) in out[from..to].iter_mut().zip(&row.pixels[from..to]) {
                if *pixel != last {
                    (last, colour) = (*pixel, S::of(*pixel));
                }
                *out = colour;
            }
        }
        let (mid, scale) = (y as f32 + 0.5, self.view.scale);
        let (reach, inner) = ((self.glow.reach * scale).max(1.0), 4.0 * scale);
        let wide = reach + inner;
        if self.glow.strong <= 0.0 || (mid - self.glass.1).abs() >= wide {
            return;
        }
        let (from, to) = (
            (self.glass.0 - wide).max(0.0) as usize,
            ((self.glass.0 + wide).max(0.0) as usize).min(self.width),
        );
        let thin = per(reach);
        for x in from..to {
            let pixel = row.pixels[x];
            let far = hypot(x as f32 + 0.5 - self.glass.0, mid - self.glass.1) - inner;
            let share =
                steps(self.glow.strong * unit(1.0 - far * thin)) * (255 - (pixel >> 24)) / 255;
            if share > 0 {
                out[x] = S::glowing(
                    pixel,
                    over(0, accent, share),
                    PATTERN[(y & 3) * 4 + (x & 3)],
                );
            }
        }
    }
}
/// In eighths of a step
const PATTERN: [u32; 16] = [0, 4, 1, 5, 6, 2, 7, 3, 2, 6, 1, 5, 7, 3, 6, 2];

/// While he appears, every place of the net on the left grows together with the next. How far the places of two lines of
/// the net are
struct Grown {
    line: i32,
    at: f32,
    rows: [[f32; Self::WIDE]; 2],
}
impl Default for Grown {
    fn default() -> Self {
        Self {
            line: i32::MIN,
            at: 0.0,
            rows: [[0.0; Self::WIDE]; 2],
        }
    }
}
impl Grown {
    const WIDE: usize = 44;
    const FULL: f32 = 0.82 * PITCH;
    fn place(i: usize, j: i32) -> P {
        (
            100.0 + (i as f32 - Self::WIDE as f32 + 2.5) * PITCH,
            NET_Y + (j as f32 + 0.5) * PITCH,
        )
    }
    fn melt(&mut self, row: &mut Row, view: View, mid: f32, middle: usize, t: f32) {
        let small = per(view.scale);
        let v = (mid - view.top) * small;
        let j = floor((v - NET_Y) * (1.0 / PITCH) - 0.5) as i32;
        if j != self.line || t != self.at {
            (self.line, self.at) = (j, t);
            for (k, grown) in self.rows.iter_mut().enumerate() {
                for (i, grown) in grown.iter_mut().enumerate() {
                    *grown = Self::FULL * melted(Self::place(i, j + k as i32), t);
                }
            }
        }
        for x in row.lit.0..middle.min(row.lit.1) {
            let u = (x as f32 + 0.5 - view.left) * small;
            let i = floor((u - 100.0) * (1.0 / PITCH) - 0.5) as i32 + Self::WIDE as i32 - 2;
            let i = i.clamp(0, Self::WIDE as i32 - 2) as usize;
            let four = [(i, 0), (i + 1, 0), (i, 1), (i + 1, 1)];
            // Grown to the full they leave no gap
            if four.iter().all(|(i, k)| self.rows[*k][*i] >= Self::FULL) {
                continue;
            }
            let mut grown = 0.0f32;
            for (i, k) in four {
                let r = self.rows[k][i];
                if r > 0.001 {
                    let at = Self::place(i, j + k as i32);
                    grown = grown.max(unit((r - hypot(u - at.0, v - at.1)) * view.scale + 0.5));
                }
            }
            row.pixels[x] = dimmed(row.pixels[x], steps(grown));
        }
    }
}

/// How the points of the right side change with what he does: a factor for the size of one
pub struct Stirred {
    pub breath: f32,
    pub think: f32,
    pub think_at: f32,
    pub listen: f32,
    pub talk: f32,
    pub loud: f32,
    pub pulse: f32,
    /// How loud the music was, now and in steps of ECHO before
    pub echo: [f32; 12],
}
pub const ECHO: f32 = 0.04;
impl Stirred {
    pub fn size(&self, p: P, t: f32) -> f32 {
        let mut q = 1.0;
        if self.breath > 0.0 {
            q *= 1.0 + self.breath * 0.09 * sin(t * 1.3 - (p.0 - 100.0) * 0.05 + p.1 * 0.02);
        }
        q *= 1.0 - self.talk * 0.12 * (1.0 - self.loud);
        if self.think > 0.0 {
            let round =
                fract(atan2(p.1 - 105.0, p.0 - 100.0) * (1.0 / crate::num::TAU) - self.think_at);
            q *= 1.0 - self.think * (0.36 - 0.62 * (1.0 - 2.6 * round).max(0.0));
        }
        if self.listen > 0.0 {
            q *= 1.0
                + self.listen
                    * 0.3
                    * sin(t * 4.2 + hypot(p.0 - 100.0, p.1 - 120.0) * (7.0 / 120.0));
        }
        if self.pulse > 0.0 {
            // The music runs from the middle out over the points
            let ago = (hypot(p.0 - 100.0, p.1 - 130.0) * (1.0 / 15.0)).min(10.99);
            let (i, share) = (ago as usize, fract(ago));
            q *= 1.0
                + self.pulse
                    * (0.6 * crate::num::mix(self.echo[i], self.echo[i + 1], share) - 0.28);
        }
        q
    }
}
