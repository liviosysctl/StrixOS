//! What the desktop does for the phone through the session's own tools: lock, sleep, open a
//! link, show a notification. The tools are on the service's PATH (modules/desktop/link.nix).

use std::process::Stdio;

use tokio::io::{AsyncBufReadExt, BufReader};
use tokio::process::Command;

use link::Power;

/// The name the link's own notifications carry.
pub const APP: &str = "Phone";

/// Runs a tool and forgets it; its failure is only logged.
pub fn spawn(program: &str, args: &[&str]) {
    let result = Command::new(program)
        .args(args)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .kill_on_drop(false)
        .spawn();
    match result {
        Ok(mut child) => {
            tokio::spawn(async move {
                let _ = child.wait().await;
            });
        }
        Err(e) => eprintln!("cannot run {program}: {e}"),
    }
}

pub fn power(action: Power) {
    match action {
        Power::Lock => spawn("loginctl", &["lock-session"]),
        Power::Sleep => spawn("systemctl", &["suspend"]),
        Power::Shutdown => spawn("systemctl", &["poweroff"]),
        Power::Reboot => spawn("systemctl", &["reboot"]),
    }
}

/// Starts a command line of the owner (a macro key) in a scope of its own, as the keys of the
/// desktop do, so it outlives the link; without uwsm it is a child of the link.
pub fn run(command_line: &str) {
    let scoped = Command::new("uwsm")
        .args(["app", "--", "sh", "-c", command_line])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn();
    match scoped {
        Ok(mut child) => {
            tokio::spawn(async move {
                let _ = child.wait().await;
            });
        }
        Err(_) => spawn("sh", &["-c", command_line]),
    }
}

/// Staying awake, which `<id>-idle` keeps: nothing dims, locks or sleeps by itself.
pub async fn awake(id: &str, set: Option<bool>) -> bool {
    let tool = format!("{id}-idle");
    if let Some(on) = set {
        let state = if on { "on" } else { "off" };
        let _ = Command::new(&tool).args(["awake", state]).status().await;
    }
    let state = Command::new(&tool).args(["awake", "state"]).output().await;
    state.is_ok_and(|output| output.stdout.trim_ascii() == b"on")
}

/// Opens a link from the phone in the default browser; only the web, mail and phone numbers.
pub fn open(url: &str) -> bool {
    let allowed = ["https://", "http://", "mailto:", "tel:"];
    if !allowed
        .iter()
        .any(|p| url.to_ascii_lowercase().starts_with(p))
        || url.contains(['\n', '\r'])
    {
        return false;
    }
    spawn("xdg-open", &[url]);
    true
}

/// A notification of the shell with buttons; `on_action` hears the key of the button pressed.
pub fn notify(
    summary: &str,
    body: &str,
    icon: &str,
    actions: &[(&str, &str)],
    on_action: impl FnOnce(String) + Send + 'static,
) {
    let mut args = vec![format!("--app-name={APP}"), format!("--icon={icon}")];
    for (key, label) in actions {
        args.push(format!("--action={key}={label}"));
    }
    args.push(summary.to_owned());
    args.push(body.to_owned());
    let child = Command::new("notify-send")
        .args(&args)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn();
    let Ok(mut child) = child else {
        eprintln!("cannot run notify-send");
        return;
    };
    let Some(stdout) = child.stdout.take() else {
        return;
    };
    tokio::spawn(async move {
        // with actions, notify-send waits and prints the key of the button that was pressed
        let mut lines = BufReader::new(stdout).lines();
        if let Ok(Some(key)) = lines.next_line().await {
            let key = key.trim().to_owned();
            if !key.is_empty() {
                on_action(key);
            }
        }
        let _ = child.wait().await;
    });
}
