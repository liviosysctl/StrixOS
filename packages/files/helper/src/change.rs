//! Making, naming, copying and moving. A name that is taken is never written over: what comes gets a number, is left
//! out, or what was there goes to the trash first, as the person chose.

use crate::{
    names::{as_text, from_text},
    places::room,
    plain, say, trash,
};
use serde_json::{Value, json};
use std::{
    collections::HashSet,
    ffi::CString,
    fs,
    io::{self, Read},
    os::unix::{ffi::OsStrExt, fs::MetadataExt},
    path::{Path, PathBuf},
    sync::Mutex,
    time::{Duration, Instant},
};

type Answer = Result<Value, String>;

/// The jobs somebody has stopped
static STOPPED: Mutex<Option<HashSet<String>>> = Mutex::new(None);

pub fn stop(job: &str) {
    STOPPED
        .lock()
        .unwrap()
        .get_or_insert_default()
        .insert(job.to_owned());
}

pub fn stopped(job: &str) -> bool {
    STOPPED
        .lock()
        .unwrap()
        .as_ref()
        .is_some_and(|s| s.contains(job))
}

pub fn there(path: &Path) -> bool {
    fs::symlink_metadata(path).is_ok()
}

/// The name in this folder, or the next free one: notes.md, notes (2).md
pub fn free_name(folder: &Path, name: &str) -> PathBuf {
    let first = folder.join(from_text(name));
    if !there(&first) {
        return first;
    }
    let (stem, end) = split(name, first.is_dir());
    (2..)
        .map(|n| folder.join(from_text(&format!("{stem} ({n}){end}"))))
        .find(|p| !there(p))
        .unwrap_or(first)
}

/// A name without its ending, and the ending with its dot. That of backup.tar.zst has two parts
pub fn split(name: &str, folder: bool) -> (&str, &str) {
    if folder {
        return (name, "");
    }
    let Some(cut) = name.rfind('.').filter(|&at| at > 0) else {
        return (name, "");
    };
    let cut = name[..cut]
        .strip_suffix(".tar")
        .filter(|s| !s.is_empty())
        .map_or(cut, str::len);
    name.split_at(cut)
}

/// Gives something another name or place. The system itself refuses where the name is taken, so nothing is lost even
/// when another program is faster
pub fn rename_raw(from: &Path, to: &Path) -> io::Result<()> {
    let text = |p: &Path| {
        CString::new(p.as_os_str().as_bytes())
            .map_err(|_| io::Error::from(io::ErrorKind::InvalidInput))
    };
    let (a, b) = (text(from)?, text(to)?);
    // SAFETY: both names end in a zero byte and live until the call is over
    let done = unsafe {
        libc::renameat2(
            libc::AT_FDCWD,
            a.as_ptr(),
            libc::AT_FDCWD,
            b.as_ptr(),
            libc::RENAME_NOREPLACE,
        )
    };
    if done == 0 {
        return Ok(());
    }
    let error = io::Error::last_os_error();
    // Some file systems (a phone, a network share) do not know the question: there it is asked before
    if error.raw_os_error() == Some(libc::EINVAL) && !to.starts_with(from) {
        return if there(to) {
            Err(io::ErrorKind::AlreadyExists.into())
        } else {
            fs::rename(from, to)
        };
    }
    Err(error)
}

pub fn rename(from: &Path, to: &Path) -> Result<(), String> {
    rename_raw(from, to).map_err(|error| match error.kind() {
        io::ErrorKind::AlreadyExists => plain(&error, to),
        _ if to.starts_with(from) => "A folder cannot go into itself".to_owned(),
        _ => plain(&error, from),
    })
}

pub fn mkdir(folder: &Path, name: &str) -> Answer {
    let path = free_name(folder, name);
    fs::create_dir(&path).map_err(|e| plain(&e, &path))?;
    Ok(json!(as_text(path)))
}

pub fn touch(folder: &Path, name: &str) -> Answer {
    let path = free_name(folder, name);
    fs::File::options()
        .write(true)
        .create_new(true)
        .open(&path)
        .map_err(|e| plain(&e, &path))?;
    Ok(json!(as_text(path)))
}

pub fn name_of(path: &Path) -> Result<String, String> {
    path.file_name()
        .map(as_text)
        .ok_or_else(|| "That has no name".to_owned())
}

/// Which of these names are taken in the folder
pub fn taken(from: &[PathBuf], to: &Path) -> Answer {
    let names = from
        .iter()
        .filter(|p| p.parent() != Some(to))
        .filter_map(|p| p.file_name());
    Ok(names
        .filter(|n| there(&to.join(n)))
        .map(|n| json!(n.to_string_lossy()))
        .collect())
}

/// Where a thing goes in the folder, by what was chosen for names that are taken: "both", "replace" or "skip".
/// None where it is left out. What is replaced is noted in `gone`, to be brought back with the rest
fn seat(
    path: &Path,
    to: &Path,
    how: &str,
    gone: &mut Vec<Value>,
) -> Result<Option<PathBuf>, String> {
    let name = name_of(path)?;
    let wanted = to.join(from_text(&name));
    if !there(&wanted) || wanted == path {
        return Ok(Some(free_name(to, &name)));
    }
    match how {
        "skip" => Ok(None),
        "replace" if !path.starts_with(&wanted) => {
            let mut answer = trash::trash(std::slice::from_ref(&wanted))?;
            if let Some(error) = answer["error"].as_str() {
                return Err(error.to_owned());
            }
            gone.extend(
                answer["done"]
                    .as_array_mut()
                    .map(std::mem::take)
                    .unwrap_or_default(),
            );
            Ok(Some(wanted))
        }
        _ => Ok(Some(free_name(to, &name))),
    }
}

struct Copying<'a> {
    job: &'a str,
    done: u64,
    total: u64,
    told: Instant,
    /// Sockets, pipes and the like cannot be copied. A move must not lose them
    all: bool,
    /// Something was made at the new place. Before that nothing there is ours to take away again
    begun: bool,
}

impl Copying<'_> {
    fn tell(&mut self, name: &str, always: bool) {
        if always || self.told.elapsed() > Duration::from_millis(80) {
            self.told = Instant::now();
            say(
                &json!({ "ev": "job", "job": self.job, "done": self.done, "total": self.total, "name": name }),
            );
        }
    }
}

fn weight(path: &Path) -> u64 {
    match fs::symlink_metadata(path) {
        Ok(m) if m.is_dir() => fs::read_dir(path)
            .into_iter()
            .flatten()
            .flatten()
            .map(|e| weight(&e.path()))
            .sum(),
        Ok(m) if m.is_file() => m.len(),
        _ => 0,
    }
}

const STOP: &str = "Stopped";

fn copy_one(from: &Path, to: &Path, state: &mut Copying) -> io::Result<()> {
    if stopped(state.job) {
        return Err(io::Error::other(STOP));
    }
    let meta = fs::symlink_metadata(from)?;
    if meta.is_symlink() {
        std::os::unix::fs::symlink(fs::read_link(from)?, to)?;
        state.begun = true;
        return Ok(());
    }
    if meta.is_dir() {
        fs::create_dir(to)?;
        state.begun = true;
        for child in fs::read_dir(from)? {
            let child = child?;
            copy_one(&child.path(), &to.join(child.file_name()), state)?;
        }
        // A phone or a stick may not know rights and times: the content counts
        let _ = fs::set_permissions(to, meta.permissions());
        let _ = fs::File::open(to).and_then(|f| f.set_modified(meta.modified()?));
        return Ok(());
    }
    if !meta.is_file() {
        return if state.all {
            Err(io::Error::other(
                "this is no file and cannot be moved to another drive",
            ))
        } else {
            Ok(())
        };
    }
    let mut source = fs::File::open(from)?;
    let mut target = fs::File::options().write(true).create_new(true).open(to)?;
    state.begun = true;
    let name = from
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_default();
    let mut written = 0;
    loop {
        // In pieces, so that one sees how far it is and can stop it. On btrfs they are shared and take no room
        let piece = io::copy(&mut (&mut source).take(16 << 20), &mut target)?;
        written += piece;
        state.done += piece;
        state.tell(&name, false);
        if piece == 0 {
            break;
        }
        if stopped(state.job) {
            return Err(io::Error::other(STOP));
        }
    }
    let _ = target.set_permissions(meta.permissions());
    let _ = target.set_modified(meta.modified()?);
    if state.all {
        // The original goes after this: the copy has to be on the drive, whole
        target.sync_all()?;
        if written != fs::metadata(from)?.len() || written != fs::metadata(to)?.len() {
            return Err(io::Error::other(
                "it changed while it was copied, so it stays where it was",
            ));
        }
    }
    Ok(())
}

/// Takes away what this program has just made itself and not finished
fn unmake(path: &Path) {
    let _ = match fs::symlink_metadata(path) {
        Ok(m) if m.is_dir() => fs::remove_dir_all(path),
        Ok(_) => fs::remove_file(path),
        Err(_) => Ok(()),
    };
}

fn enough(from: &[PathBuf], to: &Path) -> Result<u64, String> {
    let total = from.iter().map(|p| weight(p)).sum();
    // Nothing free and nothing there at all: a drive that does not say it
    match room(to) {
        Some((free, all)) if all > 0 && free < total => {
            Err("There is not enough room for that".to_owned())
        }
        _ => Ok(total),
    }
}

pub fn copy(from: &[PathBuf], to: &Path, job: &str, how: &str) -> Answer {
    let mut state = Copying {
        job,
        done: 0,
        total: enough(from, to)?,
        told: Instant::now(),
        all: false,
        begun: false,
    };
    let (mut made, mut gone) = (Vec::new(), Vec::new());
    for path in from {
        if to.starts_with(path) {
            return Ok(
                json!({ "made": made, "gone": gone, "error": "A folder cannot be copied into itself" }),
            );
        }
        let place = match seat(path, to, how, &mut gone) {
            Ok(Some(place)) => place,
            Ok(None) => continue,
            Err(error) => return Ok(json!({ "made": made, "gone": gone, "error": error })),
        };
        state.begun = false;
        if let Err(error) = copy_one(path, &place, &mut state) {
            if state.begun {
                unmake(&place);
            }
            let text = if stopped(job) {
                STOP.to_owned()
            } else {
                plain(&error, path)
            };
            return Ok(json!({ "made": made, "gone": gone, "error": text }));
        }
        made.push(json!(as_text(place)));
    }
    state.tell("", true);
    Ok(json!({ "made": made, "gone": gone }))
}

/// Brings one thing to a place that is free: by its name alone, or over to another drive, where the original goes only
/// after the copy is whole and written
fn carry(path: &Path, place: &Path, state: &mut Copying) -> Result<(), String> {
    match rename_raw(path, place) {
        Ok(()) => return Ok(()),
        Err(e) if e.raw_os_error() == Some(libc::EXDEV) => {}
        Err(error) => return Err(plain(&error, path)),
    }
    state.begun = false;
    if let Err(error) = copy_one(path, place, state) {
        if state.begun {
            unmake(place);
        }
        return Err(if stopped(state.job) {
            STOP.to_owned()
        } else {
            plain(&error, path)
        });
    }
    let folder = fs::symlink_metadata(path).is_ok_and(|m| m.is_dir());
    let away = if folder {
        fs::remove_dir_all(path)
    } else {
        fs::remove_file(path)
    };
    away.map_err(|e| {
        format!(
            "It is copied, but the original could not go: {}",
            plain(&e, path)
        )
    })
}

pub fn shift(from: &[PathBuf], to: &Path, job: &str, how: &str) -> Answer {
    let (mut done, mut gone) = (Vec::new(), Vec::new());
    let mut state = Copying {
        job,
        done: 0,
        total: 0,
        told: Instant::now(),
        all: true,
        begun: false,
    };
    let device = |p: &Path| fs::symlink_metadata(p).map(|m| m.dev()).ok();
    if from.iter().any(|p| device(p) != device(to)) {
        state.total = enough(from, to)?;
    }
    let mut wrong = None;
    for path in from.iter().filter(|p| p.parent() != Some(to)) {
        if to.starts_with(path) {
            wrong = Some("A folder cannot go into itself".to_owned());
            break;
        }
        match seat(path, to, how, &mut gone).and_then(|place| {
            place.map_or(Ok(None), |p| carry(path, &p, &mut state).map(|()| Some(p)))
        }) {
            Ok(Some(place)) => done.push(json!({ "from": as_text(path), "to": as_text(place) })),
            Ok(None) => {}
            Err(error) => {
                wrong = Some(error);
                break;
            }
        }
    }
    Ok(json!({ "done": done, "gone": gone, "error": wrong }))
}

/// Takes a move back: each thing goes to the place and the name it had, the last one first
pub fn back(items: &[Value], job: &str) -> Answer {
    let mut state = Copying {
        job,
        done: 0,
        total: 0,
        told: Instant::now(),
        all: true,
        begun: false,
    };
    let mut done = 0;
    for item in items.iter().rev() {
        let (Some(was), Some(is)) = (
            item["from"].as_str().map(from_text),
            item["to"].as_str().map(from_text),
        ) else {
            continue;
        };
        let Some(folder) = was.parent() else { continue };
        carry(&is, &free_name(folder, &name_of(&was)?), &mut state)?;
        done += 1;
    }
    Ok(json!(done))
}
