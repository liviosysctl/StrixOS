//! What the phone watches on the desktop while one of its views is open: how busy the desktop
//! is, its desks with their windows, and the macro keys for the window in front. The phone
//! subscribes to a topic and renews that every few seconds; a subscription nobody renews runs
//! out, so a closed app never keeps the desktop working.

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Topic {
    Monitor,
    Desks,
    Macros,
}

/// How busy the desktop is.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct Stats {
    /// Share of all cores that is busy, 0 to 100.
    pub cpu: f32,
    pub cores: u32,
    /// Bytes.
    pub memory_used: u64,
    pub memory_total: u64,
    pub swap_used: u64,
    pub swap_total: u64,
    /// The processor, in degrees Celsius; `None` when the desktop has no sensor for it.
    pub temperature: Option<f32>,
    pub disks: Vec<Disk>,
    /// The processes that take the most of the processor and of the memory, busiest first.
    pub processes: Vec<Process>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Disk {
    /// Where it is mounted, e.g. "/".
    pub mount: String,
    /// Bytes.
    pub used: u64,
    pub total: u64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Process {
    pub pid: u32,
    /// When it started, in ticks since the desktop did: with the pid, exactly this process.
    pub started: u64,
    pub name: String,
    /// Share of one core, so more than 100 on several.
    pub cpu: f32,
    /// Bytes it holds in memory.
    pub memory: u64,
    /// It belongs to the owner of the link, who may end it.
    pub own: bool,
}

/// A desk (a workspace of the compositor) and the windows on it.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Desk {
    /// The number the compositor knows it by.
    pub id: i32,
    /// As the desktop names it, e.g. "Desktop 2".
    pub name: String,
    /// The desk in front.
    pub active: bool,
    pub windows: Vec<Window>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Window {
    /// The compositor's name for it, e.g. "0x55d0c0ffee00".
    pub address: String,
    pub title: String,
    /// The app it belongs to (its class).
    pub app: String,
    /// The window that has the focus.
    pub focused: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "action", rename_all = "snake_case")]
pub enum DeskControl {
    /// Bring a desk to the front.
    Show {
        desk: i32,
    },
    /// Give a window the focus, on whatever desk it is.
    Focus {
        window: String,
    },
    Close {
        window: String,
    },
    /// Move a window to another desk; the desk in front stays.
    Move {
        window: String,
        desk: i32,
    },
}

/// The macro keys for the window in front.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct Macros {
    /// The app of the window in front (its class); empty on an empty desk.
    pub app: String,
    /// The keys of that app first, then the ones for every window.
    pub keys: Vec<MacroKey>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MacroKey {
    /// What the phone sends back to press it.
    pub id: String,
    pub title: String,
    /// Name of its symbol in the design system.
    pub symbol: String,
    /// It is a key of the app in front, not one for every window.
    pub own: bool,
}
