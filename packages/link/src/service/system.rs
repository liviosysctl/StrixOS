//! What the desktop does for the phone through the session's own tools: lock, sleep, open a
//! link, show a notification. The tools are on the service's PATH (modules/desktop/link.nix).

use std::process::Stdio;

use serde_json::Value;
use tokio::io::{AsyncBufReadExt, BufReader};
use tokio::process::Command;

use link::Power;

use crate::evening::Seen;
use crate::trial;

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

/// Runs a tool that changes the machine and waits for its answer: what it said when it refused.
pub async fn change(program: &str, args: &[&str]) -> Result<(), String> {
    let output = Command::new(trial::hand(program))
        .args(args)
        .stdin(Stdio::null())
        .output()
        .await
        .map_err(|e| format!("cannot run {program}: {e}"))?;
    if output.status.success() {
        return Ok(());
    }
    let said = String::from_utf8_lossy(&output.stderr);
    let said = said.lines().next().unwrap_or("no reason").to_owned();
    Err(said)
}

/// Locks, sleeps, turns off or restarts. When it is refused, the sentence that says why.
pub async fn power(action: Power) -> Result<(), String> {
    let (program, verb) = match action {
        Power::Lock => ("loginctl", "lock-session"),
        Power::Sleep => ("systemctl", "suspend"),
        Power::Shutdown => ("systemctl", "poweroff"),
        Power::Reboot => ("systemctl", "reboot"),
    };
    let Err(said) = change(program, &[verb]).await else {
        return Ok(());
    };
    eprintln!("{verb} refused: {said}");
    let what = if action == Power::Sleep {
        "sleep"
    } else {
        "shutdown"
    };
    let list = Command::new("systemd-inhibit")
        .args(["--list", "--mode=block", "--json=short"])
        .stdin(Stdio::null())
        .output()
        .await;
    let list = list.map(|output| serde_json::from_slice(&output.stdout).unwrap_or_default());
    Err(blocker(&list.unwrap_or_default(), what).unwrap_or_else(|| "The system refused it.".into()))
}

/// Who holds the machine back and why, from the list of systemd-inhibit.
fn blocker(list: &Value, what: &str) -> Option<String> {
    let held = list.as_array()?.iter().find(|held| {
        let kinds = held["what"].as_str().unwrap_or_default();
        kinds.split(':').any(|kind| kind == what)
    })?;
    let who = held["who"].as_str().filter(|who| !who.is_empty())?;
    let why = held["why"].as_str().unwrap_or_default();
    let why = why.trim_end_matches('.');
    Some(match why {
        "" => format!("{who} keeps it on."),
        why => format!("{who} keeps it on: {why}."),
    })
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
pub async fn awake(id: &str, set: Option<bool>) -> Seen {
    let tool = format!("{id}-idle");
    if let Some(on) = set {
        let state = if on { "on" } else { "off" };
        let _ = change(&tool, &["awake", state]).await;
    }
    let state = Command::new(&tool).args(["awake", "state"]).output().await;
    match state.as_ref().map(|output| output.stdout.trim_ascii()) {
        Ok(b"on") => Seen::Yes,
        Ok(b"off") => Seen::No,
        _ => Seen::Unknown,
    }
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

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn whoever_holds_the_machine_back_is_named() {
        let list = json!([
            { "who": "strix", "why": "Stay awake", "what": "idle", "mode": "block" },
            { "who": "Disk check", "why": "A disk is being repaired.", "what": "shutdown:sleep", "mode": "block" }
        ]);
        assert_eq!(
            blocker(&list, "shutdown").as_deref(),
            Some("Disk check keeps it on: A disk is being repaired.")
        );
        assert_eq!(blocker(&list, "handle-lid-switch"), None);
        assert_eq!(blocker(&Value::Null, "shutdown"), None);
    }
}
