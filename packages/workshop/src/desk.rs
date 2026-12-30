//! What the desktop does for a card: the message that one waits, the window that asks for the password, and the keyring.

use crate::place;
use serde_json::Value;
use std::{
    io::{Read, Write},
    os::unix::process::CommandExt,
    process::{Child, Command, Stdio},
    thread,
    time::{Duration, Instant},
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
        let Some(mut child) = self.0.take() else {
            return;
        };
        // Told to stop, and not killed, it takes the message off the screen first
        if let Ok(pid) = i32::try_from(child.id()) {
            // SAFETY: plain call, and nobody has waited for the child yet
            unsafe { libc::kill(pid, libc::SIGINT) };
        }
        let began = Instant::now();
        while matches!(child.try_wait(), Ok(None)) && began.elapsed() < Duration::from_secs(1) {
            thread::sleep(Duration::from_millis(20));
        }
        let _ = child.kill();
        let _ = child.wait();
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
    let mut child = Command::new("notify-send");
    child
        .args(words)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null());
    // SAFETY: prctl may be called between fork and exec. The message goes with the one who asked, however that ends
    unsafe {
        child.pre_exec(|| {
            libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGINT);
            Ok(())
        })
    };
    let child = child.spawn();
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

fn keys() -> String {
    format!("{}-keys", place::ID)
}

/// Whether the keyring has a key of this name already, which a new one would take the place of
pub fn has_key(name: &str) -> bool {
    let out = Command::new(keys())
        .arg("list")
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output();
    let list = out
        .ok()
        .and_then(|o| serde_json::from_slice(&o.stdout).ok());
    let list: Value = list.unwrap_or_default();
    list["keys"]
        .as_array()
        .is_some_and(|all| all.iter().any(|k| k["name"] == name))
}

/// Gives a key to the program that keeps it
pub fn keep(name: &str, note: &str, value: &str) -> Result<(), String> {
    let program = keys();
    let mut child = Command::new(&program)
        .args(["set", name, note])
        .stdin(Stdio::piped())
        .stdout(Stdio::null())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|e| format!("{program}: {e}"))?;
    let mut to = child.stdin.take().ok_or("the keyring does not listen")?;
    let given = to.write_all(value.as_bytes());
    drop(to);
    let out = child.wait_with_output().map_err(|e| e.to_string())?;
    if out.status.success() && given.is_ok() {
        return Ok(());
    }
    let said = String::from_utf8_lossy(&out.stderr);
    let why = said.lines().last().unwrap_or_default().trim();
    let why = why.strip_prefix(&format!("{program}: ")).unwrap_or(why);
    // Whatever it says, the key itself is not shown
    if why.is_empty() || why.contains(value) {
        Err("The keyring did not take it".to_owned())
    } else {
        Err(why.to_owned())
    }
}
