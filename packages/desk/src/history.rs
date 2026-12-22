//! `<id>-history record|list|undo ID`: what was changed in Settings, and going back. The files
//! Settings writes are watched by <id>-history.path (modules/desktop/history.nix), which runs
//! `record` after every change: it compares them with the copies it kept and notes in words what
//! is different. `undo` puts the files of one change back as they were and makes the desktop read
//! them again; that is noted as a change of its own.
//!
//! Kept in ~/.local/state/<id>/history: log.json (the last 200 changes), current/ (the files as
//! last seen) and blobs/ (every content a change can go back to, by its hash).

use crate::run::{config_home, home, ok, quiet};
use crate::{Call, usage};
use serde_json::{Map, Value, json};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

const KEPT: usize = 200;

/// What the desktop does so a group's files count again after an undo
#[derive(Clone, Copy, PartialEq)]
enum Reload {
    Hyprland,
    Idle,
    NightLight,
    Nothing,
}

/// Files Settings writes together: the first says what changed, the others are made from it
struct Group {
    id: &'static str,
    page: &'static str,
    files: &'static [&'static str],
    reload: Reload,
}

const GROUPS: [Group; 8] = [
    Group {
        id: "display",
        page: "Display",
        files: &["<id>/monitors.json", "<id>/monitors.lua"],
        reload: Reload::Hyprland,
    },
    Group {
        id: "nightlight",
        page: "Display",
        files: &["<id>/nightlight.json"],
        reload: Reload::NightLight,
    },
    Group {
        id: "input",
        page: "Input",
        files: &["<id>/input.json", "<id>/input.lua"],
        reload: Reload::Hyprland,
    },
    Group {
        id: "power",
        page: "Power",
        files: &["<id>/idle.json"],
        reload: Reload::Idle,
    },
    Group {
        id: "hotkeys",
        page: "Hotkeys",
        files: &["<id>/keys.json", "<id>/keys.lua"],
        reload: Reload::Hyprland,
    },
    Group {
        id: "added-keys",
        page: "Hotkeys",
        files: &["<id>/added-keys.json", "<id>/added-keys.lua"],
        reload: Reload::Hyprland,
    },
    Group {
        id: "desktop",
        page: "Desktop",
        files: &["<id>/desktop.json"],
        reload: Reload::Nothing,
    },
    Group {
        id: "apps",
        page: "Default apps",
        files: &["mimeapps.list"],
        reload: Reload::Nothing,
    },
];

struct Store {
    dir: PathBuf,
    config: PathBuf,
    id: String,
}

impl Store {
    fn path(&self, file: &str) -> PathBuf {
        self.config.join(file.replace("<id>", &self.id))
    }
    fn kept(&self, group: &str, file: &str) -> PathBuf {
        self.dir
            .join("current")
            .join(group)
            .join(file.replace("<id>/", ""))
    }
    fn blob(&self, hash: &str) -> PathBuf {
        self.dir.join("blobs").join(hash)
    }
    fn log(&self) -> Vec<Value> {
        let text = fs::read_to_string(self.dir.join("log.json")).unwrap_or_default();
        serde_json::from_str::<Value>(&text)
            .ok()
            .and_then(|v| v.as_array().cloned())
            .unwrap_or_default()
    }
    fn write_log(&self, log: &[Value]) -> Result<(), String> {
        let start = log.len().saturating_sub(KEPT);
        write(
            &self.dir.join("log.json"),
            &format!("{:#}\n", Value::Array(log[start..].to_vec())),
        )
    }
    /// Keeps a content and names it by its hash
    fn keep(&self, content: &str) -> Result<String, String> {
        let hash = fnv(content);
        let path = self.blob(&hash);
        if !path.exists() {
            write(&path, content)?;
        }
        Ok(hash)
    }
}

fn write(path: &Path, content: &str) -> Result<(), String> {
    if let Some(dir) = path.parent() {
        fs::create_dir_all(dir).map_err(|e| format!("{}: {e}", dir.display()))?;
    }
    let new = path.with_extension("history-new");
    fs::write(&new, content)
        .and_then(|()| fs::rename(&new, path))
        .map_err(|e| format!("{}: {e}", path.display()))
}

/// FNV-1a, 64 bit: the same hash in every version of the program
fn fnv(text: &str) -> String {
    let mut hash: u64 = 0xcbf2_9ce4_8422_2325;
    for byte in text.bytes() {
        hash ^= u64::from(byte);
        hash = hash.wrapping_mul(0x0100_0000_01b3);
    }
    format!("{hash:016x}")
}

pub fn run(call: &Call, args: &[String]) -> Result<ExitCode, String> {
    let dir = std::env::var_os("XDG_STATE_HOME")
        .filter(|d| !d.is_empty())
        .map_or_else(|| home().join(".local/state"), PathBuf::from)
        .join(&call.id)
        .join("history");
    let store = Store {
        dir,
        config: config_home(),
        id: call.id.clone(),
    };
    let words: Vec<&str> = args.iter().map(String::as_str).collect();
    match words.as_slice() {
        ["record"] => record(&store, now()).map(|()| ExitCode::SUCCESS),
        ["list"] => {
            println!("{:#}", list(&store));
            Ok(ExitCode::SUCCESS)
        }
        ["undo", id] => {
            let id: u64 = id.parse().map_err(|_| "ID is a number from list")?;
            undo(&store, id)?;
            Ok(ExitCode::SUCCESS)
        }
        _ => Ok(usage(call, "record|list|undo ID")),
    }
}

fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_secs())
}

fn record(store: &Store, at: u64) -> Result<(), String> {
    // Settings writes a group's files one after the other: let them all arrive
    if at > 0 {
        std::thread::sleep(Duration::from_millis(400));
    }
    if let Err(e) = crate::defaults::as_file(&store.path("mimeapps.list")) {
        eprintln!("{e}");
    }
    let first_time = !store.dir.join("current").exists();
    let mut log = store.log();
    let undoing = fs::read_to_string(store.dir.join("undoing"))
        .ok()
        .and_then(|t| t.trim().parse::<u64>().ok());
    let _ = fs::remove_file(store.dir.join("undoing"));
    for group in &GROUPS {
        let mut before = Map::new();
        let mut changed_main = false;
        let mut changed_any = false;
        let mut lines = Vec::new();
        for (index, file) in group.files.iter().enumerate() {
            let now_text = fs::read_to_string(store.path(file)).ok();
            let kept_path = store.kept(group.id, file);
            let kept_text = fs::read_to_string(&kept_path).ok();
            if now_text == kept_text {
                continue;
            }
            changed_any = true;
            before.insert(
                (*file).to_string(),
                match &kept_text {
                    Some(text) => json!(store.keep(text)?),
                    None => Value::Null,
                },
            );
            if index == 0 {
                changed_main = true;
                lines = describe(
                    group.id,
                    kept_text.as_deref().unwrap_or(""),
                    now_text.as_deref().unwrap_or(""),
                );
            }
            match &now_text {
                Some(text) => write(&kept_path, text)?,
                None => {
                    let _ = fs::remove_file(&kept_path);
                }
            }
        }
        if first_time || !changed_any || !changed_main || lines.is_empty() {
            continue;
        }
        let id = log
            .iter()
            .filter_map(|e| e["id"].as_u64())
            .max()
            .unwrap_or(0)
            + 1;
        log.push(json!({
            "id": id, "at": at, "group": group.id, "page": group.page,
            "lines": lines, "before": before, "undoes": undoing,
        }));
        if let Some(undone) = undoing
            && let Some(entry) = log.iter_mut().find(|e| e["id"].as_u64() == Some(undone))
        {
            entry["undone"] = json!(true);
        }
    }
    fs::create_dir_all(store.dir.join("current")).map_err(|e| e.to_string())?;
    store.write_log(&log)
}

/// The changes, newest first; only the newest change of each page can be undone, since undoing
/// an older one would also take back what came after it
fn list(store: &Store) -> Value {
    let log = store.log();
    let mut seen: Vec<String> = Vec::new();
    let mut out = Vec::new();
    for entry in log.iter().rev() {
        let group = entry["group"].as_str().unwrap_or_default().to_string();
        let newest = !seen.contains(&group);
        seen.push(group);
        let mut entry = entry.clone();
        entry["canUndo"] = json!(newest && entry["undone"] != true);
        if let Some(object) = entry.as_object_mut() {
            object.remove("before");
        }
        out.push(entry);
    }
    Value::Array(out)
}

fn undo(store: &Store, id: u64) -> Result<(), String> {
    let log = store.log();
    let entry = log
        .iter()
        .find(|e| e["id"].as_u64() == Some(id))
        .ok_or("no such change")?;
    let allowed = list(store)
        .as_array()
        .and_then(|l| {
            l.iter()
                .find(|e| e["id"].as_u64() == Some(id))
                .map(|e| e["canUndo"] == true)
        })
        .unwrap_or(false);
    if !allowed {
        return Err("only the newest change of a page can be undone, once".into());
    }
    let group = GROUPS
        .iter()
        .find(|g| entry["group"] == g.id)
        .ok_or("unknown page")?;
    write(&store.dir.join("undoing"), &id.to_string())?;
    let before = entry["before"].as_object().cloned().unwrap_or_default();
    for (file, hash) in before {
        let target = store.path(&file);
        match hash.as_str() {
            Some(hash) => {
                let text =
                    fs::read_to_string(store.blob(hash)).map_err(|e| format!("{hash}: {e}"))?;
                write(&target, &text)?;
            }
            None => {
                let _ = fs::remove_file(&target);
            }
        }
    }
    match group.reload {
        Reload::Hyprland => {
            ok("hyprctl", &["reload"]);
        }
        Reload::Idle => {
            if quiet(
                "systemctl",
                &["--user", "is-active", "--quiet", "hypridle.service"],
            ) {
                ok("systemctl", &["--user", "restart", "hypridle.service"]);
            }
        }
        Reload::NightLight => {
            ok(&format!("{}-nightlight", store.id), &["apply"]);
        }
        Reload::Nothing => {}
    }
    Ok(())
}

/// Every value of a JSON document under its path, "eDP-1.scale"
fn flatten(value: &Value, prefix: &str, out: &mut Vec<(String, Value)>) {
    match value {
        Value::Object(map) => {
            for (key, inner) in map {
                let path = if prefix.is_empty() {
                    key.clone()
                } else {
                    format!("{prefix}.{key}")
                };
                flatten(inner, &path, out);
            }
        }
        other if !prefix.is_empty() => out.push((prefix.to_string(), other.clone())),
        _ => {}
    }
}

/// [Default Applications] of mimeapps.list as paths and values
fn ini(text: &str) -> Vec<(String, Value)> {
    let mut inside = false;
    let mut out = Vec::new();
    for line in text.lines().map(str::trim) {
        if line.starts_with('[') {
            inside = line == "[Default Applications]";
        } else if inside && let Some((k, v)) = line.split_once('=') {
            out.push((
                k.trim().to_string(),
                json!(v.trim().trim_end_matches(';').trim_end_matches(".desktop")),
            ));
        }
    }
    out
}

fn shown(value: Option<&Value>, group: &str) -> String {
    match value {
        None | Some(Value::Null) => "not set".into(),
        Some(Value::Bool(true)) => "on".into(),
        Some(Value::Bool(false)) => "off".into(),
        Some(Value::Number(n)) if group == "power" => {
            let s = n.as_u64().unwrap_or_default();
            if s == 0 {
                "never".into()
            } else if s < 3600 {
                format!("{} min", s / 60)
            } else {
                format!("{} h", s / 3600)
            }
        }
        Some(Value::Number(n)) if group == "nightlight" => format!("{n} K"),
        Some(Value::Number(n)) => n.to_string(),
        Some(Value::String(s)) if s.is_empty() => "none".into(),
        Some(Value::String(s)) => s.clone(),
        Some(other) => other.to_string(),
    }
}

/// What a path is called on its page
fn label(group: &str, path: &str) -> String {
    let words = |s: &str| s.replace(['_', '-'], " ");
    match group {
        "display" => {
            let (screen, key) = path.split_once('.').unwrap_or(("", path));
            let what = match key {
                "scale" => "Scale",
                "size" => "Resolution",
                "rate" => "Refresh rate",
                "place" => "Place",
                "mirror" => "Mirrors",
                "off" => "Off",
                "vrr" => "Adaptive sync",
                other => other,
            };
            format!("{what} of {screen}")
        }
        "power" => {
            let (power, action) = path.split_once('.').unwrap_or((path, ""));
            let what = match action {
                "dim" => "Dim the screen",
                "lock" => "Lock",
                "off" => "Screen off",
                "sleep" => "Sleep",
                other => other,
            };
            format!(
                "{what} {}",
                if power == "battery" {
                    "on battery"
                } else {
                    "on power"
                }
            )
        }
        "nightlight" => match path {
            "warmth" => "Warmth of the night light".into(),
            "from" => "Night light from".into(),
            "to" => "Night light to".into(),
            other => words(other),
        },
        "desktop" => match path {
            "clock" => "Clock on the desktop".into(),
            "sounds" => "Sounds of the desktop".into(),
            "restore" => "Open the apps of the last session".into(),
            other => words(other),
        },
        "apps" => format!("Opens {path}"),
        "hotkeys" => format!("Keys of {}", words(path)),
        _ => {
            let mut text = words(path).replace('.', " ");
            if let Some(first) = text.get(..1) {
                text = first.to_uppercase() + &text[1..];
            }
            text
        }
    }
}

/// The differences between two versions of a group's first file, one line each
fn describe(group: &str, before: &str, after: &str) -> Vec<String> {
    if group == "added-keys" {
        return added_keys(before, after);
    }
    let parse = |text: &str| -> Vec<(String, Value)> {
        if group == "apps" {
            return ini(text);
        }
        let mut out = Vec::new();
        flatten(
            &serde_json::from_str(text).unwrap_or(Value::Null),
            "",
            &mut out,
        );
        out
    };
    let (old, new) = (parse(before), parse(after));
    let find = |list: &[(String, Value)], key: &str| {
        list.iter().find(|(k, _)| k == key).map(|(_, v)| v.clone())
    };
    let keys: Vec<String> = old
        .iter()
        .chain(new.iter())
        .map(|(k, _)| k.clone())
        .collect();
    let mut seen = Vec::new();
    let mut lines = Vec::new();
    for key in keys {
        if seen.contains(&key) {
            continue;
        }
        seen.push(key.clone());
        let (a, b) = (find(&old, &key), find(&new, &key));
        if a != b {
            lines.push(format!(
                "{}: {} → {}",
                label(group, &key),
                shown(a.as_ref(), group),
                shown(b.as_ref(), group)
            ));
        }
    }
    lines
}

/// The hotkeys a person added (a list of id, title and keys): which came, which went, and the
/// keys of which changed
fn added_keys(before: &str, after: &str) -> Vec<String> {
    let parse = |text: &str| -> Vec<Value> { serde_json::from_str(text).unwrap_or_default() };
    let (old, new) = (parse(before), parse(after));
    let find = |list: &[Value], id: &Value| list.iter().find(|k| k["id"] == *id).cloned();
    let title = |k: &Value| k["title"].as_str().unwrap_or_default().to_string();
    let keys = |k: &Value| match k["keys"].as_str() {
        Some(keys) if !keys.is_empty() => keys.to_string(),
        _ => "none".into(),
    };
    let mut lines = Vec::new();
    for k in &old {
        match find(&new, &k["id"]) {
            None => lines.push(format!("Removed hotkey {}", title(k))),
            Some(now) if keys(&now) != keys(k) => {
                lines.push(format!("{}: {} → {}", title(&now), keys(k), keys(&now)));
            }
            Some(_) => {}
        }
    }
    for k in new.iter().filter(|k| find(&old, &k["id"]).is_none()) {
        lines.push(format!("Added hotkey {}", title(k)));
    }
    lines
}

#[cfg(test)]
mod tests {
    use super::*;

    fn store(name: &str) -> Store {
        let base = std::env::temp_dir().join(format!("desk-history-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        Store {
            dir: base.join("state"),
            config: base.join("config"),
            id: "strix".into(),
        }
    }

    #[test]
    fn says_in_words_what_changed() {
        let lines = describe(
            "power",
            r#"{"battery":{"lock":300}}"#,
            r#"{"battery":{"lock":600},"ac":{"dim":0}}"#,
        );
        assert_eq!(
            lines,
            [
                "Lock on battery: 5 min → 10 min",
                "Dim the screen on power: not set → never"
            ]
        );
        let lines = describe(
            "display",
            r#"{"eDP-1":{"scale":1.25}}"#,
            r#"{"eDP-1":{"scale":1.5}}"#,
        );
        assert_eq!(lines, ["Scale of eDP-1: 1.25 → 1.5"]);
        let lines = describe(
            "apps",
            "[Default Applications]\ntext/html=firefox.desktop\n",
            "[Default Applications]\ntext/html=zen.desktop;\n",
        );
        assert_eq!(lines, ["Opens text/html: firefox → zen"]);
        assert_eq!(
            describe("desktop", r#"{"clock":true}"#, r#"{"clock":false}"#),
            ["Clock on the desktop: on → off"]
        );
        assert_eq!(
            describe("nightlight", "", r#"{"warmth":3800,"from":"21:00"}"#),
            [
                "Night light from: not set → 21:00",
                "Warmth of the night light: not set → 3800 K"
            ]
        );
        let browser = r#"{"id":"added-1","title":"Browser","keys":"","entry":"app:zen.desktop"}"#;
        let processes = r#"{"id":"added-2","title":"Processes","keys":"Super B","run":"btop"}"#;
        assert_eq!(
            describe("added-keys", "", &format!("[{browser}]")),
            ["Added hotkey Browser"]
        );
        assert_eq!(
            describe(
                "added-keys",
                &format!("[{browser},{processes}]"),
                &format!(
                    "[{}]",
                    browser.replace(r#""keys":"""#, r#""keys":"Super Z""#)
                )
            ),
            ["Browser: none → Super Z", "Removed hotkey Processes"]
        );
    }

    #[test]
    fn records_a_change_and_undoes_it() {
        let store = store("undo");
        let monitors = store.path("<id>/monitors.json");
        let lua = store.path("<id>/monitors.lua");
        write(&monitors, r#"{"eDP-1":{"scale":1.25}}"#).unwrap();
        write(&lua, "old").unwrap();
        // The first look only takes copies
        record(&store, 0).unwrap();
        assert!(store.log().is_empty());
        write(&monitors, r#"{"eDP-1":{"scale":1.5}}"#).unwrap();
        write(&lua, "new").unwrap();
        record(&store, 0).unwrap();
        let listed = list(&store);
        assert_eq!(listed[0]["lines"][0], "Scale of eDP-1: 1.25 → 1.5");
        assert_eq!(listed[0]["canUndo"], true);
        // Undo needs hyprctl, which is missing here: the files come back all the same
        undo(&store, 1).unwrap();
        assert_eq!(fs::read_to_string(&lua).unwrap(), "old");
        record(&store, 0).unwrap();
        let listed = list(&store);
        assert_eq!(listed[0]["undoes"], 1);
        assert_eq!(listed[0]["lines"][0], "Scale of eDP-1: 1.5 → 1.25");
        assert_eq!(listed[1]["undone"], true);
        assert_eq!(listed[1]["canUndo"], false);
        assert!(undo(&store, 1).is_err());
        let _ = fs::remove_dir_all(store.dir.parent().unwrap());
    }

    #[test]
    fn a_file_made_from_another_alone_is_no_change() {
        let store = store("lua");
        write(&store.path("<id>/keys.lua"), "a").unwrap();
        record(&store, 0).unwrap();
        write(&store.path("<id>/keys.lua"), "b").unwrap();
        record(&store, 0).unwrap();
        assert!(store.log().is_empty());
        let _ = fs::remove_dir_all(store.dir.parent().unwrap());
    }
}
