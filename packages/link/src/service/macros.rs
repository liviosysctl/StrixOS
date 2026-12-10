//! The macro keys of the phone: a grid of keys that changes with the window in front. They are
//! written in macros.toml, the owner's in ~/.config/<id>/ or else the one the distro ships in
//! /etc/xdg/<id>/. A key has a title, a symbol of the design system, and does one of:
//!
//!   keys = "Ctrl Shift T"            a key stroke, written as on the cheat sheet
//!   run  = "ghostty"                 a command line, started in a scope of its own; {id} in it
//!                                    stands for the distro id
//!   hypr = "hl.dsp.window.close()"   a Hyprland Lua dispatcher
//!
//! With `app`, a key shows only while a window of that app is in front: the text is looked for
//! in the window's class, whatever the case ("zen" finds "zen-beta"). The phone presses a key
//! by its place in the file; it never sends a command of its own.
//!
//! Settings › Phone lists the keys and writes the owner's file ([`listed`], [`save`], [`reset`]);
//! the first change there starts it as a copy of the distro's.

use std::path::PathBuf;
use std::time::SystemTime;

use link::{Key, MacroKey, Macros, Modifier};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use crate::paths;

#[derive(Debug, Serialize, Deserialize)]
struct File {
    #[serde(default)]
    key: Vec<Entry>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Entry {
    #[serde(skip_serializing_if = "Option::is_none")]
    app: Option<String>,
    title: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    symbol: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    keys: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    run: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    hypr: Option<String>,
}

/// A key as Settings shows and edits it: what it does is `kind` ("keys", "run" or "hypr") with
/// its `value`; an empty `app` is every window.
#[derive(Debug, Serialize, Deserialize)]
struct Shown {
    #[serde(default)]
    app: String,
    title: String,
    #[serde(default)]
    symbol: String,
    kind: String,
    value: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    problem: Option<String>,
}

impl From<&Entry> for Shown {
    fn from(entry: &Entry) -> Self {
        let (kind, value) = match (&entry.keys, &entry.run, &entry.hypr) {
            (Some(keys), _, _) => ("keys", keys.clone()),
            (None, Some(run), _) => ("run", run.clone()),
            (None, None, Some(hypr)) => ("hypr", hypr.clone()),
            (None, None, None) => ("keys", String::new()),
        };
        Self {
            app: entry.app.clone().unwrap_or_default(),
            title: entry.title.clone(),
            symbol: entry.symbol.clone().unwrap_or_default(),
            kind: kind.into(),
            value,
            problem: entry.action().err(),
        }
    }
}

impl Shown {
    fn entry(self) -> Result<Entry, String> {
        let filled = |text: String| {
            let text = text.trim().to_owned();
            (!text.is_empty()).then_some(text)
        };
        let title = self.title.trim().to_owned();
        if title.is_empty() {
            return Err("a key needs a title".into());
        }
        let value = filled(self.value);
        let entry = Entry {
            app: filled(self.app),
            title,
            symbol: filled(self.symbol),
            keys: value.clone().filter(|_| self.kind == "keys"),
            run: value.clone().filter(|_| self.kind == "run"),
            hypr: value.filter(|_| self.kind == "hypr"),
        };
        entry.action().map(|_| entry)
    }
}

/// What a key does.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Do {
    Stroke { key: Key, modifiers: Vec<Modifier> },
    Run(String),
    Hypr(String),
}

/// The keys as last read, and when the file they came from was written.
#[derive(Default)]
pub struct Book {
    entries: Vec<(Entry, Do)>,
    from: Option<(PathBuf, SystemTime)>,
}

/// A key stroke as on the cheat sheet: modifiers, then one key ("Ctrl Shift T", "Alt Left").
pub fn stroke(text: &str) -> Option<(Key, Vec<Modifier>)> {
    let mut words: Vec<&str> = text.split_whitespace().collect();
    let last = words.pop()?;
    let modifiers = words
        .iter()
        .map(|word| match word.to_ascii_lowercase().as_str() {
            "super" => Some(Modifier::Super),
            "ctrl" | "control" => Some(Modifier::Ctrl),
            "alt" => Some(Modifier::Alt),
            "shift" => Some(Modifier::Shift),
            _ => None,
        })
        .collect::<Option<Vec<_>>>()?;
    let name = last.to_ascii_lowercase();
    let key = match name.as_str() {
        "enter" | "return" => Key::Enter,
        "backspace" => Key::Backspace,
        "delete" | "del" => Key::Delete,
        "tab" => Key::Tab,
        "esc" | "escape" => Key::Escape,
        "space" => Key::Space,
        "up" => Key::Up,
        "down" => Key::Down,
        "left" => Key::Left,
        "right" => Key::Right,
        "home" => Key::Home,
        "end" => Key::End,
        "pageup" => Key::PageUp,
        "pagedown" => Key::PageDown,
        _ => match name.strip_prefix('f').and_then(|n| n.parse::<u8>().ok()) {
            Some(n) if (1..=12).contains(&n) => Key::F(n),
            _ => {
                let mut chars = name.chars();
                match (chars.next(), chars.next()) {
                    (Some(c), None) if c.is_ascii_alphanumeric() => Key::Char(c),
                    _ => return None,
                }
            }
        },
    };
    Some((key, modifiers))
}

impl Entry {
    /// What the key does; a key that says nothing, two things or something unreadable is none.
    fn action(&self) -> Result<Do, String> {
        match (&self.keys, &self.run, &self.hypr) {
            (Some(keys), None, None) => stroke(keys)
                .map(|(key, modifiers)| Do::Stroke { key, modifiers })
                .ok_or_else(|| format!("\"{}\": keys \"{keys}\" is no key stroke", self.title)),
            (None, Some(run), None) if !run.trim().is_empty() => {
                Ok(Do::Run(run.replace("{id}", &paths::id())))
            }
            (None, None, Some(hypr)) if hypr.starts_with("hl.dsp.") => Ok(Do::Hypr(hypr.clone())),
            (None, None, Some(_)) => Err(format!(
                "\"{}\": hypr must be an hl.dsp dispatcher",
                self.title
            )),
            _ => Err(format!(
                "\"{}\": exactly one of keys, run and hypr",
                self.title
            )),
        }
    }
}

/// The keys of a file; the ones that are wrong are named and left out.
fn parse(text: &str) -> Result<Vec<(Entry, Do)>, String> {
    let file: File = toml::from_str(text).map_err(|e| e.to_string())?;
    Ok(file
        .key
        .into_iter()
        .filter_map(|entry| match entry.action() {
            Ok(action) => Some((entry, action)),
            Err(problem) => {
                eprintln!("macros.toml: {problem}");
                None
            }
        })
        .collect())
}

/// The owner's file, else the distro's.
fn file() -> Option<PathBuf> {
    [own(), paths::shipped().join("macros.toml")]
        .into_iter()
        .find(|path| path.exists())
}

fn own() -> PathBuf {
    paths::config().join("macros.toml")
}

/// The keys as Settings shows them, a wrong one with its problem, and whether they are the
/// owner's or the distro's.
pub fn listed() -> Result<Value, String> {
    let keys: Vec<Shown> = match file() {
        Some(path) => {
            let text = std::fs::read_to_string(&path).map_err(|e| e.to_string())?;
            let file: File = toml::from_str(&text)
                .map_err(|e| format!("{}: {}", path.display(), e.message()))?;
            file.key.iter().map(Shown::from).collect()
        }
        None => Vec::new(),
    };
    Ok(json!({ "own": own().exists(), "keys": keys }))
}

/// Writes the owner's file with `keys` in this order; nothing is written while one is wrong.
pub fn save(keys: Value) -> Result<Value, String> {
    let shown: Vec<Shown> = serde_json::from_value(keys).map_err(|e| e.to_string())?;
    let key = shown
        .into_iter()
        .enumerate()
        .map(|(place, key)| key.entry().map_err(|e| format!("key {}: {e}", place + 1)))
        .collect::<Result<Vec<_>, _>>()?;
    let text = toml::to_string(&File { key }).map_err(|e| e.to_string())?;
    let header = format!(
        "# The macro keys of the phone, as Settings › Phone wrote them. What a key may hold is\n\
         # explained in {}. A comment written here by hand is lost\n\
         # the next time Settings saves.\n\n",
        paths::shipped().join("macros.toml").display()
    );
    let path = own();
    std::fs::create_dir_all(paths::config()).map_err(|e| e.to_string())?;
    let fresh = path.with_extension("toml.new");
    std::fs::write(&fresh, header + &text).map_err(|e| e.to_string())?;
    std::fs::rename(&fresh, &path).map_err(|e| e.to_string())?;
    listed()
}

/// Back to the distro's keys: the owner's file goes.
pub fn reset() -> Result<Value, String> {
    match std::fs::remove_file(own()) {
        Ok(()) => {}
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => {}
        Err(e) => return Err(e.to_string()),
    }
    listed()
}

impl Book {
    /// Reads the file again when it was written since, so a changed key shows at once.
    fn refresh(&mut self) {
        let now = file().and_then(|path| {
            let written = std::fs::metadata(&path).and_then(|m| m.modified()).ok()?;
            Some((path, written))
        });
        if now == self.from {
            return;
        }
        self.entries = match &now {
            Some((path, _)) => std::fs::read_to_string(path)
                .map_err(|e| e.to_string())
                .and_then(|text| parse(&text))
                .unwrap_or_else(|problem| {
                    eprintln!("{}: {problem}", path.display());
                    Vec::new()
                }),
            None => Vec::new(),
        };
        self.from = now;
    }

    /// The keys for a window of `app`: its own first, then the ones for every window.
    pub fn keys_for(&mut self, app: &str) -> Macros {
        self.refresh();
        let class = app.to_lowercase();
        let fits = |entry: &Entry| match &entry.app {
            Some(wanted) => !class.is_empty() && class.contains(&wanted.to_lowercase()),
            None => true,
        };
        let mut keys: Vec<MacroKey> = self
            .entries
            .iter()
            .enumerate()
            .filter(|(_, (entry, _))| fits(entry))
            .map(|(place, (entry, _))| MacroKey {
                id: place.to_string(),
                title: entry.title.clone(),
                symbol: entry.symbol.clone().unwrap_or_else(|| "square".into()),
                own: entry.app.is_some(),
            })
            .collect();
        keys.sort_by_key(|key| !key.own);
        Macros {
            app: app.to_owned(),
            keys,
        }
    }

    /// What the key with this id does.
    pub fn action(&mut self, id: &str) -> Option<Do> {
        self.refresh();
        let place: usize = id.parse().ok()?;
        self.entries.get(place).map(|(_, action)| action.clone())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const FILE: &str = r#"
        [[key]]
        title = "Terminal"
        symbol = "terminal"
        run = "ghostty"

        [[key]]
        app = "zen"
        title = "Reopen tab"
        keys = "Ctrl Shift T"

        [[key]]
        title = "Close"
        hypr = "hl.dsp.window.close()"

        [[key]]
        title = "Wrong"
        hypr = "os.execute('id')"

        [[key]]
        title = "Both"
        keys = "A"
        run = "true"
    "#;

    fn book() -> Book {
        Book {
            entries: parse(FILE).unwrap(),
            from: file()
                .and_then(|p| Some((p.clone(), std::fs::metadata(p).ok()?.modified().ok()?))),
        }
    }

    #[test]
    fn every_key_the_distro_ships_is_read() {
        let shipped = include_str!("../../macros.toml");
        let entries = parse(shipped).unwrap();
        assert_eq!(entries.len(), shipped.matches("[[key]]").count());
        assert!(entries.iter().any(|(_, action)| matches!(action, Do::Run(run) if run.ends_with("-capture region") && !run.contains('{'))));
    }

    #[test]
    fn key_strokes_are_read_as_on_the_cheat_sheet() {
        assert_eq!(
            stroke("Ctrl Shift T"),
            Some((Key::Char('t'), vec![Modifier::Ctrl, Modifier::Shift]))
        );
        assert_eq!(stroke("Alt Left"), Some((Key::Left, vec![Modifier::Alt])));
        assert_eq!(stroke("F11"), Some((Key::F(11), vec![])));
        assert_eq!(stroke("space"), Some((Key::Space, vec![])));
        assert_eq!(stroke("Hyper X"), None);
        assert_eq!(stroke("F13"), None);
        assert_eq!(stroke(""), None);
    }

    #[test]
    fn wrong_keys_are_left_out_and_the_rest_stays() {
        let entries = parse(FILE).unwrap();
        let titles: Vec<&str> = entries.iter().map(|(e, _)| e.title.as_str()).collect();
        assert_eq!(titles, ["Terminal", "Reopen tab", "Close"]);
        assert!(parse("[[key]]\ntitel = \"typo\"").is_err());
    }

    #[test]
    fn the_keys_of_the_app_in_front_come_first() {
        let mut book = book();
        let zen = book.keys_for("zen-beta");
        let titles: Vec<&str> = zen.keys.iter().map(|k| k.title.as_str()).collect();
        assert_eq!(titles, ["Reopen tab", "Terminal", "Close"]);
        assert!(zen.keys[0].own && !zen.keys[1].own);
        assert_eq!(zen.keys[1].symbol, "terminal");
        assert_eq!(zen.keys[2].symbol, "square");
        assert_eq!(book.keys_for("").keys.len(), 2);
        assert_eq!(book.keys_for("mpv").keys.len(), 2);
    }

    #[test]
    fn what_settings_shows_goes_back_into_the_file_unchanged() {
        let entries: Vec<Entry> = toml::from_str::<File>(FILE).unwrap().key;
        let shown: Vec<Shown> = entries.iter().map(Shown::from).collect();
        assert_eq!(shown[1].app, "zen");
        assert_eq!(
            (shown[1].kind.as_str(), shown[1].value.as_str()),
            ("keys", "Ctrl Shift T")
        );
        assert!(shown[3].problem.is_some() && shown[0].problem.is_none());
        let back: Vec<Entry> = shown
            .into_iter()
            .take(3)
            .map(|s| s.entry().unwrap())
            .collect();
        let text = toml::to_string(&File { key: back }).unwrap();
        assert_eq!(parse(&text).unwrap().len(), 3);
        assert!(!text.contains("symbol = \"\""));
    }

    #[test]
    fn a_wrong_key_is_not_saved() {
        let key = |title: &str, kind: &str, value: &str| Shown {
            app: String::new(),
            title: title.into(),
            symbol: String::new(),
            kind: kind.into(),
            value: value.into(),
            problem: None,
        };
        assert!(
            key("Reload", "keys", "Ctl R")
                .entry()
                .unwrap_err()
                .contains("no key stroke")
        );
        assert!(key(" ", "run", "ghostty").entry().is_err());
        assert!(key("Close", "hypr", "os.exit()").entry().is_err());
        assert!(
            key("Close", "hypr", "hl.dsp.window.close()")
                .entry()
                .is_ok()
        );
    }

    #[test]
    fn a_key_is_pressed_by_its_place_in_the_file() {
        let mut book = book();
        let id = book.keys_for("zen-beta").keys[0].id.clone();
        assert_eq!(
            book.action(&id),
            Some(Do::Stroke {
                key: Key::Char('t'),
                modifiers: vec![Modifier::Ctrl, Modifier::Shift]
            })
        );
        assert_eq!(book.action("0"), Some(Do::Run("ghostty".into())));
        assert_eq!(book.action("99"), None);
        assert_eq!(book.action("rm -rf"), None);
    }
}
