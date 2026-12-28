//! Small pictures of videos, documents and songs, the programs a file can be opened with, and what the snapshots of the
//! home still have.

use crate::{change::free_name, entry, home, names::as_text, order, plain, run, trash};
use serde_json::{Value, json};
use std::{
    collections::HashSet,
    ffi::OsString,
    fs,
    hash::{DefaultHasher, Hash, Hasher},
    io::{self, BufRead, BufReader, Read, Write},
    os::unix::{fs::MetadataExt, process::CommandExt},
    path::{Path, PathBuf},
    process::{Command, Stdio},
    sync::{Condvar, Mutex},
    thread,
    time::{Duration, SystemTime},
};
use wl_clipboard_rs::copy::{MimeSource, MimeType, Options, PreparedCopy, Source};

type Answer = Result<Value, String>;

/// No more than three are drawn at once, else a folder of films would take the whole machine
static DRAWN: (Mutex<u8>, Condvar) = (Mutex::new(0), Condvar::new());

struct Turn;

impl Turn {
    fn take() -> Self {
        let mut now = DRAWN
            .1
            .wait_while(DRAWN.0.lock().unwrap(), |n| *n >= 3)
            .unwrap();
        *now += 1;
        Self
    }
}

impl Drop for Turn {
    fn drop(&mut self) {
        *DRAWN.0.lock().unwrap() -= 1;
        DRAWN.1.notify_one();
    }
}

fn cache() -> PathBuf {
    std::env::var_os("XDG_CACHE_HOME")
        .map_or_else(|| home().join(".cache"), PathBuf::from)
        .join("strix-files")
}

/// Takes the small pictures nobody looked at for three months out of the cache of this program
pub fn tidy() {
    let old = SystemTime::now() - Duration::from_secs(90 * 86_400);
    for item in fs::read_dir(cache()).into_iter().flatten().flatten() {
        let ours = item.path().extension().is_some_and(|e| e == "png");
        if ours
            && item
                .metadata()
                .and_then(|m| m.modified())
                .is_ok_and(|t| t < old)
        {
            let _ = fs::remove_file(item.path());
        }
    }
}

pub fn thumb(path: &Path, kind: &str) -> Answer {
    let meta = fs::metadata(path).map_err(|e| plain(&e, path))?;
    let mut hash = DefaultHasher::new();
    (path, meta.len(), meta.modified().ok()).hash(&mut hash);
    let there = cache().join(format!("{:016x}.png", hash.finish()));
    if let Ok(held) = fs::metadata(&there) {
        let _ = fs::File::open(&there).and_then(|f| f.set_modified(SystemTime::now()));
        // An empty one says that none could be drawn the last time
        return Ok(if held.len() > 0 {
            json!(there)
        } else {
            Value::Null
        });
    }
    fs::create_dir_all(cache()).map_err(|e| plain(&e, &cache()))?;
    let _turn = Turn::take();
    let words = |list: &[&str]| list.iter().map(OsString::from).collect::<Vec<_>>();
    // Drawn under another name first, so that nobody sees half a picture
    let part = there.with_extension("part.png");
    let drawn = if kind == "pdf" {
        let mut args = words(&[
            "-png",
            "-singlefile",
            "-f",
            "1",
            "-l",
            "1",
            "-scale-to",
            "1400",
        ]);
        // It puts the .png behind the name itself
        args.extend([path.into(), there.with_extension("part").into()]);
        run("pdftoppm", &args, 20)
    } else {
        let mut args = words(&["-s", "720", "-c", "png", "-m", "-i"]);
        args.extend([path.into(), "-o".into(), (&part).into()]);
        run("ffmpegthumbnailer", &args, 20)
    };
    if drawn.is_ok() && fs::metadata(&part).is_ok_and(|m| m.len() > 0) {
        fs::rename(&part, &there).map_err(|e| plain(&e, &there))?;
        return Ok(json!(there));
    }
    let _ = fs::write(&there, "");
    Ok(Value::Null)
}

/// The programs that open such a file, the usual one first
pub fn apps(path: &Path) -> Answer {
    let info = run(
        "gio",
        &[
            "info".into(),
            "-a".into(),
            "standard::content-type".into(),
            OsString::from(path),
        ],
        5,
    )?;
    let kind = info
        .lines()
        .find_map(|l| l.trim().strip_prefix("standard::content-type: "));
    let kind = kind.unwrap_or("application/octet-stream").to_owned();
    let told = run("gio", &["mime".into(), OsString::from(&kind)], 5).unwrap_or_default();
    let mut seen = HashSet::new();
    let ids = told
        .split_whitespace()
        .filter(|w| w.ends_with(".desktop") && seen.insert(*w));
    let dirs = std::env::var("XDG_DATA_DIRS").unwrap_or_default();
    let roots: Vec<PathBuf> = std::iter::once(home().join(".local/share"))
        .chain(dirs.split(':').map(PathBuf::from))
        .collect();
    let found = ids.filter_map(|id| {
        let file = roots
            .iter()
            .map(|r| r.join("applications").join(id))
            .find(|f| f.is_file())?;
        let text = fs::read_to_string(&file).ok()?;
        // Its own section only: the actions below have names too
        let own = text.split("\n[").next()?;
        let says = |key: &str| own.lines().find_map(|l| l.strip_prefix(key));
        let name = says("Name=")?;
        // `gio launch` knows only the terminals of others
        let words = (says("Terminal=") == Some("true"))
            .then(|| words(says("Exec=").unwrap_or_default(), name, path));
        Some(json!({ "name": name, "file": file, "words": words }))
    });
    Ok(json!({ "kind": kind, "apps": found.collect::<Vec<_>>() }))
}

/// The `Exec` line of a desktop entry as the words of a command, with the file in it
pub fn words(exec: &str, name: &str, path: &Path) -> Vec<String> {
    let mut all: Vec<String> = Vec::new();
    let (mut open, mut quoted) = (false, false);
    let mut signs = exec.chars();
    while let Some(sign) = signs.next() {
        if sign == ' ' && !quoted {
            open = false;
            continue;
        }
        if !open {
            all.push(String::new());
            open = true;
        }
        let Some(word) = all.last_mut() else { break };
        match sign {
            '"' => quoted = !quoted,
            '\\' if quoted => word.extend(signs.next()),
            '%' => match signs.next() {
                Some('f' | 'F' | 'u' | 'U') => word.push_str(&path.to_string_lossy()),
                Some('c') => word.push_str(name),
                Some('%') => word.push('%'),
                _ => {}
            },
            _ => word.push(sign),
        }
    }
    all.retain(|w| !w.is_empty());
    all
}

/// The endings of kinds of files (`image/png`, `image/*`), for programs that ask for files by their kind. None where one
/// of the kinds has no ending: then every file has to be shown
pub fn globs(mimes: &[PathBuf]) -> Answer {
    let dirs = std::env::var("XDG_DATA_DIRS").unwrap_or_default();
    let roots =
        std::iter::once(home().join(".local/share")).chain(dirs.split(':').map(PathBuf::from));
    let text: String = roots
        .filter_map(|r| fs::read_to_string(r.join("mime/globs2")).ok())
        .collect();
    let known: Vec<(&str, &str)> = text
        .lines()
        .filter(|l| !l.starts_with('#'))
        .filter_map(|l| l.split_once(':')?.1.split_once(':'))
        .map(|(kind, glob)| (kind, glob.split(':').next().unwrap_or(glob)))
        .collect();
    let mut found = Vec::new();
    for mime in mimes.iter().filter_map(|m| m.to_str()) {
        let family = mime.strip_suffix('*');
        let before = found.len();
        found.extend(
            known
                .iter()
                .filter(|(k, _)| family.map_or(*k == mime, |f| k.starts_with(f)))
                .map(|(_, g)| *g),
        );
        if found.len() == before {
            return Ok(Value::Null);
        }
    }
    found.sort_unstable();
    found.dedup();
    Ok(json!(found))
}

/// Files in the clipboard, and how programs say there that they were cut: those of GNOME write it over the list, those
/// of KDE beside it
const FILES: &str = "text/uri-list";
const GNOME: &str = "x-special/gnome-copied-files";
const KDE: &str = "application/x-kde-cutselection";

/// Files that lie in the clipboard, of whatever program, or the kind of a picture in it
pub fn clip() -> Answer {
    let kinds = run("wl-paste", &["--list-types"], 3).unwrap_or_default();
    let has = |kind: &str| kinds.lines().any(|l| l == kind);
    let read = |kind| run("wl-paste", &["--no-newline", "--type", kind], 3).unwrap_or_default();
    let from = [GNOME, FILES].into_iter().find(|k| has(k));
    let text = from.map(read).unwrap_or_default();
    let paths = read_uris(&text);
    if !paths.is_empty() {
        let cut = from == Some(GNOME) && text.starts_with("cut")
            || has(KDE) && read(KDE).starts_with('1');
        return Ok(json!({ "paths": paths, "cut": cut }));
    }
    let image = ["image/png", "image/jpeg", "image/webp"]
        .into_iter()
        .find(|k| has(k));
    Ok(json!({ "image": image, "empty": kinds.is_empty() }))
}

/// Puts files into the clipboard. They are offered by a process of its own, for they outlive the window
pub fn hold(urls: &Value, cut: bool) -> Answer {
    let lines = urls.as_array().into_iter().flatten();
    let text = std::iter::once(if cut { "cut" } else { "copy" })
        .chain(lines.filter_map(Value::as_str))
        .collect::<Vec<_>>()
        .join("\n");
    let said = || -> io::Result<String> {
        let mut child = Command::new(std::env::current_exe()?)
            .arg("offer")
            // It must not hold on to a stick the window was started from
            .current_dir("/")
            .process_group(0)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()?;
        let (to, from) = (child.stdin.take(), child.stdout.take());
        thread::spawn(move || child.wait());
        if let Some(mut to) = to {
            to.write_all(text.as_bytes())?;
        }
        let mut line = String::new();
        if let Some(from) = from {
            BufReader::new(from).read_line(&mut line)?;
        }
        Ok(line.trim_end().to_owned())
    };
    match said() {
        Ok(line) if line == HELD => Ok(Value::Null),
        Ok(line) => Err(format!("The clipboard did not take it: {line}")),
        Err(e) => Err(format!("The clipboard did not take it: {e}")),
    }
}

const HELD: &str = "held";

/// The process `hold` starts: it offers what it is given until something else is copied
pub fn offer() {
    let take = || -> Result<PreparedCopy, Box<dyn std::error::Error>> {
        let mut text = String::new();
        io::stdin().read_to_string(&mut text)?;
        let mut options = Options::new();
        options.foreground(true);
        let kinds = kinds(&text)
            .into_iter()
            .map(|(kind, content)| MimeSource {
                source: Source::Bytes(content.into_bytes().into()),
                mime_type: MimeType::Specific(kind.to_owned()),
            })
            .collect();
        Ok(options.prepare_copy_multi(kinds)?)
    };
    match take() {
        Ok(held) => {
            println!("{HELD}");
            let _ = held.serve();
        }
        Err(e) => println!("{e}"),
    }
}

/// The same files for every program. The list comes first: it is also what a field for text gets
fn kinds(text: &str) -> [(&'static str, String); 3] {
    let (how, urls) = text.split_once('\n').unwrap_or((text, ""));
    let cut = if how == "cut" { "1" } else { "0" };
    [
        (FILES, urls.replace('\n', "\r\n")),
        (GNOME, text.to_owned()),
        (KDE, cut.to_owned()),
    ]
}

/// Empties the clipboard, if these files are still what lies in it
pub fn let_go(paths: &Value) -> Answer {
    if clip()?["paths"] == *paths {
        run("wl-copy", &["--clear"], 3)?;
    }
    Ok(Value::Null)
}

fn read_uris(text: &str) -> Vec<String> {
    let paths = text
        .lines()
        .filter_map(|l| l.trim().strip_prefix("file://"));
    paths
        .map(trash::unescaped)
        .filter(|p| p.starts_with('/'))
        .collect()
}

/// Puts the picture of the clipboard into a file of its own
pub fn paste(folder: &Path, kind: &str) -> Answer {
    let end = kind
        .strip_prefix("image/")
        .filter(|e| ["png", "jpeg", "webp"].contains(e))
        .ok_or("That is no picture")?;
    let out = Command::new("wl-paste").args(["--type", kind]).output();
    let out = out.map_err(|e| format!("wl-paste could not be started: {e}"))?;
    if !out.status.success() || out.stdout.is_empty() {
        return Err("The picture is not there any more".to_owned());
    }
    let place = free_name(folder, &format!("Picture.{end}"));
    let mut file = fs::File::options()
        .write(true)
        .create_new(true)
        .open(&place)
        .map_err(|e| plain(&e, &place))?;
    file.write_all(&out.stdout).map_err(|e| plain(&e, &place))?;
    Ok(json!(as_text(place)))
}

const KEPT: &str = "/home/.snapshots";

/// What the snapshots have of a file: every version that differs from the one after it, newest first
pub fn versions(path: &Path) -> Answer {
    let Ok(rest) = path.strip_prefix("/home") else {
        return Ok(json!([]));
    };
    let now = fs::metadata(path).ok().map(|m| (m.mtime(), m.len()));
    let mut found: Vec<(i64, u64, PathBuf)> = Vec::new();
    for dir in fs::read_dir(KEPT).into_iter().flatten().flatten() {
        let there = dir.path().join("snapshot").join(rest);
        let Ok(meta) = fs::metadata(&there) else {
            continue;
        };
        if meta.is_file() && Some((meta.mtime(), meta.len())) != now {
            found.push((meta.mtime(), meta.len(), there));
        }
    }
    found.sort_unstable_by_key(|v| std::cmp::Reverse((v.0, v.1)));
    found.dedup_by_key(|v| (v.0, v.1));
    Ok(found
        .into_iter()
        .map(|(time, size, path)| json!({ "time": time, "size": size, "path": as_text(path) }))
        .collect())
}

/// What was in this folder and is not any more, each thing as it was seen last
pub fn lost(path: &Path) -> Answer {
    let Ok(rest) = path.strip_prefix("/home") else {
        return Ok(json!([]));
    };
    let mut dirs: Vec<(u32, PathBuf)> = fs::read_dir(KEPT)
        .into_iter()
        .flatten()
        .flatten()
        .filter_map(|d| Some((d.file_name().to_str()?.parse().ok()?, d.path())))
        .collect();
    dirs.sort_unstable_by_key(|d| std::cmp::Reverse(d.0));
    let now = fs::read_dir(path).map_err(|e| plain(&e, path))?;
    let mut seen: HashSet<OsString> = now.flatten().map(|e| e.file_name()).collect();
    let mut out = Vec::new();
    for (_, dir) in dirs {
        // When it was still there: the moment of the snapshot
        let when = fs::metadata(&dir).map_or(0, |m| m.mtime());
        for item in fs::read_dir(dir.join("snapshot").join(rest))
            .into_iter()
            .flatten()
            .flatten()
        {
            if seen.insert(item.file_name()) {
                out.extend(entry(&item.path()).map(|mut found| {
                    found["seen"] = json!(when);
                    found
                }));
            }
        }
    }
    order::by_name(&mut out);
    Ok(Value::Array(out))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn files_of_other_programs_are_read() {
        assert_eq!(
            read_uris("cut\nfile:///home/me/%C3%BCber%20uns.md\nhttps://example.org/a\r\n"),
            ["/home/me/über uns.md"]
        );
    }

    #[test]
    fn every_program_hears_that_files_were_cut() {
        let said = kinds("cut\nfile:///a/%C3%BC.md\nfile:///b");
        assert_eq!(said[0].1, "file:///a/%C3%BC.md\r\nfile:///b");
        assert_eq!(said[1].1, "cut\nfile:///a/%C3%BC.md\nfile:///b");
        assert_eq!(said[2].1, "1");
        assert_eq!(kinds("copy\nfile:///b")[2].1, "0");
        for (_, text) in &said[..2] {
            assert_eq!(read_uris(text), ["/a/ü.md", "/b"]);
        }
    }
}
