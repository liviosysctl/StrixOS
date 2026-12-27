//! Where the service keeps things. The distro's id comes from LAB_ID, set by the package
//! (branding.nix), so the name lives in one place.

use std::path::PathBuf;

pub fn id() -> String {
    std::env::var("LAB_ID").unwrap_or_else(|_| "strix".into())
}

pub fn program() -> String {
    format!("{}-lab", id())
}

/// The folder of the distribution under the one this variable names.
fn under(variable: &str, or: &str) -> PathBuf {
    let base = std::env::var_os(variable).map_or_else(
        || PathBuf::from(std::env::var_os("HOME").unwrap_or("/".into())).join(or),
        PathBuf::from,
    );
    base.join(id())
}

/// $XDG_CONFIG_HOME/<id>/lab.toml: which homelab it is.
pub fn config() -> PathBuf {
    under("XDG_CONFIG_HOME", ".config").join("lab.toml")
}

/// $XDG_STATE_HOME/<id>/lab: the sealed sign-in and the numbers of the open bills.
pub fn state() -> PathBuf {
    under("XDG_STATE_HOME", ".local/state").join("lab")
}

/// $XDG_RUNTIME_DIR/<id>: in memory, only for the user, gone with the session.
fn runtime() -> PathBuf {
    let base = std::env::var_os("XDG_RUNTIME_DIR").map_or_else(std::env::temp_dir, PathBuf::from);
    base.join(id())
}

/// Where the lists of documents lie: the disk may not be encrypted, so not on it.
pub fn lists() -> PathBuf {
    runtime().join("lab")
}

pub fn socket() -> PathBuf {
    runtime().join("lab.sock")
}
