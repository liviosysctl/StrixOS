//! Whether somebody plays: GameMode runs, or the workspace in front has a window in full screen. The same two signs the
//! desktop goes by (shell/qml/Play.qml).

use serde_json::Value;
use std::process::{Command, Stdio};

fn heard(program: &str, words: &[&str]) -> Option<String> {
    let out = Command::new(program)
        .args(words)
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output()
        .ok()?;
    String::from_utf8(out.stdout).ok()
}

pub fn on() -> bool {
    let mode = heard("gamemoded", &["-s"]).is_some_and(|said| said.contains("is active"));
    mode || heard("hyprctl", &["-j", "activeworkspace"])
        .and_then(|said| serde_json::from_str::<Value>(&said).ok())
        .is_some_and(|front| front["hasfullscreen"] == true)
}
