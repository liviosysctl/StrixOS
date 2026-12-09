//! Whether the owner looks at the terminal a command ran in: the window in front, as Hyprland
//! tells on its socket, is the terminal when its process is an ancestor of this one. zsh starts
//! `<id>-link done` from the prompt of that terminal, so the terminal is up the same line.

use std::io::{Read, Write};
use std::os::unix::net::UnixStream;
use std::time::Duration;

pub fn terminal_in_front() -> bool {
    front().is_some_and(|front| ancestors(std::process::id()).contains(&front))
}

/// The process of the window that has the focus.
fn front() -> Option<u32> {
    let runtime = std::env::var("XDG_RUNTIME_DIR").ok()?;
    let instance = std::env::var("HYPRLAND_INSTANCE_SIGNATURE").ok()?;
    let mut stream = UnixStream::connect(format!("{runtime}/hypr/{instance}/.socket.sock")).ok()?;
    stream.set_read_timeout(Some(Duration::from_secs(2))).ok()?;
    stream.write_all(b"j/activewindow").ok()?;
    let mut answer = String::new();
    stream.read_to_string(&mut answer).ok()?;
    let window: serde_json::Value = serde_json::from_str(&answer).ok()?;
    window["pid"]
        .as_u64()
        .and_then(|pid| u32::try_from(pid).ok())
}

/// The parent of a process from /proc/<pid>/stat: the second field after the name, which
/// stands in brackets and may itself hold spaces and brackets.
fn parent(stat: &str) -> Option<u32> {
    let after_name = &stat[stat.rfind(')')? + 1..];
    after_name.split_whitespace().nth(1)?.parse().ok()
}

/// `pid` and everything above it, up to the first process of the machine.
fn ancestors(pid: u32) -> Vec<u32> {
    let mut line = vec![pid];
    let mut current = pid;
    while current > 1 && line.len() < 64 {
        let Some(above) = std::fs::read_to_string(format!("/proc/{current}/stat"))
            .ok()
            .and_then(|stat| parent(&stat))
        else {
            break;
        };
        line.push(above);
        current = above;
    }
    line
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_parent_is_read_past_a_name_with_spaces_and_brackets() {
        assert_eq!(parent("4242 (my (odd) app) S 17 4242 4242 0 -1"), Some(17));
        assert_eq!(parent("1 (systemd) S 0 1 1 0 -1"), Some(0));
        assert_eq!(parent("broken"), None);
    }

    #[test]
    fn the_line_of_ancestors_starts_with_the_process_itself() {
        let own = std::process::id();
        let line = ancestors(own);
        assert_eq!(line[0], own);
        assert!(line.len() > 1);
    }
}
