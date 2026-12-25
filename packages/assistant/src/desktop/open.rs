//! Starting a program of the task.

use super::{cursors, grant::Grant, hyprland};
use serde_json::Value;
use std::{
    process::{Command, Stdio},
    thread,
};

pub fn open(grant: &Grant, input: &Value, label: &str) -> Result<String, String> {
    let command = input["command"].as_str().unwrap_or("");
    let words: Vec<&str> = command.split_whitespace().collect();
    if words.is_empty() {
        return Err("no command".into());
    }
    grant.may_open(command)?;
    let before = hyprland::windows()?;
    if let Ok(room) = hyprland::room() {
        let middle = (room.x + room.width / 2, room.y + room.height / 2);
        cursors::point(&grant.who, middle, label);
    }
    let mut child = Command::new("uwsm")
        .args(["app", "--"])
        .args(&words)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|e| format!("could not start: {e}"))?;
    grant.opens(child.id(), before.into_iter().map(|w| w.address).collect());
    // Waited for beside, else every program they opened stays as a zombie
    thread::spawn(move || child.wait());
    Ok("started; desktop_look says when its window is there".into())
}
