//! The Hyprland keybindings, made from `menu.toml`: every action with `keys`, and the
//! `[[binding]]` entries for what is not an action of Search (windows, workspaces, apps).
//! One file for Search, the cheat sheet and Hyprland, so a key shown is a key bound.
//!
//! Keys are written as on the cheat sheet: modifiers first, then one key, separated by spaces.
//! `Drag` and `RightDrag` are the left and the right mouse button held down (a binding of the
//! mouse, for moving and resizing windows). `Num0` to `Num9`, `Num/`, `Num*`, `Num-`, `Num+`,
//! `Num.` and `NumEnter` are the keys of the number block, bound by their place (`code:`): what
//! Hyprland sees of them changes with Num Lock, their place does not. Four short forms stand for
//! several bindings:
//!
//! | Written | Bindings | `{key}` becomes |
//! |---|---|---|
//! | `Super 1–9` | Super 1 to Super 9 | `1` to `9` |
//! | `Super 1–0` | Super 1 to Super 9, then Super 0 | `1` to `9`, `0` |
//! | `Super Arrows` | the four arrow keys | `left`, `right`, `up`, `down` |
//! | `Super Wheel` | the wheel turned down, then up | `mouse_down`, `mouse_up` |
//! | `Super = -` | one per key after the modifiers | the Hyprland name of the key |
//!
//! A binding does one of: `run` (a command line, started with `uwsm app` so it gets its own
//! scope) or `hypr` (a Hyprland Lua dispatcher such as `hl.dsp.window.close()`, a list with one
//! per key for the last two forms, `{key}` replaced). `{number}` is the number a digit key
//! stands for, with 0 as 10: Super 0 is the tenth workspace.
//!
//!
//! A binding with `submap = "aperture"` is a key of Desktop 0 only: Hyprland binds it inside the
//! submap of that name, which the shell enters while Desktop 0 is in front, and every other key
//! is bound for every submap (hyprland.lua). It holds Super and Alt, so it never takes a key
//! that is typed and never one of the rest of the system, and instead of run or hypr it has
//! `desk`, what Desktop 0 does: ask, open {number}, back, question, replay. Hyprland hands it
//! to the shell as a global shortcut (`hl.dsp.global("<id>:<name>")`), which shows the key and
//! does it. The assistant adds keys of its own the same way (aperture.rs).
//!
//! A key of everywhere may name a `desk` beside its `hypr`: on Desktop 0 with no window in
//! front, the desk does that instead (Super W closes the open plate where there is no window to
//! close). Hyprland decides in the key itself and falls back to the dispatcher whenever it
//! cannot tell.

use std::collections::BTreeMap;
use std::path::Path;

use serde::{Deserialize, Serialize};

use crate::sources::read_toml;

#[derive(Deserialize)]
struct MenuFile {
    #[serde(default)]
    group: Vec<Group>,
    #[serde(default)]
    action: Vec<Action>,
    #[serde(default)]
    binding: Vec<Binding>,
}

#[derive(Deserialize)]
struct Group {
    id: String,
    title: String,
    parent: Option<String>,
}

/// The fields of an action this needs; the rest is read by `sources::menu`.
#[derive(Deserialize)]
struct Action {
    id: String,
    title: String,
    group: String,
    keys: Option<String>,
    run: Option<Vec<String>>,
    #[serde(default)]
    terminal: bool,
    scope: Option<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Binding {
    pub id: String,
    pub title: String,
    /// The group on the cheat sheet
    pub group: String,
    /// What it acts on, the second line on the cheat sheet
    pub target: Option<String>,
    pub keys: String,
    pub run: Option<Vec<String>>,
    pub hypr: Option<Hypr>,
    /// Held down repeats (resizing)
    #[serde(default)]
    pub repeat: bool,
    /// Works on the lock screen too (volume, brightness)
    #[serde(default)]
    pub locked: bool,
    /// Only on Desktop 0: "aperture"
    pub submap: Option<String>,
    /// What Desktop 0 does, for a key of its submap: "ask", "open {number}", "back", ...
    /// Beside `hypr`, for a key of everywhere: what the desk does instead while no window is
    /// in front there ("close")
    pub desk: Option<String>,
}

/// The submap of Desktop 0, which the shell enters while it is in front
pub const APERTURE: &str = "aperture";

#[derive(Deserialize, Clone)]
#[serde(untagged)]
pub enum Hypr {
    One(String),
    Each(Vec<String>),
}

/// One bound key combination
#[derive(Debug, PartialEq, Clone, Default)]
pub struct Bound {
    pub id: String,
    /// "SUPER + SHIFT + RETURN"
    pub combo: String,
    /// A Lua expression giving the dispatcher
    pub dispatcher: String,
    pub description: String,
    pub repeat: bool,
    pub locked: bool,
    /// Bound inside this submap only (Desktop 0)
    pub submap: Option<String>,
    /// The key as the cheat sheet writes it ("Super Alt 3")
    pub shown: String,
    /// For a key of Desktop 0: the name of its global shortcut and what the desk does
    pub desk: Option<DeskKey>,
}

/// A key of Desktop 0 as the shell takes it: Hyprland passes it on as the global shortcut
/// `<distro>:<name>`, and the shell shows `keys` and does `act` (with `arg`), or runs `run`
#[derive(Debug, PartialEq, Clone, Default, Serialize)]
pub struct DeskKey {
    pub name: String,
    pub keys: String,
    pub title: String,
    /// ask, open, back, question, replay, run; close for a key of everywhere the desk takes over
    pub act: String,
    #[serde(skip_serializing_if = "String::is_empty")]
    pub arg: String,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub run: Vec<String>,
    /// Who made it: the assistant for the keys it added, none for those of the system
    #[serde(skip_serializing_if = "Option::is_none")]
    pub by: Option<String>,
}

/// What a key of Desktop 0 may do; `run` only for the keys of the assistant (aperture.rs)
pub const DESK_ACTS: [&str; 5] = ["ask", "open", "back", "question", "replay"];

/// What the desk may do in place of a key of everywhere, while no window is in front
pub const FRONT_ACTS: [&str; 1] = ["close"];

/// The dispatcher of a key of everywhere that Desktop 0 takes over: with no window in front and
/// the submap of the desk active, its global shortcut; otherwise, and whenever Hyprland cannot
/// say, the dispatcher it always had
pub fn without_window(distro: &str, name: &str, dispatcher: &str) -> String {
    format!(
        "function() local ok, desk = pcall(function() return hl.get_active_window() == nil and hl.get_current_submap() == {} end) if ok and desk then hl.dispatch({}) else hl.dispatch({dispatcher}) end end",
        lua_string(APERTURE),
        global(distro, name)
    )
}

/// The dispatcher of a key of Desktop 0: its global shortcut
pub fn global(distro: &str, name: &str) -> String {
    format!("hl.dsp.global({})", lua_string(&format!("{distro}:{name}")))
}

/// Holds Super and Alt: every key of Desktop 0 does, so none can be one of the rest
pub fn is_desk_combo(combo: &str) -> bool {
    let mods: Vec<&str> = combo.split(" + ").collect();
    mods.contains(&"SUPER") && mods.contains(&"ALT")
}

const MODIFIERS: [(&str, &str); 4] = [
    ("Super", "SUPER"),
    ("Shift", "SHIFT"),
    ("Ctrl", "CTRL"),
    ("Alt", "ALT"),
];

/// The Hyprland name of one key as written on the cheat sheet
fn key_name(key: &str) -> Option<String> {
    let named = match key {
        "Return" => "Return",
        "Space" => "space",
        "Print" => "Print",
        "Escape" => "Escape",
        "Tab" => "Tab",
        "=" => "equal",
        "-" => "minus",
        "." => "period",
        "," => "comma",
        "/" => "slash",
        ";" => "semicolon",
        "'" => "apostrophe",
        "[" => "bracketleft",
        "]" => "bracketright",
        "\\" => "backslash",
        "`" => "grave",
        "<" => "less",
        "$" => "dollar",
        "§" => "section",
        "Ä" => "adiaeresis",
        "Ö" => "odiaeresis",
        "Ü" => "udiaeresis",
        "Delete" => "Delete",
        "Insert" => "Insert",
        "Home" => "Home",
        "End" => "End",
        "PageUp" => "Page_Up",
        "PageDown" => "Page_Down",
        "Left" => "left",
        "Right" => "right",
        "Up" => "up",
        "Down" => "down",
        // The keys of a laptop or a media keyboard, as the cheat sheet writes them
        "VolumeUp" => "XF86AudioRaiseVolume",
        "VolumeDown" => "XF86AudioLowerVolume",
        "Mute" => "XF86AudioMute",
        "MicMute" => "XF86AudioMicMute",
        "BrightnessUp" => "XF86MonBrightnessUp",
        "BrightnessDown" => "XF86MonBrightnessDown",
        "Play" => "XF86AudioPlay",
        "Next" => "XF86AudioNext",
        "Previous" => "XF86AudioPrev",
        // The mouse: a button held down while the pointer moves
        "Drag" => "mouse:272",
        "RightDrag" => "mouse:273",
        // The number block by the place of each key (the keycode of xkb)
        "Num/" => "code:106",
        "Num*" => "code:63",
        "Num-" => "code:82",
        "Num+" => "code:86",
        "Num." => "code:91",
        "NumEnter" => "code:104",
        "Num0" => "code:90",
        "Num1" => "code:87",
        "Num2" => "code:88",
        "Num3" => "code:89",
        "Num4" => "code:83",
        "Num5" => "code:84",
        "Num6" => "code:85",
        "Num7" => "code:79",
        "Num8" => "code:80",
        "Num9" => "code:81",
        _ => "",
    };
    if !named.is_empty() {
        return Some(named.to_string());
    }
    let mut chars = key.chars();
    match (chars.next(), chars.next()) {
        (Some(c), None) if c.is_ascii_uppercase() || c.is_ascii_digit() => Some(c.to_string()),
        _ => {
            // F1 to F12
            let n = key.strip_prefix('F')?.parse::<u8>().ok()?;
            (1..=12).contains(&n).then(|| key.to_string())
        }
    }
}

/// "Super Shift 1–9" into the modifier part and the keys it stands for
pub fn expand(keys: &str) -> Result<(String, Vec<String>), String> {
    let mut mods = Vec::new();
    let mut rest = Vec::new();
    for word in keys.split_whitespace() {
        match MODIFIERS.iter().find(|(name, _)| *name == word) {
            Some((_, hypr)) if rest.is_empty() => {
                if mods.contains(hypr) {
                    return Err(format!("\"{keys}\": {word} twice"));
                }
                mods.push(*hypr);
            }
            Some(_) => return Err(format!("\"{keys}\": modifiers come before the key")),
            None => rest.push(word),
        }
    }
    let keys_out: Vec<String> = match rest.as_slice() {
        [] => return Err(format!("\"{keys}\" has no key")),
        ["1–9"] | ["1-9"] => (1..=9).map(|n| n.to_string()).collect(),
        ["1–0"] | ["1-0"] => (1..=9).chain([0]).map(|n| n.to_string()).collect(),
        ["Arrows"] => ["left", "right", "up", "down"].map(String::from).to_vec(),
        ["Wheel"] => ["mouse_down", "mouse_up"].map(String::from).to_vec(),
        words => words
            .iter()
            .map(|w| key_name(w).ok_or_else(|| format!("\"{keys}\": unknown key \"{w}\"")))
            .collect::<Result<_, _>>()?,
    };
    Ok((mods.join(" + "), keys_out))
}

/// The number a digit key stands for, 0 as 10 (the tenth workspace); other keys as they are
fn number(key: &str) -> &str {
    if key == "0" { "10" } else { key }
}

/// `{key}` and `{number}` of a dispatcher filled for one key
fn fill_key(lua: &str, key: &str) -> String {
    lua.replace("{key}", key).replace("{number}", number(key))
}

/// A combination of a mouse button held down: Hyprland binds it with `mouse = true`
pub fn is_mouse(combo: &str) -> bool {
    combo.contains("mouse:")
}

fn combo(mods: &str, key: &str) -> String {
    if mods.is_empty() {
        key.to_string()
    } else {
        format!("{mods} + {key}")
    }
}

/// A Lua string literal
pub fn lua_string(text: &str) -> String {
    let mut out = String::from("\"");
    for c in text.chars() {
        match c {
            '\\' => out.push_str("\\\\"),
            '"' => out.push_str("\\\""),
            '\n' => out.push_str("\\n"),
            c if c.is_control() => out.push_str(&format!("\\{}", c as u32)),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

/// One argv as a shell command line: words with anything but safe characters in single quotes
pub fn shell_line(argv: &[String]) -> String {
    argv.iter()
        .map(|w| {
            if !w.is_empty()
                && w.chars()
                    .all(|c| c.is_ascii_alphanumeric() || "-_./:=@%+,".contains(c))
            {
                w.clone()
            } else {
                format!("'{}'", w.replace('\'', "'\\''"))
            }
        })
        .collect::<Vec<_>>()
        .join(" ")
}

/// A command line for Hyprland: long-running programs through `uwsm app`, calls into the shell
/// and other short commands as they are
pub fn exec(argv: &[String]) -> String {
    let short = matches!(
        argv.first().map(String::as_str),
        Some("qs" | "hyprctl" | "loginctl" | "systemctl" | "wpctl" | "brightnessctl" | "playerctl")
    );
    if short {
        return exec_now(argv);
    }
    format!(
        "hl.dsp.exec_cmd({})",
        lua_string(&format!("uwsm app -- {}", shell_line(argv)))
    )
}

/// A command line for Hyprland as it is, for a short call that gives what it starts a scope of
/// its own (`<id>-search activate`)
pub fn exec_now(argv: &[String]) -> String {
    format!("hl.dsp.exec_cmd({})", lua_string(&shell_line(argv)))
}

/// Every binding of the menu file, in file order: the actions first, then `[[binding]]`.
/// Problems (unknown keys, one combination twice, a binding without anything to do) are errors.
pub fn read(path: &Path, distro: &str) -> Result<Vec<Bound>, String> {
    let file: MenuFile = read_toml(path)?;
    let fill = |argv: &[String]| -> Vec<String> {
        argv.iter().map(|w| w.replace("{id}", distro)).collect()
    };
    let mut out = Vec::new();
    let mut problems = Vec::new();

    for a in &file.action {
        let Some(keys) = &a.keys else { continue };
        // Keys that only work inside one view (the theme picker) are the view's own
        if a.scope.is_some() {
            continue;
        }
        let at = format!("action {}", a.id);
        let (mods, list) = match expand(keys) {
            Ok(x) => x,
            Err(e) => {
                problems.push(format!("{at}: {e}"));
                continue;
            }
        };
        match (&a.run, a.terminal) {
            (Some(argv), false) if list.len() == 1 => out.push(Bound {
                id: a.id.clone(),
                combo: combo(&mods, &list[0]),
                dispatcher: exec(&fill(argv)),
                description: a.title.clone(),
                repeat: false,
                locked: false,
                submap: None,
                shown: keys.clone(),
                desk: None,
            }),
            (Some(_), true) => {
                problems.push(format!("{at}: a key cannot start a terminal action yet"))
            }
            (Some(_), false) => problems.push(format!("{at}: an action has one key")),
            (None, _) => problems.push(format!("{at}: keys without run")),
        }
    }

    for b in &file.binding {
        let at = format!("binding {}", b.id);
        let (mods, list) = match expand(&b.keys) {
            Ok(x) => x,
            Err(e) => {
                problems.push(format!("{at}: {e}"));
                continue;
            }
        };
        if b.submap.is_some() {
            match desk_binding(b, &mods, &list, distro) {
                Ok(mut bound) => out.append(&mut bound),
                Err(e) => problems.push(format!("{at}: {e}")),
            }
            continue;
        }
        let dispatchers: Vec<String> = match (&b.run, &b.hypr) {
            (Some(argv), None) if list.len() == 1 => vec![exec(&fill(argv))],
            (Some(_), None) => {
                problems.push(format!("{at}: run takes one key, use hypr for several"));
                continue;
            }
            (None, Some(Hypr::One(lua))) => list.iter().map(|k| fill_key(lua, k)).collect(),
            (None, Some(Hypr::Each(each))) if each.len() == list.len() => each
                .iter()
                .zip(&list)
                .map(|(lua, k)| fill_key(lua, k))
                .collect(),
            (None, Some(Hypr::Each(each))) => {
                problems.push(format!(
                    "{at}: {} dispatchers for {} keys",
                    each.len(),
                    list.len()
                ));
                continue;
            }
            (Some(_), Some(_)) => {
                problems.push(format!("{at}: run or hypr, not both"));
                continue;
            }
            (None, None) => {
                problems.push(format!("{at}: needs run or hypr"));
                continue;
            }
        };
        // What the desk does instead while no window is in front
        let front = match &b.desk {
            None => None,
            Some(act)
                if FRONT_ACTS.contains(&act.as_str()) && b.hypr.is_some() && list.len() == 1 =>
            {
                Some(act)
            }
            Some(act) => {
                problems.push(format!(
                    "{at}: desk \"{act}\" beside hypr: one key, and one of {}",
                    FRONT_ACTS.join(", ")
                ));
                continue;
            }
        };
        for (key, dispatcher) in list.iter().zip(dispatchers) {
            if !dispatcher.starts_with("hl.dsp.") {
                problems.push(format!("{at}: hypr must be an hl.dsp dispatcher"));
                break;
            }
            let shown = shown_key(&b.keys, key);
            out.push(Bound {
                id: b.id.clone(),
                combo: combo(&mods, key),
                dispatcher: match front {
                    Some(_) => without_window(distro, &b.id, &dispatcher),
                    None => dispatcher,
                },
                description: b.title.clone(),
                repeat: b.repeat,
                locked: b.locked,
                submap: None,
                desk: front.map(|act| DeskKey {
                    name: b.id.clone(),
                    keys: shown.clone(),
                    title: b.title.clone(),
                    act: act.clone(),
                    ..DeskKey::default()
                }),
                shown,
            });
        }
    }

    let mut seen: BTreeMap<String, &str> = BTreeMap::new();
    for b in &out {
        // Hyprland does not tell Shift 1 from 1 with Shift; compare without case
        if let Some(other) = seen.insert(b.combo.to_lowercase(), &b.id) {
            problems.push(format!("{} is bound twice: {other} and {}", b.combo, b.id));
        }
    }
    if problems.is_empty() {
        Ok(out)
    } else {
        Err(problems.join("\n"))
    }
}

/// One row of the cheat sheet
#[derive(Debug, PartialEq, serde::Serialize)]
pub struct Hotkey {
    pub id: String,
    pub group: String,
    pub title: String,
    pub keys: String,
    pub target: String,
    /// Only inside one view, e.g. "picker"
    #[serde(skip_serializing_if = "Option::is_none")]
    pub scope: Option<String>,
    /// Only on Desktop 0 ("aperture"): it cannot be changed in Settings
    #[serde(skip_serializing_if = "Option::is_none")]
    pub submap: Option<String>,
    /// Who added it: a key of Desktop 0 the assistant or the person made
    #[serde(skip_serializing_if = "Option::is_none")]
    pub by: Option<String>,
    /// Added in Settings › Hotkeys: it can be removed, it has no keys of Strix to go back to
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub added: bool,
    /// Changed in Settings › Hotkeys
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub changed: bool,
}

/// The groups of the cheat sheet, in this order; others follow in file order
const SHEET_ORDER: [&str; 8] = [
    "Learn",
    "Apps",
    "Windows",
    "Workspaces",
    "Style",
    "Capture",
    "Clipboard",
    "System",
];
/// The keys of Desktop 0 come last, after every other group
pub const DESK_GROUP: &str = "Desktop 0";

/// Every key as the cheat sheet shows it: actions under the top group of the menu they sit in,
/// bindings under their own group, written as in the file ("Super 1–9" stays one row).
pub fn hotkeys(path: &Path) -> Result<Vec<Hotkey>, String> {
    let file: MenuFile = read_toml(path)?;
    let groups: BTreeMap<&str, &Group> = file.group.iter().map(|g| (g.id.as_str(), g)).collect();
    let actions: BTreeMap<&str, &Action> = file.action.iter().map(|a| (a.id.as_str(), a)).collect();
    // Up through actions and groups to the group at the top
    let top = |start: &str| -> String {
        let mut at = start;
        for _ in 0..16 {
            if let Some(a) = actions.get(at) {
                at = &a.group;
            } else if let Some(g) = groups.get(at) {
                match &g.parent {
                    Some(p) => at = p,
                    None => return g.title.clone(),
                }
            } else {
                break;
            }
        }
        at.to_string()
    };
    let mut rows: Vec<Hotkey> = file
        .action
        .iter()
        .filter_map(|a| {
            let keys = a.keys.clone()?;
            let group = top(&a.group);
            Some(Hotkey {
                id: a.id.clone(),
                target: group.clone(),
                group,
                title: a.title.clone(),
                keys,
                scope: a.scope.clone(),
                submap: None,
                by: None,
                added: false,
                changed: false,
            })
        })
        .chain(file.binding.iter().map(|b| Hotkey {
            id: b.id.clone(),
            group: b.group.clone(),
            title: b.title.clone(),
            keys: b.keys.clone(),
            target: b.target.clone().unwrap_or_default(),
            scope: None,
            submap: b.submap.clone(),
            by: None,
            added: false,
            changed: false,
        }))
        .collect();
    let rank = |g: &str| {
        if g == DESK_GROUP {
            return SHEET_ORDER.len() + 1;
        }
        SHEET_ORDER
            .iter()
            .position(|o| *o == g)
            .unwrap_or(SHEET_ORDER.len())
    };
    rows.sort_by_key(|r| rank(&r.group));
    Ok(rows)
}

/// The Lua file Hyprland requires: the keys of everywhere, then those of Desktop 0 in its submap
pub fn lua(bound: &[Bound]) -> String {
    let mut out = String::from(
        "-- The keybindings, made by `strix-search bindings` from menu.toml. Do not edit:\n\
         -- change menu.toml, or add your own in strix.desktop.extraConfig.\n\n",
    );
    for b in bound.iter().filter(|b| b.submap.is_none()) {
        out.push_str(&bind_line(b, &b.combo));
    }
    out.push_str(&submap_block(bound));
    out
}

/// The keys of Desktop 0 among `bound`, inside its submap; nothing without any
pub fn submap_block(bound: &[Bound]) -> String {
    let inner: String = bound
        .iter()
        .filter(|b| b.submap.as_deref() == Some(APERTURE))
        .map(|b| format!("    {}", bind_line(b, &b.combo)))
        .collect();
    if inner.is_empty() {
        return String::new();
    }
    format!(
        "\n-- Desktop 0 only: the shell enters this submap while it is in front\nhl.define_submap({}, function()\n{inner}end)\n",
        lua_string(APERTURE)
    )
}

/// One `[[binding]]` of Desktop 0: a global shortcut for each of its keys
fn desk_binding(
    b: &Binding,
    mods: &str,
    list: &[String],
    distro: &str,
) -> Result<Vec<Bound>, String> {
    if b.submap.as_deref() != Some(APERTURE) {
        return Err(format!(
            "desk needs submap = \"{APERTURE}\", the only submap"
        ));
    }
    if b.run.is_some() || b.hypr.is_some() {
        return Err("a key of Desktop 0 has desk, not run or hypr".into());
    }
    let Some(desk) = &b.desk else {
        return Err("a key of Desktop 0 needs desk".into());
    };
    let mut words = desk.split_whitespace();
    let act = words.next().unwrap_or_default();
    let arg = words.collect::<Vec<_>>().join(" ");
    if !DESK_ACTS.contains(&act) {
        return Err(format!("desk \"{desk}\": one of {}", DESK_ACTS.join(", ")));
    }
    let mut out = Vec::new();
    for key in list {
        let combo = combo(mods, key);
        if !is_desk_combo(&combo) {
            return Err("a key of Desktop 0 holds Super and Alt".into());
        }
        if is_mouse(&combo) {
            return Err("a key of Desktop 0 is a key, no mouse button".into());
        }
        let name = if list.len() == 1 {
            b.id.clone()
        } else {
            format!("{}-{key}", b.id)
        };
        out.push(Bound {
            id: b.id.clone(),
            combo,
            dispatcher: global(distro, &name),
            description: b.title.clone(),
            repeat: false,
            locked: false,
            submap: Some(APERTURE.into()),
            shown: shown_key(&b.keys, key),
            desk: Some(DeskKey {
                name,
                keys: shown_key(&b.keys, key),
                title: b.title.clone(),
                act: act.into(),
                arg: fill_key(&arg, key),
                run: Vec::new(),
                by: None,
            }),
        });
    }
    Ok(out)
}

/// The key as the cheat sheet writes it, for one of the keys a short form stands for:
/// "Super Alt 1–9" and key 3 give "Super Alt 3"
pub fn shown_key(written: &str, key: &str) -> String {
    let words: Vec<&str> = written.split_whitespace().collect();
    let mods: Vec<&str> = words
        .iter()
        .copied()
        .take_while(|w| MODIFIERS.iter().any(|(m, _)| m == w))
        .collect();
    let rest = &words[mods.len()..];
    let one = match rest {
        [single] if key_name(single).as_deref() == Some(key) => single.to_string(),
        _ => match key {
            "left" | "right" | "up" | "down" => {
                let mut c = key.chars();
                c.next()
                    .map(|f| f.to_uppercase().collect::<String>() + c.as_str())
                    .unwrap_or_default()
            }
            "mouse_down" => "Wheel down".into(),
            "mouse_up" => "Wheel up".into(),
            other => other.to_string(),
        },
    };
    mods.into_iter()
        .chain(std::iter::once(one.as_str()))
        .collect::<Vec<_>>()
        .join(" ")
}

/// One `hl.bind` of a binding, on `combo`
pub fn bind_line(b: &Bound, combo: &str) -> String {
    let mut opts = format!("description = {}", lua_string(&b.description));
    if is_mouse(combo) {
        opts.push_str(", mouse = true");
    }
    if b.locked {
        opts.push_str(", locked = true");
    }
    if b.repeat {
        opts.push_str(", repeating = true");
    }
    format!(
        "hl.bind({}, {}, {{ {opts} }})\n",
        lua_string(combo),
        b.dispatcher
    )
}

/// The Hyprland combination of one key as the cheat sheet writes it ("Super Shift B"), or why
/// it is not one
pub fn single_combo(keys: &str) -> Result<String, String> {
    let (mods, list) = expand(keys)?;
    match list.as_slice() {
        [key] => Ok(combo(&mods, key)),
        _ => Err(format!("\"{keys}\" is more than one key")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keys_expand() {
        assert_eq!(
            expand("Super Return").unwrap(),
            ("SUPER".into(), vec!["Return".into()])
        );
        assert_eq!(expand("Super Shift 1–9").unwrap().1.len(), 9);
        assert_eq!(expand("Super Shift 1–9").unwrap().0, "SUPER + SHIFT");
        assert_eq!(
            expand("Super Arrows").unwrap().1,
            ["left", "right", "up", "down"]
        );
        assert_eq!(expand("Super = -").unwrap().1, ["equal", "minus"]);
        assert_eq!(expand("Super Shift 1–0").unwrap().1.last().unwrap(), "0");
        assert_eq!(expand("Super Shift 1–0").unwrap().1.len(), 10);
        assert_eq!(expand("Super Wheel").unwrap().1, ["mouse_down", "mouse_up"]);
        assert_eq!(expand("Super Drag").unwrap().1, ["mouse:272"]);
        assert_eq!(expand("Super RightDrag").unwrap().1, ["mouse:273"]);
        assert_eq!(expand("Super .").unwrap().1, ["period"]);
        assert_eq!(expand("Super Shift Ü").unwrap().1, ["udiaeresis"]);
        assert_eq!(expand("Super Num/").unwrap().1, ["code:106"]);
        assert_eq!(expand("Ctrl Num7").unwrap().1, ["code:79"]);
        assert_eq!(single_combo("Super NumEnter").unwrap(), "SUPER + code:104");
        assert_eq!(shown_key("Super Num/", "code:106"), "Super Num/");
        assert_eq!(expand("Ctrl Alt Delete").unwrap().1, ["Delete"]);
        assert_eq!(
            expand("Print").unwrap(),
            (String::new(), vec!["Print".into()])
        );
        assert_eq!(expand("Ctrl Print").unwrap().0, "CTRL");
        assert_eq!(
            expand("Super Ctrl Space").unwrap(),
            ("SUPER + CTRL".into(), vec!["space".into()])
        );
        for bad in [
            "Super",
            "Super Super K",
            "K Super",
            "Super Hyper",
            "Super k",
            "Super F13",
        ] {
            assert!(expand(bad).is_err(), "{bad}");
        }
    }

    #[test]
    fn quoting() {
        assert_eq!(lua_string("a \"b\" \\c"), "\"a \\\"b\\\" \\\\c\"");
        assert_eq!(
            shell_line(&["qs".into(), "ipc".into(), "call".into()]),
            "qs ipc call"
        );
        assert_eq!(
            shell_line(&["echo".into(), "it's".into(), "".into()]),
            "echo 'it'\\''s' ''"
        );
    }

    fn file(text: &str) -> std::path::PathBuf {
        use std::sync::atomic::{AtomicU32, Ordering};
        static N: AtomicU32 = AtomicU32::new(0);
        let p = std::env::temp_dir().join(format!(
            "bindings-{}-{}.toml",
            std::process::id(),
            N.fetch_add(1, Ordering::Relaxed)
        ));
        std::fs::write(&p, text).unwrap();
        p
    }

    #[test]
    fn actions_and_bindings() {
        let p = file(
            r#"
[[action]]
id = "lock"
title = "Lock"
group = "system"
keys = "Super Escape"
run = ["loginctl", "lock-session"]

[[action]]
id = "keep"
title = "Keep this theme"
group = "theme"
keys = "K"
scope = "picker"
run = ["qs", "ipc", "call", "theme", "keep"]

[[action]]
id = "update"
title = "Update"
group = "update"
run = ["{id}-update"]

[[binding]]
id = "terminal"
title = "Terminal"
group = "Apps"
keys = "Super Return"
run = ["ghostty"]

[[binding]]
id = "go"
title = "Go to workspace"
group = "Workspaces"
keys = "Super 1–9"
hypr = "hl.dsp.focus({ workspace = {key} })"

[[binding]]
id = "grow"
title = "Grow or shrink"
group = "Windows"
keys = "Super = -"
hypr = ["hl.dsp.window.resize({ x = 40, y = 40, relative = true })", "hl.dsp.window.resize({ x = -40, y = -40, relative = true })"]
repeat = true
"#,
        );
        let bound = read(&p, "strix").unwrap();
        assert_eq!(bound.len(), 1 + 1 + 9 + 2);
        assert_eq!(bound[0].combo, "SUPER + Escape");
        assert_eq!(
            bound[0].dispatcher,
            "hl.dsp.exec_cmd(\"loginctl lock-session\")"
        );
        assert_eq!(
            bound[1].dispatcher,
            "hl.dsp.exec_cmd(\"uwsm app -- ghostty\")"
        );
        assert_eq!(bound[2].combo, "SUPER + 1");
        assert_eq!(bound[2].dispatcher, "hl.dsp.focus({ workspace = 1 })");
        assert!(bound[12].dispatcher.contains("x = -40"));
        let text = lua(&bound);
        assert!(text.contains("hl.bind(\"SUPER + equal\", hl.dsp.window.resize({ x = 40, y = 40, relative = true }), { description = \"Grow or shrink\", repeating = true })"));
        assert!(!text.contains("theme keep"));
    }

    #[test]
    fn the_mouse_and_the_tenth_workspace() {
        let p = file(
            r#"
[[binding]]
id = "go"
title = "Go to workspace"
group = "Workspaces"
keys = "Super 1–0"
hypr = "hl.dsp.focus({ workspace = {number} })"

[[binding]]
id = "drag"
title = "Move with the mouse"
group = "Windows"
keys = "Super Drag"
hypr = "hl.dsp.window.drag()"

[[binding]]
id = "wheel"
title = "Scroll through the workspaces"
group = "Workspaces"
keys = "Super Wheel"
hypr = ['hl.dsp.focus({ workspace = "e+1" })', 'hl.dsp.focus({ workspace = "e-1" })']
"#,
        );
        let bound = read(&p, "strix").unwrap();
        assert_eq!(bound.len(), 10 + 1 + 2);
        assert_eq!(bound[9].combo, "SUPER + 0");
        assert_eq!(bound[9].dispatcher, "hl.dsp.focus({ workspace = 10 })");
        assert_eq!(bound[0].dispatcher, "hl.dsp.focus({ workspace = 1 })");
        let text = lua(&bound);
        assert!(text.contains(
            "hl.bind(\"SUPER + mouse:272\", hl.dsp.window.drag(), { description = \"Move with the mouse\", mouse = true })"
        ));
        assert!(
            text.contains("hl.bind(\"SUPER + mouse_down\", hl.dsp.focus({ workspace = \"e+1\" })")
        );
        assert!(!text.contains("mouse_down\", hl.dsp.focus({ workspace = \"e+1\" }), { description = \"Scroll through the workspaces\", mouse"));
    }

    #[test]
    fn the_cheat_sheet() {
        let p = file(
            r#"
[[group]]
id = "style"
title = "Style"

[[action]]
id = "theme"
title = "Theme"
group = "style"

[[action]]
id = "keep"
title = "Keep this theme"
group = "theme"
keys = "K"
scope = "picker"
run = ["x"]

[[binding]]
id = "terminal"
title = "Terminal"
group = "Apps"
target = "Ghostty"
keys = "Super Return"
run = ["ghostty"]

[[binding]]
id = "search"
title = "Search"
group = "Learn"
keys = "Super Space"
run = ["x"]
"#,
        );
        let rows = hotkeys(&p).unwrap();
        let order: Vec<(&str, &str)> = rows
            .iter()
            .map(|r| (r.group.as_str(), r.title.as_str()))
            .collect();
        assert_eq!(
            order,
            [
                ("Learn", "Search"),
                ("Apps", "Terminal"),
                ("Style", "Keep this theme")
            ]
        );
        assert_eq!(rows[2].scope.as_deref(), Some("picker"));
        assert_eq!(rows[1].target, "Ghostty");
    }

    #[test]
    fn problems_are_listed() {
        let p = file(
            r#"
[[action]]
id = "a"
title = "A"
group = "g"
keys = "Super K"
run = ["x"]

[[binding]]
id = "b"
title = "B"
group = "G"
keys = "Super K"
hypr = "hl.dsp.window.close()"

[[binding]]
id = "c"
title = "C"
group = "G"
keys = "Super Arrows"
hypr = ["hl.dsp.focus({ direction = \"left\" })"]

[[binding]]
id = "d"
title = "D"
group = "G"
keys = "Super D"
hypr = "os.execute('x')"

[[binding]]
id = "e"
title = "E"
group = "G"
keys = "Super Nope"
run = ["x"]
"#,
        );
        let e = read(&p, "strix").unwrap_err();
        assert!(e.contains("SUPER + K is bound twice: a and b"), "{e}");
        assert!(e.contains("binding c: 1 dispatchers for 4 keys"), "{e}");
        assert!(
            e.contains("binding d: hypr must be an hl.dsp dispatcher"),
            "{e}"
        );
        assert!(e.contains("unknown key \"Nope\""), "{e}");
    }

    #[test]
    fn laptop_keys_work_on_the_lock_screen() {
        assert_eq!(
            key_name("VolumeUp").as_deref(),
            Some("XF86AudioRaiseVolume")
        );
        assert_eq!(
            key_name("BrightnessDown").as_deref(),
            Some("XF86MonBrightnessDown")
        );
        assert_eq!(key_name("Volume"), None);
        let text = lua(&[Bound {
            id: "volume-up".into(),
            combo: "XF86AudioRaiseVolume".into(),
            dispatcher: "hl.dsp.exec_cmd(\"wpctl\")".into(),
            description: "Louder".into(),
            repeat: true,
            locked: true,
            ..Bound::default()
        }]);
        assert!(
            text.contains("{ description = \"Louder\", locked = true, repeating = true }"),
            "{text}"
        );
    }

    #[test]
    fn keys_of_desktop_zero() {
        let p = file(
            r#"
[[binding]]
id = "desk-open"
title = "Open plate"
group = "Desktop 0"
target = "Plate"
keys = "Super Alt 1–9"
submap = "aperture"
desk = "open {number}"

[[binding]]
id = "desk-ask"
title = "Ask GLaDOS"
group = "Desktop 0"
target = "GLaDOS"
keys = "Super Alt Space"
submap = "aperture"
desk = "ask"

[[binding]]
id = "terminal"
title = "Terminal"
group = "Apps"
keys = "Super Return"
run = ["ghostty"]
"#,
        );
        let bound = read(&p, "strix").unwrap();
        assert_eq!(bound.len(), 11);
        let three = &bound[2];
        assert_eq!(three.combo, "SUPER + ALT + 3");
        assert_eq!(three.dispatcher, "hl.dsp.global(\"strix:desk-open-3\")");
        let desk = three.desk.as_ref().unwrap();
        assert_eq!(
            (desk.keys.as_str(), desk.act.as_str(), desk.arg.as_str()),
            ("Super Alt 3", "open", "3")
        );
        assert_eq!(bound[9].desk.as_ref().unwrap().keys, "Super Alt Space");

        let text = lua(&bound);
        let (everywhere, desk0) = text
            .split_once("hl.define_submap(\"aperture\", function()")
            .expect("a submap");
        assert!(everywhere.contains("hl.bind(\"SUPER + Return\""), "{text}");
        assert!(!everywhere.contains("ALT + 3"), "{text}");
        assert!(
            desk0
                .contains("    hl.bind(\"SUPER + ALT + space\", hl.dsp.global(\"strix:desk-ask\")"),
            "{text}"
        );
        assert!(desk0.trim_end().ends_with("end)"), "{text}");

        let rows = hotkeys(&p).unwrap();
        assert_eq!(rows.last().unwrap().group, "Desktop 0");
        assert_eq!(rows.last().unwrap().submap.as_deref(), Some("aperture"));
        assert_eq!(rows[0].submap, None);
    }

    #[test]
    fn desktop_zero_refuses() {
        for (keys, desk, extra, problem) in [
            ("Super 4", "ask", "", "Super and Alt"),
            ("Super Alt 4", "dance", "", "one of ask"),
            ("Super Alt 4", "ask", "run = [\"x\"]", "not run or hypr"),
            ("Super Alt Drag", "ask", "", "no mouse"),
        ] {
            let p = file(&format!(
                "[[binding]]\nid = \"d\"\ntitle = \"D\"\ngroup = \"Desktop 0\"\nkeys = \"{keys}\"\nsubmap = \"aperture\"\ndesk = \"{desk}\"\n{extra}\n"
            ));
            let e = read(&p, "strix").unwrap_err();
            assert!(e.contains(problem), "{keys} {desk}: {e}");
        }
        let p = file(
            "[[binding]]\nid = \"d\"\ntitle = \"D\"\ngroup = \"G\"\nkeys = \"Super Alt 4\"\nsubmap = \"other\"\ndesk = \"ask\"\n",
        );
        assert!(read(&p, "strix").unwrap_err().contains("only submap"));
    }

    #[test]
    fn the_desk_takes_a_key_over_without_a_window() {
        let p = file(
            "[[binding]]\nid = \"close-window\"\ntitle = \"Close window\"\ngroup = \"Windows\"\nkeys = \"Super W\"\nhypr = \"hl.dsp.window.close()\"\ndesk = \"close\"\n",
        );
        let bound = read(&p, "strix").unwrap();
        assert_eq!(bound.len(), 1);
        // Bound everywhere, not in the submap, so Settings can still give it other keys
        assert_eq!(bound[0].submap, None);
        assert_eq!(
            bound[0].dispatcher,
            "function() local ok, desk = pcall(function() return hl.get_active_window() == nil and hl.get_current_submap() == \"aperture\" end) if ok and desk then hl.dispatch(hl.dsp.global(\"strix:close-window\")) else hl.dispatch(hl.dsp.window.close()) end end"
        );
        let desk = bound[0].desk.as_ref().unwrap();
        assert_eq!(
            (desk.name.as_str(), desk.keys.as_str(), desk.act.as_str()),
            ("close-window", "Super W", "close")
        );
        assert!(lua(&bound).contains("hl.bind(\"SUPER + W\", function() local ok, desk"));
        assert!(!lua(&bound).contains("hl.define_submap"));

        // Only beside a dispatcher, on one key, and only what the desk can do in a window's place
        for (keys, rest, problem) in [
            (
                "Super W",
                "hypr = \"hl.dsp.window.close()\"\ndesk = \"ask\"",
                "one of close",
            ),
            ("Super W", "run = [\"x\"]\ndesk = \"close\"", "beside hypr"),
            (
                "Super 1–9",
                "hypr = \"hl.dsp.window.close()\"\ndesk = \"close\"",
                "one key",
            ),
        ] {
            let p = file(&format!(
                "[[binding]]\nid = \"c\"\ntitle = \"C\"\ngroup = \"G\"\nkeys = \"{keys}\"\n{rest}\n"
            ));
            let e = read(&p, "strix").unwrap_err();
            assert!(e.contains(problem), "{keys} {rest}: {e}");
        }
    }
}
