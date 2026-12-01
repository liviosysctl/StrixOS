//! What the doctor reads off the machine before it judges: how full a disk is, which services
//! failed, and which commit of the distribution is installed.

use crate::run;
use serde_json::Value;
use std::ffi::CString;

/// How full the file system of `mount` is, in percent, rounded up as df does
pub fn used_percent(mount: &str) -> Option<u64> {
    let path = CString::new(mount).ok()?;
    // SAFETY: statvfs fills the zeroed struct it is given, and `path` ends in NUL
    let stat = unsafe {
        let mut stat: libc::statvfs = std::mem::zeroed();
        (libc::statvfs(path.as_ptr(), &mut stat) == 0).then_some(stat)?
    };
    percent(
        stat.f_blocks as u64,
        stat.f_bfree as u64,
        stat.f_bavail as u64,
    )
}

fn percent(blocks: u64, free: u64, available: u64) -> Option<u64> {
    let used = blocks.checked_sub(free)?;
    let room = used.checked_add(available).filter(|room| *room > 0)?;
    Some((used * 100).div_ceil(room))
}

/// The units systemd lists as failed
pub fn failed_units(scope: &[&str]) -> String {
    let args = [scope, &["--failed", "--no-legend", "--plain"]].concat();
    let list = run::read("systemctl", &args);
    let names: Vec<&str> = list
        .lines()
        .filter_map(|line| line.split_whitespace().next())
        .collect();
    names.join(" ")
}

/// The input of the distribution in flake.lock: owner, repository, branch and commit
pub fn locked(lock: &str, id: &str) -> Option<(String, String, String, String)> {
    let lock: Value = serde_json::from_str(lock).ok()?;
    let node = &lock["nodes"][lock["nodes"]["root"]["inputs"][id].as_str()?];
    let text = |value: &Value| value.as_str().map(str::to_string);
    Some((
        text(&node["original"]["owner"])?,
        text(&node["original"]["repo"])?,
        text(&node["original"]["ref"]).unwrap_or_else(|| "HEAD".to_string()),
        text(&node["locked"]["rev"])?,
    ))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn full_is_rounded_up_as_df_does() {
        assert_eq!(percent(100, 50, 50), Some(50));
        assert_eq!(percent(1000, 149, 149), Some(86));
        // Blocks only root may use do not count as room
        assert_eq!(percent(100, 20, 10), Some(89));
        assert_eq!(percent(0, 0, 0), None);
    }

    #[test]
    fn the_lock_names_the_branch_and_the_commit() {
        let lock = r#"{ "nodes": { "root": { "inputs": { "strix": "strix" } }, "strix": {
            "original": { "type": "github", "owner": "o", "repo": "r", "ref": "main" },
            "locked": { "rev": "abc" } } } }"#;
        let found = locked(lock, "strix").unwrap();
        assert_eq!(found, ("o".into(), "r".into(), "main".into(), "abc".into()));
        let lock = lock.replace(r#", "ref": "main""#, "");
        assert_eq!(locked(&lock, "strix").unwrap().2, "HEAD");
        assert!(locked(&lock, "other").is_none());
        assert!(locked("old", "strix").is_none());
    }
}
