//! What the staff do on Livio's desktop: the tools `desktop_*` that the staff service asks for and
//! this service runs in the session (docs/desktop.md of StrixApp).
//!
//! Looking, pointing and arranging Aperture run at once. Everything that acts needs a grant
//! (desktop/grant.rs): Livio said yes to one task, on this machine, and it names the programs the
//! task is about. Whoever acts has a cursor of its own, drawn by the shell (desktop/cursors.rs);
//! Livio's pointer is borrowed for a stroke and given back (desktop/hand.rs).

mod aperture;
pub mod cursors;
pub mod grant;
mod hand;
pub mod hyprland;
mod keyboard;
mod open;
pub mod picture;
mod pointer;

use grant::Grant;
use serde_json::{Value, json};
use std::{env, fs, io, path::Path};

/// What a tool needs before it runs
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Needs {
    Nothing,
    /// Livio's yes: this one asks for the grant
    Yes,
    Grant,
}

pub fn needs(tool: &str) -> Option<Needs> {
    Some(match tool {
        "desktop_look" | "desktop_point" | "desktop_tiles" | "desktop_arrange" | "desktop_show" => {
            Needs::Nothing
        }
        "desktop_task" => Needs::Yes,
        "desktop_see" | "desktop_click" | "desktop_scroll" | "desktop_drag" | "desktop_type"
        | "desktop_keys" | "desktop_open" | "desktop_focus" | "desktop_close"
        | "desktop_workspace" | "desktop_done" => Needs::Grant,
        _ => return None,
    })
}

/// What stands beside the pointer while a tool runs. The summary of the service says it as done,
/// for the list of steps.
pub fn words(tool: &str, input: &Value) -> String {
    let said = |k: &str| input[k].as_str().unwrap_or("").trim();
    match tool {
        "desktop_point" => said("label").into(),
        "desktop_see" => "Looks".into(),
        "desktop_click" => "Clicks".into(),
        "desktop_scroll" => "Scrolls".into(),
        "desktop_drag" => "Drags".into(),
        "desktop_type" => "Types".into(),
        "desktop_keys" => format!("Presses {}", said("keys")),
        "desktop_open" => format!("Opens {}", said("command")),
        "desktop_focus" => "Brings it to the front".into(),
        "desktop_close" => "Closes it".into(),
        _ => String::new(),
    }
}

/// Whether there is a desktop to act on
pub fn present() -> bool {
    env::var_os("HYPRLAND_INSTANCE_SIGNATURE").is_some()
}

type Done = Result<Value, String>;

/// Written beside and moved over, so the shell never reads half a file
fn write_whole(path: &Path, text: &str) -> io::Result<()> {
    if let Some(dir) = path.parent() {
        fs::create_dir_all(dir)?;
    }
    let tmp = path.with_extension("json.tmp");
    fs::write(&tmp, text)?;
    fs::rename(&tmp, path)
}

/// A tool that needs nothing; the answer goes back to who asked
pub fn look(who: &str, tool: &str, input: &Value, label: &str) -> Done {
    let text = match tool {
        "desktop_look" => hyprland::look()?,
        "desktop_point" => {
            let at = hyprland::point_of(input).ok_or("there is no such window or point")?;
            cursors::point(who, at, label);
            "pointed".into()
        }
        "desktop_tiles" => aperture::tiles()?,
        "desktop_arrange" => aperture::arrange(input)?,
        "desktop_show" => aperture::show(input)?,
        other => return Err(format!("this desktop does not know {other}")),
    };
    Ok(json!(text))
}

/// A tool that acts, under the grant Livio gave
pub fn act(grant: &Grant, tool: &str, input: &Value, label: &str) -> Done {
    grant.holds()?;
    let done = match tool {
        "desktop_open" => open::open(grant, input, label)?,
        "desktop_workspace" => {
            let n = input["number"].as_i64().filter(|n| (1..=20).contains(n));
            let n = n.ok_or("a workspace is a number from 1 to 20")?;
            hyprland::dispatch(&format!("hl.dsp.focus({{ workspace = {n} }})"))?
        }
        _ => {
            let window = grant.window(input)?;
            cursors::point(&grant.who, window.middle(), label);
            match tool {
                "desktop_see" => return picture::seen(grant, &window),
                "desktop_click" | "desktop_scroll" | "desktop_drag" => {
                    hand::strike(grant, &window, tool, input, label)?
                }
                "desktop_type" | "desktop_keys" => keyboard::write(grant, &window, tool, input)?,
                "desktop_focus" => hyprland::focus(&window.address)?,
                "desktop_close" => hyprland::dispatch(&format!(
                    "hl.dsp.window.close({{ window = \"address:{}\" }})",
                    window.address
                ))?,
                other => return Err(format!("this desktop does not know {other}")),
            }
        }
    };
    Ok(json!(done))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_pointer_says_what_happens_now() {
        let input = json!({ "keys": "ctrl+s", "command": "ghostty", "label": "Here" });
        for tool in ["see", "click", "scroll", "drag", "type", "focus", "close"] {
            assert_ne!(words(&format!("desktop_{tool}"), &input), "", "{tool}");
        }
        assert_eq!(words("desktop_keys", &input), "Presses ctrl+s");
        assert_eq!(words("desktop_open", &input), "Opens ghostty");
        assert_eq!(words("desktop_point", &input), "Here");
    }
}
