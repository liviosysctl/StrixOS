//! Finding files for the phone in the owner's home folder, with fd: by words of the file name,
//! last written first. Hidden files and folders are never found and never handed out, whatever
//! the phone asks for: keys and settings live there.

use std::path::{Component, Path, PathBuf};
use std::process::Stdio;
use std::time::UNIX_EPOCH;

use link::FoundFile;
use tokio::process::Command;

/// How many files fd may name, and how many of them, the last written, the phone gets.
const LOOKED_AT: &str = "400";
const MOST: usize = 40;

fn home() -> PathBuf {
    std::env::var_os("HOME").map_or_else(|| PathBuf::from("/"), PathBuf::from)
}

/// The files under the home folder whose names hold every word of `query`, whatever the case.
pub async fn search(query: &str) -> Vec<FoundFile> {
    let words: Vec<&str> = query.split_whitespace().collect();
    let Some((first, more)) = words.split_first() else {
        return Vec::new();
    };
    let home = home();
    let mut command = Command::new("fd");
    command
        .args([
            "--type",
            "f",
            "--fixed-strings",
            "--ignore-case",
            "--max-results",
            LOOKED_AT,
        ])
        .arg("--base-directory")
        .arg(&home);
    for word in more {
        command.args(["--and", word]);
    }
    // after "--", a word that starts with a dash is still a word
    command.args(["--", first]);
    let output = command
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output()
        .await;
    let Ok(output) = output else {
        eprintln!("cannot run fd");
        return Vec::new();
    };
    let mut found: Vec<FoundFile> = String::from_utf8_lossy(&output.stdout)
        .lines()
        .filter_map(|line| {
            let path = line.strip_prefix("./").unwrap_or(line);
            let meta = std::fs::metadata(home.join(path)).ok()?;
            let modified = meta.modified().ok()?.duration_since(UNIX_EPOCH).ok()?;
            Some(FoundFile {
                path: path.to_owned(),
                size: meta.len(),
                modified: modified.as_secs(),
            })
        })
        .collect();
    found.sort_by_key(|file| std::cmp::Reverse(file.modified));
    found.truncate(MOST);
    found
}

/// The file a path of the phone names: a file under the home folder, reached through nothing
/// hidden and through no link that leads out of it. Everything else is `None`.
pub fn resolve(path: &str) -> Option<PathBuf> {
    resolve_in(&home(), path)
}

fn resolve_in(home: &Path, path: &str) -> Option<PathBuf> {
    let asked = Path::new(path);
    let plain = asked.components().all(|part| match part {
        Component::Normal(name) => !name.to_string_lossy().starts_with('.'),
        _ => false,
    });
    if !plain {
        return None;
    }
    let home = home.canonicalize().ok()?;
    let file = home.join(asked).canonicalize().ok()?;
    let inside = file.strip_prefix(&home).ok()?;
    let hidden = inside
        .components()
        .any(|part| part.as_os_str().to_string_lossy().starts_with('.'));
    (!hidden && file.is_file()).then_some(file)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_plain_files_under_the_home_folder_are_handed_out() {
        let dir = tempfile::tempdir().unwrap();
        let home = dir.path().join("home");
        std::fs::create_dir_all(home.join("Documents")).unwrap();
        std::fs::create_dir_all(home.join(".ssh")).unwrap();
        std::fs::write(home.join("Documents/pitch.pdf"), b"x").unwrap();
        std::fs::write(home.join(".ssh/id_ed25519"), b"key").unwrap();
        std::fs::write(dir.path().join("outside.txt"), b"x").unwrap();
        std::os::unix::fs::symlink(home.join(".ssh"), home.join("keys")).unwrap();
        std::os::unix::fs::symlink(dir.path().join("outside.txt"), home.join("way-out")).unwrap();

        let found = resolve_in(&home, "Documents/pitch.pdf").unwrap();
        assert!(found.ends_with("Documents/pitch.pdf"));
        for refused in [
            ".ssh/id_ed25519",
            "keys/id_ed25519",
            "way-out",
            "../outside.txt",
            "Documents/../.ssh/id_ed25519",
            "/etc/passwd",
            "Documents",
            "Documents/missing.pdf",
            "",
        ] {
            assert_eq!(resolve_in(&home, refused), None, "{refused}");
        }
    }
}
