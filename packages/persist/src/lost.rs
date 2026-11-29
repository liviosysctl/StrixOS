//! What the next boot would take: every file in the root subvolume, all written since this boot.
//! Subvolumes, bind mounts and /proc have devices of their own, so the walk stays on the device
//! of / and only lists what is not kept. Run it after setting up something new to see which
//! state it writes and whether that belongs on the list of what is kept.

use std::fs;
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};

pub fn run() -> Result<(), String> {
    let device = fs::symlink_metadata("/")
        .map_err(|e| format!("/: {e}"))?
        .dev();
    let mut found = Vec::new();
    walk(Path::new("/"), device, &mut found);
    found.sort();
    for path in found {
        println!("{}", path.display());
    }
    Ok(())
}

fn walk(dir: &Path, device: u64, found: &mut Vec<PathBuf>) {
    let Ok(entries) = fs::read_dir(dir) else {
        return;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        // Links into the store that NixOS writes on every boot
        if path.starts_with("/etc/static") {
            continue;
        }
        let Ok(meta) = fs::symlink_metadata(&path) else {
            continue;
        };
        if meta.dev() != device {
            continue;
        }
        if meta.is_dir() {
            walk(&path, device, found);
        } else if meta.is_file() {
            found.push(path);
        }
    }
}
