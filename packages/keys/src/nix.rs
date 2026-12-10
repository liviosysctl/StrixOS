//! The tokens Nix sends to a host, from the keys of the machine. Nix reads them from root's own
//! nix.conf, so a person's `nix` never trips over a file it may not read: `export` writes
//! <id>-keys.conf beside it and includes it. It runs after the boot (Clean Root starts root's home
//! empty) and after every change in Settings.

use crate::machine::{folder, load, reveal, root, write_private};
use crate::{ID, Result};
use std::fs;
use std::path::PathBuf;

/// The line Nix reads: every host with its token
pub fn tokens(pairs: &[(String, String)]) -> String {
    let list: Vec<String> = pairs
        .iter()
        .map(|(host, token)| format!("{host}={token}"))
        .collect();
    if list.is_empty() {
        format!("# {ID}-keys: no key of the machine is a token for Nix\n")
    } else {
        format!(
            "# {ID}-keys: written from the keys of the machine\naccess-tokens = {}\n",
            list.join(" ")
        )
    }
}

/// root's home, where its nix.conf is read from
fn home() -> PathBuf {
    // SAFETY: getpwuid returns a static entry or null; the string is copied at once
    let dir = unsafe {
        let entry = libc::getpwuid(0);
        if entry.is_null() {
            None
        } else {
            Some(
                std::ffi::CStr::from_ptr((*entry).pw_dir)
                    .to_string_lossy()
                    .into_owned(),
            )
        }
    };
    PathBuf::from(dir.unwrap_or_else(|| "/root".into()))
}

/// `machine export`: the tokens for Nix into root's nix.conf (after the boot and every change)
pub fn export() -> Result<()> {
    root()?;
    let dir = folder();
    let mut pairs = Vec::new();
    for key in load(&dir)?.into_iter().filter(|k| !k.nix.is_empty()) {
        let value = reveal(&dir, &key.name)?;
        pairs.push((key.nix, String::from_utf8_lossy(&value).trim().to_string()));
    }
    let conf = home().join(".config/nix");
    fs::create_dir_all(&conf).map_err(|e| format!("cannot make {}: {e}", conf.display()))?;
    let own = format!("{ID}-keys.conf");
    write_private(&conf.join(&own), tokens(&pairs).as_bytes())?;
    let main = conf.join("nix.conf");
    let include = format!("!include {own}");
    let text = fs::read_to_string(&main).unwrap_or_default();
    if !text.lines().any(|l| l.trim() == include) {
        let joined = if text.is_empty() || text.ends_with('\n') {
            text
        } else {
            text + "\n"
        };
        write_private(&main, format!("{joined}{include}\n").as_bytes())?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_line_for_nix() {
        assert!(tokens(&[]).starts_with('#'));
        let line = tokens(&[
            ("github.com".into(), "ghp_a".into()),
            ("git.lab:3000".into(), "f0".into()),
        ]);
        assert!(line.ends_with("access-tokens = github.com=ghp_a git.lab:3000=f0\n"));
    }
}
