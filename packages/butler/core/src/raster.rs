//! Shapes into one row of pixels at a time. Nothing holds a whole picture, so it fits into the fast memory of the chip.

use crate::num::{floor, per, sqrt};
use crate::sheet::{Paint, Sheet};
use alloc::vec::Vec;

/// From the units of the head to pixels: `x * scale + left`, `y * scale + top`
#[derive(Clone, Copy)]
pub struct View {
    pub scale: f32,
    pub left: f32,
    pub top: f32,
}

/// A colour in one number, eight bits each: how much of the pixel is covered at all, red, green and blue. So one pixel is
/// two multiplications instead of a dozen
pub type Colour = u32;
/// What the picture is made of: the 16 bits of the small display, whose ground is black, or a colour with how much of it
/// covers what lies behind, for a window
pub trait Screen: Copy + Default {
    /// Red, green and blue as large as they go, such that cutting off the last bits is all that is left to do
    const MOST: [f32; 3];
    fn of(pixel: Colour) -> Self;
    /// The same with a light behind it. `grain`, 0 to 7, hides the steps between the colours in a fine pattern
    fn glowing(pixel: Colour, light: Colour, grain: u32) -> Self;
}
impl Screen for u16 {
    const MOST: [f32; 3] = [248.0, 252.0, 248.0];
    fn of(pixel: Colour) -> u16 {
        let v = (pixel & 0x00ff_ffff) + 0x0004_0204;
        ((v >> 8) & 0xf800 | (v >> 5) & 0x07e0 | (v >> 3) & 0x001f) as u16
    }
    fn glowing(pixel: Colour, light: Colour, grain: u32) -> u16 {
        let v = (pixel & 0x00ff_ffff)
            + (light & 0x00ff_ffff)
            + (grain << 16 | (grain / 2) << 8 | grain);
        ((v >> 8) & 0xf800 | (v >> 5) & 0x07e0 | (v >> 3) & 0x001f) as u16
    }
}
impl Screen for u32 {
    const MOST: [f32; 3] = [255.0; 3];
    fn of(pixel: Colour) -> u32 {
        pixel
    }
    fn glowing(pixel: Colour, light: Colour, _: u32) -> u32 {
        // The light only takes what the pixel leaves free, so nothing runs over; rounding may, by one
        let part = |at: u32| ((pixel >> at & 0xff) + (light >> at & 0xff)).min(255) << at;
        part(24) | part(16) | part(8) | part(0)
    }
}
const HALF: u32 = 0x00ff_00ff;
const ROUND: u32 = 0x0080_0080;
/// `share` of the colour over what is there; 256 is all of it
pub fn over(there: Colour, colour: Colour, share: u32) -> Colour {
    let left = 256 - share;
    let low = (there & HALF) * left + (colour & HALF) * share + ROUND;
    let high = ((there >> 8) & HALF) * left + ((colour >> 8) & HALF) * share + ROUND;
    ((low >> 8) & HALF) | (high & !HALF)
}
/// Only so much of it is left
pub fn dimmed(there: Colour, share: u32) -> Colour {
    over(there, 0, 256 - share)
}
/// A share of 0 to 1 in steps of 256
pub fn steps(share: f32) -> u32 {
    (share * 256.0 + 0.5) as i32 as u32
}

/// One row of pixels
pub struct Row {
    pub pixels: Vec<Colour>,
    cover: Vec<f32>,
    /// From where to where anything lies in it at all
    pub lit: (usize, usize),
}

impl Row {
    pub fn new(width: usize) -> Self {
        Self {
            pixels: alloc::vec![0; width],
            cover: alloc::vec![0.0f32; width + 2],
            lit: (width, 0),
        }
    }
    pub fn clear(&mut self) {
        let (from, to) = self.lit;
        if from < to {
            self.pixels[from..to].fill(0);
        }
        self.lit = (self.pixels.len(), 0);
    }
    /// Something lies between these columns now
    pub fn touch(&mut self, from: usize, to: usize) {
        self.lit = (self.lit.0.min(from), self.lit.1.max(to));
    }
    /// Paints the shapes of a band into row `y`, in the columns before `end`
    pub fn draw(&mut self, band: &Slice, paints: &[Colour; 4], y: usize, end: usize, over: bool) {
        let line = y as f32;
        for shape in band.shapes.iter().filter(|s| s.over == over) {
            let (from, to) = (shape.left, shape.right.min(end));
            if shape.bottom < line - 0.5 || shape.top > line + 1.5 || from >= to {
                continue;
            }
            self.cover[from..to + 2].fill(0.0);
            let (edges, colour) = (
                &band.edges[shape.from..shape.to],
                paints[shape.paint as usize],
            );
            self.touch(from, to);
            if shape.half > 0.0 {
                self.line(edges, shape, line, to);
                for (pixel, cover) in self.pixels[from..to].iter_mut().zip(&self.cover[from..to]) {
                    if cover.to_bits() != 0 {
                        *pixel = self::over(*pixel, colour, steps(cover * shape.strength));
                    }
                }
            } else {
                self.area(edges, line, from, to);
                self.sweep(colour, shape.strength, from, to);
            }
        }
    }
    /// How much of every pixel lies inside, exactly: each edge says where it changes
    fn area(&mut self, edges: &[[f32; 5]], line: f32, from: usize, to: usize) {
        for &[x0, y0, y1, slope, _] in edges {
            let (y0, y1) = (y0 - line, y1 - line);
            if (y0 <= 0.0 && y1 <= 0.0) || (y0 >= 1.0 && y1 >= 1.0) {
                continue;
            }
            let (a, b) = (y0.clamp(0.0, 1.0), y1.clamp(0.0, 1.0));
            self.edge(
                x0 + (a - y0) * slope,
                a,
                x0 + (b - y0) * slope,
                b,
                from as f32,
                to as f32,
            );
        }
    }
    /// Lays the colour of a filled shape, from change to change
    fn sweep(&mut self, colour: Colour, strength: f32, from: usize, to: usize) {
        let (mut sum, mut x) = (0.0f32, from);
        while x < to {
            sum += self.cover[x];
            let share = steps(sum.abs().min(1.0) * strength);
            let begin = x;
            x += 1;
            while x < to && self.cover[x].to_bits() == 0 {
                x += 1;
            }
            match share {
                0 => {}
                256 => self.pixels[begin..x].fill(colour),
                _ => self.pixels[begin..x]
                    .iter_mut()
                    .for_each(|pixel| *pixel = over(*pixel, colour, share)),
            }
        }
    }
    /// One edge inside of the row, from (x0, a) to (x1, b)
    fn edge(&mut self, x0: f32, a: f32, x1: f32, b: f32, from: f32, to: f32) {
        let (mut x0, mut a, mut x1, mut b) = (x0, a, x1, b);
        // What lies beyond the right end changes nothing here, what lies before the left end counts in full there
        if x0 >= to && x1 >= to {
            return;
        }
        if x0 > to {
            a += (to - x0) * (b - a) * per(x1 - x0);
            x0 = to;
        } else if x1 > to {
            b = a + (to - x0) * (b - a) * per(x1 - x0);
            x1 = to;
        }
        if x0 <= from && x1 <= from {
            self.cover[from as usize] += b - a;
            return;
        }
        if x0 < from {
            let cut = a + (from - x0) * (b - a) * per(x1 - x0);
            self.cover[from as usize] += cut - a;
            (x0, a) = (from, cut);
        } else if x1 < from {
            let cut = a + (from - x0) * (b - a) * per(x1 - x0);
            self.cover[from as usize] += b - cut;
            (x1, b) = (from, cut);
        }
        let (left, right, high) = if x0 < x1 {
            (x0, x1, b - a)
        } else {
            (x1, x0, b - a)
        };
        let first = floor(left);
        let mut i = first as usize;
        if right <= first + 1.0 {
            let inside = (left + right) * 0.5 - first;
            self.cover[i] += high * (1.0 - inside);
            self.cover[i + 1] += high * inside;
            return;
        }
        let steep = high * per(right - left);
        let (mut at, mut before) = (left, 0.0);
        // The share of the pixel that lies right of the edge, pixel by pixel; `before` is what was given to the last one
        while at < right {
            let next = (i as f32 + 1.0).min(right);
            let part = (next - at) * steep;
            let inside = (at + next) * 0.5 - i as f32;
            self.cover[i] += before + part * (1.0 - inside);
            before = part * inside;
            at = next;
            i += 1;
        }
        self.cover[i] += before;
    }
    /// How much of every pixel a line covers, with round ends
    fn line(&mut self, edges: &[[f32; 5]], shape: &Near, line: f32, to: usize) {
        let (reach, mid) = (shape.half + 0.5, line + 0.5);
        let (far, near) = (reach * reach, (shape.half - 0.5) * (shape.half - 0.5));
        for &[x0, y0, dx, dy, long] in edges {
            let (y1, py) = (y0 + dy, mid - y0);
            if y0.min(y1) - reach > mid || y0.max(y1) + reach < mid {
                continue;
            }
            // Only the piece of it that comes near this row
            let (mut a, mut b) = (x0, x0 + dx);
            if dy.abs() > 0.01 && dx.abs() > reach {
                let steep = dx * per(dy);
                let (c, d) = (x0 + (py - reach) * steep, x0 + (py + reach) * steep);
                let (low, high) = (a.min(b), a.max(b));
                (a, b) = (c.min(d).max(low), c.max(d).min(high));
            }
            let (first, last) = (
                (a.min(b) - reach).max(0.0) as usize,
                ((a.max(b) + reach + 1.0).max(0.0) as usize).min(to),
            );
            for x in first..last {
                let px = x as f32 + 0.5 - x0;
                let t = ((px * dx + py * dy) * long).clamp(0.0, 1.0);
                let (qx, qy) = (px - t * dx, py - t * dy);
                let away = qx * qx + qy * qy;
                if away >= far {
                    continue;
                }
                let cover = if away <= near {
                    shape.weak
                } else {
                    (reach - sqrt(away)).min(1.0) * shape.weak
                };
                if cover > self.cover[x] {
                    self.cover[x] = cover;
                }
            }
        }
    }
}

/// A shape in pixels, with the edges that come near
struct Near {
    from: usize,
    to: usize,
    paint: Paint,
    strength: f32,
    /// Half the width of a line, 0 is filled. One thinner than a pixel is a pixel wide and so much weaker
    half: f32,
    weak: f32,
    over: bool,
    left: usize,
    right: usize,
    top: f32,
    bottom: f32,
}
/// What of a sheet lies near a few rows, in pixels. Most of it lies elsewhere, and is looked at only once for all of them
#[derive(Default)]
pub struct Slice {
    shapes: Vec<Near>,
    /// Of a filled shape: x and y where it begins, y where it ends, and how far to the right it goes for every row. Of a
    /// line: where it begins, how far it goes, and one by its length squared
    edges: Vec<[f32; 5]>,
}
impl Slice {
    pub fn gather(&mut self, sheet: &Sheet, view: View, first: usize, rows: usize) {
        self.shapes.clear();
        self.edges.clear();
        let (above, below) = (first as f32, (first + rows) as f32);
        for shape in &sheet.shapes {
            let (top, bottom) = (
                shape.low.1 * view.scale + view.top,
                shape.high.1 * view.scale + view.top,
            );
            if bottom < above - 0.5 || top > below + 0.5 {
                continue;
            }
            let half = shape.width * view.scale * 0.5;
            let (half, weak) = if half > 0.0 && half < 0.5 {
                (0.5, half * 2.0)
            } else {
                (half, 1.0)
            };
            let (from, reach) = (self.edges.len(), half + 0.5);
            for e in &sheet.edges[shape.from..shape.to] {
                let (y0, y1) = (e[1] * view.scale + view.top, e[3] * view.scale + view.top);
                let (x0, dx) = (e[0] * view.scale + view.left, (e[2] - e[0]) * view.scale);
                if half > 0.0 {
                    if y0.min(y1) - reach > below || y0.max(y1) + reach < above {
                        continue;
                    }
                    let (dy, long) = (y1 - y0, dx * dx + (y1 - y0) * (y1 - y0));
                    self.edges
                        .push([x0, y0, dx, dy, if long > 1e-6 { per(long) } else { 0.0 }]);
                } else if !((y0 <= above && y1 <= above)
                    || (y0 >= below && y1 >= below)
                    || y0 == y1)
                {
                    self.edges.push([x0, y0, y1, dx * per(y1 - y0), 0.0]);
                }
            }
            if self.edges.len() == from {
                continue;
            }
            let left = floor(shape.low.0 * view.scale + view.left - 1.0).max(0.0) as usize;
            let right = (shape.high.0 * view.scale + view.left + 2.0).max(0.0) as usize;
            self.shapes.push(Near {
                from,
                to: self.edges.len(),
                paint: shape.paint,
                strength: shape.strength,
                half,
                weak,
                over: shape.over,
                left,
                right,
                top,
                bottom,
            });
        }
    }
}
