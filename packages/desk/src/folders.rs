//! What fills a disk other than that of the system: its largest folders, and the trash it has of its
//! own. Reads the whole disk, so Settings runs it at the lowest priority.

use std::collections::HashSet;
use std::fs;
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};

use serde_json::{Value, json};

/// How far below the disk a folder still stands for itself: SteamLibrary/steamapps/common/Portal 2
const DEPTH: usize = 4;
/// The most that are told
const MOST: usize = 5;

struct Folder {
    path: PathBuf,
    /// The folder it is in, by its place in the list; the first is the disk and in none
    parent: usize,
    depth: usize,
    /// With all that is inside
    bytes: u64,
}

/// The folders of a disk, itself first and each after the one it is in. What is mounted inside
/// (`skip`) and the snapshots are passed over, and what one may not read counts nothing. Links are
/// not followed, and a file with several names counts once.
fn walk(top: &Path, skip: &HashSet<PathBuf>) -> Vec<Folder> {
    let mut folders = vec![Folder {
        path: top.to_path_buf(),
        parent: 0,
        depth: 0,
        bytes: 0,
    }];
    let mut seen = HashSet::new();
    let mut stack = vec![(top.to_path_buf(), 0)];
    while let Some((dir, own)) = stack.pop() {
        let Ok(entries) = fs::read_dir(&dir) else {
            continue;
        };
        for entry in entries.flatten() {
            let path = entry.path();
            // Before anything is asked of it: a dead drive that is mounted here would not answer
            if skip.contains(&path) || entry.file_name() == ".snapshots" {
                continue;
            }
            if entry.file_type().is_ok_and(|kind| kind.is_dir()) {
                let at = if folders[own].depth < DEPTH {
                    folders.push(Folder {
                        path: path.clone(),
                        parent: own,
                        depth: folders[own].depth + 1,
                        bytes: 0,
                    });
                    folders.len() - 1
                } else {
                    own
                };
                stack.push((path, at));
            } else if let Ok(meta) = entry.metadata()
                && (meta.nlink() < 2 || seen.insert((meta.dev(), meta.ino())))
            {
                // What it takes: the picture of a virtual disk is mostly empty
                folders[own].bytes += meta.blocks() * 512;
            }
        }
    }
    for at in (1..folders.len()).rev() {
        let (parent, bytes) = (folders[at].parent, folders[at].bytes);
        folders[parent].bytes += bytes;
    }
    folders
}

/// The largest ones, none inside another. A folder that holds nearly the whole disk, and that in
/// folders of its own, says nothing: they stand in its place.
fn largest(folders: &[Folder]) -> Vec<&Folder> {
    let inside = |at: usize| (1..folders.len()).filter(move |i| folders[*i].parent == at);
    let most_of = |part: u64, whole: u64| part * 10 > whole * 9;
    let all = folders[0].bytes;
    let mut list: Vec<usize> = inside(0).collect();
    while let Some(first) = list.iter().copied().max_by_key(|i| folders[*i].bytes) {
        let held = inside(first).map(|i| folders[i].bytes).sum();
        if !most_of(folders[first].bytes, all) || !most_of(held, folders[first].bytes) {
            break;
        }
        list.retain(|i| *i != first);
        list.extend(inside(first));
    }
    let mut list: Vec<&Folder> = list
        .into_iter()
        .map(|i| &folders[i])
        .filter(|f| f.bytes > 0 && f.bytes * 100 >= all)
        .collect();
    list.sort_by(|a, b| b.bytes.cmp(&a.bytes).then_with(|| a.path.cmp(&b.path)));
    list.truncate(MOST);
    list
}

/// The trash of this person on the disk at `top`, one of the two places it may be at (the trash
/// specification of freedesktop.org)
fn trash(top: &Path, user: u32) -> Option<PathBuf> {
    [
        top.join(".Trash").join(user.to_string()),
        top.join(format!(".Trash-{user}")),
    ]
    .into_iter()
    .find(|dir| dir.symlink_metadata().is_ok_and(|m| m.is_dir()))
}

/// JSON: the largest folders by path, by name from the disk on and in bytes; all that was counted;
/// and the trash, null where the disk has none
pub fn show(top: &Path, mounted: Vec<PathBuf>, user: u32) -> Result<Value, String> {
    fs::read_dir(top).map_err(|e| format!("cannot read {}: {e}", top.display()))?;
    // The trash has a row of its own
    let mut skip: HashSet<PathBuf> = mounted.into_iter().collect();
    skip.extend([top.join(".Trash"), top.join(format!(".Trash-{user}"))]);
    let folders = walk(top, &skip);
    let trash = trash(top, user).map(|dir| crate::storage::tree(&dir.join("files")));
    let list: Vec<Value> = largest(&folders)
        .into_iter()
        .map(|f| {
            let name = f.path.strip_prefix(top).unwrap_or(&f.path);
            json!({ "path": f.path.to_string_lossy(), "name": name.to_string_lossy(), "bytes": f.bytes })
        })
        .collect();
    Ok(json!({
        "folders": list,
        "bytes": folders[0].bytes + trash.map_or(0, |(bytes, _)| bytes),
        "trash": trash.map(|(bytes, items)| json!({ "bytes": bytes, "items": items })),
    }))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::fs::{PermissionsExt, symlink};

    /// A disk of its own in the folder for temporary files, gone at the end
    struct Made(PathBuf);
    impl Made {
        fn new(name: &str) -> Made {
            let dir = std::env::temp_dir().join(format!("folders-{name}-{}", std::process::id()));
            let _ = fs::remove_dir_all(&dir);
            fs::create_dir_all(&dir).unwrap();
            Made(dir)
        }
        /// A file of that many kilobytes
        fn file(&self, path: &str, kilobytes: usize) {
            let path = self.0.join(path);
            fs::create_dir_all(path.parent().unwrap()).unwrap();
            // Bytes that no file system packs away
            let mut seed = 1u32;
            let bytes: Vec<u8> = (0..kilobytes * 1024)
                .map(|_| {
                    seed = seed.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
                    (seed >> 24) as u8
                })
                .collect();
            let file = fs::File::create(&path).unwrap();
            std::io::Write::write_all(&mut &file, &bytes).unwrap();
            // Until it is written out, btrfs does not know what it takes
            file.sync_all().unwrap();
        }
        fn names(&self, skip: &[&str]) -> Vec<String> {
            let mounted = skip.iter().map(|s| self.0.join(s)).collect();
            show(&self.0, mounted, 1000).unwrap()["folders"]
                .as_array()
                .unwrap()
                .iter()
                .map(|f| f["name"].as_str().unwrap().to_string())
                .collect()
        }
    }
    impl Drop for Made {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    #[test]
    fn the_largest_come_first_and_small_ones_not_at_all() {
        let disk = Made::new("order");
        for (path, kilobytes) in [("b/x", 300), ("a/deep/er/x", 500), ("c/x", 200), ("d/x", 4)] {
            disk.file(path, kilobytes);
        }
        disk.file("on the disk itself", 100);
        fs::create_dir(disk.0.join("empty")).unwrap();
        assert_eq!(disk.names(&[]), ["a", "b", "c"]);
        let told = show(&disk.0, vec![], 1000).unwrap();
        assert!(told["bytes"].as_u64().unwrap() >= 1104 * 1024);
        assert_eq!(told["trash"], Value::Null);
        assert_eq!(told["folders"][0]["path"], json!(disk.0.join("a")));
    }

    #[test]
    fn a_folder_that_holds_everything_is_opened_up() {
        let disk = Made::new("library");
        disk.file("Library/apps/common/Game one/data/x", 900);
        disk.file("Library/apps/common/Game two/data/x", 600);
        disk.file("Library/apps/list", 4);
        disk.file("Notes/x", 40);
        assert_eq!(
            disk.names(&[]),
            [
                "Library/apps/common/Game one",
                "Library/apps/common/Game two",
                "Notes"
            ]
        );
        // One with files of its own stays what it is
        let photos = Made::new("photos");
        photos.file("Photos/one", 400);
        photos.file("Photos/2025/one", 400);
        assert_eq!(photos.names(&[]), ["Photos"]);
    }

    #[test]
    fn other_mounts_snapshots_and_links_are_passed_over() {
        let disk = Made::new("mounts");
        disk.file("own/x", 100);
        disk.file("far/x", 500);
        disk.file("own/near/x", 500);
        disk.file(".snapshots/1/x", 500);
        symlink(disk.0.join("far"), disk.0.join("own/link")).unwrap();
        fs::hard_link(disk.0.join("own/x"), disk.0.join("own/again")).unwrap();
        assert_eq!(disk.names(&["far", "own/near"]), ["own"]);
        let mounted = vec![disk.0.join("far"), disk.0.join("own/near")];
        let bytes = show(&disk.0, mounted, 1000).unwrap()["bytes"].as_u64();
        assert!((100 * 1024..200 * 1024).contains(&bytes.unwrap()));
    }

    #[test]
    fn what_one_may_not_read_breaks_nothing() {
        let disk = Made::new("closed");
        disk.file("open/x", 100);
        disk.file("closed/x", 100);
        let closed = disk.0.join("closed");
        fs::set_permissions(&closed, fs::Permissions::from_mode(0o000)).unwrap();
        let names = disk.names(&[]);
        fs::set_permissions(&closed, fs::Permissions::from_mode(0o700)).unwrap();
        assert_eq!(names[0], "open");
        assert!(show(&disk.0.join("gone"), vec![], 1000).is_err());
    }

    #[test]
    fn an_empty_disk_and_one_with_its_own_trash() {
        let disk = Made::new("trash");
        assert!(disk.names(&[]).is_empty());
        disk.file(".Trash-1000/files/old/x", 100);
        disk.file(".Trash-1000/files/y", 50);
        disk.file(".Trash-1000/info/y.trashinfo", 1);
        disk.file("own/x", 20);
        assert_eq!(disk.names(&[]), ["own"]);
        let told = show(&disk.0, vec![], 1000).unwrap();
        assert_eq!(told["trash"], json!({ "bytes": 150 * 1024, "items": 2 }));
        // Another person has none here
        assert_eq!(show(&disk.0, vec![], 1001).unwrap()["trash"], Value::Null);
        // The other place, one folder for everybody
        disk.file(".Trash/1001/files/z", 10);
        assert_eq!(
            show(&disk.0, vec![], 1001).unwrap()["trash"]["items"],
            json!(1)
        );
    }
}
