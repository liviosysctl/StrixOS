//! The keys the assistant adds to Desktop 0. They are kept in `<config>/<id>/aperture.json` and
//! written as `<config>/<id>/aperture.lua`, which Hyprland reads after the other keys
//! (hyprland.lua): each is bound inside the submap of Desktop 0 to a global shortcut, and the
//! shell, which reads the same list (`desk_keys`), shows the key and does what it says.
//!
//! A key of the assistant holds Super and Alt like those of Desktop 0 in menu.toml, and it may not
//! have the combination of any other key, its own, the system's or one changed in Settings. It
//! does one thing: asks GLaDOS a question (`ask`), opens a plate (`open`), or runs a command line
//! (`run`). The command line is a list of words, no shell.
//!
//!   strix-search aperture add lights "Super Alt L" "Garage lights" --ask "Turn on the garage lights"
//!   strix-search aperture remove lights

use crate::bindings::{self, Bound, DeskKey, Hotkey};
use crate::entry::is_emoji;
use crate::keys::{self, Own};
use serde::{Deserialize, Serialize};
use std::fs;
use std::path::Path;

/// Who adds keys when nobody says
pub const ASSISTANT: &str = "GLaDOS";

#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Key {
    /// Lowercase letters, digits and hyphens: the name of its global shortcut
    pub id: String,
    /// As the cheat sheet writes it: "Super Alt L"
    pub keys: String,
    pub title: String,
    /// A question for GLaDOS
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub ask: Option<String>,
    /// The number of a plate on Desktop 0
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub open: Option<u32>,
    /// A command line, one word each
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub run: Option<Vec<String>>,
    #[serde(default = "assistant")]
    pub by: String,
}

fn assistant() -> String {
    ASSISTANT.into()
}

pub fn load(dir: &Path) -> Vec<Key> {
    fs::read_to_string(dir.join("aperture.json"))
        .ok()
        .and_then(|t| serde_json::from_str(&t).ok())
        .unwrap_or_default()
}

/// The global shortcut of a key of the assistant; those of menu.toml are named by their id
fn name(id: &str) -> String {
    format!("own-{id}")
}

/// The keys as the shell takes them
pub fn desk_keys(list: &[Key]) -> Vec<DeskKey> {
    list.iter()
        .map(|k| {
            let (act, arg, run) = match (&k.ask, k.open, &k.run) {
                (Some(text), _, _) => ("ask", text.clone(), Vec::new()),
                (_, Some(n), _) => ("open", n.to_string(), Vec::new()),
                (_, _, Some(argv)) => ("run", String::new(), argv.clone()),
                _ => ("ask", String::new(), Vec::new()),
            };
            DeskKey {
                name: name(&k.id),
                keys: k.keys.clone(),
                title: k.title.clone(),
                act: act.into(),
                arg,
                run,
                by: Some(k.by.clone()),
            }
        })
        .collect()
}

/// The keys as bindings, to check combinations against the others and to write the Lua file
pub fn bound(list: &[Key], distro: &str) -> Vec<Bound> {
    list.iter()
        .zip(desk_keys(list))
        .filter_map(|(k, desk)| {
            Some(Bound {
                id: name(&k.id),
                combo: bindings::single_combo(&k.keys).ok()?,
                dispatcher: bindings::global(distro, &desk.name),
                description: k.title.clone(),
                submap: Some(bindings::APERTURE.into()),
                shown: k.keys.clone(),
                desk: Some(desk),
                ..Bound::default()
            })
        })
        .collect()
}

/// The rows of the cheat sheet, in the group of Desktop 0
pub fn hotkeys(list: &[Key]) -> Vec<Hotkey> {
    list.iter()
        .map(|k| Hotkey {
            id: name(&k.id),
            group: bindings::DESK_GROUP.into(),
            title: k.title.clone(),
            keys: k.keys.clone(),
            target: match (&k.ask, k.open) {
                (Some(_), _) => "GLaDOS".into(),
                (_, Some(n)) => format!("Plate {n}"),
                _ => "Command".into(),
            },
            scope: None,
            submap: Some(bindings::APERTURE.into()),
            by: Some(k.by.clone()),
            changed: false,
        })
        .collect()
}

pub fn lua(list: &[Key], distro: &str) -> String {
    let mut out = String::from(
        "-- Keys the assistant added to Desktop 0 (aperture.json beside this file). Do not edit:\n\
         -- `strix-search aperture add` and `remove` change them.\n",
    );
    out.push_str(&bindings::submap_block(&bound(list, distro)));
    out
}

fn save(dir: &Path, list: &[Key], distro: &str) -> Result<(), String> {
    let json = serde_json::to_string_pretty(list).map_err(|e| e.to_string())?;
    keys::write(dir, "aperture.json", &(json + "\n"))?;
    keys::write(dir, "aperture.lua", &lua(list, distro))
}

/// Adds a key, or replaces the one with its id. `system` are the bindings of menu.toml and
/// `own` the keys changed in Settings: no combination may be taken twice.
pub fn add(
    system: &[Bound],
    own: &Own,
    dir: &Path,
    distro: &str,
    key: Key,
) -> Result<Vec<Key>, String> {
    check(&key)?;
    let combo = bindings::single_combo(&key.keys)?;
    if !bindings::is_desk_combo(&combo) || bindings::is_mouse(&combo) {
        return Err(format!(
            "{}: a key of Desktop 0 holds Super and Alt and a key, as Super Alt L",
            key.keys
        ));
    }
    let mut list = load(dir);
    list.retain(|k| k.id != key.id);
    let taken = keys::effective(system, own)
        .into_iter()
        .map(|(id, combo)| {
            (
                system
                    .iter()
                    .find(|b| b.id == id)
                    .map(|b| b.description.clone())
                    .unwrap_or(id),
                combo,
            )
        })
        .chain(
            list.iter()
                .map(|k| (k.title.clone(), bindings::single_combo(&k.keys).ok())),
        );
    for (title, other) in taken {
        if other.is_some_and(|o| o.eq_ignore_ascii_case(&combo)) {
            return Err(format!("{} is already \"{title}\"", key.keys));
        }
    }
    list.push(key);
    save(dir, &list, distro)?;
    Ok(list)
}

pub fn remove(dir: &Path, distro: &str, id: &str) -> Result<Vec<Key>, String> {
    let mut list = load(dir);
    let before = list.len();
    list.retain(|k| k.id != id);
    if list.len() == before {
        return Err(format!("Desktop 0 has no key \"{id}\" of the assistant"));
    }
    save(dir, &list, distro)?;
    Ok(list)
}

fn check(key: &Key) -> Result<(), String> {
    let id_ok = !key.id.is_empty()
        && key.id.len() <= 32
        && key
            .id
            .chars()
            .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '-');
    if !id_ok {
        return Err(format!(
            "\"{}\": an id is up to 32 lowercase letters, digits and hyphens",
            key.id
        ));
    }
    let title = key.title.trim();
    if title.is_empty() || title.chars().count() > 48 {
        return Err("a title has 1 to 48 characters".into());
    }
    let texts = [Some(title), key.ask.as_deref()];
    if texts.iter().flatten().any(|t| t.chars().any(is_emoji)) {
        return Err("Strix shows no emoji".into());
    }
    match (&key.ask, key.open, &key.run) {
        (Some(text), None, None) if !text.trim().is_empty() => Ok(()),
        (None, Some(n), None) if (1..=9).contains(&n) => Ok(()),
        (None, None, Some(argv)) if argv.first().is_some_and(|w| !w.is_empty()) => Ok(()),
        (None, Some(_), None) => Err("a plate is 1 to 9".into()),
        (None, None, Some(_)) => Err("a command line starts with a program".into()),
        (Some(_) | None, None, None) => {
            Err("a key needs a question, a plate or a command line".into())
        }
        _ => Err("a key does one thing: ask, open or run".into()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn system() -> Vec<Bound> {
        vec![
            Bound {
                id: "search".into(),
                combo: "SUPER + space".into(),
                description: "Search".into(),
                ..Bound::default()
            },
            Bound {
                id: "desk-ask".into(),
                combo: "SUPER + ALT + space".into(),
                description: "Ask GLaDOS".into(),
                submap: Some(bindings::APERTURE.into()),
                ..Bound::default()
            },
        ]
    }

    fn scratch(name: &str) -> std::path::PathBuf {
        let dir = std::env::temp_dir().join(format!("aperture-test-{}-{name}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        dir
    }

    fn lights() -> Key {
        Key {
            id: "lights".into(),
            keys: "Super Alt L".into(),
            title: "Garage lights".into(),
            ask: Some("Turn on the garage lights".into()),
            by: ASSISTANT.into(),
            ..Key::default()
        }
    }

    #[test]
    fn add_and_remove() {
        let dir = scratch("add");
        let list = add(&system(), &Own::new(), &dir, "strix", lights()).unwrap();
        assert_eq!(list.len(), 1);
        assert_eq!(load(&dir), list);
        let text = fs::read_to_string(dir.join("aperture.lua")).unwrap();
        assert!(
            text.contains("hl.define_submap(\"aperture\", function()"),
            "{text}"
        );
        assert!(
            text.contains("hl.bind(\"SUPER + ALT + L\", hl.dsp.global(\"strix:own-lights\")"),
            "{text}"
        );

        // The same id again replaces it
        let other = Key {
            keys: "Super Alt G".into(),
            ..lights()
        };
        assert_eq!(
            add(&system(), &Own::new(), &dir, "strix", other)
                .unwrap()
                .len(),
            1
        );

        let desk = desk_keys(&load(&dir));
        assert_eq!(
            (desk[0].act.as_str(), desk[0].arg.as_str()),
            ("ask", "Turn on the garage lights")
        );
        assert_eq!(desk[0].by.as_deref(), Some("GLaDOS"));

        assert!(remove(&dir, "strix", "lights").unwrap().is_empty());
        assert!(remove(&dir, "strix", "lights").is_err());
        let text = fs::read_to_string(dir.join("aperture.lua")).unwrap();
        assert!(!text.contains("hl.bind"), "{text}");
    }

    #[test]
    fn refused() {
        let dir = scratch("refused");
        let with = |f: &dyn Fn(&mut Key)| {
            let mut k = lights();
            f(&mut k);
            add(&system(), &Own::new(), &dir, "strix", k).unwrap_err()
        };
        assert!(with(&|k| k.keys = "Super Alt Space".into()).contains("already \"Ask GLaDOS\""));
        assert!(with(&|k| k.keys = "Super L".into()).contains("Super and Alt"));
        assert!(with(&|k| k.keys = "Super Alt Drag".into()).contains("Super and Alt"));
        assert!(with(&|k| k.keys = "Super Alt 1–9".into()).contains("more than one key"));
        assert!(with(&|k| k.id = "Lights".into()).contains("lowercase"));
        assert!(with(&|k| k.title = "Lights \u{1F4A1}".into()).contains("emoji"));
        assert!(with(&|k| k.open = Some(2)).contains("one thing"));
        assert!(
            with(&|k| {
                k.ask = None;
                k.open = Some(12)
            })
            .contains("1 to 9")
        );
        assert!(with(&|k| k.ask = None).contains("needs"));
        assert!(
            with(&|k| {
                k.ask = None;
                k.run = Some(vec![])
            })
            .contains("starts with a program")
        );
        assert!(!dir.join("aperture.json").exists());

        // A key of Strix moved to Super Alt L in Settings takes it
        let own: Own = [("search".to_string(), "Super Alt L".to_string())].into();
        let e = add(&system(), &own, &dir, "strix", lights()).unwrap_err();
        assert!(e.contains("already \"Search\""), "{e}");
    }

    #[test]
    fn a_command_line_and_a_plate() {
        let dir = scratch("run");
        let run = Key {
            id: "notes".into(),
            keys: "Super Alt N".into(),
            title: "Notes".into(),
            run: Some(vec!["ghostty".into(), "-e".into(), "nvim".into()]),
            ..Key::default()
        };
        let open = Key {
            id: "today".into(),
            keys: "Super Alt T".into(),
            title: "Today".into(),
            open: Some(2),
            ..Key::default()
        };
        add(&system(), &Own::new(), &dir, "strix", run).unwrap();
        let list = add(&system(), &Own::new(), &dir, "strix", open).unwrap();
        let desk = desk_keys(&list);
        assert_eq!(desk[0].run, ["ghostty", "-e", "nvim"]);
        assert_eq!((desk[1].act.as_str(), desk[1].arg.as_str()), ("open", "2"));
        let rows = hotkeys(&list);
        assert_eq!(rows[1].target, "Plate 2");
        assert_eq!(rows[0].group, "Desktop 0");
        // Two keys of the assistant cannot share a combination either
        let twice = Key {
            id: "other".into(),
            keys: "Super Alt N".into(),
            title: "Other".into(),
            open: Some(1),
            ..Key::default()
        };
        assert!(
            add(&system(), &Own::new(), &dir, "strix", twice)
                .unwrap_err()
                .contains("already \"Notes\"")
        );
    }
}
