//! What the doctor says about what happened lately: a new version that did not start and was
//! left for the one before it (packages/boot-menu), and how the backups go (backup.rs).

use crate::backup::{now, when};
use crate::checks::Checks;
use serde_json::Value;
use std::fs;
use std::path::Path;

/// How long a start that went back is worth a look
const RECENT: u64 = 14 * 24 * 3600;
/// A backup older than this is worth a look
const STALE: u64 = 7 * 24 * 3600;

fn read(path: &Path) -> Option<Value> {
    serde_json::from_str(&fs::read_to_string(path).ok()?).ok()
}

pub fn recent(checks: &mut Checks, state: &Path) {
    let id = checks.id.to_string();
    checks.title("Starts and backups");
    let went_back = read(&state.join(&id).join("boot/went-back.json"));
    match went_back {
        Some(record)
            if now().saturating_sub(record["at"].as_u64().unwrap_or_default()) < RECENT =>
        {
            let text = |key: &str| record[key].as_str().unwrap_or_default().to_string();
            checks.look(
                &format!("{} did not start, so {} starts again", text("failed"), text("kept")),
                &format!("sudo {id}-update brings a fixed version once there is one; {id}-generations lists both"),
            );
        }
        _ => checks.ok("The last new version started"),
    }

    let status = read(&state.join(&id).join("backup/status.json")).unwrap_or_default();
    let setup = format!("Settings › Backup, or sudo {id}-backup setup");
    let last = status["last"]["at"].as_u64();
    let message = status["message"].as_str().unwrap_or_default();
    match status["state"].as_str().unwrap_or("off") {
        "off" => checks.look("No backup is set up", &setup),
        "failed" => checks.fail(
            &format!("The last backup failed: {message}"),
            &format!("{id}-backup status"),
        ),
        _ => match last {
            None => checks.look("No backup has worked yet", message),
            Some(at) if now().saturating_sub(at) > STALE => checks.look(
                &format!("The last backup is from {}", when(at)),
                if message.is_empty() {
                    "Settings › Backup makes one now"
                } else {
                    message
                },
            ),
            Some(at) => checks.ok(&format!("The last backup is from {}", when(at))),
        },
    }
}
