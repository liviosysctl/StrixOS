//! A trial of the service beside the real one: `serve --trial PORT DIR`. It listens on a port of
//! its own and announces nothing, reads the machine's own files under DIR, and whatever would
//! change the machine (turn it off, lock it, start or stop a unit) goes to the program DIR/hand
//! instead. So no trial can turn off the desktop it runs on, whatever is wrong with it.

use std::path::{Path, PathBuf};
use std::sync::OnceLock;

static DIR: OnceLock<PathBuf> = OnceLock::new();

pub fn begin(dir: &Path) {
    let _ = DIR.set(dir.to_owned());
}

pub fn runs() -> bool {
    DIR.get().is_some()
}

/// A file of the machine such as /proc/locks; in a trial the one under its folder.
pub fn file(path: &str) -> PathBuf {
    match DIR.get() {
        Some(dir) => dir.join(path.trim_start_matches('/')),
        None => PathBuf::from(path),
    }
}

/// The program that changes the machine: `real`, in a trial the stand-in.
pub fn hand(real: &str) -> PathBuf {
    match DIR.get() {
        Some(dir) => dir.join("hand"),
        None => PathBuf::from(real),
    }
}

/// How far the clock of a trial is ahead, in seconds (DIR/ahead).
pub fn ahead() -> u64 {
    let ahead = DIR.get().and_then(|dir| {
        let text = std::fs::read_to_string(dir.join("ahead")).ok()?;
        text.trim().parse().ok()
    });
    ahead.unwrap_or(0)
}
