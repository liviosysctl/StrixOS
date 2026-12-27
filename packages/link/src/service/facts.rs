//! What the desktop is doing, for the question in the evening (evening.rs): whether a backup or
//! an update runs, somebody is logged in from outside, or a program works in a terminal. Only
//! read, never locked or changed. What cannot be read is `Seen::Unknown`, never a "no".

use std::io::ErrorKind;
use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::time::SystemTime;

use link::BackupEnd;
use serde_json::Value;
use tokio::process::Command;

use crate::evening::{Moment, Seen};
use crate::{hypr, trial};

/// A shell waits for its owner; anything else in a terminal is at work. The client of tmux only
/// shows what runs in terminals of its own.
const SHELLS: [&str; 9] = [
    "zsh",
    "bash",
    "fish",
    "sh",
    "dash",
    "ksh",
    "nu",
    "elvish",
    "tmux: client",
];

/// Now, by the clock and in the time zone of the desktop.
pub fn now() -> Moment {
    let since = SystemTime::now().duration_since(SystemTime::UNIX_EPOCH);
    let unix = since.map_or(0, |since| since.as_secs()) + trial::ahead();
    let time = libc::time_t::try_from(unix).unwrap_or_default();
    // SAFETY: both pointers are to values that live through the call; `tm` is plain numbers
    let offset = unsafe {
        let mut here: libc::tm = std::mem::zeroed();
        libc::localtime_r(&time, &mut here);
        here.tm_gmtoff
    };
    Moment::new(unix, offset)
}

async fn output(program: &str, args: &[&str]) -> Option<String> {
    let output = Command::new(program)
        .args(args)
        .stdin(Stdio::null())
        .output()
        .await
        .ok()?;
    let text = String::from_utf8_lossy(&output.stdout).into_owned();
    output.status.success().then_some(text)
}

/// Somebody is logged in over the network.
pub async fn outside() -> Seen {
    let Some(list) = output("loginctl", &["list-sessions", "--no-legend"]).await else {
        return Seen::Unknown;
    };
    let ids: Vec<&str> = list
        .lines()
        .filter_map(|line| line.split_whitespace().next())
        .collect();
    if ids.is_empty() {
        return Seen::No;
    }
    let mut args = vec!["show-session", "--property=Remote", "--property=State"];
    args.extend(ids);
    // it fails when one of them has ended in between; the next look sees the rest
    let told = output("loginctl", &args).await;
    told.map_or(Seen::Unknown, |told| any_remote(&told))
}

fn any_remote(told: &str) -> Seen {
    told.split("\n\n").fold(Seen::No, |all, session| {
        let says = |line: &str| session.lines().any(|l| l == line);
        all.or(match (says("Remote=yes"), says("Remote=no")) {
            (true, _) => (!says("State=closing")).into(),
            (_, true) => Seen::No,
            _ => Seen::Unknown,
        })
    })
}

/// Whether a backup runs, and how the last one ended. The file alone does not tell: after a kill
/// it says "running" until the next one; the units alone do not either: the timer's is active for
/// a moment every hour.
pub async fn backup(id: &str) -> (Seen, Option<BackupEnd>) {
    let units = [
        format!("{id}-backup.service"),
        format!("{id}-backup-auto.service"),
    ];
    let args = ["show", "--property=ActiveState", &units[0], &units[1]];
    let states = output("systemctl", &args).await;
    let status = trial::file(&format!("/var/lib/{id}/backup/status.json"));
    let status = match std::fs::read_to_string(status) {
        Err(e) if e.kind() == ErrorKind::NotFound => Some(Value::Null),
        status => status
            .ok()
            .and_then(|status| serde_json::from_str(&status).ok()),
    };
    backup_state(states.as_deref(), status.as_ref())
}

/// From what systemd says of the two units and from the file (null: there is none); `None` where
/// it could not be read.
fn backup_state(units: Option<&str>, status: Option<&Value>) -> (Seen, Option<BackupEnd>) {
    let states: Vec<&str> = units
        .unwrap_or_default()
        .lines()
        .filter_map(|line| line.strip_prefix("ActiveState="))
        .collect();
    let works = if states.len() == 2 {
        let moves = ["activating", "active", "reloading", "deactivating"];
        states.iter().any(|state| moves.contains(state)).into()
    } else {
        Seen::Unknown
    };
    let state = status.map(|status| &status["state"]);
    match (state, state.and_then(Value::as_str)) {
        (Some(Value::Null), _) | (_, Some("off")) => (Seen::No, None),
        (_, Some("ok")) => (Seen::No, Some(BackupEnd::Done)),
        // "waiting" has no disk or no network
        (_, Some("failed" | "waiting")) => (Seen::No, Some(BackupEnd::Failed)),
        // "running" without a unit was killed
        (_, Some("running")) if works == Seen::No => (Seen::No, Some(BackupEnd::Failed)),
        (_, Some("running")) => (works, None),
        // the file says nothing that is known here, so only the units can say no
        _ if works == Seen::No => (Seen::No, None),
        _ => (Seen::Unknown, None),
    }
}

/// An update, a rebuild or an app is on its way: the lock of the tools is held. It is looked up
/// in the kernel's list; trying to take it could make an update wait.
pub fn update(id: &str) -> Seen {
    use std::os::unix::fs::MetadataExt;
    let lock = match std::fs::metadata(trial::file(&format!("/run/{id}/rebuild.lock"))) {
        Ok(lock) => lock,
        // the tools make it the first time they need it
        Err(e) if e.kind() == ErrorKind::NotFound => return Seen::No,
        Err(_) => return Seen::Unknown,
    };
    match std::fs::read_to_string(trial::file("/proc/locks")) {
        Ok(list) => is_held(&list, lock.dev(), lock.ino()).into(),
        Err(_) => Seen::Unknown,
    }
}

/// `1: FLOCK  ADVISORY  WRITE 1813 00:4f:89 0 EOF`: the device in hexadecimal, then the inode.
fn is_held(list: &str, device: u64, inode: u64) -> bool {
    let (major, minor) = (libc::major(device), libc::minor(device));
    let file = format!("{major:02x}:{minor:02x}:{inode}");
    list.lines()
        .any(|line| line.split_whitespace().any(|word| word == file))
}

/// A program works in a terminal: closing the window would end it without a question.
pub fn terminal() -> Seen {
    let Ok(processes) = std::fs::read_dir(trial::file("/proc")) else {
        return Seen::Unknown;
    };
    processes
        .flatten()
        .filter(|entry| {
            let name = entry.file_name();
            name.as_encoded_bytes().iter().all(u8::is_ascii_digit)
        })
        // one that cannot be read has ended meanwhile; its name may be anything but text
        .filter_map(|entry| std::fs::read(entry.path().join("stat")).ok())
        .map(|stat| works_in_a_terminal(&String::from_utf8_lossy(&stat)))
        .fold(Seen::No, Seen::or)
}

/// `2695 (vim) S 2281 2695 2281 34817 ...`: what a pseudo terminal has besides its shell.
fn works_in_a_terminal(stat: &str) -> Seen {
    let Some((head, rest)) = stat.rsplit_once(") ") else {
        return Seen::Unknown;
    };
    let Some((pid, name)) = head.split_once(" (") else {
        return Seen::Unknown;
    };
    let rest: Vec<&str> = rest.split_whitespace().collect();
    let [state, _parent, _group, session, terminal, ..] = rest[..] else {
        return Seen::Unknown;
    };
    let Ok(terminal) = terminal.parse::<u32>() else {
        return Seen::Unknown;
    };
    let in_window = (136..=143).contains(&((terminal >> 8) & 0xfff));
    let works = in_window
        && state != "Z"
        && !(pid == session && SHELLS.contains(&name))
        && name != "tmux: client";
    works.into()
}

/// A window that is open, with the name of its app.
pub struct Open {
    pub address: String,
    pub app: String,
    /// It keeps the screen on, as a film in a browser does.
    pub film: bool,
}

/// The windows on all desks, the scratchpad included; those of the shell go with it. `None` when
/// the compositor does not say.
pub fn windows() -> Option<Vec<Open>> {
    open_windows(&hypr::json("clients")?)
}

fn open_windows(clients: &Value) -> Option<Vec<Open>> {
    let open = |client: &Value| {
        let class = client["class"].as_str().unwrap_or_default();
        Some(Open {
            address: client["address"].as_str()?.to_owned(),
            app: app_name(class),
            film: client["inhibitingIdle"] == true,
        })
    };
    clients
        .as_array()?
        .iter()
        .filter(|client| client["mapped"] != false)
        .filter(|client| {
            let class = client["class"].as_str().unwrap_or_default();
            !class.starts_with("org.quickshell")
        })
        .map(open)
        .collect()
}

/// "org.gnome.TextEditor" as "Text Editor": the name of its desktop entry, else what it says.
fn app_name(class: &str) -> String {
    let dirs = std::env::var("XDG_DATA_DIRS").unwrap_or_default();
    let dirs = dirs.split(':').map(PathBuf::from);
    let system = PathBuf::from("/run/current-system/sw/share");
    dirs.chain([system])
        .find_map(|dir| entry_name(&dir, class))
        .unwrap_or_else(|| last_word(class))
}

fn entry_name(dir: &Path, class: &str) -> Option<String> {
    if class.contains('/') {
        return None;
    }
    let entry = dir.join("applications").join(format!("{class}.desktop"));
    let text = std::fs::read_to_string(entry).ok()?;
    let name = text.lines().find_map(|line| line.strip_prefix("Name="))?;
    Some(name.to_owned())
}

fn last_word(class: &str) -> String {
    let word = class.rsplit('.').next().unwrap_or_default();
    let mut letters = word.chars();
    match letters.next() {
        Some(first) => first.to_uppercase().chain(letters).collect(),
        None => "A window".into(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn a_login_from_outside_counts_until_it_closes() {
        let here = "Remote=no\nState=active\n";
        assert_eq!(any_remote(here), Seen::No);
        let with = |other: &str| any_remote(&format!("{here}\n{other}"));
        assert_eq!(with("Remote=yes\nState=active\n"), Seen::Yes);
        assert_eq!(with("Remote=yes\nState=closing\n"), Seen::No);
        // one that says nothing of itself
        assert_eq!(with("State=active\n"), Seen::Unknown);
        assert_eq!(any_remote(""), Seen::Unknown);
    }

    #[test]
    fn a_backup_runs_when_its_unit_and_its_file_say_so() {
        let idle = Some("ActiveState=inactive\n\nActiveState=inactive\n");
        let works = Some("ActiveState=inactive\n\nActiveState=activating\n");
        let state = |units, state: &str| backup_state(units, Some(&json!({ "state": state })));
        assert_eq!(state(works, "running"), (Seen::Yes, None));
        // killed: the file was never set back
        let failed = (Seen::No, Some(BackupEnd::Failed));
        assert_eq!(state(idle, "running"), failed);
        // the timer only looked whether one is due
        assert_eq!(state(works, "ok"), (Seen::No, Some(BackupEnd::Done)));
        assert_eq!(state(idle, "waiting"), failed);
        assert_eq!(state(idle, "failed"), failed);
        assert_eq!(state(works, "off"), (Seen::No, None));
        // none was ever set up
        assert_eq!(backup_state(works, Some(&Value::Null)), (Seen::No, None));
    }

    #[test]
    fn a_backup_that_cannot_be_looked_at_is_no_no() {
        let idle = Some("ActiveState=inactive\n\nActiveState=inactive\n");
        let running = json!({ "state": "running" });
        for units in [None, Some(""), Some("ActiveState=inactive\n")] {
            let seen = backup_state(units, Some(&running));
            assert_eq!(seen, (Seen::Unknown, None), "{units:?}");
        }
        // the file half written, or of another version
        assert_eq!(backup_state(None, None), (Seen::Unknown, None));
        assert_eq!(backup_state(idle, None), (Seen::No, None));
        let new = json!({ "state": "something new" });
        let works = Some("ActiveState=active\n\nActiveState=inactive\n");
        assert_eq!(backup_state(works, Some(&new)), (Seen::Unknown, None));
    }

    #[test]
    fn every_window_counts_and_no_answer_is_not_no_window() {
        let list = json!([
            { "address": "0x1", "class": "org.quickshell", "mapped": true },
            { "address": "0x2", "class": "gone", "mapped": false },
            { "address": "0x3", "class": "notes" },
            // an old program without a class
            { "address": "0x4", "class": "", "mapped": true, "inhibitingIdle": true },
        ]);
        let open = open_windows(&list).unwrap();
        let said: Vec<_> = open.iter().map(|w| (w.app.as_str(), w.film)).collect();
        assert_eq!(said, [("Notes", false), ("A window", true)]);
        assert!(open_windows(&json!([])).unwrap().is_empty());
        for unknown in [json!(null), json!({}), json!([{ "class": "notes" }])] {
            assert!(open_windows(&unknown).is_none(), "{unknown}");
        }
    }

    #[test]
    fn a_lock_is_found_by_its_file() {
        let list = "1: FLOCK  ADVISORY  WRITE 1813 00:4f:89 0 EOF\n\
                    2: POSIX  ADVISORY  WRITE 1813 00:22:64633 0 0\n\
                    2: -> FLOCK  ADVISORY  WRITE 99 00:22:77 0 EOF\n";
        let device = libc::makedev(0, 0x4f);
        assert!(is_held(list, device, 89));
        assert!(!is_held(list, device, 9));
        assert!(!is_held(list, libc::makedev(0, 0x22), 89));
    }

    #[test]
    fn a_lock_that_is_really_held_is_seen() {
        use std::os::fd::AsRawFd;
        use std::os::unix::fs::MetadataExt;
        // in memory as /run is: btrfs has other device numbers in the kernel's list
        let file = tempfile::NamedTempFile::new_in("/dev/shm").unwrap();
        let held = || {
            let is = file.as_file().metadata().unwrap();
            let list = std::fs::read_to_string("/proc/locks").unwrap();
            is_held(&list, is.dev(), is.ino())
        };
        assert!(!held());
        // SAFETY: the descriptor is open for as long as `file` lives
        unsafe { libc::flock(file.as_file().as_raw_fd(), libc::LOCK_EX) };
        assert!(held());
    }

    #[test]
    fn a_program_in_a_terminal_works_and_its_shell_does_not() {
        // pts/1 is device 136:1 = 34817
        assert_eq!(
            works_in_a_terminal("2281 (zsh) S 1908 2281 2281 34817 2695 0"),
            Seen::No
        );
        assert_eq!(
            works_in_a_terminal("2695 (a) b) S 2281 2695 2281 34817 2695 0"),
            Seen::Yes
        );
        // the terminal was opened for this program alone
        assert_eq!(
            works_in_a_terminal("16723 (btop) S 16706 16723 16723 34818 16723 0"),
            Seen::Yes
        );
        // a script is a shell too, but not the one of the terminal
        assert_eq!(
            works_in_a_terminal("2700 (bash) S 2281 2700 2281 34817 2700 0"),
            Seen::Yes
        );
        assert_eq!(
            works_in_a_terminal("2701 (make) Z 2281 2700 2281 34817 2700 0"),
            Seen::No
        );
        assert_eq!(
            works_in_a_terminal("2702 (tmux: client) S 2281 2702 2281 34817 2702 0"),
            Seen::No
        );
        // the login of the session on tty1, and a service without a terminal
        assert_eq!(
            works_in_a_terminal("1716 (sh) S 1615 1716 1716 1025 1716 0"),
            Seen::No
        );
        assert_eq!(
            works_in_a_terminal("900 (sshd) S 1 900 900 0 -1 0"),
            Seen::No
        );
        assert_eq!(works_in_a_terminal("900 (half"), Seen::Unknown);
    }

    #[test]
    fn an_app_has_the_name_of_its_entry() {
        let dir = tempfile::tempdir().unwrap();
        std::fs::create_dir(dir.path().join("applications")).unwrap();
        let entry = dir.path().join("applications/org.gnome.TextEditor.desktop");
        std::fs::write(
            entry,
            "[Desktop Entry]\nName=Text Editor\nName[de]=Texteditor\n",
        )
        .unwrap();
        assert_eq!(
            entry_name(dir.path(), "org.gnome.TextEditor").as_deref(),
            Some("Text Editor")
        );
        assert_eq!(entry_name(dir.path(), "../../etc/passwd"), None);
        assert_eq!(last_word("com.example.notes"), "Notes");
    }
}
