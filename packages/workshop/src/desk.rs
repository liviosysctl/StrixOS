//! What the desktop does for a card: the message that one waits, and the window that asks for the password.

use crate::place;
use std::{
    io::Read,
    process::{Child, Command, Stdio},
    thread,
};

/// The password, in the window the system asks with everywhere
pub fn seal() -> Result<(), String> {
    let action = format!("{}.workshop.yes", place::ID);
    let me = std::process::id().to_string();
    let words = [
        "--action-id",
        &action,
        "--process",
        &me,
        "--allow-user-interaction",
    ];
    let out = Command::new("pkcheck")
        .args(words)
        .stdin(Stdio::null())
        .output();
    let out = out.map_err(|e| format!("pkcheck: {e}"))?;
    if out.status.success() {
        Ok(())
    } else {
        Err("Without the password it is no yes".to_owned())
    }
}

/// The message on the desktop. A press on it opens the window; it is over when nobody waits any more
pub struct Told(Option<Child>);

impl Drop for Told {
    fn drop(&mut self) {
        if let Some(mut child) = self.0.take() {
            let _ = child.kill();
            let _ = child.wait();
        }
    }
}

pub fn tell(line: &str) -> Told {
    let name = format!("{}-workshop", place::ID);
    let hint = format!("string:desktop-entry:{name}");
    let words = [
        "--app-name",
        "Workshop",
        "--icon",
        &format!("{}-app", place::ID),
        "--hint",
        &hint,
        "--action",
        "default=Open",
        "--",
        "Waits for you",
        line,
    ];
    let child = Command::new("notify-send")
        .args(words)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn();
    let Ok(mut child) = child else {
        return Told(None);
    };
    if let (Some(mut said), Ok(me)) = (child.stdout.take(), std::env::current_exe()) {
        thread::spawn(move || {
            let mut word = String::new();
            if said.read_to_string(&mut word).is_ok() && word.trim() == "default" {
                let _ = Command::new(me)
                    .arg("waiting")
                    .stdin(Stdio::null())
                    .stdout(Stdio::null())
                    .stderr(Stdio::null())
                    .spawn();
            }
        });
    }
    Told(Some(child))
}
