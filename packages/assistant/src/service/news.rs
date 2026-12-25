//! The messages of the staff as notifications of the desktop, from the last one seen on.

use super::{Service, http::Call};
use crate::{config, names};
use serde_json::Value;
use std::{env, fs, path::PathBuf, process::Command, sync::Arc, thread, time::Duration};

pub fn watch(service: &Arc<Service>) {
    let file = config::state_dir().join("last-message");
    let mut seen: Option<i64> = fs::read_to_string(&file)
        .ok()
        .and_then(|s| s.trim().parse().ok());
    loop {
        if service.account.is_signed_in()
            && let Some(newest) = look(service, seen)
            && seen != Some(newest)
        {
            seen = Some(newest);
            let _ = fs::create_dir_all(config::state_dir());
            let _ = fs::write(&file, newest.to_string());
        }
        thread::sleep(Duration::from_secs(30));
    }
}

/// Shows what is new and gives the number of the newest; the first look only learns where it stands
fn look(service: &Service, seen: Option<i64>) -> Option<i64> {
    let mut query = vec![("limit", "20".to_string())];
    if let Some(s) = seen {
        query.push(("after", s.to_string()));
    }
    let list = service
        .app(&Call::new("GET", "/messages").query(query))
        .ok()?;
    let list = list.as_array()?;
    if seen.is_some() {
        // They come newest first
        list.iter().rev().for_each(notify);
    }
    let newest = list.iter().filter_map(|m| m["id"].as_i64()).max();
    newest.or(seen).or(Some(0))
}

fn notify(m: &Value) {
    let channel = m["channel"].as_str().unwrap_or("glados");
    let mut body = m["text"].as_str().unwrap_or("").to_string();
    if let Some(d) = m["detail"].as_str().filter(|d| !d.is_empty()) {
        body.push('\n');
        body.push_str(d);
    }
    let urgency = if matches!(channel, "anger" | "turrets") {
        "critical"
    } else {
        "normal"
    };
    let mut cmd = Command::new("notify-send");
    cmd.args(["--app-name", "GLaDOS", "--urgency", urgency]);
    // The shell shows the face of who sent it (Staff.qml reads the hint) and opens the talk of the
    // message; other readers get the portrait as the icon where one is installed
    cmd.arg(format!("--hint=string:x-strix-staff:{channel}"));
    if let Some(id) = m["id"].as_i64() {
        cmd.arg(format!("--hint=string:x-strix-message:{id}"));
    }
    if let Some(icon) = portrait(channel) {
        cmd.arg(format!("--icon={}", icon.display()));
    }
    let _ = cmd.args(["--", &names::display(channel), &body]).status();
}

fn portrait(channel: &str) -> Option<PathBuf> {
    let data = env::var_os("XDG_DATA_HOME")
        .map(PathBuf::from)
        .or_else(|| env::var_os("HOME").map(|h| PathBuf::from(h).join(".local/share")))?;
    let file = data
        .join(config::id())
        .join("icons")
        .join(format!("{channel}.png"));
    file.is_file().then_some(file)
}
