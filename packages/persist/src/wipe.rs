//! The root of a boot, made in the initrd before the root is mounted. The root of the last boot
//! moves aside into @old-roots under the time of this boot, then an empty @root takes its place;
//! kept roots older than the given number of days are deleted last, so a failure there never
//! stops a boot. Symbolic links that live in /etc and are changed at run time (/etc/localtime)
//! are put back into the new root from @persist, where `keep-link` saved them.
//!
//! The unit orders this after the resume from hibernation: a machine that wakes up never gets
//! here, because the kernel replaces the initrd with the saved system, which still has its root.

use std::ffi::CString;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::time::{SystemTime, UNIX_EPOCH};

use crate::stamp;

/// Where the top of the btrfs (subvolid 5) is mounted while this runs
const TOP: &str = "/btrfs-top";
const DAY: u64 = 86_400;

pub fn run(device: &str, keep_days: u64, links: &[&str]) -> Result<(), String> {
    fs::create_dir_all(TOP).map_err(|e| format!("{TOP}: {e}"))?;
    mount(device, TOP)?;
    let renewed = renew(Path::new(TOP), keep_days, links);
    let unmounted = umount(TOP);
    renewed.and(unmounted)
}

fn renew(top: &Path, keep_days: u64, links: &[&str]) -> Result<(), String> {
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0);
    let root = top.join("@root");
    let old = top.join("@old-roots");

    let kept = if root.exists() {
        fs::create_dir_all(&old).map_err(|e| format!("{}: {e}", old.display()))?;
        let kept = free_name(&old, &stamp::format(now));
        fs::rename(&root, &kept).map_err(|e| format!("moving @root aside: {e}"))?;
        Some(kept)
    } else {
        None
    };

    if let Err(e) = btrfs(&["subvolume", "create"], &root) {
        // Without a root the boot stops: put the old one back
        if let Some(kept) = kept {
            let _ = fs::rename(&kept, &root);
        }
        return Err(e);
    }

    for link in links {
        if let Err(e) = restore_link(top, link) {
            eprintln!("{e}");
        }
    }
    if let Err(e) = prune(&old, now, keep_days) {
        eprintln!("{e}");
    }
    Ok(())
}

/// The link at `path` in @persist, made again at `path` in the new @root
fn restore_link(top: &Path, path: &str) -> Result<(), String> {
    let relative = path.trim_start_matches('/');
    let Ok(target) = fs::read_link(top.join("@persist").join(relative)) else {
        return Ok(());
    };
    let link = top.join("@root").join(relative);
    if let Some(parent) = link.parent() {
        fs::create_dir_all(parent).map_err(|e| format!("{}: {e}", parent.display()))?;
    }
    std::os::unix::fs::symlink(&target, &link).map_err(|e| format!("{}: {e}", link.display()))
}

/// `<dir>/<name>`, or `<name>-2`, `-3` ... when two boots share a second
fn free_name(dir: &Path, name: &str) -> PathBuf {
    let mut path = dir.join(name);
    let mut n = 2;
    while path.exists() {
        path = dir.join(format!("{name}-{n}"));
        n += 1;
    }
    path
}

/// Deletes the kept roots older than `keep_days`; names that are no time stay
fn prune(old: &Path, now: u64, keep_days: u64) -> Result<(), String> {
    let Ok(entries) = fs::read_dir(old) else {
        return Ok(());
    };
    let mut failed = Vec::new();
    for entry in entries.flatten() {
        let name = entry.file_name();
        let Some(time) = name.to_str().and_then(stamp::parse) else {
            continue;
        };
        if expired(time, now, keep_days)
            && let Err(e) = btrfs(&["subvolume", "delete", "--recursive"], &entry.path())
        {
            failed.push(e);
        }
    }
    if failed.is_empty() {
        Ok(())
    } else {
        Err(failed.join("\n"))
    }
}

fn expired(time: u64, now: u64, keep_days: u64) -> bool {
    now.saturating_sub(time) > keep_days * DAY
}

fn btrfs(args: &[&str], path: &Path) -> Result<(), String> {
    let status = Command::new("btrfs")
        .args(args)
        .arg(path)
        .status()
        .map_err(|e| format!("btrfs: {e}"))?;
    if status.success() {
        Ok(())
    } else {
        Err(format!(
            "btrfs {} {}: {status}",
            args.join(" "),
            path.display()
        ))
    }
}

fn c_string(s: &str) -> Result<CString, String> {
    CString::new(s).map_err(|e| format!("{s}: {e}"))
}

fn mount(device: &str, target: &str) -> Result<(), String> {
    let (source, dir) = (c_string(device)?, c_string(target)?);
    let (kind, data) = (c_string("btrfs")?, c_string("subvolid=5")?);
    // SAFETY: every pointer is a NUL-terminated string that lives until the call returns
    let rc = unsafe {
        libc::mount(
            source.as_ptr(),
            dir.as_ptr(),
            kind.as_ptr(),
            0,
            data.as_ptr().cast(),
        )
    };
    if rc == 0 {
        Ok(())
    } else {
        Err(format!(
            "mounting {device}: {}",
            std::io::Error::last_os_error()
        ))
    }
}

fn umount(target: &str) -> Result<(), String> {
    let dir = c_string(target)?;
    // SAFETY: a NUL-terminated string that lives until the call returns
    if unsafe { libc::umount2(dir.as_ptr(), 0) } == 0 {
        Ok(())
    } else {
        Err(format!(
            "unmounting {target}: {}",
            std::io::Error::last_os_error()
        ))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keeps_what_is_young_enough() {
        let now = 1_795_988_707;
        assert!(!expired(now, now, 30));
        assert!(!expired(now - 30 * DAY, now, 30));
        assert!(expired(now - 30 * DAY - 1, now, 30));
        // A clock that went back never deletes
        assert!(!expired(now + DAY, now, 0));
    }

    #[test]
    fn finds_a_free_name() {
        let dir = std::env::temp_dir().join(format!("persist-test-{}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        assert_eq!(free_name(&dir, "a"), dir.join("a"));
        fs::create_dir(dir.join("a")).unwrap();
        fs::create_dir(dir.join("a-2")).unwrap();
        assert_eq!(free_name(&dir, "a"), dir.join("a-3"));
        fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn puts_a_kept_link_back() {
        let top = std::env::temp_dir().join(format!("persist-wipe-link-{}", std::process::id()));
        fs::create_dir_all(top.join("@persist/etc")).unwrap();
        fs::create_dir_all(top.join("@root")).unwrap();
        std::os::unix::fs::symlink(
            "/etc/zoneinfo/Asia/Tokyo",
            top.join("@persist/etc/localtime"),
        )
        .unwrap();
        restore_link(&top, "/etc/localtime").unwrap();
        assert_eq!(
            fs::read_link(top.join("@root/etc/localtime")).unwrap(),
            Path::new("/etc/zoneinfo/Asia/Tokyo")
        );
        // Nothing kept yet: nothing to do
        restore_link(&top, "/etc/adjtime").unwrap();
        assert!(!top.join("@root/etc/adjtime").exists());
        fs::remove_dir_all(&top).unwrap();
    }
}
