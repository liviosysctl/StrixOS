//! Whether a program has a window on the screen. Only the compositor knows, and only Hyprland is
//! asked. Where it is not there or does not answer, nothing is known.

use std::env;
use std::io::{Read, Write};
use std::os::unix::net::UnixStream;
use std::time::Duration;

use serde_json::Value;

use crate::window::runtime_dir;

/// For Hyprland, which answers at once
const WAIT: Duration = Duration::from_millis(500);

/// True when a program of this process group has a window, None when that cannot be known
pub fn has(group: libc::pid_t) -> Option<bool> {
    let windows: Value = serde_json::from_slice(&clients()?).ok()?;
    let mut programs = windows.as_array()?.iter().filter_map(|w| w["pid"].as_i64());
    Some(programs.any(|program| {
        // SAFETY: only reads; of a program that is gone it gives -1
        libc::pid_t::try_from(program).is_ok_and(|pid| unsafe { libc::getpgid(pid) } == group)
    }))
}

/// The list of all windows, as Hyprland writes it
fn clients() -> Option<Vec<u8>> {
    let session = env::var_os("HYPRLAND_INSTANCE_SIGNATURE")?;
    let socket = runtime_dir().join("hypr").join(session);
    let mut hyprland = UnixStream::connect(socket.join(".socket.sock")).ok()?;
    hyprland.set_read_timeout(Some(WAIT)).ok()?;
    hyprland.set_write_timeout(Some(WAIT)).ok()?;
    hyprland.write_all(b"j/clients").ok()?;
    let mut said = Vec::new();
    hyprland.read_to_end(&mut said).ok()?;
    Some(said)
}
