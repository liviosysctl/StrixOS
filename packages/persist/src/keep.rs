//! The password of a login on a machine whose /etc is new on every boot. NixOS reads the hash
//! from a file at every boot (`users.users.<name>.hashedPasswordFile`). After passwd changed
//! /etc/shadow, this copies the hash of the user into that file, so the new password stays. A
//! path unit runs it whenever /etc/shadow changes, so passwd works as everywhere and still
//! changes the keyring along. The hash never enters the Nix store, only the path of the file.

use std::fs::{self, DirBuilder, OpenOptions};
use std::io::Write;
use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt};
use std::path::Path;

pub fn run(user: &str, dir: &str, shadow: &str) -> Result<(), String> {
    let text = fs::read_to_string(shadow).map_err(|e| format!("{shadow}: {e}"))?;
    let hash = hash_of(&text, user).ok_or(format!("{user} has no password in {shadow}"))?;
    let dir = Path::new(dir);
    let current = fs::read_to_string(dir.join(format!("passwd-{user}"))).unwrap_or_default();
    if current.trim() == hash {
        return Ok(());
    }
    write(dir, user, hash)
}

/// The hash in the second field of the user's line; None for no line, a locked or empty field
fn hash_of<'a>(shadow: &'a str, user: &str) -> Option<&'a str> {
    shadow
        .lines()
        .find_map(|line| {
            let mut fields = line.split(':');
            if fields.next()? == user {
                fields.next()
            } else {
                None
            }
        })
        .filter(|hash| hash.starts_with('$'))
}

/// `<dir>/passwd-<user>`, readable by root only, replaced in one step so a crash never leaves
/// half a file
fn write(dir: &Path, user: &str, hash: &str) -> Result<(), String> {
    DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(dir)
        .map_err(|e| format!("{}: {e}", dir.display()))?;
    let target = dir.join(format!("passwd-{user}"));
    let temp = dir.join(format!(".passwd-{user}.new"));
    let mut file = OpenOptions::new()
        .write(true)
        .create(true)
        .truncate(true)
        .mode(0o600)
        .open(&temp)
        .map_err(|e| format!("{}: {e}", temp.display()))?;
    writeln!(file, "{hash}")
        .and_then(|()| file.sync_all())
        .map_err(|e| format!("{}: {e}", temp.display()))?;
    fs::rename(&temp, &target).map_err(|e| format!("{}: {e}", target.display()))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::fs::PermissionsExt;

    const SHADOW: &str =
        "root:!:1::::::\nlivio:$y$j9T$salt$hash:20000:0:99999:7:::\nguest::1::::::\n";

    #[test]
    fn finds_the_hash_of_a_user() {
        assert_eq!(hash_of(SHADOW, "livio"), Some("$y$j9T$salt$hash"));
        assert_eq!(hash_of(SHADOW, "root"), None);
        assert_eq!(hash_of(SHADOW, "guest"), None);
        assert_eq!(hash_of(SHADOW, "nobody"), None);
    }

    #[test]
    fn keeps_the_hash_for_root_only() {
        let dir = std::env::temp_dir().join(format!("persist-keep-{}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        let shadow = dir.join("shadow");
        fs::write(&shadow, SHADOW).unwrap();
        let secrets = dir.join("secrets");
        let (secrets_str, shadow_str) = (secrets.to_str().unwrap(), shadow.to_str().unwrap());
        run("livio", secrets_str, shadow_str).unwrap();
        let file = secrets.join("passwd-livio");
        assert_eq!(fs::read_to_string(&file).unwrap(), "$y$j9T$salt$hash\n");
        let mode = |p: &Path| fs::metadata(p).unwrap().permissions().mode() & 0o777;
        assert_eq!(mode(&file), 0o600);
        assert_eq!(mode(&secrets), 0o700);
        assert!(run("root", secrets_str, shadow_str).is_err());
        fs::remove_dir_all(&dir).unwrap();
    }
}
