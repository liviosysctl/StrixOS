//! The phone as touchpad and keyboard: a virtual pointer (wlr-virtual-pointer-unstable-v1) and
//! a virtual keyboard (virtual-keyboard-unstable-v1) of the compositor, no root and no uinput.
//! The keyboard has the layout of the desktop's own (layout.rs), which the compositor hands to
//! every client of the seat.

use std::io::Write;
use std::os::fd::{AsFd, AsRawFd, FromRawFd, OwnedFd};
use std::sync::{Mutex, mpsc};
use std::time::{Duration, Instant};

use wayland_client::globals::{GlobalListContents, registry_queue_init};
use wayland_client::protocol::wl_keyboard::{self, KeymapFormat, WlKeyboard};
use wayland_client::protocol::wl_pointer::{Axis, AxisSource, ButtonState};
use wayland_client::protocol::wl_registry::WlRegistry;
use wayland_client::protocol::wl_seat::{self, Capability, WlSeat};
use wayland_client::{Connection, Dispatch, EventQueue, Proxy, QueueHandle, WEnum, delegate_noop};
use wayland_protocols_misc::zwp_virtual_keyboard_v1::client::zwp_virtual_keyboard_manager_v1::ZwpVirtualKeyboardManagerV1;
use wayland_protocols_misc::zwp_virtual_keyboard_v1::client::zwp_virtual_keyboard_v1::ZwpVirtualKeyboardV1;
use wayland_protocols_wlr::virtual_pointer::v1::client::zwlr_virtual_pointer_manager_v1::ZwlrVirtualPointerManagerV1;
use wayland_protocols_wlr::virtual_pointer::v1::client::zwlr_virtual_pointer_v1::ZwlrVirtualPointerV1;
use xkbcommon::xkb;

use link::{Key, Modifier, MouseButton};

use crate::layout::{Layout, Stroke, keysym_of_char};

pub enum Action {
    Pointer { dx: f64, dy: f64 },
    Scroll { dx: f64, dy: f64 },
    Button { button: MouseButton, pressed: bool },
    Type(String),
    Key { key: Key, modifiers: Vec<Modifier> },
}

impl From<link::touch::Touch> for Action {
    fn from(touch: link::touch::Touch) -> Self {
        use link::touch::Touch;
        match touch {
            Touch::Move { dx, dy } => Self::Pointer { dx, dy },
            Touch::Scroll { dx, dy } => Self::Scroll { dx, dy },
            Touch::Button { button, pressed } => Self::Button { button, pressed },
        }
    }
}

/// Hands actions to a thread of its own that holds the Wayland connection; it connects on the
/// first action and again after the compositor went away.
pub struct Input {
    tx: mpsc::Sender<Action>,
    /// When the last one came.
    last: Mutex<Option<Instant>>,
}

impl Input {
    pub fn start() -> Self {
        let (tx, rx) = mpsc::channel();
        std::thread::Builder::new()
            .name("input".into())
            .spawn(move || run(&rx))
            .expect("a thread");
        Self {
            tx,
            last: Mutex::new(None),
        }
    }

    pub fn send(&self, action: Action) {
        if let Ok(mut last) = self.last.lock() {
            *last = Some(Instant::now());
        }
        let _ = self.tx.send(action);
    }

    /// How long no phone pressed or moved anything.
    pub fn quiet_for(&self) -> Duration {
        match self.last.lock() {
            Ok(last) => last.map_or(Duration::MAX, |at| at.elapsed()),
            Err(_) => Duration::ZERO,
        }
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

/// What the seat tells: whether it has a keyboard, and that keyboard's keymap when it changes.
#[derive(Default)]
struct State {
    keyboard: bool,
    keymap: Option<String>,
}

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

impl Dispatch<WlSeat, ()> for State {
    fn event(
        state: &mut Self,
        _: &WlSeat,
        event: wl_seat::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let wl_seat::Event::Capabilities {
            capabilities: WEnum::Value(capabilities),
        } = event
        {
            state.keyboard = capabilities.contains(Capability::Keyboard);
        }
    }
}

impl Dispatch<WlKeyboard, ()> for State {
    fn event(
        state: &mut Self,
        _: &WlKeyboard,
        event: wl_keyboard::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let wl_keyboard::Event::Keymap {
            format: WEnum::Value(KeymapFormat::XkbV1),
            fd,
            size,
        } = event
        {
            state.keymap = read_keymap(&fd, size as usize).or(state.keymap.take());
        }
    }
}

/// The text of a keymap a compositor shares: mapped privately, as the protocol asks.
fn read_keymap(fd: &OwnedFd, size: usize) -> Option<String> {
    if size == 0 {
        return None;
    }
    let map = unsafe {
        libc::mmap(
            std::ptr::null_mut(),
            size,
            libc::PROT_READ,
            libc::MAP_PRIVATE,
            fd.as_raw_fd(),
            0,
        )
    };
    if map == libc::MAP_FAILED {
        return None;
    }
    let bytes = unsafe { std::slice::from_raw_parts(map.cast::<u8>(), size) };
    let text = bytes.split(|b| *b == 0).next().unwrap_or_default();
    let text = std::str::from_utf8(text).ok().map(str::to_owned);
    unsafe { libc::munmap(map, size) };
    text
}

delegate_noop!(State: ZwlrVirtualPointerManagerV1);
delegate_noop!(State: ZwlrVirtualPointerV1);
delegate_noop!(State: ZwpVirtualKeyboardManagerV1);
delegate_noop!(State: ZwpVirtualKeyboardV1);

type Error = Box<dyn std::error::Error>;

struct Devices {
    conn: Connection,
    queue: EventQueue<State>,
    state: State,
    pointer: ZwlrVirtualPointerV1,
    keyboard: ZwpVirtualKeyboardV1,
    layout: Layout,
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
        let mut state = State::default();
        let seat: WlSeat = globals.bind(&qh, 1..=9, ())?;
        let pointers: ZwlrVirtualPointerManagerV1 = globals.bind(&qh, 1..=2, ())?;
        let keyboards: ZwpVirtualKeyboardManagerV1 = globals.bind(&qh, 1..=1, ())?;
        queue.roundtrip(&mut state)?;
        // the keymap of the desktop's keyboard, before a keyboard of ours joins the seat
        if state.keyboard {
            seat.get_keyboard(&qh, ());
            queue.roundtrip(&mut state)?;
        }
        let layout = state
            .keymap
            .take()
            .and_then(Layout::new)
            .or_else(Layout::fallback)
            .ok_or("no keyboard layout")?;
        let pointer = pointers.create_virtual_pointer(Some(&seat), &qh, ());
        let keyboard = keyboards.create_virtual_keyboard(&seat, &qh, ());
        let mut devices = Self {
            conn,
            queue,
            state,
            pointer,
            keyboard,
            layout,
            start: Instant::now(),
        };
        devices.upload()?;
        // a seat that only now got a keyboard has more to tell
        if !devices.state.keyboard {
            devices.queue.roundtrip(&mut devices.state)?;
            if devices.state.keyboard {
                seat.get_keyboard(&qh, ());
            }
        }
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
                self.follow()?;
                for c in text.chars() {
                    if c.is_control() && c != '\n' && c != '\t' {
                        continue;
                    }
                    self.tap(keysym_of_char(c), 0)?;
                }
            }
            Action::Key { key, modifiers } => {
                self.follow()?;
                let mods = self.layout.mods;
                let held = modifiers.iter().fold(0, |held, modifier| {
                    held | match modifier {
                        Modifier::Shift => mods.shift,
                        Modifier::Ctrl => mods.ctrl,
                        Modifier::Alt => mods.alt,
                        Modifier::Super => mods.logo,
                    }
                });
                self.tap(keysym_of_key(&key), held)?;
            }
        }
        self.conn.flush()?;
        Ok(())
    }

    /// Takes over the desktop's layout when it changed (another language was chosen).
    fn follow(&mut self) -> Result<(), Error> {
        self.queue.roundtrip(&mut self.state)?;
        let Some(text) = self.state.keymap.take() else {
            return Ok(());
        };
        if self.layout.is(&text) {
            return Ok(());
        }
        if let Some(layout) = Layout::new(text) {
            self.layout = layout;
            self.upload()?;
        }
        Ok(())
    }

    /// Presses and releases the key that types `sym`, with the modifiers in `held` held too.
    /// A character no key can take is left out.
    fn tap(&mut self, sym: xkb::Keysym, held: u32) -> Result<(), Error> {
        let Some((Stroke { code, mods }, changed)) = self.layout.stroke(sym) else {
            return Ok(());
        };
        if changed {
            self.upload()?;
        }
        let mods = mods | held;
        if mods != 0 {
            self.keyboard.modifiers(mods, 0, 0, 0);
        }
        // the protocol counts evdev codes, eight below the codes of the keymap
        self.keyboard.key(self.time(), code - 8, 1);
        self.keyboard.key(self.time(), code - 8, 0);
        if mods != 0 {
            self.keyboard.modifiers(0, 0, 0, 0);
        }
        self.conn.flush()?;
        std::thread::sleep(Duration::from_millis(2));
        Ok(())
    }

    fn upload(&mut self) -> Result<(), Error> {
        let text = self.layout.text();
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
        self.queue.roundtrip(&mut self.state)?;
        Ok(())
    }
}

fn keysym_of_key(key: &Key) -> xkb::Keysym {
    match key {
        Key::Enter => xkb::Keysym::Return,
        Key::Backspace => xkb::Keysym::BackSpace,
        Key::Delete => xkb::Keysym::Delete,
        Key::Tab => xkb::Keysym::Tab,
        Key::Escape => xkb::Keysym::Escape,
        Key::Space => xkb::Keysym::space,
        Key::Up => xkb::Keysym::Up,
        Key::Down => xkb::Keysym::Down,
        Key::Left => xkb::Keysym::Left,
        Key::Right => xkb::Keysym::Right,
        Key::Home => xkb::Keysym::Home,
        Key::End => xkb::Keysym::End,
        Key::PageUp => xkb::Keysym::Page_Up,
        Key::PageDown => xkb::Keysym::Page_Down,
        Key::F(n) => xkb::Keysym::new(xkb::Keysym::F1.raw() + u32::from((*n).clamp(1, 12)) - 1),
        Key::Char(c) => keysym_of_char(c.to_ascii_lowercase()),
    }
}
