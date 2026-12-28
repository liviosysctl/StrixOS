//! What is not whole yet. Everything that takes a while to write comes into being under a hidden name beside its place, and
//! gets its own name only when all of it is there. The hidden names are kept in a list, so that nothing half is left behind
//! when this program is told to stop.

use crate::change::there;
use std::{
    collections::BTreeSet,
    fs, io,
    os::unix::fs::PermissionsExt,
    path::{Path, PathBuf},
    sync::{
        Mutex,
        atomic::{AtomicU32, Ordering},
    },
    time::{SystemTime, UNIX_EPOCH},
};

static HALVES: Mutex<BTreeSet<PathBuf>> = Mutex::new(BTreeSet::new());
static NUMBER: AtomicU32 = AtomicU32::new(1);

/// The place where something is being made. What lies there when this is let go of is taken away: it never became whole
pub struct Half {
    path: PathBuf,
    named: bool,
}

impl Half {
    /// A hidden name nobody else has, also not on another machine that sees the same folder. Some programs go by its end
    pub fn within(folder: &Path, end: &str) -> Self {
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_or(0, |d| d.subsec_nanos());
        loop {
            let number = NUMBER.fetch_add(1, Ordering::Relaxed);
            let own = format!(".strix-files-{}-{now:x}-{number}{end}", std::process::id());
            let path = folder.join(own);
            if !there(&path) {
                return Self::made(path, false);
            }
        }
    }

    /// Under the name it will keep. Only something new may be put there, never what the person had before
    pub fn of(path: PathBuf) -> Self {
        Self::made(path, true)
    }

    fn made(path: PathBuf, named: bool) -> Self {
        HALVES.lock().unwrap().insert(path.clone());
        Self { path, named }
    }

    pub fn path(&self) -> &Path {
        &self.path
    }

    pub fn named(&self) -> bool {
        self.named
    }

    /// It stays as it is
    pub fn keep(mut self) -> PathBuf {
        HALVES.lock().unwrap().remove(&self.path);
        std::mem::take(&mut self.path)
    }
}

impl Drop for Half {
    fn drop(&mut self) {
        if HALVES.lock().unwrap().contains(&self.path) {
            wipe(&self.path);
            HALVES.lock().unwrap().remove(&self.path);
        }
    }
}

/// Takes away all that is not whole. The program ends after this
pub fn sweep() {
    let left = std::mem::take(&mut *HALVES.lock().unwrap());
    left.iter().for_each(|path| wipe(path));
}

/// Takes away what this program has just made itself
pub fn wipe(path: &Path) {
    let away = || match fs::symlink_metadata(path) {
        Ok(m) if m.is_dir() => fs::remove_dir_all(path),
        Ok(_) => fs::remove_file(path),
        Err(_) => Ok(()),
    };
    // The copy of a folder nobody may write in cannot be emptied either
    if away().is_err_and(|e| e.kind() == io::ErrorKind::PermissionDenied) {
        unlock(path);
        let _ = away();
    }
}

fn unlock(folder: &Path) {
    if !fs::symlink_metadata(folder).is_ok_and(|m| m.is_dir()) {
        return;
    }
    let _ = fs::set_permissions(folder, fs::Permissions::from_mode(0o700));
    for child in fs::read_dir(folder).into_iter().flatten().flatten() {
        unlock(&child.path());
    }
}
