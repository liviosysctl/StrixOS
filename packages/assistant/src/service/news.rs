//! The messages of the homelab, its alarms and reminders, as notifications of the desktop, from the
//! last one seen on.

use super::{Service, http::Call};
use crate::config;
use serde_json::Value;
use std::{fs, process::Command, sync::Arc, thread, time::Duration};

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

/// Something is wrong now: the backend says so with the channel, and nowhere else. The two names after
/// `alarm` stand in messages from before 26.12.2026
fn is_alarm(m: &Value) -> bool {
    matches!(m["channel"].as_str(), Some("alarm" | "anger" | "turrets"))
}

fn notify(m: &Value) {
    let mut body = m["text"].as_str().unwrap_or("").to_string();
    if let Some(d) = m["detail"].as_str().filter(|d| !d.is_empty()) {
        body.push('\n');
        body.push_str(d);
    }
    let urgency = if is_alarm(m) { "critical" } else { "normal" };
    let _ = Command::new("notify-send")
        .args(["--app-name", "Homelab", "--urgency", urgency])
        .args(["--", "Homelab", &body])
        .status();
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn only_what_is_wrong_is_an_alarm() {
        assert!(is_alarm(&json!({ "channel": "alarm" })));
        assert!(!is_alarm(&json!({ "channel": "homelab" })));
        assert!(!is_alarm(&json!({})));
    }
}
