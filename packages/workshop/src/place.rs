//! Where things lie. Everything is under the state of the person, so nothing is lost when the window closes.
//!
//!   runs/<id>.jsonl   what happened in a run, one line each; runs/<id>.log what its programs wrote
//!   cards/<id>.json   what waits for the person, and beside it <id>.answer.json
//!   usage.json        what Claude Code last said about the subscription

use std::{
    env, fs,
    io::{self, Write},
    path::{Path, PathBuf},
    time::{SystemTime, UNIX_EPOCH},
};

/// The id of the distribution: folders carry it
pub const ID: &str = match option_env!("WORKSHOP_ID") {
    Some(id) => id,
    None => "strix",
};

/// How many runs are kept
pub const KEPT: usize = 50;

pub fn home() -> PathBuf {
    env::var_os("HOME").map_or_else(|| "/".into(), PathBuf::from)
}

fn base(name: &str, otherwise: &str) -> PathBuf {
    env::var_os(name)
        .filter(|p| !p.is_empty())
        .map_or_else(|| home().join(otherwise), PathBuf::from)
        .join(format!("{ID}-workshop"))
}

pub fn state() -> PathBuf {
    base("XDG_STATE_HOME", ".local/state")
}

pub fn config() -> PathBuf {
    base("XDG_CONFIG_HOME", ".config").join("config.toml")
}

/// A folder in the state, only for the person
pub fn folder(name: &str) -> io::Result<PathBuf> {
    use std::os::unix::fs::DirBuilderExt;
    let path = state().join(name);
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(&path)?;
    Ok(path)
}

pub fn now() -> u64 {
    let since = SystemTime::now().duration_since(UNIX_EPOCH);
    since.map_or(0, |d| u64::try_from(d.as_millis()).unwrap_or(u64::MAX))
}

/// Writes a file whole or not at all, so nobody ever reads half of it
pub fn write(path: &Path, text: &str) -> io::Result<()> {
    let half = path.with_extension(format!("half-{}", std::process::id()));
    let mut file = fs::File::create(&half)?;
    file.write_all(text.as_bytes())?;
    file.sync_all()?;
    fs::rename(&half, path)
}

/// A new file only the person can read
pub fn private(path: &Path) -> io::Result<fs::File> {
    use std::os::unix::fs::OpenOptionsExt;
    fs::OpenOptions::new()
        .create_new(true)
        .append(true)
        .mode(0o600)
        .open(path)
}

/// A new file in a folder of the state, called by the time, and held by this program for as long as it lives. Two that
/// begin at once get two names
pub fn new(name: &str, ending: &str) -> io::Result<(String, fs::File)> {
    let folder = folder(name)?;
    let mut id = now();
    loop {
        match private(&folder.join(id.to_string()).with_extension(ending)) {
            Ok(file) => {
                file.lock()?;
                return Ok((id.to_string(), file));
            }
            Err(e) if e.kind() == io::ErrorKind::AlreadyExists => id += 1,
            Err(e) => return Err(e),
        }
    }
}

/// A name that may be part of a path
pub fn plain(id: &str) -> bool {
    !id.is_empty() && id.len() <= 80 && id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-')
}

#[derive(Default, serde::Deserialize)]
struct Config {
    /// The folder with the locks, shared with whatever else runs heavy things on this machine
    locks: Option<String>,
}

pub fn locks() -> PathBuf {
    let text = fs::read_to_string(config()).unwrap_or_default();
    let config: Config = toml::from_str(&text).unwrap_or_default();
    match config.locks {
        Some(path) => path
            .strip_prefix("~/")
            .map_or_else(|| PathBuf::from(&path), |rest| home().join(rest)),
        None => state().join("locks"),
    }
}
