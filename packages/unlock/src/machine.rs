//! What the verifier needs to know of the machine, behind a trait: the tests have clocks and
//! sessions of their own.

use std::process::Command;
use std::time::{SystemTime, UNIX_EPOCH};

use nix::time::{ClockId, clock_gettime};

/// loginctl from the store (packages/unlock/default.nix).
const LOGINCTL: &str = match option_env!("UNLOCK_LOGINCTL") {
    Some(path) => path,
    None => "loginctl",
};

pub trait Machine: Send + 'static {
    /// Seconds since the start, sleep included: a clock nobody can set.
    fn up(&self) -> u64;
    /// The name of this start (boot_id).
    fn boot(&self) -> String;
    /// Seconds since 1970, only to show.
    fn now(&self) -> u64;
    /// The session of this user that is in front on the desktop's own screen, if there is one.
    fn session(&self, uid: u32) -> Option<String>;
    /// Who may enrol a phone and say that a login was done with the password.
    fn is_root(&self, uid: u32) -> bool {
        uid == 0
    }
    /// One line for the journal.
    fn tell(&self, line: &str) {
        eprintln!("{line}");
    }
}

pub struct Real;

impl Machine for Real {
    fn up(&self) -> u64 {
        // without the clock: so late that the password is needed
        clock_gettime(ClockId::CLOCK_BOOTTIME)
            .ok()
            .and_then(|time| u64::try_from(time.tv_sec()).ok())
            .unwrap_or(u64::MAX)
    }

    fn boot(&self) -> String {
        std::fs::read_to_string("/proc/sys/kernel/random/boot_id")
            .map(|id| id.trim().to_owned())
            .unwrap_or_default()
    }

    fn now(&self) -> u64 {
        SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_or(0, |time| time.as_secs())
    }

    fn session(&self, uid: u32) -> Option<String> {
        let session = loginctl(&["show-seat", "seat0", "-p", "ActiveSession", "--value"])?;
        let session = session.trim();
        let plain = !session.is_empty() && session.bytes().all(|b| b.is_ascii_alphanumeric());
        if !plain {
            return None;
        }
        let about = loginctl(&[
            "show-session",
            session,
            "-p",
            "User",
            "-p",
            "Class",
            "-p",
            "Type",
            "-p",
            "Active",
        ])?;
        is_desktop_of(&about, uid).then(|| session.to_owned())
    }
}

fn loginctl(args: &[&str]) -> Option<String> {
    let output = Command::new(LOGINCTL).args(args).output().ok()?;
    let good = output.status.success();
    good.then(|| String::from_utf8(output.stdout).ok())?
}

fn is_desktop_of(about: &str, uid: u32) -> bool {
    let has = |line: &str| about.lines().any(|l| l == line);
    has(&format!("User={uid}"))
        && has("Class=user")
        && has("Active=yes")
        && (has("Type=wayland") || has("Type=x11"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_the_desktop_in_front_and_only_of_this_user() {
        let mine = "User=1000\nType=wayland\nClass=user\nActive=yes\n";
        assert!(is_desktop_of(mine, 1000));
        assert!(!is_desktop_of(mine, 100));
        for other in [
            ("Active=yes", "Active=no"),
            ("Class=user", "Class=greeter"),
            ("Class=user", "Class=user-early"),
            ("Type=wayland", "Type=tty"),
        ] {
            assert!(!is_desktop_of(&mine.replace(other.0, other.1), 1000));
        }
        assert!(!is_desktop_of("", 0));
    }

    #[test]
    fn the_clock_since_the_start_runs() {
        assert!(Real.up() > 0 && Real.up() < u64::MAX);
        assert_eq!(Real.boot().len(), 36);
    }
}
