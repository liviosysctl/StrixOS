//! The desktop's clipboard through wl-clipboard: `wl-paste --watch` calls this program back with
//! every text that is copied, `wl-copy` puts the phone's text on it.

use std::process::Stdio;
use std::sync::Mutex;

use tokio::io::AsyncWriteExt;
use tokio::process::{Child, Command};

/// MIME type password managers set on what they copy; such text never leaves the desktop.
const SECRET_HINT: &str = "x-kde-passwordManagerHint";

#[derive(Default)]
pub struct Clipboard {
    /// The last text that came from the phone, so it is not sent straight back.
    from_phone: Mutex<Option<String>>,
}

impl Clipboard {
    /// Starts the watcher; it lives as long as the returned child.
    pub fn watch() -> Option<Child> {
        let program = std::env::current_exe().ok()?;
        Command::new("wl-paste")
            .args(["--type", "text", "--watch"])
            .arg(program)
            .arg("clipboard-changed")
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .kill_on_drop(true)
            .spawn()
            .map_err(|e| eprintln!("cannot watch the clipboard: {e}"))
            .ok()
    }

    /// Text copied on the desktop that should go to the phone, or `None`.
    pub async fn changed(&self, text: String) -> Option<String> {
        if text.trim().is_empty() {
            return None;
        }
        if self.from_phone.lock().ok()?.as_deref() == Some(text.as_str()) {
            return None;
        }
        if is_secret().await {
            return None;
        }
        Some(text)
    }

    pub async fn set(&self, text: &str) {
        if let Ok(mut last) = self.from_phone.lock() {
            *last = Some(text.to_owned());
        }
        let child = Command::new("wl-copy")
            .stdin(Stdio::piped())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn();
        match child {
            Ok(mut child) => {
                if let Some(mut stdin) = child.stdin.take() {
                    let _ = stdin.write_all(text.as_bytes()).await;
                }
                let _ = child.wait().await;
            }
            Err(e) => eprintln!("cannot run wl-copy: {e}"),
        }
    }

    /// What is on the clipboard now, if it is text.
    pub async fn current() -> Option<String> {
        let output = Command::new("wl-paste")
            .args(["--no-newline", "--type", "text"])
            .stderr(Stdio::null())
            .output()
            .await
            .ok()?;
        let text = String::from_utf8(output.stdout).ok()?;
        (!text.is_empty()).then_some(text)
    }
}

async fn is_secret() -> bool {
    let Ok(output) = Command::new("wl-paste")
        .arg("--list-types")
        .stderr(Stdio::null())
        .output()
        .await
    else {
        return false;
    };
    String::from_utf8_lossy(&output.stdout)
        .lines()
        .any(|t| t.trim() == SECRET_HINT)
}
