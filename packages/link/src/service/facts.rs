//! What the desktop is doing, for the question in the evening (evening.rs): whether a backup or
//! an update runs, somebody is logged in from outside, or a program works in a terminal. Only
//! read, never locked or changed.

use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::time::SystemTime;

use link::BackupEnd;
use serde_json::Value;
use tokio::process::Command;

use crate::evening::Moment;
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

/// Somebody is logged in over the network. In doubt somebody is.
pub async fn outside() -> bool {
    let Some(list) = output("loginctl", &["list-sessions", "--no-legend"]).await else {
        return true;
    };
    let ids: Vec<&str> = list
        .lines()
        .filter_map(|line| line.split_whitespace().next())
        .collect();
    if ids.is_empty() {
        return false;
    }
    let mut args = vec!["show-session", "--property=Remote", "--property=State"];
    args.extend(ids);
    // one of them may have ended in between: what is told of the others counts
    match output("loginctl", &args).await {
        Some(told) => any_remote(&told),
        None => true,
    }
}

fn any_remote(told: &str) -> bool {
    told.split("\n\n").any(|session| {
        let says = |line: &str| session.lines().any(|l| l == line);
        says("Remote=yes") && !says("State=closing")
    })
}

/// Whether a backup runs, and how the last one ended. The file alone does not tell: after a kill
/// it says "running" until the next one; the units alone do not either: the timer's is active for
/// a moment every hour.
pub async fn backup(id: &str) -> (bool, Option<BackupEnd>) {
    let units = [
        format!("{id}-backup.service"),
        format!("{id}-backup-auto.service"),
    ];
    let args = ["show", "--property=ActiveState", &units[0], &units[1]];
    let states = output("systemctl", &args).await.unwrap_or_default();
    let status = trial::file(&format!("/var/lib/{id}/backup/status.json"));
    let status = std::fs::read_to_string(status).unwrap_or_default();
    backup_state(&states, &status)
}

fn backup_state(units: &str, status: &str) -> (bool, Option<BackupEnd>) {
    let works = units.lines().any(|line| {
        let state = line.strip_prefix("ActiveState=").unwrap_or_default();
        ["activating", "active", "reloading", "deactivating"].contains(&state)
    });
    let status: Value = serde_json::from_str(status).unwrap_or_default();
    match status["state"].as_str() {
        Some("running") if works => (true, None),
        Some("ok") => (false, Some(BackupEnd::Done)),
        // "running" without a unit was killed; "waiting" has no disk or no network
        Some("running" | "failed" | "waiting") => (false, Some(BackupEnd::Failed)),
        _ => (false, None),
    }
}

/// An update, a rebuild or an app is on its way: the lock of the tools is held. It is looked up
/// in the kernel's list; trying to take it could make an update wait.
pub fn update(id: &str) -> bool {
    use std::os::unix::fs::MetadataExt;
    let Ok(lock) = std::fs::metadata(trial::file(&format!("/run/{id}/rebuild.lock"))) else {
        return false;
    };
    let list = std::fs::read_to_string(trial::file("/proc/locks")).unwrap_or_default();
    is_held(&list, lock.dev(), lock.ino())
}

/// `1: FLOCK  ADVISORY  WRITE 1813 00:4f:89 0 EOF`: the device in hexadecimal, then the inode.
fn is_held(list: &str, device: u64, inode: u64) -> bool {
    let (major, minor) = (libc::major(device), libc::minor(device));
    let file = format!("{major:02x}:{minor:02x}:{inode}");
    list.lines()
        .any(|line| line.split_whitespace().any(|word| word == file))
}

/// A program works in a terminal: closing the window would end it without a question.
pub fn terminal() -> bool {
    let Ok(processes) = std::fs::read_dir(trial::file("/proc")) else {
        return false;
    };
    processes
        .flatten()
        .filter(|entry| {
            let name = entry.file_name();
            name.as_encoded_bytes().iter().all(u8::is_ascii_digit)
        })
        .filter_map(|entry| std::fs::read_to_string(entry.path().join("stat")).ok())
        .any(|stat| works_in_a_terminal(&stat))
}

/// `2695 (vim) S 2281 2695 2281 34817 ...`: what a pseudo terminal has besides its shell.
fn works_in_a_terminal(stat: &str) -> bool {
    let Some((head, rest)) = stat.rsplit_once(") ") else {
        return false;
    };
    let Some((pid, name)) = head.split_once(" (") else {
        return false;
    };
    let rest: Vec<&str> = rest.split_whitespace().collect();
    let [state, _parent, _group, session, terminal, ..] = rest[..] else {
        return false;
    };
    let major = terminal.parse::<u32>().map_or(0, |t| (t >> 8) & 0xfff);
    let in_window = (136..=143).contains(&major);
    in_window
        && state != "Z"
        && !(pid == session && SHELLS.contains(&name))
        && name != "tmux: client"
}

/// A window that is open, with the name of its app.
pub struct Open {
    pub address: String,
    pub app: String,
}

/// The windows on all desks, the scratchpad included; those of the shell go with it.
pub fn windows() -> Vec<Open> {
    let clients = hypr::json("clients").unwrap_or_default();
    let list = clients.as_array().map_or(&[][..], Vec::as_slice);
    list.iter()
        .filter(|client| client["mapped"].as_bool() != Some(false))
        .filter_map(|client| Some((client["address"].as_str()?, client["class"].as_str()?)))
        .filter(|(_, class)| !class.starts_with("org.quickshell"))
        .map(|(address, class)| Open {
            address: address.to_owned(),
            app: app_name(class),
        })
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

    #[test]
    fn a_login_from_outside_counts_until_it_closes() {
        let here = "Remote=no\nState=active\n";
        assert!(!any_remote(here));
        assert!(any_remote(&format!("{here}\nRemote=yes\nState=active\n")));
        assert!(!any_remote(&format!("{here}\nRemote=yes\nState=closing\n")));
    }

    #[test]
    fn a_backup_runs_when_its_unit_and_its_file_say_so() {
        let idle = "ActiveState=inactive\n\nActiveState=inactive\n";
        let works = "ActiveState=inactive\n\nActiveState=activating\n";
        let state = |units, state: &str| backup_state(units, &format!("{{\"state\":\"{state}\"}}"));
        assert_eq!(state(works, "running"), (true, None));
        // killed: the file was never set back
        assert_eq!(state(idle, "running"), (false, Some(BackupEnd::Failed)));
        // the timer only looked whether one is due
        assert_eq!(state(works, "ok"), (false, Some(BackupEnd::Done)));
        assert_eq!(state(idle, "waiting"), (false, Some(BackupEnd::Failed)));
        assert_eq!(state(idle, "failed"), (false, Some(BackupEnd::Failed)));
        for unknown in ["off", "something new"] {
            assert_eq!(state(works, unknown), (false, None));
        }
        assert_eq!(backup_state("", ""), (false, None));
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
        assert!(!works_in_a_terminal(
            "2281 (zsh) S 1908 2281 2281 34817 2695 0"
        ));
        assert!(works_in_a_terminal(
            "2695 (a) b) S 2281 2695 2281 34817 2695 0"
        ));
        // the terminal was opened for this program alone
        assert!(works_in_a_terminal(
            "16723 (btop) S 16706 16723 16723 34818 16723 0"
        ));
        // a script is a shell too, but not the one of the terminal
        assert!(works_in_a_terminal(
            "2700 (bash) S 2281 2700 2281 34817 2700 0"
        ));
        assert!(!works_in_a_terminal(
            "2701 (make) Z 2281 2700 2281 34817 2700 0"
        ));
        assert!(!works_in_a_terminal(
            "2702 (tmux: client) S 2281 2702 2281 34817 2702 0"
        ));
        // the login of the session on tty1, and a service without a terminal
        assert!(!works_in_a_terminal(
            "1716 (sh) S 1615 1716 1716 1025 1716 0"
        ));
        assert!(!works_in_a_terminal("900 (sshd) S 1 900 900 0 -1 0"));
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
