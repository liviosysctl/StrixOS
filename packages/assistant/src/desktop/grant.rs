//! Livio's yes to one task on the desktop. The staff service keeps it too, and both have to
//! agree: what is refused here is refused whatever the service says.

use super::hyprland::{self, Window};
use serde_json::Value;
use std::{
    collections::{HashMap, HashSet},
    fs,
    sync::{
        Mutex,
        atomic::{AtomicBool, Ordering},
    },
    time::{Duration, Instant},
};

/// The longest a yes is good for
const LONGEST: Duration = Duration::from_secs(600);
const ENDED: &str = "the yes for this task has ended; ask for a new one with desktop_task";

/// Windows nobody but Livio touches: the shell itself with the chat, what keeps passwords, and
/// what asks for one. Parts of the class, in small letters.
const PRIVATE: [&str; 14] = [
    "org.quickshell",
    "proton-pass",
    "proton pass",
    "protonpass",
    "bitwarden",
    "1password",
    "keepass",
    "seahorse",
    "gcr-prompter",
    "pinentry",
    "polkit",
    "ksecretd",
    "kwallet",
    "authenticat",
];

/// Surfaces of the shell that take the keyboard or the pointer while they are there
const OVER: [&str; 11] = [
    "strix-aperture",
    "strix-authenticate",
    "strix-capture",
    "strix-cheatsheet",
    "strix-clipboard",
    "strix-news",
    "strix-overview",
    "strix-search",
    "strix-switcher",
    "strix-theme-picker",
    "strix-welcome",
];

/// What a task opened: the program, and the windows there were before
struct Opened {
    pid: u32,
    before: HashSet<String>,
}

pub struct Grant {
    pub who: String,
    pub goal: String,
    /// Window classes, or commands it will open
    apps: Vec<String>,
    opened: Mutex<Vec<Opened>>,
    /// How large the last picture of a window was: its points are given in the pixels of that
    seen: Mutex<HashMap<String, (i64, i64)>>,
    until: Instant,
    over: AtomicBool,
}

impl Grant {
    /// From the call `desktop_task` Livio said yes to
    pub fn new(who: &str, input: &Value) -> Result<Self, String> {
        let apps: Vec<String> = input["apps"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|a| a.as_str().map(|a| program(a).to_lowercase()))
            .filter(|a| !a.is_empty())
            .collect();
        if apps.is_empty() {
            return Err("the task names no program it is about".into());
        }
        Ok(Self {
            who: who.into(),
            goal: input["goal"].as_str().unwrap_or("").trim().into(),
            apps,
            opened: Mutex::default(),
            seen: Mutex::default(),
            until: Instant::now() + LONGEST,
            over: AtomicBool::new(false),
        })
    }

    pub fn end(&self) {
        self.over.store(true, Ordering::Relaxed);
    }

    /// It was ended, or its time ran out: asked between two strokes
    pub fn ended(&self) -> bool {
        self.over.load(Ordering::Relaxed) || Instant::now() > self.until
    }

    /// Whether anything may be done now
    pub fn holds(&self) -> Result<(), String> {
        if self.ended() {
            return Err(ENDED.into());
        }
        if hyprland::locked() {
            self.end();
            return Err("the screen is locked, and with that the task has ended".into());
        }
        Ok(())
    }

    /// Nothing of the shell takes the keyboard or lies over the windows
    pub fn unobstructed(&self) -> Result<(), String> {
        let layers = hyprland::layers();
        if layers.iter().any(|l| l.name == "strix-authenticate") {
            return Err("the desktop asks Livio for the password; wait until that is over".into());
        }
        if layers.iter().any(|l| OVER.contains(&l.name.as_str())) {
            return Err(
                "Livio is using a panel of Strix that lies over the windows; try again later"
                    .into(),
            );
        }
        Ok(())
    }

    /// The window of a call, when this task may touch it
    pub fn window(&self, input: &Value) -> Result<Window, String> {
        let address = hyprland::address(input)?;
        let all = hyprland::windows()?;
        let window = all.into_iter().find(|w| w.address == address);
        let window = window.ok_or("that window is not there any more")?;
        self.allows(&window)?;
        Ok(window)
    }

    fn allows(&self, w: &Window) -> Result<(), String> {
        if private(&w.class) {
            return Err(format!("{} is Livio's alone", named(w)));
        }
        if self.apps.iter().any(|a| is(a, &w.class)) || self.opened_it(w) {
            return Ok(());
        }
        Err(format!(
            "{} is not part of this task, which is about {}",
            named(w),
            self.apps.join(", ")
        ))
    }

    fn opened_it(&self, w: &Window) -> bool {
        let opened = self.opened.lock().unwrap_or_else(|b| b.into_inner());
        opened
            .iter()
            .any(|o| !o.before.contains(&w.address) && descends(w.pid, o.pid))
    }

    /// Whether the task may start this program
    pub fn may_open(&self, command: &str) -> Result<(), String> {
        // A program is what the name finds on this computer: a file somewhere may be called like it
        if command
            .split_whitespace()
            .next()
            .is_some_and(|c| c.contains('/'))
        {
            return Err("name the program without a path".into());
        }
        let name = program(command).to_lowercase();
        if private(&name) {
            return Err(format!("{name} is Livio's alone"));
        }
        if self.apps.iter().any(|a| *a == name || is(&name, a)) {
            return Ok(());
        }
        Err(format!(
            "{name} is not part of this task, which is about {}",
            self.apps.join(", ")
        ))
    }

    pub fn opens(&self, pid: u32, before: HashSet<String>) {
        if let Ok(mut opened) = self.opened.lock() {
            opened.push(Opened { pid, before });
        }
    }

    pub fn saw(&self, address: &str, size: (i64, i64)) {
        if let Ok(mut seen) = self.seen.lock() {
            seen.insert(address.into(), size);
        }
    }

    /// A point of the last picture of a window, on the desktop
    pub fn place(&self, w: &Window, x: &Value, y: &Value) -> Result<(i64, i64), String> {
        let seen = self.seen.lock().map_err(|_| "broken lock")?;
        let (pw, ph) = seen
            .get(&w.address)
            .ok_or("look at the window with desktop_see first")?;
        let (x, y) = (x.as_f64(), y.as_f64());
        let (x, y) = x.zip(y).ok_or("a point needs x and y")?;
        if x < 0.0 || y < 0.0 || x >= *pw as f64 || y >= *ph as f64 {
            return Err(format!(
                "the picture is {pw} by {ph}, and that point is outside"
            ));
        }
        Ok((
            w.at.0 + (x * w.size.0 as f64 / *pw as f64) as i64,
            w.at.1 + (y * w.size.1 as f64 / *ph as f64) as i64,
        ))
    }
}

/// The name of the program in a command line
fn program(command: &str) -> &str {
    let first = command.split_whitespace().next().unwrap_or("");
    first.rsplit('/').next().unwrap_or(first)
}

/// Whether a class belongs to a program: "nautilus" is "org.gnome.Nautilus"
fn is(app: &str, class: &str) -> bool {
    let class = class.to_lowercase();
    class == app || class.rsplit('.').next() == Some(app)
}

fn private(class: &str) -> bool {
    let class = class.to_lowercase();
    PRIVATE.iter().any(|p| class.contains(p))
}

fn named(w: &Window) -> &str {
    if w.class.is_empty() {
        "that window"
    } else {
        &w.class
    }
}

/// Whether a process is this one or was started by it
fn descends(mut pid: u32, from: u32) -> bool {
    for _ in 0..32 {
        if pid == from {
            return true;
        }
        let stat = fs::read_to_string(format!("/proc/{pid}/stat")).unwrap_or_default();
        // The name stands in brackets and may hold anything; the parent is the second after it
        let parent = stat
            .rsplit_once(')')
            .and_then(|(_, rest)| rest.split_whitespace().nth(1)?.parse().ok());
        match parent {
            Some(p) if p > 1 => pid = p,
            _ => return false,
        }
    }
    false
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn grant() -> Grant {
        let task = json!({ "goal": "Fill in the form", "apps": ["zen", "/usr/bin/nautilus ~"] });
        Grant::new("glados", &task).unwrap()
    }

    fn window(class: &str) -> Window {
        Window {
            address: "0x1".into(),
            class: class.into(),
            at: (100, 50),
            size: (1000, 800),
            ..Window::default()
        }
    }

    #[test]
    fn only_the_programs_of_the_task() {
        let g = grant();
        for class in ["zen", "Zen", "org.gnome.Nautilus"] {
            assert!(g.allows(&window(class)).is_ok(), "{class}");
        }
        for class in ["com.mitchellh.ghostty", "zenity", "", "zen.evil"] {
            let said = g.allows(&window(class)).unwrap_err();
            assert!(said.contains("not part of this task"), "{said}");
        }
        assert!(g.may_open("nautilus /tmp").is_ok() && g.may_open("zen").is_ok());
        assert!(g.may_open("ghostty").is_err() && g.may_open("").is_err());
        for path in ["/tmp/zen", "./zen", "../bin/nautilus /tmp"] {
            assert!(
                g.may_open(path).unwrap_err().contains("without a path"),
                "{path}"
            );
        }
        assert!(Grant::new("glados", &json!({ "goal": "x", "apps": [] })).is_err());
    }

    #[test]
    fn some_windows_are_never_touched() {
        let all = json!({ "apps": ["org.quickshell", "proton-pass", "org.keepassxc.KeePassXC", "pinentry-qt"] });
        let g = Grant::new("glados", &all).unwrap();
        for class in [
            "org.quickshell",
            "Proton-Pass",
            "org.keepassxc.KeePassXC",
            "pinentry-qt",
        ] {
            let said = g.allows(&window(class)).unwrap_err();
            assert!(said.ends_with("Livio's alone"), "{said}");
        }
        assert!(g.may_open("proton-pass").is_err());
    }

    #[test]
    fn a_window_it_opened_is_its_own() {
        let g = grant();
        let mut w = window("some-dialog");
        w.pid = std::process::id();
        assert!(g.allows(&w).is_err());
        // Its own process stands for the program that was opened
        g.opens(std::process::id(), HashSet::from(["0x9".to_string()]));
        assert!(g.allows(&w).is_ok());
        // One that was there before is not
        w.address = "0x9".into();
        assert!(g.allows(&w).is_err());
        w.address = "0x2".into();
        w.pid = 1;
        assert!(g.allows(&w).is_err());
    }

    #[test]
    fn a_point_of_the_picture_on_the_desktop() {
        let g = grant();
        let w = window("zen");
        let place = |x: f64, y: f64| g.place(&w, &json!(x), &json!(y));
        assert!(place(1.0, 1.0).unwrap_err().contains("desktop_see"));
        g.saw("0x1", (500, 400));
        assert_eq!(place(0.0, 0.0).unwrap(), (100, 50));
        assert_eq!(place(250.0, 200.0).unwrap(), (600, 450));
        assert!(place(500.0, 1.0).is_err() && place(-1.0, 1.0).is_err());
        assert!(g.place(&w, &Value::Null, &json!(1)).is_err());
    }

    #[test]
    fn it_ends() {
        let g = grant();
        assert!(!g.ended());
        g.end();
        assert!(g.ended());
        assert_eq!(g.holds().unwrap_err(), ENDED);
        let mut late = grant();
        late.until = Instant::now() - Duration::from_secs(1);
        assert!(late.ended());
    }
}
