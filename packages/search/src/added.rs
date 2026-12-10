//! Hotkeys a person adds in Settings › Hotkeys ("Add hotkey", the group "Your hotkeys"): each
//! opens an app or does an action of Search, or runs a command line, by itself or in the
//! terminal. They are kept in `<config>/<id>/added-keys.json` and written as
//! `<config>/<id>/added-keys.lua`, which Hyprland reads after keys.lua (hyprland.lua).
//!
//! A new one comes without keys: Settings records them right after (`set_keys`). No combination
//! is taken twice: not one of a key of Strix as it is now (changed in Settings or not), of the
//! assistant on Desktop 0, or of another one of these.
//!
//! An app or an action starts through Search (`<id>-search activate ID`), the way Search starts
//! it, so the key stays right when the app is updated and its command line changes.

use crate::bindings::{self, Bound, Hotkey};
use crate::entry::is_emoji;
use crate::index::Index;
use crate::keys;
use serde::{Deserialize, Serialize};
use std::fs;
use std::path::Path;

/// Their group on the cheat sheet and in Settings
pub const GROUP: &str = "Your hotkeys";
/// The ids of these start with it, so none is one of menu.toml
const PREFIX: &str = "added-";

#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Key {
    /// "added-3", given when it is added
    #[serde(default)]
    pub id: String,
    pub title: String,
    /// As the cheat sheet writes them; "" while it has none
    #[serde(default)]
    pub keys: String,
    /// What it does, one of the two: an entry of Search, an app or an action ("app:zen.desktop")
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub entry: Option<String>,
    /// or a command line for sh
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub run: Option<String>,
    /// The command line in the terminal, which stays open after it
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub terminal: bool,
}

/// Where these keys are kept and what starts what they do
pub struct Place<'a> {
    pub dir: &'a Path,
    /// The distro: Search is `<distro>-search`
    pub distro: &'a str,
    /// The terminal and its options before a command line
    pub terminal: &'a [String],
}

pub fn is_added(id: &str) -> bool {
    id.starts_with(PREFIX)
}

pub fn load(dir: &Path) -> Vec<Key> {
    fs::read_to_string(dir.join("added-keys.json"))
        .ok()
        .and_then(|t| serde_json::from_str(&t).ok())
        .unwrap_or_default()
}

/// What Hyprland runs for a key; None for one that does nothing (a file edited by hand)
fn dispatcher(key: &Key, at: &Place) -> Option<String> {
    match (&key.entry, &key.run) {
        (Some(entry), None) => Some(bindings::exec_now(&[
            format!("{}-search", at.distro),
            "activate".into(),
            entry.clone(),
        ])),
        (None, Some(line)) => {
            let sh = ["sh".to_string(), "-c".into(), line.clone()];
            Some(if key.terminal {
                bindings::exec(&at.terminal.iter().cloned().chain(sh).collect::<Vec<_>>())
            } else {
                bindings::exec(&sh)
            })
        }
        _ => None,
    }
}

/// The keys that have keys, as bindings: to check combinations against them and to bind them
pub fn bound(list: &[Key], at: &Place) -> Vec<Bound> {
    list.iter()
        .filter_map(|k| {
            Some(Bound {
                id: k.id.clone(),
                combo: bindings::single_combo(&k.keys).ok()?,
                dispatcher: dispatcher(k, at)?,
                description: k.title.clone(),
                shown: k.keys.clone(),
                ..Bound::default()
            })
        })
        .collect()
}

pub fn lua(list: &[Key], at: &Place) -> String {
    let mut out = String::from(
        "-- Hotkeys added in Settings › Hotkeys (added-keys.json beside this file). Do not edit:\n\
         -- add, change and remove them in Settings.\n\n",
    );
    for b in bound(list, at) {
        out.push_str(&bindings::bind_line(&b, &b.combo));
    }
    out
}

/// What a key does, the second line of its row: where its entry lives in Search, or its command
/// line, after the name of the terminal when it runs there
pub fn target(key: &Key, index: &Index, terminal: &[String]) -> String {
    match (&key.entry, &key.run) {
        (Some(id), _) => match index.get(id) {
            Some(e) => e
                .path
                .iter()
                .chain(std::iter::once(&e.title))
                .cloned()
                .collect::<Vec<_>>()
                .join(" › "),
            None => format!("Not there anymore: {id}"),
        },
        (None, Some(line)) if key.terminal => {
            let program = terminal.first().map(String::as_str).unwrap_or("terminal");
            let mut name = program.chars();
            let name = name
                .next()
                .map(|c| c.to_uppercase().collect::<String>() + name.as_str())
                .unwrap_or_default();
            format!("{name}: {line}")
        }
        (None, Some(line)) => line.clone(),
        _ => String::new(),
    }
}

/// The rows of the cheat sheet and of Settings
pub fn hotkeys(list: &[Key], target: impl Fn(&Key) -> String) -> Vec<Hotkey> {
    list.iter()
        .map(|k| Hotkey {
            id: k.id.clone(),
            group: GROUP.into(),
            title: k.title.clone(),
            keys: k.keys.clone(),
            target: target(k),
            scope: None,
            submap: None,
            by: None,
            added: true,
            changed: false,
        })
        .collect()
}

fn save(at: &Place, list: &[Key]) -> Result<(), String> {
    let json = serde_json::to_string_pretty(list).map_err(|e| e.to_string())?;
    keys::write(at.dir, "added-keys.json", &(json + "\n"))?;
    keys::write(at.dir, "added-keys.lua", &lua(list, at))
}

/// Adds a key and gives it its id. `taken` are the combinations of Strix and the assistant
/// (`keys::taken`).
pub fn add(at: &Place, taken: &[(String, String)], mut key: Key) -> Result<Key, String> {
    key.title = key.title.trim().to_string();
    key.keys = key.keys.trim().to_string();
    key.run = key.run.map(|line| line.trim().to_string());
    check(&key)?;
    let mut list = load(at.dir);
    if let Some(combo) = combo(&key.keys)? {
        free(taken, &list, "", &key.keys, &combo)?;
    }
    let n = list
        .iter()
        .filter_map(|k| k.id.strip_prefix(PREFIX)?.parse::<u32>().ok())
        .max()
        .unwrap_or(0);
    key.id = format!("{PREFIX}{}", n + 1);
    list.push(key.clone());
    save(at, &list)?;
    Ok(key)
}

/// Gives key `id` other keys, or none with ""
pub fn set_keys(
    at: &Place,
    taken: &[(String, String)],
    id: &str,
    keys: &str,
) -> Result<Vec<Key>, String> {
    let mut list = load(at.dir);
    let i = list
        .iter()
        .position(|k| k.id == id)
        .ok_or_else(|| format!("there is no hotkey \"{id}\" of yours"))?;
    let keys = keys.trim();
    if let Some(combo) = combo(keys)? {
        free(taken, &list, id, keys, &combo)?;
    }
    list[i].keys = keys.to_string();
    save(at, &list)?;
    Ok(list)
}

pub fn remove(at: &Place, id: &str) -> Result<Vec<Key>, String> {
    let mut list = load(at.dir);
    let before = list.len();
    list.retain(|k| k.id != id);
    if list.len() == before {
        return Err(format!("there is no hotkey \"{id}\" of yours"));
    }
    save(at, &list)?;
    Ok(list)
}

/// The Hyprland combination of the keys of one of these, None for none. A key that types (a
/// letter, Space, Return) holds Super, Ctrl or Alt, so it is never taken from typing.
fn combo(keys: &str) -> Result<Option<String>, String> {
    if keys.is_empty() {
        return Ok(None);
    }
    let combo = bindings::single_combo(keys)?;
    if bindings::is_mouse(&combo) {
        return Err(format!("{keys} is a mouse button: a hotkey needs a key"));
    }
    let (mods, key) = combo.rsplit_once(" + ").unwrap_or(("", &combo));
    let types = !(key == "Print"
        || key.starts_with("XF86")
        || key
            .strip_prefix('F')
            .is_some_and(|n| n.parse::<u8>().is_ok()));
    if types
        && !mods
            .split(" + ")
            .any(|m| matches!(m, "SUPER" | "CTRL" | "ALT"))
    {
        return Err(format!(
            "{keys} would be taken from typing: hold Super, Ctrl or Alt"
        ));
    }
    Ok(Some(combo))
}

/// Refuses a combination that a key of Strix or another one of these (not `id`) has
fn free(
    taken: &[(String, String)],
    list: &[Key],
    id: &str,
    keys: &str,
    combo: &str,
) -> Result<(), String> {
    let mine = list
        .iter()
        .filter(|k| k.id != id)
        .filter_map(|k| Some((k.title.clone(), bindings::single_combo(&k.keys).ok()?)));
    for (title, other) in taken.iter().cloned().chain(mine) {
        if other.eq_ignore_ascii_case(combo) {
            return Err(format!("{keys} is already \"{title}\""));
        }
    }
    Ok(())
}

fn check(key: &Key) -> Result<(), String> {
    if key.title.is_empty() || key.title.chars().count() > 48 {
        return Err("a name has 1 to 48 characters".into());
    }
    let texts = [Some(key.title.as_str()), key.run.as_deref()];
    if texts.iter().flatten().any(|t| t.chars().any(is_emoji)) {
        return Err("Strix shows no emoji".into());
    }
    match (&key.entry, &key.run) {
        (Some(entry), None) if entry.is_empty() => Err("choose what it opens".into()),
        (Some(_), None) if key.terminal => Err("only a command line runs in the terminal".into()),
        (Some(_), None) => Ok(()),
        (None, Some(line)) if line.is_empty() => Err("the command line is empty".into()),
        (None, Some(line)) if line.contains(['\n', '\r']) => {
            Err("a command line is one line".into())
        }
        (None, Some(_)) => Ok(()),
        _ => Err("a hotkey opens an app, does an action or runs a command line".into()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::keys::Own;

    fn system() -> Vec<Bound> {
        vec![
            Bound {
                id: "search".into(),
                combo: "SUPER + space".into(),
                description: "Search".into(),
                ..Bound::default()
            },
            Bound {
                id: "files".into(),
                combo: "SUPER + E".into(),
                description: "Files".into(),
                ..Bound::default()
            },
            Bound {
                id: "own-lights".into(),
                combo: "SUPER + ALT + L".into(),
                description: "Garage lights".into(),
                submap: Some(bindings::APERTURE.into()),
                ..Bound::default()
            },
        ]
    }

    fn scratch(name: &str) -> std::path::PathBuf {
        let dir = std::env::temp_dir().join(format!("added-test-{}-{name}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        dir
    }

    const TERMINAL: [&str; 3] = ["ghostty", "--wait-after-command=true", "-e"];

    fn place(dir: &Path) -> (std::path::PathBuf, Vec<String>) {
        (dir.to_path_buf(), TERMINAL.map(String::from).to_vec())
    }

    fn zen() -> Key {
        Key {
            title: "Browser".into(),
            entry: Some("app:zen.desktop".into()),
            ..Key::default()
        }
    }

    fn btop() -> Key {
        Key {
            title: "Processes".into(),
            run: Some("btop".into()),
            terminal: true,
            ..Key::default()
        }
    }

    #[test]
    fn add_record_and_remove() {
        let (dir, terminal) = place(&scratch("add"));
        let at = Place {
            dir: &dir,
            distro: "strix",
            terminal: &terminal,
        };
        let taken = keys::taken(&system(), &Own::new());

        let browser = add(&at, &taken, zen()).unwrap();
        assert_eq!(browser.id, "added-1");
        assert_eq!(browser.keys, "", "a new one waits for its keys");
        let text = fs::read_to_string(dir.join("added-keys.lua")).unwrap();
        assert!(!text.contains("hl.bind"), "{text}");

        set_keys(&at, &taken, "added-1", "Super Z").unwrap();
        let text = fs::read_to_string(dir.join("added-keys.lua")).unwrap();
        assert!(
            text.contains(
                "hl.bind(\"SUPER + Z\", hl.dsp.exec_cmd(\"strix-search activate app:zen.desktop\"), { description = \"Browser\" })"
            ),
            "{text}"
        );

        let processes = add(
            &at,
            &taken,
            Key {
                keys: "Super Shift B".into(),
                ..btop()
            },
        )
        .unwrap();
        assert_eq!(processes.id, "added-2");
        let note = Key {
            title: "Say hello".into(),
            run: Some(" notify-send 'it works' ".into()),
            keys: "Ctrl Alt H".into(),
            ..Key::default()
        };
        assert_eq!(
            add(&at, &taken, note).unwrap().run.as_deref(),
            Some("notify-send 'it works'")
        );
        let text = fs::read_to_string(dir.join("added-keys.lua")).unwrap();
        assert!(
            text.contains("uwsm app -- ghostty --wait-after-command=true -e sh -c btop"),
            "{text}"
        );
        assert!(
            text.contains(r#"uwsm app -- sh -c 'notify-send '\\''it works'\\''"#),
            "{text}"
        );
        assert_eq!(load(&dir).len(), 3);

        // Off again, then gone
        set_keys(&at, &taken, "added-1", "").unwrap();
        assert!(
            !fs::read_to_string(dir.join("added-keys.lua"))
                .unwrap()
                .contains("SUPER + Z")
        );
        let list = remove(&at, "added-2").unwrap();
        assert_eq!(list.len(), 2);
        assert!(remove(&at, "added-2").is_err());
        // The next one gets a new number, after the highest
        assert_eq!(add(&at, &taken, zen()).unwrap().id, "added-4");
    }

    #[test]
    fn no_combination_twice() {
        let (dir, terminal) = place(&scratch("twice"));
        let at = Place {
            dir: &dir,
            distro: "strix",
            terminal: &terminal,
        };
        let taken = keys::taken(&system(), &Own::new());
        let with = |keys: &str| {
            add(
                &at,
                &taken,
                Key {
                    keys: keys.into(),
                    ..zen()
                },
            )
        };
        assert!(
            with("Super Space")
                .unwrap_err()
                .contains("already \"Search\"")
        );
        assert!(
            with("Super Alt L")
                .unwrap_err()
                .contains("already \"Garage lights\"")
        );
        with("Super Z").unwrap();
        assert!(with("Super Z").unwrap_err().contains("already \"Browser\""));
        // Its own keys again are no clash
        set_keys(&at, &taken, "added-1", "Super Z").unwrap();

        // A key of Strix moved away sets its keys free, one moved here takes them
        let own: Own = [
            ("files".to_string(), "Super Shift F".to_string()),
            ("search".to_string(), "Super Y".to_string()),
        ]
        .into();
        let taken = keys::taken(&system(), &own);
        set_keys(&at, &taken, "added-1", "Super E").unwrap();
        assert!(
            set_keys(&at, &taken, "added-1", "Super Y")
                .unwrap_err()
                .contains("already \"Search\"")
        );
        assert!(
            set_keys(&at, &taken, "added-9", "Super Q")
                .unwrap_err()
                .contains("no hotkey")
        );
    }

    #[test]
    fn refused() {
        let (dir, terminal) = place(&scratch("refused"));
        let at = Place {
            dir: &dir,
            distro: "strix",
            terminal: &terminal,
        };
        let with = |f: &dyn Fn(&mut Key)| {
            let mut k = zen();
            f(&mut k);
            add(&at, &[], k).unwrap_err()
        };
        assert!(with(&|k| k.title = "  ".into()).contains("1 to 48"));
        assert!(with(&|k| k.title = "x".repeat(49)).contains("1 to 48"));
        assert!(with(&|k| k.title = "Browser \u{1F310}".into()).contains("emoji"));
        assert!(with(&|k| k.entry = Some(String::new())).contains("choose"));
        assert!(with(&|k| k.terminal = true).contains("only a command line"));
        assert!(with(&|k| k.run = Some("zen".into())).contains("opens an app"));
        assert!(with(&|k| k.entry = None).contains("opens an app"));
        let run = |line: &str| {
            with(&|k| {
                k.entry = None;
                k.run = Some(line.into())
            })
        };
        assert!(run(" ").contains("empty"));
        assert!(run("a\nb").contains("one line"));
        assert!(run("echo \u{2705}").contains("emoji"));
        // Keys that type, keys of the mouse, several keys
        for keys in ["Q", "Shift Q", "Space", "Return", "Escape"] {
            assert!(with(&|k| k.keys = keys.into()).contains("typing"), "{keys}");
        }
        assert!(with(&|k| k.keys = "Super Drag".into()).contains("mouse"));
        assert!(with(&|k| k.keys = "Super 1–9".into()).contains("more than one key"));
        assert!(with(&|k| k.keys = "Super Banana".into()).contains("unknown key"));
        assert!(!dir.join("added-keys.json").exists());
        // The number block types too
        assert!(with(&|k| k.keys = "Num/".into()).contains("typing"));
        // Keys that type nothing may stand alone
        for keys in ["F5", "Print", "Play", "Ctrl Q", "Super Num/"] {
            add(
                &at,
                &[],
                Key {
                    keys: keys.into(),
                    ..zen()
                },
            )
            .unwrap();
        }
    }

    #[test]
    fn rows_and_what_they_do() {
        let list = vec![
            Key {
                id: "added-1".into(),
                keys: "Super Z".into(),
                ..zen()
            },
            Key {
                id: "added-2".into(),
                ..btop()
            },
            Key {
                id: "added-3".into(),
                title: "Hello".into(),
                run: Some("notify-send hi".into()),
                ..Key::default()
            },
        ];
        let nothing = Index::build(&crate::config::Config::empty());
        let terminal = TERMINAL.map(String::from);
        let rows = hotkeys(&list, |k| target(k, &nothing, &terminal));
        assert_eq!(rows[0].group, "Your hotkeys");
        assert!(rows.iter().all(|r| r.added && !r.changed));
        assert_eq!(rows[0].keys, "Super Z");
        assert_eq!(rows[0].target, "Not there anymore: app:zen.desktop");
        assert_eq!(rows[1].target, "Ghostty: btop");
        assert_eq!(rows[2].target, "notify-send hi");
        assert!(is_added("added-1") && !is_added("terminal"));
    }
}
