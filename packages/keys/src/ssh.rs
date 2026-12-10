//! SSH keys: OpenSSH's own files in ~/.ssh, each with a passphrase. A key made here gets a long
//! random passphrase that only the keyring knows, and the agent gets the key after the login
//! (`ssh load`, a user service), so nobody types it. ssh-keygen and ssh-add take the passphrase
//! from this program as their askpass: KEYS_ASKPASS names the key, never the passphrase.

use crate::keyring::{self, SSH};
use crate::{Result, name};
use serde_json::{Value, json};
use std::fs;
use std::io::{Read, Write};
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

/// Set for ssh-keygen and ssh-add: the name of the key whose passphrase they are asking for
pub const ASKPASS: &str = "KEYS_ASKPASS";

/// A program of OpenSSH, from the store when the package names it
fn tool(program: &str) -> String {
    match option_env!("KEYS_OPENSSH") {
        Some(bin) => format!("{bin}/{program}"),
        None => program.to_string(),
    }
}

fn folder() -> Result<PathBuf> {
    let home = std::env::var_os("HOME").ok_or("HOME is not set.")?;
    Ok(PathBuf::from(home).join(".ssh"))
}

fn private(key: &str) -> Result<PathBuf> {
    name::check(key)?;
    Ok(folder()?.join(key))
}

/// Whether a private key asks for a passphrase: an empty one does not open it
fn encrypted(file: &Path) -> bool {
    !Command::new(tool("ssh-keygen"))
        .args(["-y", "-P", "", "-f"])
        .arg(file)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .is_ok_and(|s| s.success())
}

/// The key pairs in ~/.ssh whose names a key may have, with their public line
pub fn listing(kept: &[String]) -> Result<Vec<Value>> {
    let Ok(dir) = fs::read_dir(folder()?) else {
        return Ok(Vec::new());
    };
    let mut keys = Vec::new();
    for entry in dir.flatten() {
        let file = entry.path();
        let Some(key) = file
            .file_name()
            .and_then(|n| n.to_str())
            .and_then(|n| n.strip_suffix(".pub"))
        else {
            continue;
        };
        let secret = file.with_extension("");
        if name::check(key).is_err() || !secret.is_file() {
            continue;
        }
        let public = fs::read_to_string(&file).unwrap_or_default();
        keys.push(json!({
            "name": key,
            "public": public.trim(),
            "encrypted": encrypted(&secret),
            "kept": kept.iter().any(|k| k == key),
        }));
    }
    keys.sort_by(|a, b| a["name"].as_str().cmp(&b["name"].as_str()));
    Ok(keys)
}

/// As askpass: the passphrase the keyring keeps for the key
pub fn askpass(key: &str) -> Result<()> {
    let value = keyring::secret(key, SSH)?.ok_or_else(|| format!("No passphrase for {key}."))?;
    let mut out = std::io::stdout();
    out.write_all(&value)
        .and_then(|()| out.write_all(b"\n"))
        .map_err(|e| format!("cannot write: {e}"))
}

/// A program of OpenSSH that asks this program for the passphrase of the key, never a person
fn asking(program: &str, key: &str) -> Result<Command> {
    let me = std::env::current_exe().map_err(|e| format!("cannot find myself: {e}"))?;
    let mut command = Command::new(tool(program));
    command
        .env("SSH_ASKPASS", me)
        .env("SSH_ASKPASS_REQUIRE", "force")
        .env(ASKPASS, key)
        .stdin(Stdio::null());
    Ok(command)
}

/// 32 random bytes as 64 hex digits: a passphrase nobody has to remember
fn passphrase() -> Result<String> {
    let mut bytes = [0u8; 32];
    fs::File::open("/dev/urandom")
        .and_then(|mut f| f.read_exact(&mut bytes))
        .map_err(|e| format!("no randomness: {e}"))?;
    Ok(bytes.iter().map(|b| format!("{b:02x}")).collect())
}

/// Gives the agent a key; the agent may be gone, and the key then asks on its first use
fn add(key: &str, file: &Path) -> bool {
    asking("ssh-add", key)
        .and_then(|mut c| {
            c.arg(file).stdout(Stdio::null()).stderr(Stdio::null());
            c.status().map_err(|e| e.to_string())
        })
        .is_ok_and(|s| s.success())
}

pub fn new(key: &str) -> Result<()> {
    let file = private(key)?;
    if file.exists() {
        return Err(format!("There is a key {key} already."));
    }
    let dir = folder()?;
    fs::create_dir_all(&dir).map_err(|e| format!("cannot make {}: {e}", dir.display()))?;
    // ssh refuses keys in a folder others may read
    fs::set_permissions(&dir, fs::Permissions::from_mode(0o700))
        .map_err(|e| format!("cannot close {}: {e}", dir.display()))?;
    keyring::store(key, SSH, "", passphrase()?.as_bytes())?;
    let user = std::env::var("USER").unwrap_or_default();
    let host = fs::read_to_string("/proc/sys/kernel/hostname").unwrap_or_default();
    let made = asking("ssh-keygen", key)?
        .args(["-q", "-t", "ed25519", "-C"])
        .arg(format!("{user}@{} {key}", host.trim()))
        .arg("-f")
        .arg(&file)
        .stdout(Stdio::null())
        .status()
        .is_ok_and(|s| s.success());
    if !made {
        let _ = keyring::forget(key, SSH);
        return Err(format!("ssh-keygen could not make {key}."));
    }
    add(key, &file);
    Ok(())
}

pub fn keep(key: &str, given: &str) -> Result<()> {
    let file = private(key)?;
    if !file.is_file() {
        return Err(format!("There is no key {key}."));
    }
    keyring::store(key, SSH, "", given.as_bytes())?;
    // The passphrase is right if it opens the key; a wrong one is not kept
    let opens = asking("ssh-keygen", key)?
        .args(["-y", "-f"])
        .arg(&file)
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .is_ok_and(|s| s.success());
    if !opens {
        let _ = keyring::forget(key, SSH);
        return Err(format!("That is not the passphrase of {key}."));
    }
    add(key, &file);
    Ok(())
}

pub fn delete(key: &str) -> Result<()> {
    let file = private(key)?;
    let public = file.with_extension("pub");
    if !file.exists() && !public.exists() {
        return Err(format!("There is no key {key}."));
    }
    // Out of the agent first: it is found by its public half
    let _ = Command::new(tool("ssh-add"))
        .arg("-d")
        .arg(&public)
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
    for gone in [&file, &public] {
        if gone.exists() {
            fs::remove_file(gone).map_err(|e| format!("cannot delete {}: {e}", gone.display()))?;
        }
    }
    keyring::forget(key, SSH)?;
    Ok(())
}

/// After the login: the agent gets every key whose passphrase the keyring keeps
pub fn load() -> Result<()> {
    let kept: Vec<String> = keyring::entries()?
        .into_iter()
        .filter(|e| e.kind == SSH)
        .map(|e| e.name)
        .collect();
    for key in kept {
        let file = private(&key)?;
        if file.is_file() && !add(&key, &file) {
            eprintln!("{}-keys: the agent did not take {key}", crate::ID);
        }
    }
    Ok(())
}
