//! The files of the talks that were opened here, in `~/.cache/<id>/assistant/files`: one folder
//! per file and version, so a program that opens one finds it under its own name. When there is
//! too much of it, what was not opened for longest goes.

use crate::config;
use serde_json::{Value, json};
use std::{
    fs,
    os::unix::fs::PermissionsExt,
    path::{Path, PathBuf},
    time::SystemTime,
};

/// The most the folder may hold
const ROOM: u64 = 200 * 1024 * 1024;
/// The longest text that is given along with the path: the preview shows no longer one
const TEXT: usize = 1024 * 1024;

pub struct Kept {
    pub name: String,
    pub path: PathBuf,
}

impl Kept {
    /// What a client gets: the path, and the text where it is one
    pub fn shown(&self) -> Value {
        let text = fs::read(&self.path)
            .ok()
            .filter(|b| b.len() <= TEXT && !b.contains(&0))
            .and_then(|b| String::from_utf8(b).ok());
        json!({ "name": self.name, "path": self.path, "text": text })
    }
}

fn root() -> PathBuf {
    config::cache_dir().join("files")
}

/// A name as a file may have one: no way to another folder, nothing hidden
pub fn plain(name: &str) -> String {
    let last = name.rsplit(['/', '\\']).next().unwrap_or("");
    let clean: String = last.chars().filter(|c| !c.is_control()).collect();
    let clean = clean.trim().trim_start_matches('.');
    if clean.is_empty() {
        "file".into()
    } else {
        // 255 bytes are the most a name may have; some room for a number and the end of a copy
        let mut end = clean.len().min(200);
        while !clean.is_char_boundary(end) {
            end -= 1;
        }
        clean[..end].into()
    }
}

/// The file of this folder when it was opened before; it counts as opened now
pub fn find(folder: &str) -> Option<Kept> {
    let path = fs::read_dir(root().join(folder))
        .ok()?
        .flatten()
        .map(|e| e.path())
        .find(|p| p.is_file())?;
    let now = fs::File::options().write(true).open(&path).ok()?;
    let _ = now.set_modified(SystemTime::now());
    Some(Kept {
        name: path.file_name()?.to_string_lossy().into_owned(),
        path,
    })
}

pub fn keep(folder: &str, name: &str, bytes: &[u8]) -> Result<Kept, String> {
    keep_in(&root(), folder, name, bytes, ROOM)
}

fn keep_in(root: &Path, folder: &str, name: &str, bytes: &[u8], room: u64) -> Result<Kept, String> {
    let dir = root.join(folder);
    let failed = |e: std::io::Error| format!("{}: {e}", dir.display());
    fs::create_dir_all(&dir).map_err(failed)?;
    let _ = fs::set_permissions(root, fs::Permissions::from_mode(0o700));
    let path = dir.join(plain(name));
    fs::write(&path, bytes).map_err(failed)?;
    tidy(root, room, &path);
    Ok(Kept {
        name: plain(name),
        path,
    })
}

/// Lets go of the oldest until the rest fits; never of the one that was just written
fn tidy(root: &Path, room: u64, just: &Path) {
    let mut all: Vec<(SystemTime, u64, PathBuf)> = fs::read_dir(root)
        .into_iter()
        .flatten()
        .flatten()
        .filter_map(|d| fs::read_dir(d.path()).ok())
        .flatten()
        .flatten()
        .filter_map(|f| {
            let m = f.metadata().ok()?;
            Some((m.modified().ok()?, m.len(), f.path()))
        })
        .collect();
    all.sort();
    let mut size: u64 = all.iter().map(|f| f.1).sum();
    for (_, bytes, path) in all {
        if size <= room {
            break;
        }
        if path != just && fs::remove_file(&path).is_ok() {
            size -= bytes;
            if let Some(dir) = path.parent() {
                // Only when nothing else lies in it
                let _ = fs::remove_dir(dir);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{env, time::Duration};

    #[test]
    fn a_name_leads_nowhere_else() {
        assert_eq!(plain("../../.bashrc"), "bashrc");
        assert_eq!(plain("C:\\a\\plan.md"), "plan.md");
        assert_eq!(plain("a\nb.md"), "ab.md");
        assert_eq!(plain(".."), "file");
        assert_eq!(plain(""), "file");
        assert!(plain(&"ü".repeat(300)).len() <= 200);
    }

    #[test]
    fn what_was_not_opened_for_longest_goes() {
        let root = env::temp_dir().join(format!("assistant-cache-{}", std::process::id()));
        let _ = fs::remove_dir_all(&root);
        for (i, folder) in ["1-1", "2-1", "3-1"].iter().enumerate() {
            let kept = keep_in(&root, folder, "a.bin", &[0; 100], 1000).unwrap();
            let ago = SystemTime::now() - Duration::from_secs(100 - i as u64);
            let file = fs::File::options().write(true).open(&kept.path).unwrap();
            file.set_modified(ago).unwrap();
        }
        // Room for two: the oldest two go for the new one, which stays whatever its size
        keep_in(&root, "4-1", "b.bin", &[0; 100], 250).unwrap();
        let mut left: Vec<String> = fs::read_dir(&root)
            .unwrap()
            .flatten()
            .map(|d| d.file_name().to_string_lossy().into_owned())
            .collect();
        left.sort();
        assert_eq!(left, ["3-1", "4-1"]);
        fs::remove_dir_all(&root).unwrap();
    }
}
