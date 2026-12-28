//! `<id>-storage`: what the disks hold, for Settings › Storage.
//!
//!   show          JSON: the disk of the system (size, used, free), every disk of the machine
//!                 (the same with its path and name, that of the system first), the trash (bytes
//!                 and items), the snapshots of /home (how many, the newest) and the versions of
//!                 the system still installed
//!   folders PATH  JSON: the largest folders of the disk at PATH and its own trash; reads all of it
//!   watch         a line whenever a disk came or went
//!   empty-trash   empty the trash of the person, for good

use std::fs;
use std::path::Path;
use std::process::ExitCode;

use serde_json::{Value, json};

use crate::run::{home, read};
use crate::{Call, disks, folders};

/// Bytes and entries under `dir`, links not followed
pub fn tree(dir: &Path) -> (u64, u64) {
    let mut bytes = 0;
    let mut stack = vec![dir.to_path_buf()];
    while let Some(folder) = stack.pop() {
        let Ok(entries) = fs::read_dir(&folder) else {
            continue;
        };
        for entry in entries.flatten() {
            let Ok(meta) = entry.path().symlink_metadata() else {
                continue;
            };
            if meta.is_dir() {
                stack.push(entry.path());
            } else {
                bytes += meta.len();
            }
        }
    }
    let items = fs::read_dir(dir).map(|e| e.count() as u64).unwrap_or(0);
    (bytes, items)
}

/// How many snapshots snapper keeps of /home, and the date of the newest
pub fn snapshots(json: &str) -> (usize, Option<String>) {
    let Ok(value) = serde_json::from_str::<Value>(json) else {
        return (0, None);
    };
    let list: Vec<&Value> = value
        .get("home")
        .and_then(Value::as_array)
        .map(|l| {
            l.iter()
                .filter(|s| s["number"].as_u64() != Some(0))
                .collect()
        })
        .unwrap_or_default();
    let newest = list
        .iter()
        .filter_map(|s| s["date"].as_str())
        .max()
        .map(String::from);
    (list.len(), newest)
}

/// The versions of the system still installed: the links system-N-link of its profile
fn generations(profiles: &Path) -> usize {
    fs::read_dir(profiles)
        .map(|entries| {
            entries
                .flatten()
                .filter(|e| {
                    let name = e.file_name().to_string_lossy().to_string();
                    name.starts_with("system-") && name.ends_with("-link")
                })
                .count()
        })
        .unwrap_or(0)
}

fn trash_dir() -> std::path::PathBuf {
    std::env::var_os("XDG_DATA_HOME")
        .filter(|d| !d.is_empty())
        .map(std::path::PathBuf::from)
        .unwrap_or_else(|| home().join(".local/share"))
        .join("Trash")
}

fn show() -> Result<Value, String> {
    let disks = disks::now();
    let (_, system) = disks
        .iter()
        .find(|(disk, _)| disk.path == "/")
        .ok_or("the disk of the system cannot be measured")?;
    let all: Vec<Value> = disks
        .iter()
        .map(|(disk, space)| {
            json!({
                "path": disk.path,
                "name": disk.name,
                "size": space.size,
                "used": space.used,
                "free": space.free,
            })
        })
        .collect();
    let (trash, items) = tree(&trash_dir().join("files"));
    let (count, newest) = read("snapper", &["--jsonout", "-c", "home", "list"])
        .map(|text| snapshots(&text))
        .unwrap_or((0, None));
    Ok(json!({
        "disk": { "size": system.size, "used": system.used, "free": system.free },
        "disks": all,
        "trash": { "bytes": trash, "items": items },
        "snapshots": { "count": count, "newest": newest },
        "generations": generations(Path::new("/nix/var/nix/profiles")),
    }))
}

/// Everything in the trash and what it knows about it, gone for good
fn empty_trash() -> Result<(), String> {
    let trash = trash_dir();
    for part in ["files", "info", "expunged"] {
        let dir = trash.join(part);
        let Ok(entries) = fs::read_dir(&dir) else {
            continue;
        };
        for entry in entries.flatten() {
            let path = entry.path();
            let gone = if path.symlink_metadata().is_ok_and(|m| m.is_dir()) {
                fs::remove_dir_all(&path)
            } else {
                fs::remove_file(&path)
            };
            gone.map_err(|e| format!("cannot remove {}: {e}", path.display()))?;
        }
    }
    let _ = fs::remove_file(trash.join("directorysizes"));
    Ok(())
}

pub fn run(call: &Call, args: &[String]) -> Result<ExitCode, String> {
    match args
        .iter()
        .map(String::as_str)
        .collect::<Vec<_>>()
        .as_slice()
    {
        [] | ["show"] => {
            println!("{}", show()?);
            Ok(ExitCode::SUCCESS)
        }
        ["folders", path] => {
            // SAFETY: getuid has no preconditions and cannot fail
            let user = unsafe { libc::getuid() };
            let told = folders::show(Path::new(path), disks::below(path), user)?;
            println!("{told}");
            Ok(ExitCode::SUCCESS)
        }
        ["watch"] => {
            disks::watch()?;
            Ok(ExitCode::SUCCESS)
        }
        ["measure", path] => {
            disks::answer(path)?;
            Ok(ExitCode::SUCCESS)
        }
        ["empty-trash"] => {
            empty_trash()?;
            Ok(ExitCode::SUCCESS)
        }
        _ => Ok(crate::usage(
            call,
            "show | folders PATH | watch | empty-trash",
        )),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_snapshots_of_home() {
        let json = r#"{"home": [
            {"number": 0, "date": ""},
            {"number": 12, "date": "2026-11-25 12:00:01"},
            {"number": 13, "date": "2026-11-25 13:00:01"}
        ]}"#;
        assert_eq!(
            snapshots(json),
            (2, Some("2026-11-25 13:00:01".to_string()))
        );
        assert_eq!(snapshots("not json"), (0, None));
    }

    #[test]
    fn a_tree() {
        let dir = std::env::temp_dir().join(format!("storage-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(dir.join("a/b")).unwrap();
        fs::write(dir.join("a/b/one"), [0u8; 10]).unwrap();
        fs::write(dir.join("two"), [0u8; 5]).unwrap();
        assert_eq!(tree(&dir), (15, 2));
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn the_versions_of_the_system() {
        let dir = std::env::temp_dir().join(format!("generations-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        for name in ["system", "system-41-link", "system-42-link", "per-user"] {
            fs::write(dir.join(name), "").unwrap();
        }
        assert_eq!(generations(&dir), 2);
        let _ = fs::remove_dir_all(&dir);
    }
}
