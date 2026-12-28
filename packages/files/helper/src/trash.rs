//! The trash as every desktop on Linux keeps it (the specification of freedesktop.org), so that other programs find the
//! same things in it: one in the home, and one on every other drive, so that nothing has to be copied to get there.

use crate::{
    change::{Refusal, exchange, free_name, name_of, rename, rename_raw, there},
    entry, home,
    names::{as_text, from_text},
    order, places, plain,
};
use serde_json::{Value, json};
use std::{
    ffi::OsString,
    fs,
    io::{self, Write},
    os::unix::{
        ffi::{OsStrExt, OsStringExt},
        fs::{DirBuilderExt, MetadataExt},
    },
    path::{Path, PathBuf},
    time::{SystemTime, UNIX_EPOCH},
};

type Answer = Result<Value, String>;

fn own() -> PathBuf {
    std::env::var_os("XDG_DATA_HOME")
        .map_or_else(|| home().join(".local/share"), PathBuf::from)
        .join("Trash")
}

fn uid() -> u32 {
    // SAFETY: it only reads who runs this program
    unsafe { libc::getuid() }
}

/// The folder a drive is mounted at
fn top(path: &Path) -> io::Result<PathBuf> {
    let device = fs::symlink_metadata(path)?.dev();
    let mut at = path.to_owned();
    while let Some(up) = at.parent() {
        if fs::metadata(up)?.dev() != device {
            break;
        }
        at = up.to_owned();
    }
    Ok(at)
}

fn make(bin: &Path) -> io::Result<()> {
    for part in ["files", "info"] {
        fs::DirBuilder::new()
            .recursive(true)
            .mode(0o700)
            .create(bin.join(part))?;
    }
    Ok(())
}

/// The trash of the drive this lies on, made where there is none yet. `real` is a path without links on the way: over a
/// link it would be another drive than the one its folders lie on
fn bin_of(real: &Path) -> io::Result<PathBuf> {
    let bin = own();
    make(&bin)?;
    let device = fs::symlink_metadata(real)?.dev();
    if fs::metadata(&bin)?.dev() == device {
        return Ok(bin);
    }
    let top = top(real)?;
    // Only where `bins` looks for one: in any other nobody would find the thing again
    if !places::mounts().iter().any(|m| m.at == top) {
        return Err(io::ErrorKind::Unsupported.into());
    }
    let other = top.join(format!(".Trash-{}", uid()));
    // Somebody else could have put a link there that leads out of the drive
    if fs::symlink_metadata(&other).is_ok_and(|m| !m.is_dir() || m.uid() != uid()) {
        return Err(io::ErrorKind::PermissionDenied.into());
    }
    make(&other)?;
    Ok(other)
}

/// Every trash there is
pub fn bins() -> Vec<PathBuf> {
    let name = format!(".Trash-{}", uid());
    let others = places::mounts()
        .into_iter()
        .map(|m| m.at.join(&name))
        .filter(|b| b.join("files").is_dir());
    let mut all: Vec<PathBuf> = std::iter::once(own()).chain(others).collect();
    all.dedup();
    all
}

pub fn count() -> usize {
    bins()
        .iter()
        .map(|b| fs::read_dir(b.join("files")).map_or(0, Iterator::count))
        .sum()
}

fn escaped(path: &Path) -> String {
    path.as_os_str()
        .as_bytes()
        .iter()
        .map(|&b| {
            if b.is_ascii_alphanumeric() || b"/-_.~".contains(&b) {
                char::from(b).to_string()
            } else {
                format!("%{b:02X}")
            }
        })
        .collect()
}

pub fn unescaped(text: &str) -> String {
    let (bytes, mut out, mut i) = (text.as_bytes(), Vec::new(), 0);
    while i < bytes.len() {
        let two = (bytes[i] == b'%')
            .then(|| text.get(i + 1..i + 3))
            .flatten()
            .and_then(|h| u8::from_str_radix(h, 16).ok());
        out.push(two.unwrap_or(bytes[i]));
        i += if two.is_some() { 3 } else { 1 };
    }
    as_text(OsString::from_vec(out))
}

/// The local time as the trash writes it
fn clock() -> String {
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_secs()) as libc::time_t;
    // SAFETY: both places live here and have the right size
    let t = unsafe {
        let mut t = std::mem::zeroed::<libc::tm>();
        libc::localtime_r(&raw const now, &raw mut t);
        t
    };
    format!(
        "{:04}-{:02}-{:02}T{:02}:{:02}:{:02}",
        t.tm_year + 1900,
        t.tm_mon + 1,
        t.tm_mday,
        t.tm_hour,
        t.tm_min,
        t.tm_sec
    )
}

/// The note that belongs to a name in the trash
fn info(bin: &Path, name: &str) -> PathBuf {
    bin.join("info")
        .join(from_text(&format!("{name}.trashinfo")))
}

/// Takes a name in the trash and writes down where the thing came from. The note is made first: whoever makes it has
/// the name, also when another program puts something of the same name there at the same moment
fn note_down(bin: &Path, name: &str, from: &Path) -> io::Result<(PathBuf, PathBuf)> {
    // On another drive the way is told from its top, so that it is still right where the drive is mounted elsewhere
    let from = bin
        .parent()
        .filter(|_| *bin != own())
        .and_then(|top| from.strip_prefix(top).ok())
        .unwrap_or(from);
    let mut number = 1;
    loop {
        let kept = if number == 1 {
            name.to_owned()
        } else {
            format!("{name} ({number})")
        };
        number += 1;
        let (place, note) = (bin.join("files").join(from_text(&kept)), info(bin, &kept));
        if there(&place) {
            continue;
        }
        match fs::File::options().write(true).create_new(true).open(&note) {
            Ok(mut file) => {
                write!(
                    file,
                    "[Trash Info]\nPath={}\nDeletionDate={}\n",
                    escaped(from),
                    clock()
                )?;
                return Ok((place, note));
            }
            Err(e) if e.kind() == io::ErrorKind::AlreadyExists => {}
            Err(e) => return Err(e),
        }
    }
}

/// What must stay: the home, the trash itself, every place something is mounted at, and each folder that holds one of
/// them. `path` is one without links and `..` in it
fn stays(path: &Path, home: &Path, bins: &[PathBuf], mounted: &[PathBuf]) -> bool {
    path.parent().is_none()
        || home.starts_with(path)
        || bins
            .iter()
            .any(|b| b.starts_with(path) || path == b.join("files") || path == b.join("info"))
        || mounted.iter().any(|m| m.starts_with(path))
}

/// The place this really is, if it may go
fn may_go(path: &Path) -> Result<PathBuf, String> {
    let stay = || "That folder has to stay".to_owned();
    // `file_name` has none for `/` and for what ends in `..`
    let (Some(folder), Some(name)) = (
        path.parent().filter(|_| path.is_absolute()),
        path.file_name(),
    ) else {
        return Err(stay());
    };
    let real = folder
        .canonicalize()
        .map_err(|e| plain(&e, path))?
        .join(name);
    if !there(&real) {
        return Err(plain(&io::ErrorKind::NotFound.into(), path));
    }
    let home = home().canonicalize().map_err(|e| plain(&e, path))?;
    if stays(&real, &home, &bins(), &places::mount_points()) {
        Err(stay())
    } else {
        Ok(real)
    }
}

const NONE: &str = "There is no trash on that drive";

/// What brings a thing back from the trash
fn kept(from: &Path, bin: &Path, place: &Path) -> Result<Value, String> {
    Ok(json!({ "from": as_text(from), "bin": as_text(bin), "name": name_of(place)? }))
}

/// `none` in the answer says that there is no trash where these things lie: they can only be deleted for good
pub fn trash(from: &[PathBuf]) -> Answer {
    let mut done = Vec::new();
    for path in from {
        let real = match may_go(path) {
            Ok(real) => real,
            Err(error) => return Ok(json!({ "done": done, "error": error })),
        };
        let Ok(bin) = bin_of(&real) else {
            return Ok(json!({ "done": done, "none": true, "error": NONE }));
        };
        let (place, note) = match note_down(&bin, &name_of(&real)?, &real) {
            Ok(both) => both,
            Err(e) => return Ok(json!({ "done": done, "error": plain(&e, &bin) })),
        };
        if let Err(error) = rename_raw(&real, &place) {
            let _ = fs::remove_file(&note);
            return Ok(json!({ "done": done, "error": plain(&error, path) }));
        }
        done.push(kept(&real, &bin, &place)?);
    }
    Ok(json!({ "done": done }))
}

/// Whether this could go to a trash, asked before anything is done for it
pub fn takes(path: &Path) -> Result<(), String> {
    bin_of(&may_go(path)?)
        .map(|_| ())
        .map_err(|_| NONE.to_owned())
}

/// Puts `new` in the place of `old`, which goes to the trash. Nothing where there was no old one any more. Whatever goes
/// wrong, both are where they were
pub fn swap(new: &Path, old: &Path) -> Result<Option<Value>, Refusal> {
    let real = may_go(old)?;
    let bin = bin_of(&real).map_err(|_| NONE.to_owned())?;
    let (place, note) = note_down(&bin, &name_of(&real)?, &real).map_err(|e| plain(&e, &bin))?;
    let done = change_places(new, &real, &place);
    // The note is for what lies there; it stays where the old one could not go back either
    if !there(&place) {
        let _ = fs::remove_file(&note);
    }
    Ok(done?.then_some(kept(&real, &bin, &place)?))
}

/// True where the old one is in the trash now, false where there was none any more
fn change_places(new: &Path, old: &Path, place: &Path) -> Result<bool, Refusal> {
    // The new one lies in the trash for a moment, so that the two can change places in one step: the name is never without
    // a file, and at no point is the old one anywhere but in its place or in the trash
    match rename_raw(new, place) {
        Err(e) if e.raw_os_error() == Some(libc::EXDEV) => return Err(Refusal::Far),
        other => other.map_err(|e| plain(&e, new))?,
    }
    let Err(why) = exchange(place, old) else {
        return Ok(true);
    };
    rename_raw(place, new).map_err(|e| plain(&e, new))?;
    if !there(old) {
        rename_raw(new, old).map_err(|e| plain(&e, old))?;
        return Ok(false);
    }
    // Not every drive can do that
    let unknown = [libc::EINVAL, libc::ENOSYS, libc::EOPNOTSUPP];
    if !why.raw_os_error().is_some_and(|n| unknown.contains(&n)) {
        return Err(plain(&why, old).into());
    }
    rename_raw(old, place).map_err(|e| plain(&e, old))?;
    if let Err(error) = rename_raw(new, old) {
        let _ = rename_raw(place, old);
        return Err(plain(&error, old).into());
    }
    Ok(true)
}

pub fn trashed() -> Answer {
    let mut out = Vec::new();
    for bin in bins() {
        for item in fs::read_dir(bin.join("files"))
            .into_iter()
            .flatten()
            .flatten()
        {
            let Some(mut found) = entry(&item.path()) else {
                continue;
            };
            let name = as_text(item.file_name());
            let note = fs::read_to_string(info(&bin, &name)).unwrap_or_default();
            let of = |key: &str| {
                note.lines()
                    .find_map(|l| l.strip_prefix(key))
                    .map(str::to_owned)
            };
            let from = of("Path=").map(|p| from_text(&unescaped(&p)));
            // What lies on another drive is told from the top of that drive
            let from = from.map(|p| {
                if p.is_absolute() {
                    p
                } else {
                    bin.parent().unwrap_or(&bin).join(p)
                }
            });
            if let Some(real) = from.as_deref().and_then(Path::file_name) {
                found["name"] = json!(real.to_string_lossy());
            }
            found["kept"] = json!(name);
            found["bin"] = json!(as_text(&bin));
            found["from"] = json!(from.map(as_text));
            found["gone"] = json!(of("DeletionDate="));
            out.push(found);
        }
    }
    order::by_name(&mut out);
    Ok(json!({ "path": "trash:", "entries": out }))
}

/// The trash and the name in it that an item speaks of; nothing outside a trash can be meant
fn item(value: &Value) -> Option<(PathBuf, &str)> {
    let bin = from_text(value["bin"].as_str()?);
    let name = value["name"]
        .as_str()
        .filter(|n| !n.is_empty() && !n.contains('/') && *n != "." && *n != "..")?;
    bins().contains(&bin).then_some((bin, name))
}

pub fn restore(items: &[Value]) -> Answer {
    let mut done = Vec::new();
    for value in items {
        let (Some((bin, name)), Some(to)) = (item(value), value["from"].as_str()) else {
            return Ok(
                json!({ "done": done, "error": "The trash it lay in is not there any more" }),
            );
        };
        let to = from_text(to);
        let Some(folder) = to.parent().filter(|_| to.is_absolute()) else {
            continue;
        };
        if let Err(e) = fs::create_dir_all(folder) {
            return Ok(json!({ "done": done, "error": plain(&e, folder) }));
        }
        let place = free_name(folder, &name_of(&to)?);
        if let Err(error) = rename(&bin.join("files").join(from_text(name)), &place) {
            return Ok(json!({ "done": done, "error": error }));
        }
        let _ = fs::remove_file(info(&bin, name));
        done.push(json!(as_text(place)));
    }
    Ok(json!({ "done": done }))
}

fn gone(path: &Path) -> io::Result<()> {
    if fs::symlink_metadata(path)?.is_dir() {
        fs::remove_dir_all(path)
    } else {
        fs::remove_file(path)
    }
}

/// Deletes for good. The window asks before, each time
pub fn erase(from: &[PathBuf], items: &[Value]) -> Answer {
    let mut done = 0;
    for path in from {
        let real = match may_go(path) {
            Ok(real) => real,
            Err(error) => return Ok(json!({ "done": done, "error": error })),
        };
        if let Err(e) = gone(&real) {
            return Ok(json!({ "done": done, "error": plain(&e, path) }));
        }
        done += 1;
    }
    for value in items {
        let Some((bin, name)) = item(value) else {
            continue;
        };
        let path = bin.join("files").join(from_text(name));
        if let Err(e) = gone(&path) {
            return Ok(json!({ "done": done, "error": plain(&e, &path) }));
        }
        let _ = fs::remove_file(info(&bin, name));
        done += 1;
    }
    Ok(json!({ "done": done }))
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The rule alone, on names: nothing is deleted here
    #[test]
    fn what_has_to_stay_stays() {
        let (home, bins, mounted) = (
            Path::new("/home/me"),
            [PathBuf::from("/home/me/.local/share/Trash")],
            ["/", "/home", "/data", "/run/media/me/STICK"].map(PathBuf::from),
        );
        let stays = |p: &str| stays(Path::new(p), home, &bins, &mounted);
        for path in [
            "/",
            "/home",
            "/home/me",
            "/home/me/.local",
            "/home/me/.local/share/Trash",
            "/home/me/.local/share/Trash/files",
            "/data",
            "/run/media/me",
            "/run/media/me/STICK",
        ] {
            assert!(stays(path), "{path}");
        }
        for path in [
            "/home/me/notes.md",
            "/home/me/.local/share/Trash/files/old",
            "/data/films",
            "/run/media/me/STICK/a",
            "/home/mel",
        ] {
            assert!(!stays(path), "{path}");
        }
    }
}
