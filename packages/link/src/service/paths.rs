//! Where the service keeps things. The distro's id comes from LINK_ID, set by the package
//! (branding.nix), so the name lives in one place.

use std::path::PathBuf;

pub fn id() -> String {
    std::env::var("LINK_ID").unwrap_or_else(|_| "strix".into())
}

pub fn program() -> String {
    format!("{}-link", id())
}

fn home() -> PathBuf {
    std::env::var_os("HOME").map_or_else(|| PathBuf::from("/"), PathBuf::from)
}

/// $XDG_STATE_HOME/<id>/link: the key of this desktop and the paired phones.
pub fn state() -> PathBuf {
    let base = std::env::var_os("XDG_STATE_HOME")
        .map_or_else(|| home().join(".local/state"), PathBuf::from);
    base.join(id()).join("link")
}

/// $XDG_DATA_HOME/<id>/link: what the owner keeps, as the inbox.
pub fn data() -> PathBuf {
    let base = std::env::var_os("XDG_DATA_HOME")
        .map_or_else(|| home().join(".local/share"), PathBuf::from);
    base.join(id()).join("link")
}

/// $XDG_RUNTIME_DIR/<id>: in memory, only for the user, gone with the session.
pub fn runtime() -> PathBuf {
    let base = std::env::var_os("XDG_RUNTIME_DIR").map_or_else(std::env::temp_dir, PathBuf::from);
    base.join(id())
}

/// $XDG_RUNTIME_DIR/<id>/link.sock
pub fn socket() -> PathBuf {
    runtime().join("link.sock")
}

/// /run/<id>/unlock.sock: the service of root that checks the phone's signature.
pub fn unlock() -> PathBuf {
    crate::trial::file(&format!("/run/{}/unlock.sock", id()))
}

/// $XDG_CONFIG_HOME/<id>: what the owner set up for the distro's own programs.
pub fn config() -> PathBuf {
    let base =
        std::env::var_os("XDG_CONFIG_HOME").map_or_else(|| home().join(".config"), PathBuf::from);
    base.join(id())
}

/// /etc/xdg/<id>: what the distro ships for them.
pub fn shipped() -> PathBuf {
    PathBuf::from("/etc/xdg").join(id())
}

/// The sockets of every user whose link runs, with the user's id: what a tool of the machine
/// (sshd) tells goes to all of them.
pub fn sockets() -> Vec<(u32, PathBuf)> {
    let Ok(users) = std::fs::read_dir("/run/user") else {
        return Vec::new();
    };
    users
        .flatten()
        .filter_map(|entry| {
            let uid = entry.file_name().to_str()?.parse().ok()?;
            let socket = entry.path().join(id()).join("link.sock");
            socket.exists().then_some((uid, socket))
        })
        .collect()
}

/// The theme engine's tokens.json: the theme of the session, which changes by itself, else the
/// one the machine starts with.
pub fn theme() -> PathBuf {
    let session = std::env::var_os("XDG_RUNTIME_DIR")
        .map(|dir| PathBuf::from(dir).join(id()).join("theme/tokens.json"))
        .filter(|path| path.exists());
    session.unwrap_or_else(|| PathBuf::from(format!("/run/{}/theme/tokens.json", id())))
}

/// The download folder of the user (xdg-user-dirs), ~/Downloads without one.
pub fn downloads() -> PathBuf {
    let home = home();
    let config =
        std::env::var_os("XDG_CONFIG_HOME").map_or_else(|| home.join(".config"), PathBuf::from);
    if let Ok(text) = std::fs::read_to_string(config.join("user-dirs.dirs")) {
        for line in text.lines() {
            if let Some(value) = line.trim().strip_prefix("XDG_DOWNLOAD_DIR=") {
                let value = value
                    .trim_matches('"')
                    .replace("$HOME", &home.display().to_string());
                return PathBuf::from(value);
            }
        }
    }
    home.join("Downloads")
}
