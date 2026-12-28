//! Making, naming, copying and moving. A name that is taken is never written over: what comes gets a number, is left
//! out, or what was there goes to the trash first, as the person chose.

use crate::{
    half::{Half, wipe},
    life::ending,
    names::{as_text, from_text},
    places::{net_root, room},
    plain, say, trash,
};
use serde_json::{Value, json};
use std::{
    collections::HashSet,
    ffi::CString,
    fs,
    io::{self, Read},
    os::{
        fd::AsRawFd,
        unix::{
            ffi::OsStrExt,
            fs::{DirBuilderExt, MetadataExt, OpenOptionsExt},
        },
    },
    path::{Path, PathBuf},
    sync::{Mutex, Once},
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

/// Also true when the whole program is told to stop
pub fn stopped(job: &str) -> bool {
    let held = STOPPED.lock().unwrap();
    ending() || held.as_ref().is_some_and(|s| s.contains(job))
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

fn rename_as(from: &Path, to: &Path, how: libc::c_uint) -> io::Result<()> {
    #[cfg(test)]
    trip::over()?;
    let text = |p: &Path| {
        CString::new(p.as_os_str().as_bytes())
            .map_err(|_| io::Error::from(io::ErrorKind::InvalidInput))
    };
    let (a, b) = (text(from)?, text(to)?);
    // SAFETY: both names end in a zero byte and live until the call is over
    let done =
        unsafe { libc::renameat2(libc::AT_FDCWD, a.as_ptr(), libc::AT_FDCWD, b.as_ptr(), how) };
    if done == 0 {
        Ok(())
    } else {
        Err(io::Error::last_os_error())
    }
}

/// Two things on the same drive change places, in one step
pub fn exchange(one: &Path, other: &Path) -> io::Result<()> {
    rename_as(one, other, libc::RENAME_EXCHANGE)
}

/// Lets a test have the system refuse one of the next renames
#[cfg(test)]
pub mod trip {
    use std::{cell::RefCell, io};

    thread_local!(static WIRES: RefCell<Vec<Option<i32>>> = const { RefCell::new(Vec::new()) });

    /// What the next ones answer, the first one first; None lets one pass
    pub fn set(wires: &[Option<i32>]) {
        WIRES.with_borrow_mut(|w| *w = wires.iter().rev().copied().collect());
    }

    pub fn over() -> io::Result<()> {
        WIRES
            .with_borrow_mut(Vec::pop)
            .flatten()
            .map_or(Ok(()), |n| Err(io::Error::from_raw_os_error(n)))
    }
}

/// Gives something another name or place. The system itself refuses where the name is taken, so nothing is lost even
/// when another program is faster
pub fn rename_raw(from: &Path, to: &Path) -> io::Result<()> {
    let Err(error) = rename_as(from, to, libc::RENAME_NOREPLACE) else {
        return Ok(());
    };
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

/// Where a thing really lies, without links on the way to it. What it is itself, a link too, stays what it is
fn real(path: &Path) -> PathBuf {
    match (path.parent().map(Path::canonicalize), path.file_name()) {
        (Some(Ok(folder)), Some(name)) => folder.join(name),
        _ => path.to_owned(),
    }
}

/// Whether a folder is this one or lies in it, over whatever links
fn within(folder: &Path, path: &Path) -> bool {
    folder
        .canonicalize()
        .unwrap_or_else(|_| folder.to_owned())
        .starts_with(real(path))
}

fn lies_in(path: &Path, folder: &Path) -> bool {
    real(path).parent() == folder.canonicalize().ok().as_deref()
}

/// Which of these names are taken in the folder, and how many of them by folders
pub fn taken(from: &[PathBuf], to: &Path) -> Answer {
    let held: Vec<PathBuf> = from
        .iter()
        .filter(|p| !lies_in(p, to))
        .filter_map(|p| Some(to.join(p.file_name()?)))
        .filter(|p| there(p))
        .collect();
    let folder = |p: &&PathBuf| fs::symlink_metadata(p).is_ok_and(|m| m.is_dir());
    let names: Vec<_> = held
        .iter()
        .filter_map(|p| p.file_name())
        .map(|n| n.to_string_lossy())
        .collect();
    Ok(json!({ "names": names, "folders": held.iter().filter(folder).count() }))
}

/// Why a thing did not get to its place: it lies on another drive, or what there is to say
#[derive(Debug)]
pub enum Refusal {
    Far,
    Said(String),
}

impl From<String> for Refusal {
    fn from(text: String) -> Self {
        Self::Said(text)
    }
}

impl From<Refusal> for String {
    fn from(why: Refusal) -> Self {
        match why {
            Refusal::Far => "That lies on another drive".to_owned(),
            Refusal::Said(text) => text,
        }
    }
}

/// A place in a folder: the name it wants, with a number where that is taken, or that of something that goes to the trash
/// for it
pub enum Seat {
    Free(PathBuf),
    Instead(PathBuf),
}

/// Where a thing goes in the folder, by what was chosen for names that are taken: "both", "replace" or "skip".
/// None where it is left out. Nothing is done yet
fn seat(path: &Path, to: &Path, how: &str) -> Result<Option<Seat>, String> {
    let name = name_of(path)?;
    let wanted = to.join(from_text(&name));
    if !there(&wanted) || real(&wanted) == real(path) {
        return Ok(Some(Seat::Free(wanted)));
    }
    Ok(match how {
        "skip" => None,
        "replace" if !real(path).starts_with(real(&wanted)) => {
            trash::takes(&wanted)?;
            Some(Seat::Instead(wanted))
        }
        _ => Some(Seat::Free(wanted)),
    })
}

/// What was made or moved, and what went to the trash for it, to be taken back together
#[derive(Default)]
struct Done {
    places: HashSet<PathBuf>,
    gone: Vec<Value>,
}

impl Done {
    /// Gives something that is whole its place and its name
    fn put(&mut self, new: &Path, seat: Seat) -> Result<PathBuf, Refusal> {
        let wanted = match seat {
            // Two of the same name came along: the second does not replace the first
            Seat::Instead(place) if !self.places.contains(&place) => {
                self.gone.extend(trash::swap(new, &place)?);
                self.places.insert(place.clone());
                return Ok(place);
            }
            Seat::Free(place) | Seat::Instead(place) => place,
        };
        let (Some(folder), name) = (wanted.parent(), name_of(&wanted)?) else {
            return Err("That has no folder".to_owned().into());
        };
        let place = loop {
            let place = free_name(folder, &name);
            match rename_raw(new, &place) {
                Ok(()) => break place,
                // Somebody was faster: the next number
                Err(e) if e.kind() == io::ErrorKind::AlreadyExists => {}
                Err(e) if e.raw_os_error() == Some(libc::EXDEV) => return Err(Refusal::Far),
                Err(e) => return Err(plain(&e, new).into()),
            }
        };
        self.places.insert(place.clone());
        Ok(place)
    }

    /// The same for a copy, which may have its name already
    fn land(&mut self, half: Half, seat: Seat) -> Result<PathBuf, String> {
        if half.named() {
            return Ok(half.keep());
        }
        Ok(self.put(half.path(), seat)?)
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
const FULL: &str = "There is not enough room for that";

/// Why a copy came to nothing
pub enum Trouble {
    Stopped,
    /// Somebody wrote in it meanwhile
    Changed(PathBuf),
    /// A socket, a pipe and the like
    Strange(PathBuf),
    At(PathBuf, io::Error),
}

impl From<Trouble> for String {
    fn from(trouble: Trouble) -> Self {
        let name = |p: &Path| {
            p.file_name()
                .unwrap_or_default()
                .to_string_lossy()
                .into_owned()
        };
        match trouble {
            Trouble::Stopped => STOP.to_owned(),
            Trouble::Changed(path) => {
                format!("{} changed meanwhile and stays where it was", name(&path))
            }
            Trouble::Strange(path) => {
                format!("{} is no file and cannot go to another drive", name(&path))
            }
            Trouble::At(_, e)
                if matches!(
                    e.kind(),
                    io::ErrorKind::StorageFull | io::ErrorKind::QuotaExceeded
                ) =>
            {
                FULL.to_owned()
            }
            Trouble::At(path, e) => plain(&e, &path),
        }
    }
}

/// What the file system says of a thing. Where all of it is as it was, so is the thing
#[derive(Clone, Copy)]
struct Seen {
    mode: u32,
    size: u64,
    written: (i64, i64),
    changed: (i64, i64),
    names: u64,
}

impl Seen {
    fn of(meta: &fs::Metadata) -> Self {
        Self {
            mode: meta.mode(),
            size: meta.len(),
            written: (meta.mtime(), meta.mtime_nsec()),
            changed: (meta.ctime(), meta.ctime_nsec()),
            names: meta.nlink(),
        }
    }

    fn is(&self, meta: &fs::Metadata) -> bool {
        let now = Self::of(meta);
        (self.mode, self.size, self.written) == (now.mode, now.size, now.written)
            // Of a file with several names another one may have gone just now, which counts as a change of this one too
            && (self.names > 1 || self.changed == now.changed)
    }
}

/// One thing that was copied and shall go from where it was
struct Copied {
    from: PathBuf,
    to: PathBuf,
    /// None for a folder, which goes when it is empty
    seen: Option<Seen>,
}

impl Copied {
    /// Whether it is still what was copied, and nobody has it open to write in it. As long as the file in the answer is
    /// held nobody else can begin to
    fn still(&self, seen: &Seen) -> Option<Option<fs::File>> {
        static ONCE: Once = Once::new();
        // Somebody who wants to write meanwhile is made to wait, and this program is told by a signal that would end it
        // SAFETY: ignoring a signal calls nothing
        ONCE.call_once(|| unsafe {
            libc::signal(libc::SIGIO, libc::SIG_IGN);
        });
        let named = || fs::symlink_metadata(&self.from).ok().filter(|m| seen.is(m));
        if named()?.is_symlink() {
            return Some(None);
        }
        let file = open(&self.from).ok()?;
        // SAFETY: the number belongs to the file that is open here
        let held = unsafe { libc::fcntl(file.as_raw_fd(), libc::F_SETLEASE, libc::F_RDLCK) };
        // Any other refusal means that this file system does not know the question
        if held < 0 && io::Error::last_os_error().raw_os_error() == Some(libc::EAGAIN) {
            return None;
        }
        // Looked at again now that nobody can write, and that the name still leads to it
        let (own, named) = (file.metadata().ok()?, named()?);
        (seen.is(&own) && own.ino() == named.ino()).then_some(Some(file))
    }
}

/// Opens a file, and never something else that has taken its name
fn open(path: &Path) -> io::Result<fs::File> {
    fs::File::options()
        .read(true)
        .custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK)
        .open(path)
}

/// The drive that is written to, and what of it is not on it for sure yet
struct Disk {
    folder: Option<fs::File>,
    /// It can be told to write out everything at once
    whole: bool,
    things: u32,
    owed: bool,
}

/// Waits until this is on the drive. Not every file system knows the question
fn sync(file: &fs::File) -> io::Result<()> {
    file.sync_all().or_else(|e| match e.raw_os_error() {
        Some(libc::EINVAL | libc::ENOSYS | libc::EOPNOTSUPP) => Ok(()),
        _ => Err(e),
    })
}

impl Disk {
    fn of(folder: &Path) -> Self {
        // Those behind a cable or a program tell of a failure only file by file
        const SINGLE: [i64; 4] = [0x6573_5546, 0x6969, 0xff53_4d42, 0xfe53_4d42];
        let folder = fs::File::open(folder).ok();
        let whole = folder.as_ref().is_some_and(|file| {
            // SAFETY: a struct of numbers of the right size, and the number of a file that is open here
            unsafe {
                let mut found = std::mem::zeroed::<libc::statfs>();
                libc::fstatfs(file.as_raw_fd(), &raw mut found) == 0
                    && !SINGLE.contains(&(found.f_type & 0xffff_ffff))
            }
        });
        Self {
            folder,
            whole,
            things: 0,
            owed: false,
        }
    }

    /// Something is written. The first few are waited for one by one, which is quick also while other programs write a lot;
    /// for many of them that would take minutes
    fn wrote(&mut self, file: &fs::File) -> io::Result<()> {
        self.things += 1;
        if self.whole && self.things > 16 {
            self.owed = true;
            return Ok(());
        }
        sync(file)
    }

    /// Waits until everything is on the drive, and the names in the folder too
    fn settle(&mut self) -> io::Result<()> {
        let owed = std::mem::take(&mut self.owed);
        let Some(folder) = &self.folder else {
            return Ok(());
        };
        // SAFETY: the number belongs to a folder that is open here
        if owed && unsafe { libc::syncfs(folder.as_raw_fd()) } < 0 {
            return Err(io::Error::last_os_error());
        }
        if owed || !self.whole {
            return Ok(());
        }
        sync(folder)
    }
}

/// What takes so long that nothing whole should wait for it
const LONG: u64 = 256 << 20;

/// How much is copied at once: so often one sees how far it is, and can stop it
const PIECE: u64 = 16 << 20;

pub struct Copying<'a> {
    job: &'a str,
    to: &'a Path,
    done: u64,
    total: u64,
    told: Instant,
    /// The originals go afterwards, so nothing may be missing in the copy
    moves: bool,
    copied: Vec<Copied>,
    /// Something was made at the new place
    begun: bool,
    disk: Disk,
}

impl<'a> Copying<'a> {
    pub fn new(job: &'a str, to: &'a Path, total: u64, moves: bool) -> Self {
        Self {
            job,
            to,
            done: 0,
            total,
            told: Instant::now(),
            moves,
            copied: Vec::new(),
            begun: false,
            disk: Disk::of(to),
        }
    }

    fn tell(&mut self, name: &str, always: bool) {
        if always || self.told.elapsed() > Duration::from_millis(80) {
            self.told = Instant::now();
            say(
                &json!({ "ev": "job", "job": self.job, "done": self.done, "total": self.total, "name": name }),
            );
        }
    }

    fn note(&mut self, from: &Path, to: &Path, seen: Option<Seen>) {
        if self.moves {
            let (from, to) = (from.to_owned(), to.to_owned());
            self.copied.push(Copied { from, to, seen });
        }
    }

    pub fn one(&mut self, from: &Path, to: &Path) -> Result<(), Trouble> {
        if stopped(self.job) {
            return Err(Trouble::Stopped);
        }
        let read = |e: io::Error| Trouble::At(from.to_owned(), e);
        // Of the hidden name nobody has heard; who has no right to it has none to the folder
        let folder = self.to.to_owned();
        let write = |e: io::Error| match e.kind() {
            io::ErrorKind::PermissionDenied | io::ErrorKind::ReadOnlyFilesystem => {
                Trouble::At(folder.clone(), e)
            }
            _ => Trouble::At(from.to_owned(), e),
        };
        let meta = fs::symlink_metadata(from).map_err(read)?;
        if meta.is_symlink() {
            let target = fs::read_link(from).map_err(read)?;
            std::os::unix::fs::symlink(target, to).map_err(write)?;
            self.begun = true;
            self.note(from, to, Some(Seen::of(&meta)));
            return Ok(());
        }
        if meta.is_dir() {
            fs::DirBuilder::new()
                .mode(0o700)
                .create(to)
                .map_err(write)?;
            self.begun = true;
            for child in fs::read_dir(from).map_err(read)? {
                let name = child.map_err(read)?.file_name();
                let (from, to) = (from.join(&name), to.join(&name));
                match self.one(&from, &to) {
                    // It has gone in the meantime, or somebody writes in it: then it stays where it is
                    Err(Trouble::At(_, _)) if !there(&from) => wipe(&to),
                    Err(Trouble::Changed(_)) => wipe(&to),
                    other => other?,
                }
            }
            // A phone or a stick may not know rights and times: the content counts
            if let Ok(folder) = fs::File::open(to) {
                let _ = folder.set_modified(meta.modified().map_err(read)?);
                self.disk.wrote(&folder).map_err(write)?;
            }
            let _ = fs::set_permissions(to, meta.permissions());
            self.note(from, to, None);
            return Ok(());
        }
        let strange = || Trouble::Strange(from.to_owned());
        if !meta.is_file() {
            return if self.moves { Err(strange()) } else { Ok(()) };
        }
        let mut source = open(from).map_err(read)?;
        let meta = source.metadata().map_err(read)?;
        if !meta.is_file() {
            return Err(strange());
        }
        let mut target = fs::File::options()
            .write(true)
            .create_new(true)
            .mode(0o600)
            .open(to)
            .map_err(write)?;
        self.begun = true;
        let name = from.file_name().unwrap_or_default().to_string_lossy();
        let mut written = 0;
        loop {
            // On btrfs the pieces are shared and take no room
            let piece = io::copy(&mut (&mut source).take(PIECE), &mut target).map_err(write)?;
            if piece == 0 {
                break;
            }
            push_out(&target, written, piece);
            written += piece;
            self.done += piece;
            self.tell(&name, false);
            if stopped(self.job) {
                return Err(Trouble::Stopped);
            }
        }
        let _ = target.set_permissions(meta.permissions());
        let _ = target.set_modified(meta.modified().map_err(read)?);
        self.disk.wrote(&target).map_err(write)?;
        if self.moves {
            let seen = Seen::of(&meta);
            let same = seen.is(&source.metadata().map_err(read)?);
            let held = target.metadata().map_err(write)?.len();
            if !same || written != meta.len() || held != written {
                return Err(Trouble::Changed(from.to_owned()));
            }
            self.note(from, to, Some(seen));
        }
        Ok(())
    }

    /// Copies something to a hidden name beside its place, whole or not at all
    fn fetch(&mut self, path: &Path) -> Result<Half, String> {
        // Not every phone lets a thing be named anew
        let phone = self.to.strip_prefix(net_root()).is_ok_and(|p| {
            let host = p.to_string_lossy();
            host.starts_with("mtp:") || host.starts_with("gphoto2:")
        });
        let half = if phone {
            Half::of(free_name(self.to, &name_of(path)?))
        } else {
            Half::within(self.to, "")
        };
        self.begun = false;
        if let Err(error) = self.one(path, half.path()) {
            if !self.begun {
                // What lies there, if anything, is not from here
                half.keep();
            }
            return Err(error.into());
        }
        if there(half.path()) {
            Ok(half)
        } else {
            Err(Trouble::Strange(path.to_owned()).into())
        }
    }

    /// Everything that was copied is on the drive for sure after this
    fn settle(&mut self) -> Result<(), String> {
        if ending() {
            return Err(STOP.to_owned());
        }
        let to = self.to.to_owned();
        self.disk.settle().map_err(|e| Trouble::At(to, e).into())
    }
}

/// Sends a piece on its way to the drive and waits for the one before it. So what is told of how far it is stays true on a
/// slow stick, and the wait at the end is short
fn push_out(file: &fs::File, at: u64, piece: u64) {
    let send = |at: u64, count: u64, how| {
        // SAFETY: the number belongs to the file that is open here. Where the drive cannot do it nothing is lost
        unsafe {
            libc::sync_file_range(file.as_raw_fd(), at.cast_signed(), count.cast_signed(), how);
        }
    };
    send(at, piece, libc::SYNC_FILE_RANGE_WRITE);
    if at >= PIECE {
        let wait = libc::SYNC_FILE_RANGE_WAIT_BEFORE
            | libc::SYNC_FILE_RANGE_WRITE
            | libc::SYNC_FILE_RANGE_WAIT_AFTER;
        send(at - PIECE, PIECE, wait);
    }
}

fn enough(from: &[PathBuf], to: &Path) -> Result<u64, String> {
    let total = from.iter().map(|p| weight(p)).sum();
    // Nothing free and nothing there at all: a drive that does not say it
    match room(to) {
        Some((free, all)) if all > 0 && free < total => Err(FULL.to_owned()),
        _ => Ok(total),
    }
}

pub fn copy(from: &[PathBuf], to: &Path, job: &str, how: &str) -> Answer {
    let mut state = Copying::new(job, to, enough(from, to)?, false);
    let (mut made, mut done) = (Vec::new(), Done::default());
    // What is copied and has no name yet. To wait for the drive after each of many small things would take minutes
    let mut whole: Vec<(Half, Seat)> = Vec::new();
    let mut since = Instant::now();
    let mut name = |whole: &mut Vec<(Half, Seat)>, state: &mut Copying| {
        if !whole.is_empty() {
            state.settle()?;
        }
        for (half, seat) in std::mem::take(whole) {
            made.push(json!(as_text(done.land(half, seat)?)));
        }
        Ok::<(), String>(())
    };
    let mut wrong = None;
    for path in from {
        let got = if within(to, path) {
            Err("A folder cannot be copied into itself".to_owned())
        } else {
            seat(path, to, how).and_then(|seat| {
                if let Some(seat) = seat {
                    if !whole.is_empty() && weight(path) > LONG {
                        name(&mut whole, &mut state)?;
                    }
                    whole.push((state.fetch(path)?, seat));
                }
                if since.elapsed() > Duration::from_secs(1) {
                    name(&mut whole, &mut state)?;
                    since = Instant::now();
                }
                Ok(())
            })
        };
        if let Err(error) = got {
            wrong = Some(error);
            break;
        }
    }
    // What was whole before something went wrong is kept
    if let Err(error) = name(&mut whole, &mut state) {
        wrong = wrong.or(Some(error));
    }
    if wrong.is_none() {
        state.tell("", true);
    }
    Ok(json!({ "made": made, "gone": done.gone, "error": wrong }))
}

/// What became of the originals after a copy to another drive
#[derive(Default)]
pub struct Rest {
    /// How many things are still where they were, and one of them
    left: usize,
    one: PathBuf,
    /// Why the first of them could not go, where that is known
    refused: Option<String>,
    went: bool,
}

impl Rest {
    /// Takes away what was copied, if it is still what was copied, and folders if they are empty
    fn of(path: &Path, copied: &[Copied]) -> Self {
        let mut rest = Self::default();
        for thing in copied {
            let gone = match thing.seen {
                None => fs::remove_dir(&thing.from),
                Some(seen) => match thing.still(&seen) {
                    Some(_held) => fs::remove_file(&thing.from),
                    None => continue,
                },
            };
            match gone {
                Ok(()) => rest.went = true,
                Err(e) if e.kind() == io::ErrorKind::DirectoryNotEmpty => {}
                Err(e) if e.kind() == io::ErrorKind::NotFound => {}
                Err(e) => {
                    rest.refused.get_or_insert_with(|| plain(&e, &thing.from));
                }
            }
        }
        rest.count(path);
        rest
    }

    fn count(&mut self, path: &Path) {
        let before = self.left;
        if fs::symlink_metadata(path).is_ok_and(|m| m.is_dir()) {
            for child in fs::read_dir(path).into_iter().flatten().flatten() {
                self.count(&child.path());
            }
        }
        // A folder counts by what is in it, an empty one for itself
        if self.left == before && there(path) {
            self.left += 1;
            path.clone_into(&mut self.one);
        }
    }

    /// What there is to say of it, where not everything went
    pub fn text(&self, path: &Path) -> Option<String> {
        let name = |p: &Path| {
            p.file_name()
                .unwrap_or_default()
                .to_string_lossy()
                .into_owned()
        };
        match (self.left, &self.refused) {
            (0, _) => None,
            (_, Some(why)) if self.went => Some(format!(
                "Not all of {} could go from where it was: {why}",
                name(path)
            )),
            (_, Some(why)) => Some(format!(
                "It is copied, but the original could not go: {why}"
            )),
            (1, None) => Some(format!(
                "{} changed or came in meanwhile and stays where it was",
                name(&self.one)
            )),
            (n, None) => Some(format!(
                "{n} things in {} changed or came in meanwhile and stay where they were",
                name(path)
            )),
        }
    }
}

/// Something that is copied whole and shall have its place on another drive
pub struct Over {
    path: PathBuf,
    half: Half,
    seat: Seat,
    copied: Vec<Copied>,
}

impl Over {
    /// What somebody has written in since then does not go along: there would be an old one here and a new one there. It is
    /// off the list with that, whatever becomes of it: only what lies at the new place may go from the old one
    pub fn sift(&mut self) -> Result<(), String> {
        let whole = self.copied.len();
        self.copied.retain(|thing| {
            let still = thing.seen.is_none_or(|seen| thing.still(&seen).is_some());
            if !still {
                wipe(&thing.to);
            }
            still
        });
        if self.copied.is_empty() && whole > 0 {
            return Err(Trouble::Changed(self.path.clone()).into());
        }
        Ok(())
    }
}

/// What became of a move
#[derive(Default)]
pub struct Moved {
    seats: Done,
    /// What came to its place, and what there is to say of the originals
    pub went: Vec<(PathBuf, PathBuf, Rest)>,
    pub over: Vec<Over>,
}

impl Moved {
    /// By its name alone, or, where it lies on another drive, a copy that waits for `land`
    pub fn carry(
        &mut self,
        path: &Path,
        seat: impl Fn() -> Result<Option<Seat>, String>,
        state: &mut Copying,
    ) -> Result<(), String> {
        let Some(near) = seat()? else {
            return Ok(());
        };
        match self.seats.put(path, near) {
            Ok(place) => self.went.push((path.to_owned(), place, Rest::default())),
            Err(Refusal::Said(text)) => return Err(text),
            Err(Refusal::Far) => {
                if !self.over.is_empty() && weight(path) > LONG {
                    self.land(state)?;
                }
                let Some(seat) = seat()? else {
                    return Ok(());
                };
                let half = state.fetch(path)?;
                self.over.push(Over {
                    path: path.to_owned(),
                    half,
                    seat,
                    copied: std::mem::take(&mut state.copied),
                });
            }
        }
        Ok(())
    }

    /// Gives the copies their places. The originals go only when these are whole, written out and there under their names
    pub fn land(&mut self, state: &mut Copying) -> Result<(), String> {
        if self.over.is_empty() {
            return Ok(());
        }
        state.settle()?;
        let (mut there, mut wrong) = (Vec::new(), None);
        for mut one in std::mem::take(&mut self.over) {
            let place = one
                .sift()
                .and_then(|()| self.seats.land(one.half, one.seat));
            match place {
                Ok(place) => there.push((one.path, place, one.copied)),
                Err(error) => wrong = wrong.or(Some(error)),
            }
        }
        let named = state.settle().err();
        for (path, place, copied) in there {
            let rest = match &named {
                None => Rest::of(&path, &copied),
                // Not sure to be on the drive: then the originals stay
                Some(why) => Rest {
                    left: 1,
                    refused: Some(why.clone()),
                    ..Rest::default()
                },
            };
            self.went.push((path, place, rest));
        }
        wrong.map_or(Ok(()), Err)
    }
}

pub fn shift(from: &[PathBuf], to: &Path, job: &str, how: &str) -> Answer {
    let from: Vec<PathBuf> = from.iter().filter(|p| !lies_in(p, to)).cloned().collect();
    let device = fs::metadata(to).map_err(|e| plain(&e, to))?.dev();
    let near = |p: &PathBuf| fs::symlink_metadata(p).is_ok_and(|m| m.dev() == device);
    let total = if from.iter().all(near) {
        0
    } else {
        enough(&from, to)?
    };
    let mut state = Copying::new(job, to, total, true);
    let (mut moved, mut wrong, mut since) = (Moved::default(), None, Instant::now());
    for path in &from {
        let mut got = if within(to, path) {
            Err("A folder cannot go into itself".to_owned())
        } else if stopped(job) {
            Err(STOP.to_owned())
        } else {
            moved.carry(path, || seat(path, to, how), &mut state)
        };
        if got.is_ok() && since.elapsed() > Duration::from_secs(1) {
            got = moved.land(&mut state);
            since = Instant::now();
        }
        // Where the originals may not go there is no use in making more copies
        if got.is_err() || moved.went.iter().any(|(_, _, rest)| rest.refused.is_some()) {
            wrong = got.err();
            break;
        }
    }
    if let Err(error) = moved.land(&mut state) {
        wrong = wrong.or(Some(error));
    }
    let (mut done, mut made, mut notes) = (Vec::new(), Vec::new(), Vec::new());
    for (path, place, rest) in &moved.went {
        if rest.refused.is_some() && !rest.went {
            // Nothing went, so it is a copy, and is taken back like one
            made.push(json!(as_text(place)));
        } else {
            done.push(
                json!({ "from": as_text(path), "to": as_text(place), "left": rest.left > 0 }),
            );
        }
        notes.extend(rest.text(path));
    }
    let note = match notes.len() {
        0 | 1 => notes.pop(),
        n => Some(format!("{}, and {} more like that", notes[0], n - 1)),
    };
    Ok(
        json!({ "done": done, "made": made, "gone": moved.seats.gone, "note": note, "error": wrong }),
    )
}

/// Takes a move back: each thing goes to the place and the name it had, the last one first. Where something had stayed
/// there the rest joins it again. What does not work does not keep the others from going back
pub fn back(items: &[Value], job: &str) -> Answer {
    let (mut count, mut wrong) = (0, None);
    for item in items.iter().rev() {
        let (Some(was), Some(is)) = (
            item["from"].as_str().map(from_text),
            item["to"].as_str().map(from_text),
        ) else {
            continue;
        };
        match home_again(&is, &was, item["left"] == true, job) {
            Ok(()) => count += 1,
            Err(error) => wrong = wrong.or(Some(error)),
        }
    }
    wrong.map_or(Ok(json!(count)), Err)
}

fn home_again(is: &Path, was: &Path, joins: bool, job: &str) -> Result<(), String> {
    let folder = |p: &Path| fs::symlink_metadata(p).is_ok_and(|m| m.is_dir());
    if joins && folder(is) && folder(was) {
        let children: Vec<_> = fs::read_dir(is)
            .map_err(|e| plain(&e, is))?
            .flatten()
            .collect();
        for child in children {
            home_again(&child.path(), &was.join(child.file_name()), true, job)?;
        }
        return fs::remove_dir(is).map_err(|e| plain(&e, is));
    }
    let to = was.parent().ok_or("That has no folder")?;
    fs::create_dir_all(to).map_err(|e| plain(&e, to))?;
    let mut state = Copying::new(job, to, 0, true);
    let mut moved = Moved::default();
    moved.carry(is, || Ok(Some(Seat::Free(was.to_owned()))), &mut state)?;
    moved.land(&mut state)?;
    let rest = moved.went.pop().and_then(|(_, _, rest)| rest.text(is));
    rest.map_or(Ok(()), Err)
}
