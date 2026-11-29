//! Everything Clean Root keeps, copied into /persist as it is now: by the installer before the
//! first boot, and on a running machine before it switches to Clean Root. The module writes
//! what to copy to /etc/<id>/persist.list, one entry per line:
//!
//!   dir /var/lib/nixos     a directory; its contents go into the kept one, which may exist
//!   file /etc/machine-id   a file, unless it is empty (where it was only a mount point)
//!   link /etc/localtime    a symbolic link
//!   user livio             the user whose password is kept
//!
//! A path that already is its kept copy (a bind mount of Clean Root) is left alone.

use crate::{keep, link};
use std::fs;
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};
use std::process::Command;

#[derive(Debug, PartialEq)]
enum Entry {
    Dir(String),
    File(String),
    Link(String),
    User(String),
}

pub fn run(list: &Path, root: &Path, into: &Path) -> Result<(), String> {
    let text = fs::read_to_string(list).map_err(|e| format!("{}: {e}", list.display()))?;
    let mut failed = 0;
    for entry in parse(&text)? {
        match keep_entry(&entry, root, into) {
            Ok(Some(done)) => println!("{done}"),
            Ok(None) => {}
            Err(e) => {
                eprintln!("{e}");
                failed += 1;
            }
        }
    }
    match failed {
        0 => Ok(()),
        n => Err(format!("{n} of the kept paths could not be copied")),
    }
}

fn parse(text: &str) -> Result<Vec<Entry>, String> {
    text.lines()
        .filter(|line| !line.trim().is_empty())
        .map(|line| {
            let (kind, value) = line
                .split_once(' ')
                .ok_or(format!("Not an entry: {line}"))?;
            let value = value.to_string();
            match kind {
                "dir" => Ok(Entry::Dir(value)),
                "file" => Ok(Entry::File(value)),
                "link" => Ok(Entry::Link(value)),
                "user" => Ok(Entry::User(value)),
                _ => Err(format!("Unknown entry: {line}")),
            }
        })
        .collect()
}

/// What was copied, for the log; None for nothing to do
fn keep_entry(entry: &Entry, root: &Path, into: &Path) -> Result<Option<String>, String> {
    match entry {
        Entry::Dir(path) => {
            let (from, to) = (within(root, path), within(into, path));
            if !is(&from, fs::Metadata::is_dir) || same(&from, &to) {
                return Ok(None);
            }
            if to.exists() {
                // The contents, into the kept directory and its owner and mode
                copy(&from.join("."), &to)?;
            } else {
                parent_of(&to)?;
                copy(&from, &to)?;
            }
            Ok(Some(format!("Kept {path}")))
        }
        Entry::File(path) => {
            let (from, to) = (within(root, path), within(into, path));
            let filled = fs::symlink_metadata(&from).is_ok_and(|m| m.is_file() && m.len() > 0);
            if !filled || same(&from, &to) {
                return Ok(None);
            }
            parent_of(&to)?;
            copy(&from, &to)?;
            Ok(Some(format!("Kept {path}")))
        }
        Entry::Link(path) => {
            let from = within(root, path);
            if fs::read_link(&from).is_err() {
                return Ok(None);
            }
            link::keep(&from, &within(into, path))?;
            Ok(Some(format!("Kept {path}")))
        }
        Entry::User(user) => {
            let shadow = within(root, "/etc/shadow");
            let secrets = within(into, "/secrets");
            keep::run(user, &secrets.to_string_lossy(), &shadow.to_string_lossy())?;
            Ok(Some(format!("Kept the password of {user}")))
        }
    }
}

fn within(base: &Path, path: &str) -> PathBuf {
    base.join(path.trim_start_matches('/'))
}

fn is(path: &Path, kind: fn(&fs::Metadata) -> bool) -> bool {
    fs::symlink_metadata(path).is_ok_and(|m| kind(&m))
}

/// Whether both name the same file, as a bind mount does
fn same(a: &Path, b: &Path) -> bool {
    match (fs::metadata(a), fs::metadata(b)) {
        (Ok(a), Ok(b)) => a.dev() == b.dev() && a.ino() == b.ino(),
        _ => false,
    }
}

fn parent_of(path: &Path) -> Result<(), String> {
    match path.parent() {
        Some(parent) => {
            fs::create_dir_all(parent).map_err(|e| format!("{}: {e}", parent.display()))
        }
        None => Ok(()),
    }
}

/// cp -a keeps owners, modes, links and extended attributes; on btrfs it shares the blocks
fn copy(from: &Path, to: &Path) -> Result<(), String> {
    let status = Command::new("cp")
        .args(["-a", "--reflink=auto"])
        .arg(from)
        .arg(to)
        .status()
        .map_err(|e| format!("cp: {e}"))?;
    if status.success() {
        Ok(())
    } else {
        Err(format!("Copying {} failed ({status})", from.display()))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_the_list() {
        let list = "dir /etc/nixos\nfile /etc/machine-id\n\nlink /etc/localtime\nuser livio\n";
        assert_eq!(
            parse(list).unwrap(),
            [
                Entry::Dir("/etc/nixos".into()),
                Entry::File("/etc/machine-id".into()),
                Entry::Link("/etc/localtime".into()),
                Entry::User("livio".into()),
            ]
        );
        assert!(parse("folder /etc").is_err());
        assert!(parse("dir").is_err());
    }

    #[test]
    fn keeps_what_is_there() {
        let dir = std::env::temp_dir().join(format!("persist-all-{}", std::process::id()));
        let (root, into) = (dir.join("root"), dir.join("persist"));
        for d in ["etc/nixos", "var/lib/nixos"] {
            fs::create_dir_all(root.join(d)).unwrap();
        }
        fs::write(root.join("etc/nixos/flake.nix"), "{ }").unwrap();
        fs::write(root.join("var/lib/nixos/uid-map"), "{}").unwrap();
        fs::write(root.join("etc/machine-id"), "").unwrap();
        fs::write(root.join("etc/shadow"), "livio:$y$j9T$abc:20000::::::\n").unwrap();
        std::os::unix::fs::symlink("/etc/zoneinfo/Europe/Zurich", root.join("etc/localtime"))
            .unwrap();
        // Made by the activation of the system already, empty
        fs::create_dir_all(into.join("var/lib/nixos")).unwrap();
        let list = dir.join("persist.list");
        fs::write(
            &list,
            "dir /etc/nixos\ndir /var/lib/nixos\ndir /var/lib/bluetooth\nfile /etc/machine-id\n\
             link /etc/localtime\nuser livio\n",
        )
        .unwrap();

        run(&list, &root, &into).unwrap();
        assert_eq!(
            fs::read_to_string(into.join("etc/nixos/flake.nix")).unwrap(),
            "{ }"
        );
        assert_eq!(
            fs::read_to_string(into.join("var/lib/nixos/uid-map")).unwrap(),
            "{}"
        );
        assert!(!into.join("var/lib/bluetooth").exists());
        assert!(!into.join("etc/machine-id").exists());
        assert_eq!(
            fs::read_link(into.join("etc/localtime")).unwrap(),
            Path::new("/etc/zoneinfo/Europe/Zurich")
        );
        assert_eq!(
            fs::read_to_string(into.join("secrets/passwd-livio"))
                .unwrap()
                .trim(),
            "$y$j9T$abc"
        );
        // A second run changes nothing and fails on nothing
        run(&list, &root, &into).unwrap();
        fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn leaves_a_bind_mounted_path_alone() {
        let dir = std::env::temp_dir().join(format!("persist-same-{}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        assert!(same(&dir, &dir.join(".")));
        assert!(!same(&dir, &dir.join("missing")));
        fs::remove_dir_all(&dir).unwrap();
    }
}
