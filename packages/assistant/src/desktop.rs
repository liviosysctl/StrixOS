//! GLaDOS's hands on the desktop: the tools `desktop_*` that GLaDOS (on DEG-BOT-01) asks for and
//! this service runs, in the session, through Hyprland and wtype.
//!
//! GLaDOS has her own cursor, drawn by the shell (GladosCursor.qml) from the file
//! `$XDG_RUNTIME_DIR/<id>/glados-cursor.json`: where it points, its label, and whether it asks.
//! Livio's pointer is never moved. Looking and pointing run at once; every other tool waits for
//! Livio's yes, and the cursor shows what it is about while it waits and while it acts.

use crate::config;
use serde_json::{Value, json};
use std::{
    env, fs,
    path::PathBuf,
    process::{Command, Stdio},
    time::{SystemTime, UNIX_EPOCH},
};

/// The tools that run without a yes
pub fn free(name: &str) -> bool {
    matches!(name, "desktop_look" | "desktop_point")
}

/// Whether there is a desktop to act on
pub fn present() -> bool {
    env::var_os("HYPRLAND_INSTANCE_SIGNATURE").is_some()
}

fn cursor_file() -> Option<PathBuf> {
    env::var("XDG_RUNTIME_DIR")
        .ok()
        .map(|d| PathBuf::from(d).join(config::id()).join("glados-cursor.json"))
}

fn now_ms() -> u128 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis())
        .unwrap_or(0)
}

fn hyprctl_json(what: &str) -> Value {
    Command::new("hyprctl")
        .args(["-j", what])
        .output()
        .ok()
        .and_then(|o| serde_json::from_slice(&o.stdout).ok())
        .unwrap_or(Value::Null)
}

fn dispatch(lua: &str) -> Result<String, String> {
    let out = Command::new("hyprctl")
        .args(["dispatch", lua])
        .output()
        .map_err(|e| format!("hyprctl: {e}"))?;
    let said = String::from_utf8_lossy(&out.stdout).trim().to_string();
    if out.status.success() && (said.is_empty() || said == "ok") {
        Ok("done".into())
    } else {
        Err(format!("Hyprland: {said}"))
    }
}

/// A window address as Hyprland gives it: 0x and hex digits only
fn address(input: &Value) -> Result<String, String> {
    let a = input["window"].as_str().unwrap_or("").trim();
    let hex = a.strip_prefix("0x").unwrap_or(a);
    if hex.is_empty() || !hex.chars().all(|c| c.is_ascii_hexdigit()) {
        return Err(format!("not a window address: {a}"));
    }
    Ok(format!("0x{hex}"))
}

/// The middle of a window, in layout pixels
fn window_centre(addr: &str) -> Option<(i64, i64)> {
    let clients = hyprctl_json("clients");
    let c = clients.as_array()?.iter().find(|c| c["address"] == addr)?;
    let (x, y) = (c["at"][0].as_i64()?, c["at"][1].as_i64()?);
    let (w, h) = (c["size"][0].as_i64()?, c["size"][1].as_i64()?);
    Some((x + w / 2, y + h / 2))
}

/// Where the cursor goes for a call: its window, its point, or the focused window
fn target(name: &str, input: &Value) -> Option<(i64, i64)> {
    if let Ok(a) = address(input) {
        return window_centre(&a);
    }
    if let (Some(x), Some(y)) = (input["x"].as_i64(), input["y"].as_i64()) {
        return Some((x, y));
    }
    if matches!(name, "desktop_type" | "desktop_keys") {
        let active = hyprctl_json("activewindow");
        if let Some(a) = active["address"].as_str() {
            return window_centre(a);
        }
    }
    // Opening and changing the workspace: the middle of the focused monitor
    let monitors = hyprctl_json("monitors");
    let m = monitors.as_array()?.iter().find(|m| m["focused"] == true)?;
    Some((
        m["x"].as_i64()? + m["width"].as_i64()? / 2,
        m["y"].as_i64()? + m["height"].as_i64()? / 2,
    ))
}

/// Put GLaDOS's cursor at what a call is about; `asks` while it waits for Livio
pub fn point(name: &str, input: &Value, label: &str, asks: bool) {
    let Some(file) = cursor_file() else { return };
    let Some((x, y)) = target(name, input) else { return };
    let body = json!({ "x": x, "y": y, "label": label, "asks": asks, "at": now_ms() as u64 });
    let _ = fs::write(file, body.to_string());
}

/// The cursor leaves
pub fn hide() {
    if let Some(file) = cursor_file() {
        let _ = fs::write(file, json!({ "hidden": true, "at": now_ms() as u64 }).to_string());
    }
}

fn look() -> String {
    let monitors: Vec<Value> = hyprctl_json("monitors")
        .as_array()
        .cloned()
        .unwrap_or_default()
        .iter()
        .map(|m| json!({ "name": m["name"], "x": m["x"], "y": m["y"], "width": m["width"], "height": m["height"], "focused": m["focused"], "workspace": m["activeWorkspace"]["id"] }))
        .collect();
    let active = hyprctl_json("activewindow")["address"].clone();
    let windows: Vec<Value> = hyprctl_json("clients")
        .as_array()
        .cloned()
        .unwrap_or_default()
        .iter()
        .filter(|c| c["mapped"] == true)
        .map(|c| json!({ "address": c["address"], "class": c["class"], "title": c["title"], "workspace": c["workspace"]["id"], "at": c["at"], "size": c["size"], "focused": c["address"] == active }))
        .collect();
    json!({ "monitors": monitors, "windows": windows }).to_string()
}

fn wtype(args: &[String]) -> Result<String, String> {
    let st = Command::new("wtype")
        .args(args)
        .status()
        .map_err(|e| format!("wtype: {e}"))?;
    if st.success() { Ok("done".into()) } else { Err("wtype failed".into()) }
}

/// "ctrl+shift+t" as wtype's arguments
fn keys_args(keys: &str) -> Result<Vec<String>, String> {
    let parts: Vec<&str> = keys.split('+').map(str::trim).filter(|p| !p.is_empty()).collect();
    let (key, mods) = parts.split_last().ok_or("no key")?;
    let mut mods_named = vec![];
    for m in mods {
        mods_named.push(match m.to_ascii_lowercase().as_str() {
            "ctrl" | "control" => "ctrl",
            "shift" => "shift",
            "alt" => "alt",
            "super" | "logo" | "win" | "meta" => "logo",
            other => return Err(format!("not a modifier: {other}")),
        });
    }
    if !key.chars().all(|c| c.is_ascii_alphanumeric() || c == '_') {
        return Err(format!("not a key name: {key}"));
    }
    let mut args = vec![];
    for m in &mods_named {
        args.push("-M".into());
        args.push(m.to_string());
    }
    args.push("-k".into());
    args.push(key.to_string());
    for m in mods_named.iter().rev() {
        args.push("-m".into());
        args.push(m.to_string());
    }
    Ok(args)
}

/// Run one tool; the text goes back to GLaDOS ("error: …" when it failed)
pub fn run(name: &str, input: &Value, label: &str) -> String {
    if name != "desktop_look" {
        point(name, input, label, false);
    }
    let r: Result<String, String> = match name {
        "desktop_look" => Ok(look()),
        "desktop_point" => Ok("pointed".into()),
        "desktop_open" => {
            let words: Vec<String> = input["command"]
                .as_str()
                .unwrap_or("")
                .split_whitespace()
                .map(str::to_string)
                .collect();
            if words.is_empty() {
                Err("no command".into())
            } else {
                Command::new("uwsm")
                    .args(["app", "--"])
                    .args(&words)
                    .stdin(Stdio::null())
                    .stdout(Stdio::null())
                    .stderr(Stdio::null())
                    .spawn()
                    .map(|_| "started".to_string())
                    .map_err(|e| format!("could not start: {e}"))
            }
        }
        "desktop_focus" => address(input).and_then(|a| dispatch(&format!("hl.dsp.focus({{ window = \"address:{a}\" }})"))),
        "desktop_close" => address(input).and_then(|a| dispatch(&format!("hl.dsp.window.close({{ window = \"address:{a}\" }})"))),
        "desktop_workspace" => match input["number"].as_i64() {
            Some(n) if (1..=20).contains(&n) => dispatch(&format!("hl.dsp.focus({{ workspace = {n} }})")),
            _ => Err("a workspace is a number from 1 to 20".into()),
        },
        "desktop_type" => match input["text"].as_str() {
            Some(t) if !t.is_empty() && t.len() <= 4000 => wtype(&["--".into(), t.into()]),
            _ => Err("nothing to type, or too much".into()),
        },
        "desktop_keys" => keys_args(input["keys"].as_str().unwrap_or("")).and_then(|a| wtype(&a)),
        other => Err(format!("this desktop does not know {other}")),
    };
    match r {
        Ok(s) => s,
        Err(e) => format!("error: {e}"),
    }
}

#[cfg(test)]
mod tests {
    use serde_json::json;

    #[test]
    fn keys() {
        assert_eq!(
            super::keys_args("ctrl+shift+t").unwrap(),
            ["-M", "ctrl", "-M", "shift", "-k", "t", "-m", "shift", "-m", "ctrl"]
        );
        assert_eq!(super::keys_args("Return").unwrap(), ["-k", "Return"]);
        assert!(super::keys_args("ctrl+;rm").is_err());
        assert!(super::keys_args("hyper+a").is_err());
    }

    #[test]
    fn addresses() {
        assert_eq!(super::address(&json!({ "window": "0x61ab" })).unwrap(), "0x61ab");
        assert!(super::address(&json!({ "window": "0x61\" })" })).is_err());
        assert!(super::address(&json!({})).is_err());
    }
}
