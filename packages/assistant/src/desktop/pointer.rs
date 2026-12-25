//! A click of the staff on Livio's desktop. Hyprland has one pointer, so a click elsewhere has to
//! borrow it: a virtual pointer goes there, presses, and goes back to where Livio's was, all in
//! one stroke that takes a few hundredths of a second. It waits until Livio's own pointer rests, so
//! that it never pulls it out of a movement, and gives up when it does not come to rest.

use std::{
    thread,
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};
use wayland_client::{
    Connection, Dispatch, EventQueue, QueueHandle, delegate_noop,
    globals::{GlobalListContents, registry_queue_init},
    protocol::{
        wl_pointer::{Axis, AxisSource, ButtonState},
        wl_registry,
    },
};
use wayland_protocols_wlr::virtual_pointer::v1::client::{
    zwlr_virtual_pointer_manager_v1::ZwlrVirtualPointerManagerV1,
    zwlr_virtual_pointer_v1::ZwlrVirtualPointerV1,
};

/// The part of the layout all monitors fill together, in layout pixels
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Room {
    pub x: i64,
    pub y: i64,
    pub width: i64,
    pub height: i64,
}

impl Room {
    /// Around the monitors given as (x, y, width, height)
    pub fn around(monitors: &[(i64, i64, i64, i64)]) -> Option<Self> {
        let x = monitors.iter().map(|m| m.0).min()?;
        let y = monitors.iter().map(|m| m.1).min()?;
        let right = monitors.iter().map(|m| m.0 + m.2).max()?;
        let bottom = monitors.iter().map(|m| m.1 + m.3).max()?;
        (right > x && bottom > y).then_some(Self {
            x,
            y,
            width: right - x,
            height: bottom - y,
        })
    }

    pub fn holds(&self, at: (i64, i64)) -> bool {
        (self.x..self.x + self.width).contains(&at.0)
            && (self.y..self.y + self.height).contains(&at.1)
    }
}

/// What the pointer does once it is there
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Stroke {
    Click {
        button: Button,
        times: u8,
    },
    /// In notches of a wheel, down and to the right are positive
    Scroll {
        down: i32,
        right: i32,
    },
    /// Pressed at the point, let go at the other
    Drag {
        to: (i64, i64),
    },
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Button {
    Left,
    Right,
    Middle,
}

impl Button {
    fn code(self) -> u32 {
        // linux/input-event-codes.h
        match self {
            Button::Left => 0x110,
            Button::Right => 0x111,
            Button::Middle => 0x112,
        }
    }
}

pub const STOPPED: &str = "stopped by Livio";

/// How a stroke behaves towards Livio
pub struct Manners<'a> {
    /// Where the pointer is
    pub whereabouts: &'a dyn Fn() -> Option<(i64, i64)>,
    /// Asked all the time while it waits
    pub stop: &'a dyn Fn() -> bool,
    /// Asked once, right before the stroke
    pub ready: &'a dyn Fn() -> Result<(), String>,
}

/// Livio's pointer rests when it has not moved for this long
const REST: Duration = Duration::from_millis(250);
/// How long a stroke waits for that
const PATIENCE: Duration = Duration::from_secs(6);
/// Between two steps of a stroke: a program has to see them one after the other
const STEP: Duration = Duration::from_millis(12);
/// How far a wheel's notch scrolls
const NOTCH: f64 = 15.0;

struct Client;

impl Dispatch<wl_registry::WlRegistry, GlobalListContents> for Client {
    fn event(
        _: &mut Self,
        _: &wl_registry::WlRegistry,
        _: wl_registry::Event,
        _: &GlobalListContents,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}
delegate_noop!(Client: ZwlrVirtualPointerManagerV1);
delegate_noop!(Client: ZwlrVirtualPointerV1);

struct Pointer {
    queue: EventQueue<Client>,
    pointer: ZwlrVirtualPointerV1,
    room: Room,
}

fn now() -> u32 {
    // The protocol wants milliseconds that only have to grow; they may wrap around
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u32)
        .unwrap_or(0)
}

impl Pointer {
    fn open(room: Room) -> Result<Self, String> {
        let connection = Connection::connect_to_env().map_err(|e| format!("no Wayland: {e}"))?;
        let (globals, queue) =
            registry_queue_init::<Client>(&connection).map_err(|e| format!("Wayland: {e}"))?;
        let handle = queue.handle();
        let manager: ZwlrVirtualPointerManagerV1 = globals
            .bind(&handle, 1..=2, ())
            .map_err(|_| "this desktop lends no pointer".to_string())?;
        let pointer = manager.create_virtual_pointer(None, &handle, ());
        Ok(Self {
            queue,
            pointer,
            room,
        })
    }

    /// Everything said so far reaches the compositor before the next step
    fn done(&mut self) -> Result<(), String> {
        self.pointer.frame();
        self.queue
            .roundtrip(&mut Client)
            .map(|_| ())
            .map_err(|e| format!("Wayland: {e}"))
    }

    fn go(&mut self, at: (i64, i64)) -> Result<(), String> {
        let x = (at.0 - self.room.x).clamp(0, self.room.width - 1) as u32;
        let y = (at.1 - self.room.y).clamp(0, self.room.height - 1) as u32;
        self.pointer
            .motion_absolute(now(), x, y, self.room.width as u32, self.room.height as u32);
        self.done()
    }

    fn press(&mut self, button: Button, state: ButtonState) -> Result<(), String> {
        self.pointer.button(now(), button.code(), state);
        self.done()
    }

    fn scroll(&mut self, axis: Axis, notches: i32) -> Result<(), String> {
        for _ in 0..notches.unsigned_abs().min(50) {
            let way = notches.signum();
            self.pointer.axis_source(AxisSource::Wheel);
            self.pointer
                .axis_discrete(now(), axis, NOTCH * f64::from(way), way);
            self.done()?;
            thread::sleep(STEP);
        }
        Ok(())
    }

    fn stroke(&mut self, at: (i64, i64), stroke: Stroke) -> Result<(), String> {
        self.go(at)?;
        thread::sleep(STEP);
        match stroke {
            Stroke::Click { button, times } => {
                for _ in 0..times.clamp(1, 3) {
                    self.press(button, ButtonState::Pressed)?;
                    thread::sleep(STEP);
                    self.press(button, ButtonState::Released)?;
                    thread::sleep(STEP);
                }
                Ok(())
            }
            Stroke::Scroll { down, right } => {
                self.scroll(Axis::VerticalScroll, down)?;
                self.scroll(Axis::HorizontalScroll, right)
            }
            Stroke::Drag { to } => {
                self.press(Button::Left, ButtonState::Pressed)?;
                let moved = self.drag(at, to);
                // Whatever went wrong on the way, the button does not stay down
                self.press(Button::Left, ButtonState::Released)?;
                moved
            }
        }
    }

    fn drag(&mut self, from: (i64, i64), to: (i64, i64)) -> Result<(), String> {
        const PIECES: i64 = 12;
        for i in 1..=PIECES {
            thread::sleep(STEP);
            self.go((
                from.0 + (to.0 - from.0) * i / PIECES,
                from.1 + (to.1 - from.1) * i / PIECES,
            ))?;
        }
        thread::sleep(STEP);
        Ok(())
    }
}

/// Where Livio's pointer is once it rests; `whereabouts` asks the compositor
fn resting(
    whereabouts: &dyn Fn() -> Option<(i64, i64)>,
    stop: &dyn Fn() -> bool,
) -> Result<(i64, i64), String> {
    let until = Instant::now() + PATIENCE;
    let mut last = whereabouts().ok_or("Hyprland did not answer")?;
    let mut since = Instant::now();
    while since.elapsed() < REST {
        if stop() {
            return Err(STOPPED.into());
        }
        if Instant::now() > until {
            return Err("Livio is using the pointer; try again later".into());
        }
        thread::sleep(Duration::from_millis(25));
        let here = whereabouts().ok_or("Hyprland did not answer")?;
        if here != last {
            last = here;
            since = Instant::now();
        }
    }
    Ok(last)
}

/// Puts the pointer back where Livio had it
pub fn put(room: Room, at: (i64, i64)) -> Result<(), String> {
    let mut pointer = Pointer::open(room)?;
    pointer.go(at)?;
    pointer.pointer.destroy();
    pointer.queue.flush().map_err(|e| format!("Wayland: {e}"))
}

/// Does `stroke` at a point of the layout and puts the pointer back where Livio had it
pub fn act(
    room: Room,
    at: (i64, i64),
    stroke: Stroke,
    manners: &Manners,
) -> Result<Duration, String> {
    if !room.holds(at) || matches!(stroke, Stroke::Drag { to } if !room.holds(to)) {
        return Err("that point is on no screen".into());
    }
    let mut pointer = Pointer::open(room)?;
    let home = resting(manners.whereabouts, manners.stop)?;
    (manners.ready)()?;
    let began = Instant::now();
    let did = pointer.stroke(at, stroke);
    pointer.go(home)?;
    pointer.pointer.destroy();
    let _ = pointer.queue.flush();
    did.map(|()| began.elapsed())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::cell::Cell;

    #[test]
    fn the_room_is_around_all_monitors() {
        let room = Room::around(&[(0, 0, 2560, 1440), (-1920, 200, 1920, 1080)]).unwrap();
        assert_eq!(
            room,
            Room {
                x: -1920,
                y: 0,
                width: 4480,
                height: 1440
            }
        );
        assert!(room.holds((-1920, 0)) && !room.holds((2560, 10)));
        assert!(Room::around(&[]).is_none());
    }

    #[test]
    fn it_waits_for_the_pointer_to_rest() {
        let n = Cell::new(0);
        // Moving for the first few looks, then still
        let moving = || {
            n.set(n.get() + 1);
            Some((n.get().min(5), 0))
        };
        assert_eq!(resting(&moving, &|| false).unwrap(), (5, 0));
        assert_eq!(
            resting(&|| Some((1, 1)), &|| true).unwrap_err(),
            "stopped by Livio"
        );
        assert!(resting(&|| None, &|| false).is_err());
    }

    #[test]
    fn a_point_on_no_screen_is_refused() {
        let room = Room {
            x: 0,
            y: 0,
            width: 100,
            height: 100,
        };
        let click = Stroke::Click {
            button: Button::Left,
            times: 1,
        };
        let manners = Manners {
            whereabouts: &|| Some((0, 0)),
            stop: &|| false,
            ready: &|| Err("asked".into()),
        };
        assert!(
            act(room, (100, 5), click, &manners)
                .unwrap_err()
                .contains("no screen")
        );
        assert!(act(room, (5, 5), Stroke::Drag { to: (5, 300) }, &manners).is_err());
    }
}
