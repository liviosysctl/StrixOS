//! `<id>-update --watch SINCE`: the update the shell started as a service, shown as it runs.

use crate::machine::setting;
use crate::{Outcome, run};
use std::process::Command;
use std::thread::sleep;
use std::time::Duration;

/// The service is running from the moment it leaves inactive until it is inactive or failed
/// again
fn running(unit: &str) -> bool {
    let state = run::read("systemctl", &["show", "-P", "ActiveState", unit]);
    matches!(
        state.as_str(),
        "activating" | "active" | "deactivating" | "reloading"
    )
}

/// The service was started at `since` or later
fn started(unit: &str, since: u64) -> bool {
    let show = ["show", "-P", "InactiveExitTimestamp", "--timestamp=unix"];
    let left = run::read("systemctl", &[&show[..], &[unit]].concat());
    left.trim_start_matches('@')
        .parse::<u64>()
        .is_ok_and(|left| left >= since)
}

pub fn run(since: u64) -> Outcome {
    let unit = setting("UPDATE_UNIT").ok_or_else(|| "UPDATE_UNIT is not set".to_string())?;
    let mut follower = Command::new("journalctl")
        .args(["--follow", "--output=cat"])
        .args(["--since", &format!("@{since}"), "--unit", &unit])
        .spawn()
        .ok();
    for _ in 0..50 {
        if started(&unit, since) {
            break;
        }
        sleep(Duration::from_millis(200));
    }
    while running(&unit) {
        sleep(Duration::from_secs(1));
    }
    // The last lines reach the journal a moment after the service ends
    sleep(Duration::from_secs(1));
    if let Some(follower) = &mut follower {
        let _ = follower.kill();
        let _ = follower.wait();
    }
    let status = run::read("systemctl", &["show", "-P", "ExecMainStatus", &unit]);
    if let Some(check) = setting("UPDATE_CHECK_UNIT") {
        run::quiet("systemctl", &["--user", "start", &check]);
    }
    Ok(status.parse().unwrap_or(1))
}
