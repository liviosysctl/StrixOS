//! The machine's side, for root only: each key encrypted with systemd-creds under
//! /var/lib/<id>/keys (Clean Root keeps the folder, and the machine's key of systemd-creds in
//! /var/lib/systemd), named in index.json with its note and the host Nix sends it to (nix.rs
//! writes those tokens for root).

use crate::{ID, Result, name};
use serde_json::{Value, json};
use std::fs;
use std::io::Write;
use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::{SystemTime, UNIX_EPOCH};

/// A key of the machine as the list shows it: never its value
#[derive(Clone, Debug, PartialEq)]
pub struct Key {
    pub name: String,
    pub note: String,
    /// The host Nix sends it to as a token, empty if Nix does not use it
    pub nix: String,
    /// Seconds since 1970
    pub changed: u64,
}

impl Key {
    pub fn json(&self) -> Value {
        let uses: Vec<String> = if self.nix.is_empty() {
            Vec::new()
        } else {
            vec![format!("Nix, for {}", self.nix)]
        };
        json!({ "name": self.name, "note": self.note, "nix": self.nix, "changed": self.changed, "uses": uses })
    }
}

pub fn folder() -> PathBuf {
    PathBuf::from(format!("/var/lib/{ID}/keys"))
}

fn creds() -> &'static str {
    option_env!("KEYS_SYSTEMD_CREDS").unwrap_or("systemd-creds")
}

pub fn root() -> Result<()> {
    // SAFETY: geteuid has no preconditions
    if unsafe { libc::geteuid() } == 0 {
        Ok(())
    } else {
        Err("The keys of the machine are for root: Settings opens them with your password.".into())
    }
}

pub fn load(dir: &Path) -> Result<Vec<Key>> {
    let Ok(text) = fs::read_to_string(dir.join("index.json")) else {
        return Ok(Vec::new());
    };
    let index: Value = serde_json::from_str(&text).map_err(|e| format!("index.json: {e}"))?;
    let text = |k: &Value, f: &str| k[f].as_str().unwrap_or_default().to_string();
    Ok(index["keys"]
        .as_array()
        .map(|keys| {
            keys.iter()
                .map(|k| Key {
                    name: text(k, "name"),
                    note: text(k, "note"),
                    nix: text(k, "nix"),
                    changed: k["changed"].as_u64().unwrap_or(0),
                })
                .filter(|k| name::check(&k.name).is_ok())
                .collect()
        })
        .unwrap_or_default())
}

/// A file only root reads, written whole or not at all
pub fn write_private(file: &Path, bytes: &[u8]) -> Result<()> {
    let part = file.with_extension("part");
    let written = fs::OpenOptions::new()
        .write(true)
        .create(true)
        .truncate(true)
        .mode(0o600)
        .open(&part)
        .and_then(|mut f| f.write_all(bytes).and_then(|()| f.sync_all()))
        .and_then(|()| fs::rename(&part, file));
    written.map_err(|e| format!("cannot write {}: {e}", file.display()))
}

fn save(dir: &Path, keys: &[Key]) -> Result<()> {
    let list: Vec<Value> = keys
        .iter()
        .map(|k| json!({ "name": k.name, "note": k.note, "nix": k.nix, "changed": k.changed }))
        .collect();
    write_private(
        &dir.join("index.json"),
        json!({ "keys": list }).to_string().as_bytes(),
    )
}

fn ready(dir: &Path) -> Result<()> {
    fs::create_dir_all(dir)
        .and_then(|()| fs::set_permissions(dir, fs::Permissions::from_mode(0o700)))
        .map_err(|e| format!("cannot make {}: {e}", dir.display()))
}

/// The value of a key, decrypted by systemd-creds (bound to this machine and its name)
pub fn reveal(dir: &Path, key: &str) -> Result<Vec<u8>> {
    name::check(key)?;
    let out = Command::new(creds())
        .arg(format!("--name={key}"))
        .arg("decrypt")
        .arg(dir.join(format!("{key}.cred")))
        .arg("-")
        .stderr(Stdio::piped())
        .output()
        .map_err(|e| format!("cannot run systemd-creds: {e}"))?;
    if !out.status.success() {
        return Err(format!(
            "{key} cannot be decrypted: {}",
            String::from_utf8_lossy(&out.stderr).trim()
        ));
    }
    Ok(out.stdout)
}

pub fn store(dir: &Path, key: &str, note: &str, nix: &str, value: &str) -> Result<()> {
    name::check(key)?;
    name::check_host(nix)?;
    if !nix.is_empty() {
        name::check_token(value)?;
    }
    ready(dir)?;
    let file = dir.join(format!("{key}.cred"));
    let mut child = Command::new(creds())
        .arg(format!("--name={key}"))
        .arg("encrypt")
        .arg("-")
        .arg(file.with_extension("part"))
        .stdin(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|e| format!("cannot run systemd-creds: {e}"))?;
    if let Some(mut input) = child.stdin.take() {
        input
            .write_all(value.as_bytes())
            .map_err(|e| format!("cannot hand {key} over: {e}"))?;
    }
    let out = child.wait_with_output().map_err(|e| e.to_string())?;
    if !out.status.success() {
        return Err(format!(
            "{key} cannot be encrypted: {}",
            String::from_utf8_lossy(&out.stderr).trim()
        ));
    }
    fs::rename(file.with_extension("part"), &file)
        .and_then(|()| fs::set_permissions(&file, fs::Permissions::from_mode(0o600)))
        .map_err(|e| format!("cannot keep {key}: {e}"))?;
    let changed = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0);
    let mut keys: Vec<Key> = load(dir)?.into_iter().filter(|k| k.name != key).collect();
    keys.push(Key {
        name: key.into(),
        note: note.into(),
        nix: nix.into(),
        changed,
    });
    keys.sort_by(|a, b| a.name.cmp(&b.name));
    save(dir, &keys)
}

pub fn forget(dir: &Path, key: &str) -> Result<()> {
    name::check(key)?;
    let keys = load(dir)?;
    if !keys.iter().any(|k| k.name == key) {
        return Err(format!("There is no key {key}."));
    }
    let file = dir.join(format!("{key}.cred"));
    if file.exists() {
        fs::remove_file(&file).map_err(|e| format!("cannot delete {key}: {e}"))?;
    }
    let rest: Vec<Key> = keys.into_iter().filter(|k| k.name != key).collect();
    save(dir, &rest)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_index_is_read_back() {
        let dir = std::env::temp_dir().join(format!("keys-test-{}", std::process::id()));
        ready(&dir).unwrap();
        let keys = vec![
            Key {
                name: "backup".into(),
                note: "restic".into(),
                nix: String::new(),
                changed: 1,
            },
            Key {
                name: "github-strix-app".into(),
                note: String::new(),
                nix: "github.com".into(),
                changed: 2,
            },
        ];
        save(&dir, &keys).unwrap();
        assert_eq!(load(&dir).unwrap(), keys);
        let mode = fs::metadata(dir.join("index.json"))
            .unwrap()
            .permissions()
            .mode()
            & 0o777;
        assert_eq!(mode, 0o600);
        assert_eq!(keys[1].json()["uses"][0], "Nix, for github.com");
        fs::remove_dir_all(&dir).unwrap();
    }
}
