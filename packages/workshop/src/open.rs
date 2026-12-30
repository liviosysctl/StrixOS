//! The window. There is one: whoever opens it again is shown the one that stands already, and where in it they want to be.
//! The package says by `WORKSHOP_WINDOW` which QML it is, and by `WORKSHOP_HELPER` which program answers it.

use crate::place;
use std::{
    env, io,
    os::unix::process::CommandExt,
    process::{Command, Stdio},
};

/// What can be opened from outside, beside the dashboard itself
const PAGES: [&str; 5] = ["tests", "waiting", "sessions", "past", "usage"];

/// Opens the window at a page, the dashboard for an empty one. It becomes the window where there is none yet
pub fn open(page: &str) -> Result<(), String> {
    if !page.is_empty() && !PAGES.contains(&page) {
        return Err(format!("the pages are {}", PAGES.join(", ")));
    }
    let window = env::var_os("WORKSHOP_WINDOW").ok_or("WORKSHOP_WINDOW is not set")?;
    let shown = Command::new("qs")
        .arg("-p")
        .arg(&window)
        .args(["ipc", "call", "workshop", "front", page])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
    if shown.map_err(|e| format!("qs: {e}"))?.success() {
        return Ok(());
    }
    let failed: io::Error = Command::new("qs")
        .arg("-p")
        .arg(&window)
        .env("QS_APP_ID", format!("{}-workshop", place::ID))
        .env("WORKSHOP_PAGE", page)
        .exec();
    Err(format!("qs: {failed}"))
}
