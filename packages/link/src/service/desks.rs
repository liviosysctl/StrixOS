//! The desks and their windows, as Hyprland knows them, and what the phone does with them.
//! A desk is a workspace; the first workspace is Desktop 0, the desk of the assistant, and the
//! desks people count from 1 follow (shell/hypr/hyprland.lua, shell/qml/Desks.qml).

use link::{Desk, DeskControl, Window};
use serde_json::Value;

use crate::hypr;

/// The workspace of Desktop 0.
const ZERO: i64 = 1;

/// The desks with their windows, lowest first; `None` when Hyprland does not answer.
pub fn desks() -> Option<Vec<Desk>> {
    Some(build(
        &hypr::json("workspaces")?,
        &hypr::json("clients")?,
        &hypr::json("activeworkspace")?,
        &hypr::json("activewindow").unwrap_or(Value::Null),
    ))
}

/// The app (class) of the window in front; empty on an empty desk.
pub fn front_app() -> String {
    hypr::json("activewindow")
        .and_then(|window| window["class"].as_str().map(str::to_owned))
        .unwrap_or_default()
}

fn build(workspaces: &Value, clients: &Value, active: &Value, focused: &Value) -> Vec<Desk> {
    let active = active["id"].as_i64();
    let focused = focused["address"].as_str();
    let list = |value: &Value| value.as_array().cloned().unwrap_or_default();
    let mut desks: Vec<Desk> = list(workspaces)
        .iter()
        .filter_map(|workspace| workspace["id"].as_i64())
        // the special workspaces (scratchpad) have numbers below zero
        .filter(|id| *id >= ZERO)
        .filter_map(|id| {
            Some(Desk {
                id: i32::try_from(id).ok()?,
                name: format!("Desktop {}", id - ZERO),
                active: active == Some(id),
                windows: Vec::new(),
            })
        })
        .collect();
    desks.sort_by_key(|desk| desk.id);
    desks.dedup_by_key(|desk| desk.id);
    for client in list(clients) {
        let (Some(address), Some(on)) = (
            client["address"].as_str(),
            client["workspace"]["id"].as_i64(),
        ) else {
            continue;
        };
        if client["mapped"].as_bool() == Some(false) {
            continue;
        }
        let Some(desk) = desks.iter_mut().find(|desk| i64::from(desk.id) == on) else {
            continue;
        };
        desk.windows.push(Window {
            address: address.to_owned(),
            title: client["title"].as_str().unwrap_or_default().to_owned(),
            app: client["class"].as_str().unwrap_or_default().to_owned(),
            focused: focused == Some(address),
        });
    }
    desks
}

/// The name of a window as the dispatchers take it; only what Hyprland itself hands out, since
/// it goes into a line of Lua.
fn selector(address: &str) -> Option<String> {
    let digits = address.strip_prefix("0x")?;
    (!digits.is_empty() && digits.len() <= 16 && digits.bytes().all(|b| b.is_ascii_hexdigit()))
        .then(|| format!("\"address:{address}\""))
}

/// The dispatcher that does what the phone asked; `None` for a window no compositor names so.
pub fn dispatcher(control: &DeskControl) -> Option<String> {
    Some(match control {
        DeskControl::Show { desk } => format!("hl.dsp.focus({{ workspace = {desk} }})"),
        DeskControl::Focus { window } => {
            format!("hl.dsp.focus({{ window = {} }})", selector(window)?)
        }
        DeskControl::Close { window } => {
            format!("hl.dsp.window.close({{ window = {} }})", selector(window)?)
        }
        DeskControl::Move { window, desk } => format!(
            "hl.dsp.window.move({{ workspace = {desk}, window = {}, follow = false }})",
            selector(window)?
        ),
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn windows_stand_on_their_desks_and_the_scratchpad_is_left_out() {
        let workspaces = json!([{ "id": 3 }, { "id": 1 }, { "id": -98, "name": "special:scratchpad" }, { "id": 2 }]);
        let clients = json!([
            { "address": "0xaa", "workspace": { "id": 2 }, "class": "zen-beta", "title": "Strix", "mapped": true },
            { "address": "0xbb", "workspace": { "id": 3 }, "class": "com.mitchellh.ghostty", "title": "zsh", "mapped": true },
            { "address": "0xcc", "workspace": { "id": -98 }, "class": "btop", "title": "btop", "mapped": true },
            { "address": "0xdd", "workspace": { "id": 3 }, "class": "ghost", "title": "", "mapped": false }
        ]);
        let desks = build(
            &workspaces,
            &clients,
            &json!({ "id": 3 }),
            &json!({ "address": "0xbb" }),
        );
        let names: Vec<&str> = desks.iter().map(|d| d.name.as_str()).collect();
        assert_eq!(names, ["Desktop 0", "Desktop 1", "Desktop 2"]);
        assert!(desks[0].windows.is_empty() && !desks[0].active);
        assert_eq!(desks[1].windows[0].app, "zen-beta");
        assert!(desks[2].active && desks[2].windows.len() == 1 && desks[2].windows[0].focused);
    }

    #[test]
    fn a_window_goes_into_lua_only_by_an_address() {
        let close = |window: &str| {
            dispatcher(&DeskControl::Close {
                window: window.into(),
            })
        };
        assert_eq!(
            close("0x55d0c0ffee").as_deref(),
            Some("hl.dsp.window.close({ window = \"address:0x55d0c0ffee\" })")
        );
        assert_eq!(close("0x1\" }) os.execute(\"id"), None);
        assert_eq!(close("class:zen"), None);
        assert_eq!(
            dispatcher(&DeskControl::Move {
                window: "0xaa".into(),
                desk: 4
            })
            .as_deref(),
            Some(
                "hl.dsp.window.move({ workspace = 4, window = \"address:0xaa\", follow = false })"
            )
        );
        assert_eq!(
            dispatcher(&DeskControl::Show { desk: 2 }).as_deref(),
            Some("hl.dsp.focus({ workspace = 2 })")
        );
    }
}
