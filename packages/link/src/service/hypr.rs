//! Hyprland's two sockets: one answers a request and closes (what `hyprctl` talks to), the other
//! tells what happens, one line an event. The instance is the one of the session
//! (HYPRLAND_INSTANCE_SIGNATURE); a service started before the session knew it takes the newest.

use std::io::{Read, Write};
use std::os::unix::net::UnixStream;
use std::path::PathBuf;
use std::time::Duration;

use serde_json::Value;
use tokio::io::{AsyncBufReadExt, BufReader, Lines};

/// The folder of the running instance: `$XDG_RUNTIME_DIR/hypr/<instance>`.
fn dir() -> Option<PathBuf> {
    let all = PathBuf::from(std::env::var_os("XDG_RUNTIME_DIR")?).join("hypr");
    if let Ok(instance) = std::env::var("HYPRLAND_INSTANCE_SIGNATURE") {
        let dir = all.join(instance);
        if dir.join(".socket.sock").exists() {
            return Some(dir);
        }
    }
    std::fs::read_dir(all)
        .ok()?
        .flatten()
        .map(|entry| entry.path())
        .filter(|dir| dir.join(".socket.sock").exists())
        .max_by_key(|dir| std::fs::metadata(dir).and_then(|m| m.modified()).ok())
}

/// One request and its answer, as `hyprctl` would print it. The title of a window may be anything
/// but text: a byte that is none must not cost the whole answer.
pub fn request(command: &str) -> Option<String> {
    let mut stream = UnixStream::connect(dir()?.join(".socket.sock")).ok()?;
    stream.set_read_timeout(Some(Duration::from_secs(2))).ok()?;
    stream.write_all(command.as_bytes()).ok()?;
    let mut answer = Vec::new();
    stream.read_to_end(&mut answer).ok()?;
    Some(String::from_utf8_lossy(&answer).into_owned())
}

/// What `hyprctl -j <what>` prints: clients, workspaces, activewindow, activeworkspace.
pub fn json(what: &str) -> Option<Value> {
    serde_json::from_str(&request(&format!("j/{what}"))?).ok()
}

/// Runs a Lua dispatcher such as `hl.dsp.window.close()`; whether Hyprland took it.
pub fn dispatch(dispatcher: &str) -> bool {
    request(&format!("dispatch {dispatcher}")).is_some_and(|answer| answer.trim() == "ok")
}

/// The events of the compositor from now on, one a line ("activewindow>>class,title").
pub async fn events() -> Option<Lines<BufReader<tokio::net::UnixStream>>> {
    let stream = tokio::net::UnixStream::connect(dir()?.join(".socket2.sock"))
        .await
        .ok()?;
    Some(BufReader::new(stream).lines())
}
