//! The touchpad of the phone, live (feature "touch"). What the finger moves, scrolls and presses
//! travels in QUIC datagrams instead of on the message stream: a datagram is sent once and
//! never waits for one that went missing, so the pointer follows as soon as a packet arrives.
//!
//! The phone numbers each step of the finger. Every datagram carries the newest step and the
//! ones just before it ([`REDUNDANCY`] in all): a lost datagram costs nothing while one of the
//! next arrives. The desktop takes every step once and in order, and drops what is older than
//! what it already has. A step tells which buttons are held after it, not that one was pressed:
//! a datagram that never arrives cannot leave a button held. When the finger stops, the phone
//! sends its last datagram again after the times in [`TAIL`], so the end of a gesture arrives
//! too.
//!
//! A datagram: version (1 byte), the number of its newest step (u32), how many steps it holds
//! (1 byte), then the steps newest first: dx, dy, sx, sy (f32 each) and the buttons (1 byte).
//! Little-endian throughout.

use std::collections::VecDeque;
use std::time::Duration;

use crate::MouseButton;

/// Steps in a datagram: the newest and the two before it.
pub const REDUNDANCY: usize = 3;

/// When the last datagram goes once more after the finger stopped, counted from the step.
pub const TAIL: [Duration; 2] = [Duration::from_millis(4), Duration::from_millis(24)];

const VERSION: u8 = 1;
const HEAD: usize = 6;
const STEP: usize = 17;
/// Larger than any finger moves in one step; what is beyond it is a broken peer.
const MOST: f32 = 10_000.0;

/// Buttons held, as bits of [`Step::buttons`].
pub const LEFT: u8 = 1;
pub const RIGHT: u8 = 2;
pub const MIDDLE: u8 = 4;

/// One step of the finger: how far the pointer moves and how much it scrolls, in pixels, and
/// which buttons are held once it is done.
#[derive(Debug, Clone, Copy, Default, PartialEq)]
pub struct Step {
    pub dx: f32,
    pub dy: f32,
    pub sx: f32,
    pub sy: f32,
    pub buttons: u8,
}

/// A datagram without steps. The desktop takes nothing from it but acknowledges it: while the
/// touchpad is open, the phone sends one now and then, so that the round trip it shows is fresh
/// and the way to the desktop stays awake.
pub fn ping() -> Vec<u8> {
    let mut out = vec![VERSION];
    out.extend_from_slice(&0u32.to_le_bytes());
    out.push(0);
    out
}

/// The phone's side: numbers the steps and packs them into datagrams.
#[derive(Debug, Default)]
pub struct Steps {
    newest: u32,
    /// Newest first, at most [`REDUNDANCY`]
    recent: VecDeque<Step>,
}

impl Steps {
    /// The datagram that carries `step`.
    pub fn push(&mut self, step: Step) -> Vec<u8> {
        self.newest = self.newest.wrapping_add(1);
        self.recent.push_front(step);
        self.recent.truncate(REDUNDANCY);
        self.datagram()
    }

    /// The last datagram once more, for the end of a gesture; `None` before the first step.
    pub fn again(&self) -> Option<Vec<u8>> {
        (!self.recent.is_empty()).then(|| self.datagram())
    }

    fn datagram(&self) -> Vec<u8> {
        let mut out = Vec::with_capacity(HEAD + STEP * self.recent.len());
        out.push(VERSION);
        out.extend_from_slice(&self.newest.to_le_bytes());
        out.push(self.recent.len() as u8);
        for step in &self.recent {
            for value in [step.dx, step.dy, step.sx, step.sy] {
                out.extend_from_slice(&value.to_le_bytes());
            }
            out.push(step.buttons);
        }
        out
    }
}

/// What the desktop does for a step, in this order.
#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Touch {
    Move { dx: f64, dy: f64 },
    Scroll { dx: f64, dy: f64 },
    Button { button: MouseButton, pressed: bool },
}

/// The desktop's side, one per connection: takes each step once and in order.
#[derive(Debug, Default)]
pub struct Applied {
    /// The number of the newest step taken; none before the first
    last: Option<u32>,
    buttons: u8,
}

impl Applied {
    /// What to do for the steps in `datagram` that are new. A datagram this version cannot read
    /// gives nothing.
    pub fn take(&mut self, datagram: &[u8]) -> Vec<Touch> {
        let Some((newest, steps)) = read(datagram) else {
            return Vec::new();
        };
        let mut out = Vec::new();
        // the steps come newest first; the oldest of them that is new goes first
        for (age, step) in steps.iter().enumerate().rev() {
            let number = newest.wrapping_sub(age as u32);
            if self.last.is_some_and(|last| !is_after(number, last)) {
                continue;
            }
            self.last = Some(number);
            self.apply(step, &mut out);
        }
        out
    }

    /// Releases what is still held: the phone went while the finger was down.
    pub fn release(&mut self) -> Vec<Touch> {
        let mut out = Vec::new();
        self.press(0, &mut out);
        out
    }

    fn apply(&mut self, step: &Step, out: &mut Vec<Touch>) {
        if step.dx != 0.0 || step.dy != 0.0 {
            out.push(Touch::Move {
                dx: f64::from(step.dx),
                dy: f64::from(step.dy),
            });
        }
        if step.sx != 0.0 || step.sy != 0.0 {
            out.push(Touch::Scroll {
                dx: f64::from(step.sx),
                dy: f64::from(step.sy),
            });
        }
        self.press(step.buttons, out);
    }

    fn press(&mut self, buttons: u8, out: &mut Vec<Touch>) {
        for (bit, button) in [
            (LEFT, MouseButton::Left),
            (RIGHT, MouseButton::Right),
            (MIDDLE, MouseButton::Middle),
        ] {
            let held = buttons & bit != 0;
            if held != (self.buttons & bit != 0) {
                out.push(Touch::Button {
                    button,
                    pressed: held,
                });
            }
        }
        self.buttons = buttons & (LEFT | RIGHT | MIDDLE);
    }
}

/// Whether step `a` comes after step `b`; the numbers wrap around.
fn is_after(a: u32, b: u32) -> bool {
    (a.wrapping_sub(b) as i32) > 0
}

fn read(datagram: &[u8]) -> Option<(u32, Vec<Step>)> {
    let (head, body) = datagram.split_at_checked(HEAD)?;
    if head[0] != VERSION {
        return None;
    }
    let newest = u32::from_le_bytes(head[1..5].try_into().ok()?);
    let count = usize::from(head[5]);
    if count == 0 || body.len() != count * STEP {
        return None;
    }
    let value = |bytes: &[u8]| {
        let v = f32::from_le_bytes(bytes.try_into().expect("four bytes"));
        if v.is_finite() {
            v.clamp(-MOST, MOST)
        } else {
            0.0
        }
    };
    let steps = body
        .chunks_exact(STEP)
        .map(|s| Step {
            dx: value(&s[0..4]),
            dy: value(&s[4..8]),
            sx: value(&s[8..12]),
            sy: value(&s[12..16]),
            buttons: s[16],
        })
        .collect();
    Some((newest, steps))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn moved(dx: f32) -> Step {
        Step {
            dx,
            ..Step::default()
        }
    }

    fn moves(touches: &[Touch]) -> Vec<f64> {
        touches
            .iter()
            .filter_map(|t| match t {
                Touch::Move { dx, .. } => Some(*dx),
                _ => None,
            })
            .collect()
    }

    #[test]
    fn every_step_arrives_once_and_in_order() {
        let (mut steps, mut applied) = (Steps::default(), Applied::default());
        let mut got = Vec::new();
        for i in 1..=5 {
            got.extend(applied.take(&steps.push(moved(i as f32))));
        }
        assert_eq!(moves(&got), [1.0, 2.0, 3.0, 4.0, 5.0]);
        // the tail repeats nothing
        assert!(applied.take(&steps.again().unwrap()).is_empty());
    }

    #[test]
    fn two_lost_datagrams_cost_nothing() {
        let (mut steps, mut applied) = (Steps::default(), Applied::default());
        let mut got = applied.take(&steps.push(moved(1.0)));
        steps.push(moved(2.0));
        steps.push(moved(3.0));
        got.extend(applied.take(&steps.push(moved(4.0))));
        assert_eq!(moves(&got), [1.0, 2.0, 3.0, 4.0]);
    }

    #[test]
    fn a_late_datagram_is_dropped() {
        let (mut steps, mut applied) = (Steps::default(), Applied::default());
        let first = steps.push(moved(1.0));
        let second = steps.push(moved(2.0));
        assert_eq!(moves(&applied.take(&second)), [1.0, 2.0]);
        assert!(applied.take(&first).is_empty());
    }

    #[test]
    fn buttons_follow_the_state_and_a_click_survives_a_loss() {
        let (mut steps, mut applied) = (Steps::default(), Applied::default());
        let press = Step {
            buttons: LEFT,
            ..Step::default()
        };
        steps.push(press);
        // the press was lost, the release brings it along
        let got = applied.take(&steps.push(Step::default()));
        assert_eq!(
            got,
            [
                Touch::Button {
                    button: MouseButton::Left,
                    pressed: true
                },
                Touch::Button {
                    button: MouseButton::Left,
                    pressed: false
                },
            ]
        );
    }

    #[test]
    fn a_held_button_is_let_go_when_the_phone_goes() {
        let (mut steps, mut applied) = (Steps::default(), Applied::default());
        applied.take(&steps.push(Step {
            dx: 3.0,
            buttons: LEFT,
            ..Step::default()
        }));
        assert_eq!(
            applied.release(),
            [Touch::Button {
                button: MouseButton::Left,
                pressed: false
            }]
        );
        assert!(applied.release().is_empty());
    }

    #[test]
    fn numbers_wrap_around() {
        let mut steps = Steps {
            newest: u32::MAX - 1,
            ..Steps::default()
        };
        let mut applied = Applied::default();
        let mut got = Vec::new();
        for i in 1..=4 {
            got.extend(applied.take(&steps.push(moved(i as f32))));
        }
        assert_eq!(moves(&got), [1.0, 2.0, 3.0, 4.0]);
    }

    #[test]
    fn what_cannot_be_read_does_nothing() {
        let mut applied = Applied::default();
        assert!(applied.take(&[]).is_empty());
        assert!(applied.take(&ping()).is_empty());
        assert!(applied.take(&[2, 1, 0, 0, 0, 1]).is_empty());
        let mut broken = Steps::default().push(moved(f32::NAN));
        assert!(applied.take(&broken).is_empty());
        broken.pop();
        assert!(applied.take(&broken).is_empty());
    }
}
