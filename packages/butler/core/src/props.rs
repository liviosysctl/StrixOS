//! What he brings. The brim of his hat lets go of a tray, the thing lies on it for a moment, then he tucks it into the
//! band of his hat as a small card, and the tray is the brim again. The band has room for three cards, one for each
//! colour and each in a place of its own, so that one tells them apart without the colour too.

use crate::form::Form;
use crate::num::{
    P, PI, TAU, between, chance, cos, floor, fract, mix, out, part, pow, sin, soft, spring, unit,
    visit,
};
use crate::parts::{both, disc};
use crate::path::curve;
use crate::sheet::{Paint, Pen, Sheet};
use alloc::vec::Vec;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Thing {
    /// A message or a mail
    Letter,
    /// He waits for a yes or a no
    Cards,
    /// Something is down
    Bell,
    /// It is time for something
    Watch,
    /// An update or a delivery
    Parcel,
}
impl Thing {
    pub const ALL: [Thing; 5] = [
        Thing::Letter,
        Thing::Cards,
        Thing::Bell,
        Thing::Watch,
        Thing::Parcel,
    ];
    pub fn word(self) -> &'static str {
        match self {
            Thing::Letter => "letter",
            Thing::Cards => "cards",
            Thing::Bell => "bell",
            Thing::Watch => "watch",
            Thing::Parcel => "parcel",
        }
    }
    pub fn named(word: &str) -> Option<Thing> {
        Self::ALL.iter().copied().find(|t| t.word() == word)
    }
    /// The card that stays of it
    pub fn card(self) -> Card {
        match self {
            Thing::Bell => Card::Red,
            Thing::Cards => Card::Gold,
            _ => Card::Cream,
        }
    }
    /// What comes first when several wait; 0 is the most important
    pub fn rank(self) -> usize {
        self.card() as usize
    }
}

/// The cards in the band of the hat, the most important first
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Card {
    /// Something is down
    Red,
    /// Something waits for a yes or a no
    Gold,
    /// Something new to see
    Cream,
}
impl Card {
    pub const ALL: [Card; 3] = [Card::Red, Card::Gold, Card::Cream];
    pub fn named(word: &str) -> Option<Card> {
        match word {
            "red" => Some(Card::Red),
            "gold" => Some(Card::Gold),
            "cream" => Some(Card::Cream),
            _ => None,
        }
    }
    /// What he shows for it when nobody said what it was
    pub fn thing(self) -> Thing {
        match self {
            Card::Red => Thing::Bell,
            Card::Gold => Thing::Cards,
            Card::Cream => Thing::Letter,
        }
    }
    fn paint(self) -> Paint {
        match self {
            Card::Red => Paint::Alert,
            Card::Gold => Paint::Accent,
            Card::Cream => Paint::Ink,
        }
    }
}
/// How far each card is in the band, 0 to 1
pub type Band = [f32; 3];

/// Where a card sticks in the band, and how much it leans
fn slot(i: usize) -> (P, f32) {
    let i = i as f32;
    ((67.0 + 12.5 * i, 80.0 + 0.6 * i), -0.3 + 0.17 * i)
}
/// The cards behind the band
pub fn tucked(to: &mut Sheet, cards: &Band, map: &dyn Fn(P) -> P) {
    for card in Card::ALL.into_iter().rev() {
        let ((x, y), lean) = slot(card as usize);
        let (c, s) = (cos(lean), sin(lean));
        let high = 31.0 * cards[card as usize];
        let at = |p: P| map((x + p.0 * c - p.1 * s, y + p.0 * s + p.1 * c));
        if high > 1.0 {
            to.fill(Paint::Cut, |pen| block(pen, 9.6, high + 2.4, 0.0, &at));
            to.fill(card.paint(), |pen| block(pen, 7.2, high, 0.0, &at));
            if card == Card::Cream {
                to.fill(Paint::Accent, |pen| disc(pen, 0.0, -high + 8.0, 3.0, &at));
            } else {
                to.fill(Paint::Cut, |pen| disc(pen, 0.0, -high + 8.0, 2.4, &at));
            }
        }
    }
}
/// A sheet that stands on its lower edge
fn block(pen: &mut Pen, half: f32, high: f32, low: f32, at: &dyn Fn(P) -> P) {
    let r = 2.0f32.min(half);
    let line = [
        (-half + r, low),
        (-half, low - r),
        (-half, -high + r),
        (-half + r, -high),
        (half - r, -high),
        (half, -high + r),
        (half, low - r),
        (half - r, low),
    ];
    pen.closed(line.iter().map(|p| at(*p)));
}

/// How long he shows what he brings, and how long he takes to tuck it away
pub const SHOWS: f32 = 3.6;
pub const TUCKS: f32 = 1.1;
/// How high the tray hangs
pub const TRAY: f32 = 238.0;

/// He is showing something: what, how many of it, for how long already, and since when he puts it away
#[derive(Clone, Copy)]
pub struct Show {
    pub thing: Thing,
    pub count: u32,
    pub since: f32,
    pub away: Option<f32>,
    /// Whether a card stays of it
    pub stays: bool,
}
impl Show {
    /// Since when the card is in the band
    pub const TUCKED: f32 = 0.56;
    fn slot(&self) -> (P, f32) {
        slot(self.thing.card() as usize)
    }
    /// How far the tray is out, for the place he needs below him
    pub fn low(&self) -> f32 {
        soft(part(self.since, 0.0, 0.5)) * (1.0 - soft(part(self.away.unwrap_or(0.0), 0.45, 1.0)))
    }
    /// How he looks at it, and how his hat takes the card
    pub fn nod(&self) -> f32 {
        visit(self.since, 0.5, 0.8, 1.5, 2.0)
    }
    pub fn takes(&self) -> f32 {
        self.away.map_or(0.0, |a| visit(a, 0.5, 0.6, 0.66, 0.95))
    }
    /// `off` is how far the place where it is drawn lies from his head
    pub fn draw(&self, to: &mut Sheet, form: &Form, t: f32, off: P) {
        let gone = self.away.unwrap_or(0.0);
        let v =
            spring(part(self.since, 0.05, 0.75), 2.0, 5.0) * (1.0 - soft(part(gone, 0.45, 0.85)));
        if v > 0.02 {
            let sinks = 2.5 * visit(self.since, 0.5, 0.62, 0.66, 0.95);
            tray(to, form, v, sinks);
        }
        // The thing grows out of the tray, and at the end it flies up into the band and becomes a card
        let grown = spring(part(self.since, 0.4, 1.0), 2.2, 5.0);
        let flies = part(gone, 0.0, 0.6);
        if grown <= 0.0 || flies >= 1.0 {
            return;
        }
        let ((sx, sy), lean) = self.slot();
        let e = flies * flies * (3.0 - 2.0 * flies);
        let from = (100.0, TRAY + 1.0);
        let place = if self.stays {
            // Around his glass from below, or over his hat from beside him
            let by = if off.0 > 0.0 {
                (165.0 - off.0, -50.0 - off.1)
            } else {
                (8.0, 190.0)
            };
            let (a, b) = (
                between(from, by, e),
                between(by, (sx - off.0, sy - off.1), e),
            );
            between(a, b, e)
        } else {
            (100.0, TRAY + 1.0)
        };
        let size = grown
            * if self.stays {
                mix(1.0, 0.42, e)
            } else {
                1.0 - e
            };
        let tilt = if self.stays { lean * e } else { 0.0 };
        let (c, s) = (cos(tilt), sin(tilt));
        let at = |p: P| {
            (
                place.0 + size * (p.0 * c - p.1 * s),
                place.1 + size * (p.0 * s + p.1 * c),
            )
        };
        draw(to, self.thing, self.count, self.since, t, size, &at);
    }
    /// Gold dust as the thing appears, and as the card goes into the band
    pub fn dust(&self, off: P, mut give: impl FnMut(f32, f32, f32, f32)) {
        for i in 0..36u32 {
            let c = |n: u32| chance(i * 16 + n + 900);
            let v = (self.since - 0.42 - c(0) * 0.12) / (0.4 + c(1) * 0.35);
            if (0.0..1.0).contains(&v) {
                let (a, d) = (-PI * c(2), out(v) * (22.0 + 34.0 * c(3)));
                give(
                    100.0 + cos(a) * d * 1.2,
                    TRAY - 14.0 + sin(a) * d * 0.7 + 16.0 * v * v,
                    0.6 + 1.5 * c(4) * (1.0 - v),
                    pow(1.0 - v, 1.3),
                );
            }
        }
        if let Some(gone) = self.away {
            // Into the band, or, when it was seen, into nothing
            burst(
                gone - if self.stays { 0.55 } else { 0.35 },
                if self.stays {
                    (self.slot().0.0 - off.0, self.slot().0.1 - off.1)
                } else {
                    (100.0, TRAY + 6.0)
                },
                &mut give,
            );
        }
    }
}
/// The tray, `v` of the way out of his brim
pub fn tray(to: &mut Sheet, form: &Form, v: f32, sinks: f32) {
    to.fill(Paint::Ink, |pen| {
        let line = form.hat[2]
            .line
            .iter()
            .zip(&form.tray)
            .map(|(a, b)| between(*a, (b.0, b.1 + TRAY + sinks), v));
        both(pen, line, &|p| p);
    });
}
/// A small burst of gold dust from a card in the band
fn burst(u: f32, (x, y): P, give: &mut impl FnMut(f32, f32, f32, f32)) {
    for i in 0..22u32 {
        let c = |n: u32| chance(i * 16 + n + 300);
        let v = u / (0.35 + 0.35 * c(1));
        if (0.0..1.0).contains(&v) {
            let (a, d) = (-PI * (0.1 + 0.9 * c(2)), out(v) * (12.0 + 30.0 * c(3)));
            give(
                x + cos(a) * d,
                y - 24.0 + sin(a) * d + 14.0 * v * v,
                0.5 + 1.4 * c(4) * (1.0 - v),
                pow(1.0 - v, 1.2),
            );
        }
    }
}
/// A card of the band turns into dust: `u` seconds since it went
pub fn scatter(u: f32, card: Card, mut give: impl FnMut(f32, f32, f32, f32)) {
    burst(u, slot(card as usize).0, &mut give);
}

/// The thing itself. It stands on (0, 0)
fn draw(to: &mut Sheet, thing: Thing, count: u32, u: f32, t: f32, size: f32, at: &dyn Fn(P) -> P) {
    match thing {
        Thing::Letter => {
            for k in (0..count.clamp(1, 3)).rev() {
                let k = k as f32;
                let back = |p: P| at((p.0 - 6.5 * k, p.1 - 6.0 * k));
                to.fill(Paint::Cut, |pen| block(pen, 32.5, 41.0, 2.5, &back));
                to.fill(Paint::Ink, |pen| block(pen, 30.0, 38.5, 0.0, &back));
            }
            to.stroke(Paint::Cut, 2.8 * size, |pen| {
                pen.open(
                    [(-30.0, -37.0), (0.0, -15.0), (30.0, -37.0)]
                        .iter()
                        .map(|p| at(*p)),
                )
            });
            to.fill(Paint::Cut, |pen| disc(pen, 0.0, -16.0, 9.6, at));
            to.fill(Paint::Accent, |pen| disc(pen, 0.0, -16.0, 7.0, at));
        }
        Thing::Cards => {
            // One for yes, one for no; now and then he lifts one and then the other
            let w = (u * 0.45) % 1.0;
            for (side, lift) in [
                (1.0, visit(w, 0.55, 0.65, 0.75, 0.88)),
                (-1.0, visit(w, 0.1, 0.2, 0.3, 0.43)),
            ] {
                let (c, s) = (cos(0.13 * side), sin(0.13 * side));
                let held = |p: P| {
                    let q = (
                        p.0 * c - p.1 * s + 18.0 * side,
                        p.0 * s + p.1 * c - 7.0 * lift,
                    );
                    at(q)
                };
                to.fill(Paint::Cut, |pen| block(pen, 16.5, 43.5, 2.5, &held));
                to.fill(Paint::Ink, |pen| block(pen, 14.0, 41.0, 0.0, &held));
                if side < 0.0 {
                    to.stroke(Paint::Accent, 4.2 * size, |pen| {
                        pen.open(
                            [(-7.0, -20.0), (-2.0, -14.0), (7.0, -28.0)]
                                .iter()
                                .map(|p| held(*p)),
                        )
                    });
                } else {
                    for (a, b) in [((-6.0, -27.0), (6.0, -14.0)), ((6.0, -27.0), (-6.0, -14.0))] {
                        to.stroke(Paint::Cut, 5.0 * size, |pen| {
                            pen.open([a, b].iter().map(|p| held(*p)))
                        });
                    }
                }
            }
        }
        Thing::Bell => {
            // Somebody rings it by its handle, and sets it down again
            let rings = visit(fract(u * 0.55 + 0.1), 0.1, 0.2, 0.62, 0.78);
            let (swing, high) = (0.42 * sin(t * 19.0) * rings, 3.5 * rings);
            let (c, s) = (cos(swing), sin(swing));
            let hung = |p: P| {
                let (x, y) = (p.0, p.1 + 46.0);
                at((x * c - y * s, x * s + y * c - 46.0 - high))
            };
            let mut half = alloc::vec![(0.0, -33.0)];
            curve(
                &mut half,
                (0.0, -33.0),
                (-13.0, -33.0),
                (-15.0, -25.0),
                (-16.5, -15.0),
            );
            curve(
                &mut half,
                (-16.5, -15.0),
                (-17.5, -8.0),
                (-24.0, -6.0),
                (-25.0, -1.5),
            );
            half.push((0.0, -1.5));
            to.fill(Paint::Alert, |pen| {
                disc(pen, 8.0 * sin(t * 19.0 - 1.1) * rings, 1.0, 5.0, &hung)
            });
            to.fill(Paint::Ink, |pen| {
                both(pen, half.iter().map(|p| (p.0 + 100.0, p.1)), &|p| {
                    hung((p.0 - 100.0, p.1))
                })
            });
            to.stroke(Paint::Cut, 2.4 * size, |pen| {
                pen.open([(-18.5, -9.5), (18.5, -9.5)].iter().map(|p| hung(*p)))
            });
            to.stroke(Paint::Accent, 7.5 * size, |pen| {
                pen.open([(0.0, -36.0), (0.0, -46.0)].iter().map(|p| hung(*p)))
            });
        }
        Thing::Watch => {
            to.stroke(Paint::Ink, 5.0 * size, |pen| {
                disc(pen, 0.0, -21.0, 18.0, at)
            });
            to.fill(Paint::Ink, |pen| disc(pen, 0.0, -44.0, 4.4, at));
            let hand = |a: f32, r: f32| [at((0.0, -21.0)), at((r * sin(a), -21.0 - r * cos(a)))];
            to.stroke(Paint::Accent, 3.4 * size, |pen| {
                pen.open(hand(-TAU * 0.03, 11.5).into_iter())
            });
            to.stroke(Paint::Accent, 3.4 * size, |pen| {
                pen.open(
                    hand(
                        -TAU * 0.3 + 0.5 * spring(fract(u), 3.0, 6.0) + 0.5 * floor(u),
                        8.0,
                    )
                    .into_iter(),
                )
            });
        }
        Thing::Parcel => {
            to.fill(Paint::Cut, |pen| block(pen, 29.5, 37.5, 2.5, at));
            to.fill(Paint::Ink, |pen| block(pen, 27.0, 35.0, 0.0, at));
            to.stroke(Paint::Cut, 9.5 * size, |pen| {
                pen.open([(0.0, 0.0), (0.0, -35.0)].iter().map(|p| at(*p)))
            });
            to.stroke(Paint::Cut, 8.0 * size, |pen| {
                pen.open([(-27.0, -20.0), (27.0, -20.0)].iter().map(|p| at(*p)))
            });
            to.stroke(Paint::Accent, 6.0 * size, |pen| {
                pen.open([(0.0, -2.0), (0.0, -35.0)].iter().map(|p| at(*p)))
            });
            to.stroke(Paint::Accent, 4.6 * size, |pen| {
                pen.open([(-25.0, -20.0), (25.0, -20.0)].iter().map(|p| at(*p)))
            });
            let mut bow: Vec<P> = alloc::vec![(0.0, -35.0)];
            curve(
                &mut bow,
                (0.0, -35.0),
                (-8.0, -52.0),
                (-24.0, -49.0),
                (-16.0, -39.0),
            );
            bow.push((0.0, -35.0));
            for side in [1.0, -1.0] {
                to.stroke(Paint::Accent, 3.6 * size, |pen| {
                    pen.open(bow.iter().map(|p| at((p.0 * side, p.1))))
                });
            }
        }
    }
}

/// His tea: how full the cup is, how much it steams, how large it is. It stands on (0, 0)
pub fn tea(to: &mut Sheet, full: f32, steam: f32, t: f32, size: f32, at: &dyn Fn(P) -> P) {
    let mut half = alloc::vec![(0.0, -27.0), (-22.0, -27.0)];
    curve(
        &mut half,
        (-22.0, -27.0),
        (-22.0, -9.0),
        (-12.0, -2.0),
        (0.0, -2.0),
    );
    // Cut free from what is behind it
    to.stroke(Paint::Cut, 6.0 * size, |pen| {
        both(pen, half.iter().map(|p| (p.0 + 100.0, p.1)), &|p| {
            at((p.0 - 100.0, p.1))
        })
    });
    to.stroke(Paint::Cut, 9.0 * size, |pen| {
        disc(pen, -23.0, -18.0, 6.6, at)
    });
    to.stroke(Paint::Ink, 4.0 * size, |pen| {
        disc(pen, -23.0, -18.0, 6.6, at)
    });
    to.fill(Paint::Ink, |pen| {
        both(pen, half.iter().map(|p| (p.0 + 100.0, p.1)), &|p| {
            at((p.0 - 100.0, p.1))
        })
    });
    to.fill(Paint::Cut, |pen| {
        pen.closed(
            [(-19.0, -24.4), (19.0, -24.4), (18.4, -21.6), (-18.4, -21.6)]
                .iter()
                .map(|p| at(*p)),
        )
    });
    to.tint(Paint::Accent, unit(full * 5.0), |pen| {
        pen.closed(
            [(-18.6, -22.8), (18.6, -22.8), (17.6, -19.4), (-17.6, -19.4)]
                .iter()
                .map(|p| at(*p)),
        )
    });
    // Steam, whole on the left; the points on the right take it on
    for (x, off) in [(-9.0, 0.0), (9.0, 1.7)] {
        let line = (0..14).map(|i| {
            let h = i as f32 / 13.0;
            at((
                x + 3.4 * sin(h * 7.0 - t * 2.6 + off) * (0.3 + h),
                -31.0 - 21.0 * h,
            ))
        });
        to.shape(Paint::Ink, 0.6 * unit(steam), 3.0, false, |pen| {
            pen.open(line)
        });
    }
}
/// What the cup hides of him: the points know nothing of what stands before them
pub fn hidden_by_cup(to: &mut Sheet, size: f32, at: &dyn Fn(P) -> P) {
    let line = [
        (-26.0, -31.0),
        (26.0, -31.0),
        (26.0, -20.0),
        (20.0, -6.0),
        (11.0, 1.5),
        (-11.0, 1.5),
        (-20.0, -6.0),
        (-33.0, -9.0),
        (-33.0, -28.0),
    ];
    to.tint(Paint::Cut, unit(size * 1.5), |pen| {
        pen.closed(line.iter().map(|p| at(*p)))
    });
}
