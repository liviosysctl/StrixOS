//! Archives, and files that are packed one by one. bsdtar reads and writes nearly all of them, and refuses by itself to
//! write outside of the folder it is given. 7-Zip opens the 7z with a password, which bsdtar cannot.
//!
//! A single file (dump.sql.gz) is unpacked by the program of its kind and not by bsdcat: that one goes on for as long as
//! it recognises something, and makes of a letter with a file in it only that file.

use crate::{
    change::{free_name, name_of, rename_raw, split},
    names::as_text,
    plain,
    tool::{self, Input, Trouble},
};
use serde_json::{Value, json};
use std::{
    ffi::OsString,
    fs,
    io::{self, BufRead, Read, Seek, SeekFrom},
    os::unix::fs::{OpenOptionsExt, PermissionsExt},
    path::{Path, PathBuf},
    process::Stdio,
    sync::mpsc,
    thread,
    time::{Duration, Instant},
};

type Answer = Result<Value, String>;

// The window asks for the password at the first of these, and again at the ones that begin like the second
const LOCKED: &str = "It has a password";
const WRONG: &str = "That was not the right one";
/// Where nobody can tell the two apart
const DOUBT: &str = "That was not the right one, or the archive is damaged";

const FULL: &str = "There is not enough room for that";

// What it is

/// The program that unpacks a single file of this kind, by its first bytes
fn packer(head: &[u8]) -> Option<(&'static str, &'static [&'static str])> {
    const KINDS: [(&[u8], &str, &[&str]); 4] = [
        (b"\x1f\x8b", "gzip", &["-dc"]),
        (
            b"\xfd7zXZ\x00",
            "xz",
            &["-dc", "-T1", "--memlimit-decompress=2GiB"],
        ),
        (b"\x28\xb5\x2f\xfd", "zstd", &["-dcq"]),
        (b"BZh", "bzip2", &["-dc"]),
    ];
    KINDS
        .iter()
        .find(|k| head.starts_with(k.0))
        .map(|k| (k.1, k.2))
}

/// Whether a block is the first of a tar, by the sum that stands in it, or of a cpio
fn is_archive(block: &[u8]) -> bool {
    if block.starts_with(b"07070") {
        return true;
    }
    let Some(said) = block.get(148..156).filter(|_| block.len() == 512) else {
        return false;
    };
    let said = String::from_utf8_lossy(said);
    let said = said.trim_matches([' ', '\0']);
    let sum: u32 = block
        .iter()
        .enumerate()
        .map(|(i, b)| u32::from(if (148..156).contains(&i) { b' ' } else { *b }))
        .sum();
    u32::from_str_radix(said, 8) == Ok(sum)
}

enum Kind {
    /// One file, for this program with these arguments
    Single(&'static str, &'static [&'static str]),
    Archive,
    /// A 7z, which 7-Zip knows better where bsdtar has its trouble with it
    Seven,
    Rar,
}

fn first(mut from: impl Read) -> io::Result<Vec<u8>> {
    let mut block = Vec::new();
    from.by_ref().take(512).read_to_end(&mut block)?;
    Ok(block)
}

/// What a file is, by what stands in it: a name says little, and bsdtar takes a plain text for a list of files and makes
/// them, empty
fn kind(path: &Path) -> Result<Kind, String> {
    let sorry = |e: io::Error| plain(&e, path);
    if !fs::metadata(path).map_err(sorry)?.is_file() {
        return Err("That is no archive".to_owned());
    }
    let head = first(fs::File::open(path).map_err(sorry)?).map_err(sorry)?;
    if head.is_empty() {
        return Err("There is nothing in it".to_owned());
    }
    let Some((program, args)) = packer(&head) else {
        return if head.starts_with(b"7z\xbc\xaf\x27\x1c") {
            Ok(Kind::Seven)
        } else if head.starts_with(b"Rar!\x1a\x07") {
            Ok(Kind::Rar)
        } else if !head.contains(&0) && std::str::from_utf8(&head).is_ok() {
            Err("That is no archive".to_owned())
        } else {
            Ok(Kind::Archive)
        };
    };
    // Its first block is enough to know; one that is damaged there says so when it is unpacked
    let mut child = tool::command(program, &args.iter().map(Into::into).collect::<Vec<_>>())
        .stdin(fs::File::open(path).map_err(sorry)?)
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|e| format!("{program} could not be started: {e}"))?;
    let block = child.stdout.take().map(first);
    let _ = child.kill();
    let _ = child.wait();
    Ok(match block {
        Some(Ok(block)) if is_archive(&block) => Kind::Archive,
        _ => Kind::Single(program, args),
    })
}

/// The name of what is in a file that is packed by itself
fn bare(name: &str) -> String {
    match name.rsplit_once('.') {
        Some((stem, "tgz")) if !stem.is_empty() => format!("{stem}.tar"),
        Some((stem, _)) if !stem.is_empty() => stem.to_owned(),
        _ => name.to_owned(),
    }
}

/// Whether a rar of the older kind has a password: bsdtar takes what is locked for damaged. The newer kind it knows
fn locked_rar(path: &Path) -> io::Result<bool> {
    let mut file = fs::File::open(path)?;
    let mut at = 7;
    loop {
        // Of each part: a sum, the kind, marks, how long it is, and how much follows
        let mut head = [0; 11];
        file.seek(SeekFrom::Start(at))?;
        file.read_exact(&mut head[..7])?;
        let marks = u16::from_le_bytes([head[3], head[4]]);
        let long = u16::from_le_bytes([head[5], head[6]]);
        match head[2] {
            0x73 if marks & 0x80 != 0 => return Ok(true),
            0x74 if marks & 0x04 != 0 => return Ok(true),
            0x72..=0x7a if long >= 7 => {}
            _ => return Ok(false),
        }
        at += u64::from(long);
        if marks & 0x8000 != 0 {
            file.read_exact(&mut head[7..])?;
            at += u64::from(u32::from_le_bytes([head[7], head[8], head[9], head[10]]));
        }
    }
}

// Under another name until it is whole

/// The name something has while it is made: nobody sees it, and nobody takes it for the whole
fn aside(folder: &Path, name: &str) -> PathBuf {
    free_name(folder, &format!(".{name}"))
}

/// Gives it the name it is to have, or the next free one
fn settle(part: &Path, folder: &Path, name: &str) -> io::Result<PathBuf> {
    loop {
        let place = free_name(folder, name);
        match rename_raw(part, &place) {
            Err(e) if e.kind() == io::ErrorKind::AlreadyExists => {}
            done => return done.map(|()| place),
        }
    }
}

/// Takes away what was made here and is not whole
fn clear(part: &Path) {
    fn open(folder: &Path) {
        let _ = fs::set_permissions(folder, fs::Permissions::from_mode(0o700));
        for child in fs::read_dir(folder).into_iter().flatten().flatten() {
            if child.file_type().is_ok_and(|t| t.is_dir()) {
                open(&child.path());
            }
        }
    }
    if !fs::symlink_metadata(part).is_ok_and(|m| m.is_dir()) {
        let _ = fs::remove_file(part);
    } else if fs::remove_dir_all(part).is_err() {
        // A folder out of an archive may be one nobody may change
        open(part);
        let _ = fs::remove_dir_all(part);
    }
}

// Why it did not work

/// The first thing a program had to say: that is the cause, what comes after it follows from it
fn reason(words: &str, program: &str) -> String {
    let own = format!("{program}: ");
    let line = words
        .lines()
        .map(|l| l.trim().trim_start_matches(&own))
        .find(|l| {
            !["", "(null)"].contains(l)
                && !l.starts_with("Error exit delayed")
                && !l.starts_with("Removing lead")
        });
    let Some(mut line) = line else {
        return format!("{program} did not get it done");
    };
    for lead in [
        "Error opening archive: ",
        "stdin: ",
        "(stdin): ",
        "/*stdin*\\ : ",
        "./",
    ] {
        line = line.strip_prefix(lead).unwrap_or(line);
    }
    for end in [
        ": Unknown error -1",
        ": Inappropriate file type or format",
        ";",
    ] {
        line = line.strip_suffix(end).unwrap_or(line);
    }
    line.to_owned()
}

/// Whether it was the system that refused something, and not the archive
fn refused(reason: &str) -> bool {
    (1..=133)
        .filter(|n| *n != libc::EILSEQ)
        .map(|n| io::Error::from_raw_os_error(n).to_string())
        .any(|said| {
            said.split_once(" (os")
                .is_some_and(|(said, _)| reason.contains(said))
        })
}

// Unpacking

/// Unpacks into a new folder beside the archive. Where there is only one thing in it, that thing itself lies there
/// afterwards, and not a folder with a folder in it. A file that is packed by itself lies beside it, too
pub fn unpack(path: &Path, job: &str, password: &str) -> Answer {
    let folder = path.parent().ok_or("That has no folder")?;
    let name = name_of(path)?;
    let kind = kind(path)?;
    if let Kind::Single(program, args) = kind {
        return single(path, folder, &bare(&name), (program, args), job);
    }
    let part = aside(folder, split(&name, false).0);
    fs::create_dir(&part).map_err(|e| plain(&e, folder))?;
    let place = fill(path, &kind, &part, job, password).and_then(|()| {
        let mut held = fs::read_dir(&part).map_err(|e| plain(&e, &part))?.flatten();
        let one = match (held.next(), held.next()) {
            (None, _) => return Err("There is nothing in it".to_owned()),
            (Some(one), None) => Some(one),
            _ => None,
        };
        // One that may not be changed cannot leave the folder it is in
        let alone = one
            .and_then(|one| settle(&one.path(), folder, &as_text(one.file_name())).ok())
            .inspect(|_| clear(&part));
        alone.map_or_else(
            || settle(&part, folder, split(&name, false).0).map_err(|e| plain(&e, folder)),
            Ok,
        )
    });
    place
        .map(|place| json!(as_text(place)))
        .inspect_err(|_| clear(&part))
}

/// Everything in an archive into a folder of ours
fn fill(path: &Path, kind: &Kind, into: &Path, job: &str, password: &str) -> Result<(), String> {
    let mut args: Vec<OsString> = ["-x", "-k", "--no-same-owner", "--no-same-permissions", "-f"]
        .map(Into::into)
        .to_vec();
    args.extend([path.into(), "-C".into(), into.into()]);
    let input = Input::Password(password);
    let trouble = match tool::run(tool::command("bsdtar", &args), input, None, into, job) {
        Ok(()) => return Ok(()),
        Err(trouble) => trouble,
    };
    let (words, given) = match trouble {
        Trouble::Stopped => return Err("Stopped".to_owned()),
        Trouble::Full => return Err(FULL.to_owned()),
        Trouble::Asked if password.is_empty() => return Err(LOCKED.to_owned()),
        Trouble::Asked => return Err(WRONG.to_owned()),
        Trouble::Failed { words, given, .. } => (words, given),
    };
    let why = reason(&words, "bsdtar");
    let locked = words.to_lowercase().contains("encrypt");
    match kind {
        Kind::Rar if locked || locked_rar(path).unwrap_or(false) => {
            Err("It has a password, and Files cannot open a rar with one".to_owned())
        }
        // What bsdtar has unpacked before it came to an end is made anew
        Kind::Archive if locked => again(path, into, job, password),
        Kind::Seven => again(path, into, job, password),
        // The old way of a zip takes one wrong password of 256 for the right one
        _ if given && !refused(&why) => Err(DOUBT.to_owned()),
        _ => Err(why),
    }
}

/// The same with 7-Zip. Not from the beginning: it leaves out links that lead out of their folder and back
fn again(path: &Path, into: &Path, job: &str, password: &str) -> Result<(), String> {
    clear(into);
    fs::create_dir(into).map_err(|e| plain(&e, into))?;
    let mut to = OsString::from("-o");
    to.push(into);
    let mut args: Vec<OsString> = ["x", "-y", "-aou", "-bso0", "-bsp0"]
        .map(Into::into)
        .to_vec();
    if password.is_empty() {
        // An empty one, else it would ask
        args.push("-p".into());
    }
    args.extend([to, "--".into(), path.into()]);
    let input = Input::Password(password);
    match tool::run(tool::command("7zz", &args), input, None, into, job) {
        // One is only a warning
        Ok(()) | Err(Trouble::Failed { code: Some(1), .. }) => Ok(()),
        Err(Trouble::Failed { words, .. }) if words.contains("Wrong password") => {
            Err(if password.is_empty() { LOCKED } else { DOUBT }.to_owned())
        }
        Err(Trouble::Failed { words, .. }) => {
            // Here the cause stands behind the names
            let last = words.lines().map(str::trim).rfind(|l| !l.is_empty());
            Err(last
                .map_or("7-Zip did not get it done", |l| {
                    l.trim_start_matches("ERROR: ")
                })
                .to_owned())
        }
        Err(Trouble::Full) => Err(FULL.to_owned()),
        Err(Trouble::Stopped | Trouble::Asked) => Err("Stopped".to_owned()),
    }
}

/// The one file in a file. It keeps the rights and the time of the one it came in
fn single(
    path: &Path,
    folder: &Path,
    name: &str,
    (program, args): (&str, &[&str]),
    job: &str,
) -> Answer {
    let sorry = |e: io::Error| plain(&e, path);
    let source = fs::File::open(path).map_err(sorry)?;
    let meta = source.metadata().map_err(sorry)?;
    let part = aside(folder, name);
    let target = fs::File::options()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(&part)
        .map_err(|e| plain(&e, folder))?;
    let args: Vec<OsString> = args.iter().map(Into::into).collect();
    let done = target.try_clone().map_err(sorry).and_then(|out| {
        let input = Input::File(source);
        match tool::run(tool::command(program, &args), input, Some(out), folder, job) {
            Ok(()) => Ok(()),
            // Something behind the end that does not belong to it
            Err(Trouble::Failed { code: Some(2), .. }) if program == "gzip" => Ok(()),
            Err(Trouble::Failed { words, .. }) => Err(reason(&words, program)),
            Err(Trouble::Full) => Err(FULL.to_owned()),
            Err(Trouble::Stopped | Trouble::Asked) => Err("Stopped".to_owned()),
        }
    });
    let place = done.and_then(|()| {
        // A phone or a stick may not know rights and times: the content counts
        let rights = fs::Permissions::from_mode(meta.permissions().mode() & 0o777);
        let _ = target.set_permissions(rights);
        let _ = meta.modified().and_then(|t| target.set_modified(t));
        settle(&part, folder, name).map_err(|e| plain(&e, folder))
    });
    place
        .map(|place| json!(as_text(place)))
        .inspect_err(|_| clear(&part))
}

// Packing

/// Packs things of one folder. The ending of the name says how: .zip, .tar.zst, .tar.gz, .7z
pub fn pack(from: &[PathBuf], name: &str, job: &str) -> Answer {
    let folder = from
        .first()
        .and_then(|p| p.parent())
        .ok_or("Nothing was chosen")?;
    if name.contains('/')
        || !["zip", "zst", "gz", "xz", "7z"]
            .iter()
            .any(|e| name.ends_with(&format!(".{e}")))
    {
        return Err("The name has to end in .zip, .7z or .tar.zst".to_owned());
    }
    // The ending of the hidden name says how as well
    let part = aside(folder, name);
    let mut args: Vec<OsString> = ["-a", "-c", "-f"].map(Into::into).to_vec();
    args.extend([(&part).into(), "-C".into(), folder.into()]);
    // "./" before each: a name that begins with - or @ would mean something else to bsdtar
    args.extend(
        from.iter()
            .filter(|p| p.parent() == Some(folder))
            .filter_map(|p| p.file_name())
            .map(|n| {
                let mut own = OsString::from("./");
                own.push(n);
                own
            }),
    );
    let run = tool::run(
        tool::command("bsdtar", &args),
        Input::Password(""),
        None,
        folder,
        job,
    );
    let place = match run {
        Ok(()) => settle(&part, folder, name).map_err(|e| plain(&e, folder)),
        Err(Trouble::Failed { words, .. }) => Err(reason(&words, "bsdtar")),
        Err(Trouble::Full) => Err(FULL.to_owned()),
        Err(Trouble::Stopped | Trouble::Asked) => Err("Stopped".to_owned()),
    };
    place
        .map(|place| json!(as_text(place)))
        .inspect_err(|_| clear(&part))
}

// Looking

/// The names in an archive, for a look at it
pub fn inside(path: &Path) -> Answer {
    if let Kind::Single(..) = kind(path)? {
        return Ok(json!({ "names": [bare(&name_of(path)?)], "whole": true }));
    }
    let mut child = tool::command("bsdtar", &["-tf".into(), path.into()])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|e| format!("bsdtar could not be started: {e}"))?;
    let (tell, heard) = mpsc::channel();
    if let Some(out) = child.stdout.take() {
        thread::spawn(move || {
            for line in io::BufReader::new(out).lines().map_while(Result::ok) {
                if tell.send(line).is_err() {
                    break;
                }
            }
        });
    }
    // To find the next name in a tar everything before it is unpacked; nobody looks for that long
    let until = Instant::now() + Duration::from_secs(10);
    let mut names = Vec::new();
    let whole = loop {
        match heard.recv_timeout(until.saturating_duration_since(Instant::now())) {
            Ok(_) if names.len() == 300 => break false,
            Ok(name) => names.push(name.trim_start_matches("./").to_owned()),
            Err(end) => break end == mpsc::RecvTimeoutError::Disconnected,
        }
        // The folder itself has no name in there
        names.pop_if(|name| name.is_empty());
    };
    let _ = child.kill();
    let _ = child.wait();
    Ok(json!({ "names": names, "whole": whole }))
}

#[cfg(test)]
mod tests;
