//! Symbolic links in /etc that a program changes at run time, such as /etc/localtime, which
//! Settings › Date and time points at another zone. A path unit runs this whenever the folder of
//! the link changes; it saves the link under /persist, and `wipe-root` puts it back into the next
//! root. A change of another file in the folder finds the link as kept and leaves it.

use std::fs;
use std::path::Path;

pub fn run(path: &str, into: &str) -> Result<(), String> {
    keep(
        Path::new(path),
        &Path::new(into).join(path.trim_start_matches('/')),
    )
}

/// `link` saved as `kept`; nothing when `link` is not a symbolic link (any more)
pub fn keep(link: &Path, kept: &Path) -> Result<(), String> {
    let Ok(target) = fs::read_link(link) else {
        return Ok(());
    };
    if fs::read_link(kept).is_ok_and(|current| current == target) {
        return Ok(());
    }
    let parent = kept
        .parent()
        .ok_or(format!("{} has no parent", kept.display()))?;
    fs::create_dir_all(parent).map_err(|e| format!("{}: {e}", parent.display()))?;
    // Made beside it and moved over it, so the kept link is never missing
    let name = kept.file_name().and_then(|n| n.to_str()).unwrap_or("link");
    let temp = parent.join(format!(".{name}.new"));
    let _ = fs::remove_file(&temp);
    std::os::unix::fs::symlink(&target, &temp).map_err(|e| format!("{}: {e}", temp.display()))?;
    fs::rename(&temp, kept).map_err(|e| format!("{}: {e}", kept.display()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keeps_a_link_and_follows_a_change() {
        let dir = std::env::temp_dir().join(format!("persist-link-{}", std::process::id()));
        let etc = dir.join("etc");
        fs::create_dir_all(&etc).unwrap();
        let link = etc.join("localtime");
        let into = dir.join("persist");
        let kept = into.join(link.strip_prefix("/").unwrap());
        std::os::unix::fs::symlink("/etc/zoneinfo/Europe/Zurich", &link).unwrap();
        run(link.to_str().unwrap(), into.to_str().unwrap()).unwrap();
        assert_eq!(
            fs::read_link(&kept).unwrap(),
            Path::new("/etc/zoneinfo/Europe/Zurich")
        );
        fs::remove_file(&link).unwrap();
        std::os::unix::fs::symlink("/etc/zoneinfo/Asia/Tokyo", &link).unwrap();
        run(link.to_str().unwrap(), into.to_str().unwrap()).unwrap();
        assert_eq!(
            fs::read_link(&kept).unwrap(),
            Path::new("/etc/zoneinfo/Asia/Tokyo")
        );
        fs::remove_dir_all(&dir).unwrap();
    }
}
