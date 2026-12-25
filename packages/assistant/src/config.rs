//! Where the homelab is: `~/.config/<id>/assistant.toml`. Without the file the assistant runs, but
//! cannot sign in. Example:
//!
//! ```toml
//! glados = "https://glados.aperture-labs.ch"
//! app = "https://app.strix-lab.ch"
//! issuer = "https://auth.strix-lab.ch"
//! client = "strix-devices"
//! ```

use serde::Deserialize;
use std::{env, fs, path::PathBuf};

#[derive(Deserialize, Default, Clone, Debug)]
pub struct Config {
    /// GLaDOS's service
    pub glados: Option<String>,
    /// The backend of the Strix app
    pub app: Option<String>,
    /// Authelia
    pub issuer: Option<String>,
    /// The OIDC client of the devices (device flow)
    pub client: Option<String>,
    #[serde(skip)]
    pub id: String,
}

fn home() -> PathBuf {
    PathBuf::from(env::var("HOME").unwrap_or_else(|_| "/tmp".into()))
}

/// The distribution's id (`strix`): from the environment the wrapper sets
pub fn id() -> String {
    env::var("ASSISTANT_ID").unwrap_or_else(|_| "strix".into())
}

pub fn file() -> PathBuf {
    let base = env::var("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|_| home().join(".config"));
    base.join(id()).join("assistant.toml")
}

/// What can be fetched again
pub fn cache_dir() -> PathBuf {
    if cfg!(test) {
        return env::temp_dir().join("assistant-test-cache");
    }
    let base = env::var("XDG_CACHE_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|_| home().join(".cache"));
    base.join(id()).join("assistant")
}

/// Where the sign-in and the last message seen are kept (in the home folder, so they survive
/// Clean Root)
pub fn state_dir() -> PathBuf {
    // The sign-in of the session a test is run from stays out of its reach
    if cfg!(test) {
        return env::temp_dir().join("assistant-test");
    }
    let base = env::var("XDG_STATE_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|_| home().join(".local/state"));
    base.join(id()).join("assistant")
}

/// What only lives as long as the session: the socket, the cursors, the screens of workplaces
pub fn runtime_dir() -> Option<PathBuf> {
    env::var_os("XDG_RUNTIME_DIR").map(|d| PathBuf::from(d).join(id()))
}

pub fn socket() -> Option<PathBuf> {
    Some(runtime_dir()?.join("assistant.sock"))
}

impl Config {
    pub fn load() -> Result<Self, String> {
        let path = file();
        let mut cfg: Config = match fs::read_to_string(&path) {
            Ok(text) => toml::from_str(&text).map_err(|e| format!("{}: {e}", path.display()))?,
            Err(_) => Config::default(),
        };
        let trim = |v: &mut Option<String>| {
            if let Some(s) = v {
                *s = s.trim_end_matches('/').to_string();
            }
        };
        trim(&mut cfg.glados);
        trim(&mut cfg.app);
        trim(&mut cfg.issuer);
        cfg.id = id();
        Ok(cfg)
    }
}
