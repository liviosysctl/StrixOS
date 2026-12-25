//! What Hyprland knows of the desktop, and what it is told to do.

use super::pointer::Room;
use crate::run::within;
use serde_json::{Value, json};
use std::{process::Command, time::Duration};

/// How long Hyprland may take to answer
const PATIENCE: Duration = Duration::from_secs(5);

pub fn ask(what: &str) -> Value {
    within(Command::new("hyprctl").args(["-j", what]), PATIENCE)
        .ok()
        .and_then(|(_, said)| serde_json::from_slice(&said).ok())
        .unwrap_or(Value::Null)
}

fn list(what: &str) -> Result<Vec<Value>, String> {
    // Without this answer a list would be empty, and it would be taken that nothing is open
    let all = ask(what).as_array().cloned();
    all.ok_or_else(|| "Hyprland did not answer".into())
}

pub fn dispatch(lua: &str) -> Result<String, String> {
    let (ok, said) = within(Command::new("hyprctl").args(["dispatch", lua]), PATIENCE)?;
    let said = String::from_utf8_lossy(&said).trim().to_string();
    if ok && (said.is_empty() || said == "ok") {
        Ok("done".into())
    } else {
        Err(format!("Hyprland: {said}"))
    }
}

pub fn focus(address: &str) -> Result<String, String> {
    dispatch(&format!(
        "hl.dsp.focus({{ window = \"address:{address}\" }})"
    ))
}

/// A window, in layout pixels
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Window {
    pub address: String,
    pub class: String,
    pub title: String,
    /// By this grim takes a picture of it alone
    pub stable_id: String,
    pub pid: u32,
    pub at: (i64, i64),
    pub size: (i64, i64),
    /// It is on a workspace that is shown now
    pub visible: bool,
    pub floating: bool,
    pub fullscreen: bool,
    /// How many windows had the keyboard after it
    pub since: i64,
}

impl Window {
    fn read(c: &Value) -> Option<Self> {
        let pair = |k: &str| Some((c[k][0].as_i64()?, c[k][1].as_i64()?));
        let text = |k: &str| c[k].as_str().unwrap_or("").to_string();
        (c["mapped"] == true).then_some(())?;
        Some(Self {
            address: text("address"),
            class: text("class"),
            title: text("title"),
            stable_id: text("stableId"),
            pid: c["pid"].as_u64().unwrap_or(0) as u32,
            at: pair("at")?,
            size: pair("size")?,
            visible: c["visible"] == true && c["hidden"] != true,
            floating: c["floating"] == true,
            fullscreen: c["fullscreen"].as_i64().unwrap_or(0) > 1,
            since: c["focusHistoryID"].as_i64().unwrap_or(i64::MAX),
        })
    }

    pub fn middle(&self) -> (i64, i64) {
        (self.at.0 + self.size.0 / 2, self.at.1 + self.size.1 / 2)
    }

    pub fn holds(&self, at: (i64, i64)) -> bool {
        within_box(self.at, self.size, at)
    }
}

/// Every window, the lowest first
pub fn windows() -> Result<Vec<Window>, String> {
    Ok(list("clients")?.iter().filter_map(Window::read).collect())
}

/// The window that has the keyboard
pub fn active() -> Option<String> {
    ask("activewindow")["address"].as_str().map(str::to_string)
}

/// A window address as Hyprland gives it: 0x and hex digits only
pub fn address(input: &Value) -> Result<String, String> {
    let a = input["window"].as_str().unwrap_or("").trim();
    let hex = a.strip_prefix("0x").unwrap_or(a);
    if hex.is_empty() || !hex.chars().all(|c| c.is_ascii_hexdigit()) {
        return Err(format!("not a window address: {a}"));
    }
    Ok(format!("0x{hex}"))
}

/// Where Livio's pointer is
pub fn pointer() -> Option<(i64, i64)> {
    let p = ask("cursorpos");
    Some((p["x"].as_i64()?, p["y"].as_i64()?))
}

/// The part of the layout the monitors fill, in layout pixels: a scaled one takes less of it
/// than it has pixels, a turned one is as wide as it was high
pub fn room() -> Result<Room, String> {
    let all: Vec<(i64, i64, i64, i64)> = list("monitors")?.iter().filter_map(area).collect();
    Room::around(&all).ok_or_else(|| "there is no screen".into())
}

fn area(m: &Value) -> Option<(i64, i64, i64, i64)> {
    let scale = m["scale"].as_f64().filter(|s| *s > 0.0).unwrap_or(1.0);
    let length = |k: &str| Some((m[k].as_f64()? / scale).round() as i64);
    let (w, h) = (length("width")?, length("height")?);
    let turned = m["transform"].as_i64().unwrap_or(0) % 2 == 1;
    let (w, h) = if turned { (h, w) } else { (w, h) };
    Some((m["x"].as_i64()?, m["y"].as_i64()?, w, h))
}

pub fn locked() -> bool {
    ask("locked")["locked"] == true
}

/// A surface of the shell that lies over the windows
pub struct Layer {
    pub name: String,
    pub at: (i64, i64),
    pub size: (i64, i64),
}

impl Layer {
    pub fn holds(&self, at: (i64, i64)) -> bool {
        within_box(self.at, self.size, at)
    }
}

fn within_box(at: (i64, i64), size: (i64, i64), (x, y): (i64, i64)) -> bool {
    (at.0..at.0 + size.0).contains(&x) && (at.1..at.1 + size.1).contains(&y)
}

/// What stands over the windows now; levels 2 and 3 are the ones above them
pub fn layers() -> Vec<Layer> {
    let all = ask("layers");
    let screens = all.as_object().into_iter().flat_map(|o| o.values());
    screens
        .flat_map(|s| ["2", "3"].map(|l| s["levels"][l].as_array().cloned().unwrap_or_default()))
        .flatten()
        .filter_map(|l| {
            Some(Layer {
                name: l["namespace"].as_str()?.into(),
                at: (l["x"].as_i64()?, l["y"].as_i64()?),
                size: (l["w"].as_i64()?, l["h"].as_i64()?),
            })
        })
        .collect()
}

/// Where a call points to: its window, or its point
pub fn point_of(input: &Value) -> Option<(i64, i64)> {
    if let Ok(a) = address(input) {
        let all = windows().ok()?;
        return all.iter().find(|w| w.address == a).map(Window::middle);
    }
    Some((input["x"].as_i64()?, input["y"].as_i64()?))
}

/// The monitors and windows, as the staff are told of them
pub fn look() -> Result<String, String> {
    let pick = |v: &Value, keys: &[&str]| -> Value {
        let kept = keys.iter().map(|k| ((*k).to_string(), v[*k].clone()));
        Value::Object(kept.collect())
    };
    let monitors: Vec<Value> = list("monitors")?
        .iter()
        .map(|m| {
            let mut one = pick(m, &["name", "x", "y", "width", "height", "focused"]);
            one["workspace"] = m["activeWorkspace"]["id"].clone();
            one
        })
        .collect();
    let active = active();
    let windows: Vec<Value> = list("clients")?
        .iter()
        .filter(|c| c["mapped"] == true)
        .map(|c| {
            let mut one = pick(c, &["address", "class", "title", "at", "size"]);
            one["workspace"] = c["workspace"]["id"].clone();
            one["focused"] = json!(c["address"].as_str() == active.as_deref());
            one
        })
        .collect();
    Ok(json!({ "monitors": monitors, "windows": windows }).to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn addresses() {
        assert_eq!(address(&json!({ "window": "0x61ab" })).unwrap(), "0x61ab");
        assert!(address(&json!({ "window": "0x61\" })" })).is_err());
        assert!(address(&json!({})).is_err());
    }

    #[test]
    fn a_monitor_takes_what_it_shows() {
        let m = |scale: f64, transform: i64| json!({ "x": 100, "y": 0, "width": 2560, "height": 1440, "scale": scale, "transform": transform });
        assert_eq!(area(&m(1.0, 0)), Some((100, 0, 2560, 1440)));
        assert_eq!(area(&m(1.6, 0)), Some((100, 0, 1600, 900)));
        assert_eq!(area(&m(1.0, 1)), Some((100, 0, 1440, 2560)));
    }
}
