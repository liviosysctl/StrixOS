//! The phone as touchpad and keyboard: a virtual pointer (wlr-virtual-pointer-unstable-v1) and
//! a virtual keyboard (virtual-keyboard-unstable-v1) of the compositor, no root and no uinput.
//! The keyboard brings its own keymap holding exactly the keys that were typed, so every
//! character arrives as it was typed, whatever the layout of the real keyboard.

use std::collections::HashMap;
use std::io::Write;
use std::os::fd::{AsFd, FromRawFd, OwnedFd};
use std::sync::mpsc;
use std::time::{Duration, Instant};

use wayland_client::globals::{GlobalListContents, registry_queue_init};
use wayland_client::protocol::wl_pointer::{Axis, AxisSource, ButtonState};
use wayland_client::protocol::wl_registry::WlRegistry;
use wayland_client::protocol::wl_seat::WlSeat;
use wayland_client::{Connection, Dispatch, EventQueue, Proxy, QueueHandle, delegate_noop};
use wayland_protocols_misc::zwp_virtual_keyboard_v1::client::zwp_virtual_keyboard_manager_v1::ZwpVirtualKeyboardManagerV1;
use wayland_protocols_misc::zwp_virtual_keyboard_v1::client::zwp_virtual_keyboard_v1::ZwpVirtualKeyboardV1;
use wayland_protocols_wlr::virtual_pointer::v1::client::zwlr_virtual_pointer_manager_v1::ZwlrVirtualPointerManagerV1;
use wayland_protocols_wlr::virtual_pointer::v1::client::zwlr_virtual_pointer_v1::ZwlrVirtualPointerV1;

use link::{Key, Modifier, MouseButton};

pub enum Action {
    Pointer { dx: f64, dy: f64 },
    Scroll { dx: f64, dy: f64 },
    Button { button: MouseButton, pressed: bool },
    Type(String),
    Key { key: Key, modifiers: Vec<Modifier> },
}

/// Hands actions to a thread of its own that holds the Wayland connection; it connects on the
/// first action and again after the compositor went away.
pub struct Input {
    tx: mpsc::Sender<Action>,
}

impl Input {
    pub fn start() -> Self {
        let (tx, rx) = mpsc::channel();
        std::thread::Builder::new()
            .name("input".into())
            .spawn(move || run(&rx))
            .expect("a thread");
        Self { tx }
    }

    pub fn send(&self, action: Action) {
        let _ = self.tx.send(action);
    }
}

fn run(rx: &mpsc::Receiver<Action>) {
    while let Ok(first) = rx.recv() {
        let mut devices = match Devices::connect() {
            Ok(devices) => devices,
            Err(e) => {
                eprintln!("no virtual input: {e}");
                continue;
            }
        };
        let mut next = Some(first);
        while let Some(action) = next.take() {
            if let Err(e) = devices.apply(action) {
                eprintln!("virtual input lost: {e}");
                break;
            }
            next = rx.recv().ok();
        }
    }
}

struct State;

impl Dispatch<WlRegistry, GlobalListContents> for State {
    fn event(
        _: &mut Self,
        _: &WlRegistry,
        _: <WlRegistry as Proxy>::Event,
        _: &GlobalListContents,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

delegate_noop!(State: ignore WlSeat);
delegate_noop!(State: ZwlrVirtualPointerManagerV1);
delegate_noop!(State: ZwlrVirtualPointerV1);
delegate_noop!(State: ZwpVirtualKeyboardManagerV1);
delegate_noop!(State: ZwpVirtualKeyboardV1);

type Error = Box<dyn std::error::Error>;

struct Devices {
    conn: Connection,
    queue: EventQueue<State>,
    pointer: ZwlrVirtualPointerV1,
    keyboard: ZwpVirtualKeyboardV1,
    keymap: Keymap,
    start: Instant,
}

const BTN_LEFT: u32 = 0x110;
const BTN_RIGHT: u32 = 0x111;
const BTN_MIDDLE: u32 = 0x112;

impl Devices {
    fn connect() -> Result<Self, Error> {
        let conn = Connection::connect_to_env()?;
        let (globals, mut queue) = registry_queue_init::<State>(&conn)?;
        let qh = queue.handle();
        let seat: WlSeat = globals.bind(&qh, 1..=9, ())?;
        let pointers: ZwlrVirtualPointerManagerV1 = globals.bind(&qh, 1..=2, ())?;
        let keyboards: ZwpVirtualKeyboardManagerV1 = globals.bind(&qh, 1..=1, ())?;
        let pointer = pointers.create_virtual_pointer(Some(&seat), &qh, ());
        let keyboard = keyboards.create_virtual_keyboard(&seat, &qh, ());
        let mut devices = Self {
            conn,
            queue: {
                queue.roundtrip(&mut State)?;
                queue
            },
            pointer,
            keyboard,
            keymap: Keymap::default(),
            start: Instant::now(),
        };
        devices.upload()?;
        Ok(devices)
    }

    fn time(&self) -> u32 {
        (self.start.elapsed().as_millis() & 0xffff_ffff) as u32
    }

    fn apply(&mut self, action: Action) -> Result<(), Error> {
        let t = self.time();
        match action {
            Action::Pointer { dx, dy } => {
                self.pointer.motion(t, dx, dy);
                self.pointer.frame();
            }
            Action::Scroll { dx, dy } => {
                if self.pointer.version() >= 2 {
                    self.pointer.axis_source(AxisSource::Finger);
                }
                if dy != 0.0 {
                    self.pointer.axis(t, Axis::VerticalScroll, dy);
                }
                if dx != 0.0 {
                    self.pointer.axis(t, Axis::HorizontalScroll, dx);
                }
                self.pointer.frame();
            }
            Action::Button { button, pressed } => {
                let code = match button {
                    MouseButton::Left => BTN_LEFT,
                    MouseButton::Right => BTN_RIGHT,
                    MouseButton::Middle => BTN_MIDDLE,
                };
                let state = if pressed {
                    ButtonState::Pressed
                } else {
                    ButtonState::Released
                };
                self.pointer.button(t, code, state);
                self.pointer.frame();
            }
            Action::Type(text) => {
                for c in text.chars() {
                    let name = match c {
                        '\n' => "Return".to_owned(),
                        '\t' => "Tab".to_owned(),
                        c if c.is_control() => continue,
                        c => keysym_of_char(c),
                    };
                    self.tap(&name, 0)?;
                }
            }
            Action::Key { key, modifiers } => {
                let mask = modifiers.iter().fold(0u32, |m, x| {
                    m | match x {
                        Modifier::Shift => 1,
                        Modifier::Ctrl => 4,
                        Modifier::Alt => 8,
                        Modifier::Super => 64,
                    }
                });
                self.tap(&keysym_of_key(&key), mask)?;
            }
        }
        self.conn.flush()?;
        Ok(())
    }

    /// Presses and releases the key that carries `keysym`, with the modifiers in `mask` held.
    fn tap(&mut self, keysym: &str, mask: u32) -> Result<(), Error> {
        let (code, changed) = self.keymap.code(keysym);
        if changed {
            self.upload()?;
        }
        if mask != 0 {
            self.keyboard.modifiers(mask, 0, 0, 0);
        }
        // the protocol counts evdev codes, eight below the codes of the keymap
        self.keyboard.key(self.time(), code - 8, 1);
        self.keyboard.key(self.time(), code - 8, 0);
        if mask != 0 {
            self.keyboard.modifiers(0, 0, 0, 0);
        }
        self.conn.flush()?;
        std::thread::sleep(Duration::from_millis(2));
        Ok(())
    }

    fn upload(&mut self) -> Result<(), Error> {
        let text = self.keymap.text();
        let fd = unsafe { libc::memfd_create(c"keymap".as_ptr(), libc::MFD_CLOEXEC) };
        if fd < 0 {
            return Err(std::io::Error::last_os_error().into());
        }
        let fd = unsafe { OwnedFd::from_raw_fd(fd) };
        let mut file = std::fs::File::from(fd);
        file.write_all(text.as_bytes())?;
        file.write_all(&[0])?;
        let size = u32::try_from(text.len() + 1)?;
        // format 1: XKB_V1
        self.keyboard.keymap(1, file.as_fd(), size);
        self.queue.roundtrip(&mut State)?;
        Ok(())
    }
}

/// Codes 9 to 255 handed out to keysyms as they are needed.
#[derive(Default)]
struct Keymap {
    codes: HashMap<String, u32>,
}

impl Keymap {
    /// The code of `keysym` and whether the keymap had to grow for it.
    fn code(&mut self, keysym: &str) -> (u32, bool) {
        if let Some(code) = self.codes.get(keysym) {
            return (*code, false);
        }
        if self.codes.len() >= 247 {
            self.codes.clear();
        }
        let code = 9 + self.codes.len() as u32;
        self.codes.insert(keysym.to_owned(), code);
        (code, true)
    }

    fn text(&self) -> String {
        let mut keys: Vec<(&String, &u32)> = self.codes.iter().collect();
        keys.sort_by_key(|(_, code)| **code);
        let mut codes = String::new();
        let mut symbols = String::new();
        for (keysym, code) in keys {
            codes.push_str(&format!("<K{code}> = {code};\n"));
            symbols.push_str(&format!("key <K{code}> {{ [ {keysym} ] }};\n"));
        }
        format!(
            "xkb_keymap {{\n\
             xkb_keycodes \"link\" {{ minimum = 8; maximum = 255;\n{codes}}};\n\
             xkb_types \"link\" {{ include \"complete\" }};\n\
             xkb_compatibility \"link\" {{ include \"complete\" }};\n\
             xkb_symbols \"link\" {{\n{symbols}}};\n\
             }};\n"
        )
    }
}

fn keysym_of_char(c: char) -> String {
    match c {
        ' ' => "space".into(),
        c if c.is_ascii_alphanumeric() => c.to_string(),
        c => format!("U{:04X}", c as u32),
    }
}

fn keysym_of_key(key: &Key) -> String {
    match key {
        Key::Enter => "Return".into(),
        Key::Backspace => "BackSpace".into(),
        Key::Delete => "Delete".into(),
        Key::Tab => "Tab".into(),
        Key::Escape => "Escape".into(),
        Key::Space => "space".into(),
        Key::Up => "Up".into(),
        Key::Down => "Down".into(),
        Key::Left => "Left".into(),
        Key::Right => "Right".into(),
        Key::Home => "Home".into(),
        Key::End => "End".into(),
        Key::PageUp => "Prior".into(),
        Key::PageDown => "Next".into(),
        Key::F(n) => format!("F{}", (*n).clamp(1, 12)),
        Key::Char(c) if c.is_ascii_alphanumeric() => c.to_ascii_lowercase().to_string(),
        Key::Char(c) => keysym_of_char(*c),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keymap_grows_and_names_unicode() {
        let mut keymap = Keymap::default();
        assert_eq!(keymap.code("a"), (9, true));
        assert_eq!(keymap.code("a"), (9, false));
        assert_eq!(keysym_of_char('ä'), "U00E4");
        assert_eq!(keysym_of_key(&Key::Char('C')), "c");
        let text = keymap.text();
        assert!(text.contains("<K9> = 9;") && text.contains("key <K9> { [ a ] };"));
    }
}
