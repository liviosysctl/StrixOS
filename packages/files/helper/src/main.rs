//! The helper of the window Files. It reads one request per line, `{"id":1,"do":"list","path":"/home/me"}`, and answers
//! with one line of the same id. Longer work reports in between with lines that have an `ev` in place of the id.
//!
//! Two rules hold for everything in here: nothing is ever written over, and nothing is deleted without the person having
//! been asked (it goes to the trash, from where it can come back).

mod archive;
mod change;
mod extras;
mod half;
mod life;
mod names;
mod order;
mod places;
mod trash;

use life::say;
use names::{as_text, from_text};
use serde_json::{Map, Value, json};
use std::{
    collections::HashMap,
    ffi::OsStr,
    fs, io,
    io::{BufRead, Read},
    os::unix::fs::MetadataExt,
    panic::{AssertUnwindSafe, catch_unwind},
    path::{Path, PathBuf},
    process::{Command, Stdio},
    sync::{
        Arc, Mutex,
        atomic::{AtomicU64, Ordering},
    },
    thread,
    time::{Duration, Instant, UNIX_EPOCH},
};

type Answer = Result<Value, String>;

/// What is shared between the requests
#[derive(Default)]
struct Shared {
    /// The newest search and the newest measuring of each pane; older ones stop when they see a newer number
    turns: Mutex<HashMap<String, Arc<AtomicU64>>>,
    /// The folder each pane shows, and when that folder changed last
    watched: Mutex<HashMap<String, (PathBuf, i128)>>,
}

impl Shared {
    fn turn(&self, name: &str) -> (Arc<AtomicU64>, u64) {
        let counter = self
            .turns
            .lock()
            .unwrap()
            .entry(name.to_owned())
            .or_default()
            .clone();
        let mine = counter.fetch_add(1, Ordering::SeqCst) + 1;
        (counter, mine)
    }
}

fn main() {
    life::split();
    life::guard().expect("no pipe is left for the word to stop");
    let shared = Arc::new(Shared::default());
    let watcher = shared.clone();
    thread::spawn(extras::tidy);
    thread::spawn(move || watch(&watcher));
    for line in io::stdin().lock().lines() {
        let Ok(line) = line else { break };
        let Ok(ask) = serde_json::from_str::<Value>(&line) else {
            continue;
        };
        let shared = shared.clone();
        // Counted before the next line is read: the window may be gone by then
        let work = life::Work::of(&ask);
        thread::spawn(move || {
            let id = ask["id"].clone();
            // Whoever asks waits: there is an answer also where something went wrong that nobody thought of
            let said = catch_unwind(AssertUnwindSafe(|| answer(&ask, &shared)));
            let said = said.unwrap_or_else(|_| Err("Something went wrong with that".to_owned()));
            let heard = match &said {
                Ok(value) => say(&json!({ "id": id, "ok": value })),
                Err(error) => say(&json!({ "id": id, "error": error })),
            };
            if !heard && !life::ending() && work.is_some() {
                if let Some((title, line)) = life::news(&ask, &said) {
                    life::tell(&title, &line);
                }
            }
            drop(work);
        });
    }
    life::finish();
}

fn answer(ask: &Value, shared: &Shared) -> Answer {
    let path = || {
        ask["path"]
            .as_str()
            .map(from_text)
            .ok_or_else(|| "No path was given".to_owned())
    };
    let many = |name: &str| -> Vec<PathBuf> {
        ask[name]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(Value::as_str)
            .map(from_text)
            .collect()
    };
    let word = |name: &str| ask[name].as_str().unwrap_or_default();
    let items = || ask["items"].as_array().map_or(&[][..], Vec::as_slice);
    match word("do") {
        "list" => list(&path()?, ask["pane"].as_str(), shared),
        "git" => git(&path()?),
        "sizes" => sizes(&path()?, word("pane"), shared),
        "find" => find(&path()?, word("words"), ask["inside"] == true, shared),
        "read" => read(&path()?),
        "facts" => facts(&path()?),
        "entries" => Ok(many("paths").iter().filter_map(|p| entry(p)).collect()),
        "versions" => extras::versions(&path()?),
        "lost" => extras::lost(&path()?),
        "thumb" => extras::thumb(&path()?, word("kind")),
        "apps" => extras::apps(&path()?),
        "places" => places::places(),
        "mount" => places::mount(word("uri"), word("user"), word("password")),
        "eject" => places::eject(&path()?),
        "mkdir" => change::mkdir(&path()?, word("name")),
        "touch" => change::touch(&path()?, word("name")),
        "rename" => {
            let to = ask["to"]
                .as_str()
                .map(from_text)
                .ok_or("No new name was given")?;
            change::rename(&path()?, &to).map(|()| json!(as_text(to)))
        }
        "taken" => change::taken(&many("from"), &path()?),
        "copy" => change::copy(&many("from"), &path()?, word("job"), word("how")),
        "move" => change::shift(&many("from"), &path()?, word("job"), word("how")),
        "back" => {
            let count = change::back(items(), word("job"));
            // What had been replaced comes back in the same go, or the window could be closed in between. Where something
            // could not leave, the old one waits in the trash
            let gone: Vec<Value> = ask["gone"]
                .as_array()
                .into_iter()
                .flatten()
                .filter(|item| {
                    count.is_ok()
                        || item["from"]
                            .as_str()
                            .is_some_and(|was| std::fs::symlink_metadata(from_text(was)).is_err())
                })
                .cloned()
                .collect();
            let old = trash::restore(&gone)?;
            match old["error"].as_str() {
                Some(error) => count.and_then(|_| Err(error.to_owned())),
                None => count,
            }
        }
        "clip" => extras::clip(),
        "paste" => extras::paste(&path()?, word("kind")),
        "globs" => extras::globs(&many("mimes")),
        "unpack" => archive::unpack(&path()?, word("job"), word("password")),
        "pack" => archive::pack(&many("from"), word("name"), word("job")),
        "inside" => archive::inside(&path()?),
        "stop" => {
            change::stop(word("job"));
            Ok(Value::Null)
        }
        "trash" => trash::trash(&many("from")),
        "trashed" => trash::trashed(),
        "restore" => trash::restore(items()),
        "erase" => trash::erase(&many("from"), items()),
        other => Err(format!("Unknown request: {other}")),
    }
}

fn home() -> PathBuf {
    std::env::var_os("HOME").map_or_else(|| PathBuf::from("/"), PathBuf::from)
}

/// What a program says, if it is done in `seconds` and content with it
fn run<S: AsRef<OsStr>>(program: &str, args: &[S], seconds: u32) -> Result<String, String> {
    let out = Command::new("timeout")
        .arg(seconds.to_string())
        .arg(program)
        .args(args)
        .env("LC_ALL", "C.UTF-8")
        .stdin(Stdio::null())
        .output()
        .map_err(|e| format!("{program} could not be started: {e}"))?;
    if out.status.success() {
        return Ok(String::from_utf8_lossy(&out.stdout).into_owned());
    }
    Err(last_words(&String::from_utf8_lossy(&out.stderr), program))
}

fn last_words(text: &str, program: &str) -> String {
    let line = text
        .lines()
        .map(str::trim)
        .rfind(|l| !l.is_empty() && !l.ends_with("Error exit delayed from previous errors."));
    line.map_or_else(
        || format!("{program} did not get it done"),
        |l| l.trim_start_matches(&format!("{program}: ")).to_owned(),
    )
}

/// A program that may take long and can be stopped
fn run_job<S: AsRef<OsStr>>(program: &str, args: &[S], job: &str) -> Result<(), String> {
    let mut child = Command::new(program)
        .args(args)
        .env("LC_ALL", "C.UTF-8")
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|e| format!("{program} could not be started: {e}"))?;
    let errors = child.stderr.take();
    let reader = thread::spawn(move || {
        let mut text = String::new();
        for line in errors
            .map(io::BufReader::new)
            .map(BufRead::lines)
            .into_iter()
            .flatten()
            .map_while(Result::ok)
        {
            // The last words count; a flood of them is let go
            if text.len() > 20_000 {
                text.clear();
            }
            text.push_str(&line);
            text.push('\n');
        }
        text
    });
    loop {
        match child.try_wait() {
            Ok(Some(status)) => {
                let text = reader.join().unwrap_or_default();
                return if status.success() {
                    Ok(())
                } else {
                    Err(last_words(&text, program))
                };
            }
            Ok(None) if change::stopped(job) => {
                let _ = child.kill();
                let _ = child.wait();
                return Err("Stopped".to_owned());
            }
            Ok(None) => thread::sleep(Duration::from_millis(60)),
            Err(e) => return Err(format!("{program}: {e}")),
        }
    }
}

// Reading

fn plain(error: &io::Error, path: &Path) -> String {
    let name = path
        .file_name()
        .map_or_else(|| path.to_string_lossy(), |n| n.to_string_lossy());
    match error.kind() {
        io::ErrorKind::NotFound => format!("{name} is not there any more"),
        io::ErrorKind::PermissionDenied => format!("You have no right to {name}"),
        io::ErrorKind::AlreadyExists => format!("{name} exists already"),
        _ => format!("{name}: {error}"),
    }
}

fn kind(name: &str) -> &'static str {
    let lower = name.to_lowercase();
    let end = lower.rsplit_once('.').map_or("", |(_, e)| e);
    match end {
        "png" | "jpg" | "jpeg" | "webp" | "gif" | "svg" | "bmp" | "avif" | "ico" => "image",
        "mp4" | "mkv" | "webm" | "mov" | "avi" => "video",
        "mp3" | "flac" | "wav" | "ogg" | "opus" | "m4a" => "audio",
        "pdf" => "pdf",
        "zip" | "tar" | "gz" | "xz" | "zst" | "7z" | "rar" | "bz2" | "tgz" => "archive",
        "xlsx" | "ods" | "csv" => "sheet",
        "pptx" | "odp" => "slides",
        "docx" | "odt" | "rtf" => "document",
        "md" | "txt" | "log" => "text",
        "iso" | "img" | "qcow2" => "disk",
        "glb" | "gltf" | "blend" | "obj" | "stl" | "fbx" | "smd" => "model",
        "rs" | "nix" | "qml" | "js" | "mjs" | "ts" | "tsx" | "py" | "sh" | "lua" | "css"
        | "html" | "json" | "toml" | "yaml" | "yml" | "kt" | "java" | "c" | "h" | "cpp"
        | "frag" | "vert" | "glsl" | "tf" | "sql" | "xml" | "lock" | "conf" | "sieve" => "code",
        _ => "other",
    }
}

fn seconds(meta: &fs::Metadata) -> i64 {
    meta.mtime()
}

fn entry(path: &Path) -> Option<Value> {
    let own = fs::symlink_metadata(path).ok()?;
    // As it is shown: in one line
    let name = path.file_name()?.to_string_lossy();
    let name = name.replace(char::is_control, "\u{fffd}");
    let link = own.is_symlink().then(|| fs::read_link(path).ok()).flatten();
    // A link counts as what it leads to; one that leads nowhere stays a link
    let meta = fs::metadata(path).unwrap_or(own);
    let folder = meta.is_dir();
    Some(json!({
        "name": name, "path": as_text(path), "folder": folder,
        "kind": if folder { "folder" } else { kind(&name) },
        "size": if folder { Value::Null } else { json!(meta.len()) },
        "time": seconds(&meta), "link": link.map(as_text),
        "holds": folder.then(|| fs::read_dir(path).map(Iterator::count).ok()).flatten(),
    }))
}

fn stamp(path: &Path) -> i128 {
    fs::metadata(path).map_or(0, |m| {
        i128::from(m.mtime()) * 1_000_000_000 + i128::from(m.mtime_nsec())
    })
}

fn list(path: &Path, pane: Option<&str>, shared: &Shared) -> Answer {
    let when = stamp(path);
    let mut entries: Vec<Value> = fs::read_dir(path)
        .map_err(|e| plain(&e, path))?
        .flatten()
        .filter_map(|e| entry(&e.path()))
        .collect();
    order::by_name(&mut entries);
    if let Some(pane) = pane {
        shared
            .watched
            .lock()
            .unwrap()
            .insert(pane.to_owned(), (path.to_owned(), when));
    }
    Ok(
        json!({ "path": as_text(path), "entries": entries, "free": places::room(path).map(|r| r.0) }),
    )
}

/// Says when something is added to a folder in sight or goes from it
fn watch(shared: &Shared) {
    loop {
        thread::sleep(Duration::from_millis(700));
        let looked: Vec<_> = shared
            .watched
            .lock()
            .unwrap()
            .iter()
            .map(|(p, (at, was))| (p.clone(), at.clone(), *was))
            .collect();
        for (pane, path, was) in looked {
            let now = stamp(&path);
            if now == was {
                continue;
            }
            let mut watched = shared.watched.lock().unwrap();
            // The pane may show another folder by now
            if let Some(seen) = watched.get_mut(&pane).filter(|seen| seen.0 == path) {
                seen.1 = now;
                say(&json!({ "ev": "changed", "pane": pane, "path": as_text(path) }));
            }
        }
    }
}

fn git(path: &Path) -> Answer {
    let run = |args: &[&str]| {
        Command::new("git")
            .arg("-C")
            .arg(path)
            .args(["--no-optional-locks"])
            .args(args)
            .output()
            .ok()
            .filter(|o| o.status.success())
    };
    let Some(top) = run(&["rev-parse", "--show-prefix"]) else {
        return Ok(Value::Null);
    };
    let prefix = String::from_utf8_lossy(&top.stdout).trim().to_owned();
    let branch = run(&["branch", "--show-current"])
        .map(|o| String::from_utf8_lossy(&o.stdout).trim().to_owned());
    let mut marks = Map::new();
    if let Some(out) = run(&["status", "--porcelain=v1", "-z", "--no-renames", "--", "."]) {
        for line in String::from_utf8_lossy(&out.stdout)
            .split('\0')
            .filter(|l| l.len() > 3)
        {
            let (state, file) = line.split_at(3);
            let rest = file.strip_prefix(&prefix).unwrap_or(file);
            let name = rest.split('/').next().unwrap_or(rest);
            let word = if state.starts_with("??") {
                "new"
            } else {
                "changed"
            };
            // A folder with both is a changed one
            if word == "changed" || !marks.contains_key(name) {
                marks.insert(name.to_owned(), json!(word));
            }
        }
    }
    Ok(json!({ "branch": branch, "marks": marks }))
}

/// How much lies in every folder of this one, told one after the other
fn sizes(path: &Path, pane: &str, shared: &Shared) -> Answer {
    let (counter, mine) = shared.turn(&format!("sizes {pane}"));
    let until = Instant::now() + Duration::from_secs(30);
    let current = || counter.load(Ordering::SeqCst) == mine && Instant::now() < until;
    let device = fs::metadata(path).map_err(|e| plain(&e, path))?.dev();
    for dir in fs::read_dir(path).map_err(|e| plain(&e, path))?.flatten() {
        if !dir.file_type().is_ok_and(|t| t.is_dir()) || fs::read_dir(dir.path()).is_err() {
            continue;
        }
        let (mut sum, mut open) = (0u64, vec![dir.path()]);
        while let Some(next) = open.pop() {
            if !current() {
                return Ok(json!(false));
            }
            for child in fs::read_dir(&next).into_iter().flatten().flatten() {
                let Ok(meta) = child.metadata() else { continue };
                if meta.is_dir() && meta.dev() == device {
                    open.push(child.path());
                } else if meta.is_file() {
                    sum += meta.len();
                }
            }
        }
        say(&json!({ "ev": "size", "pane": pane, "path": as_text(dir.path()), "size": sum }));
    }
    Ok(json!(true))
}

/// Folders nobody looks for something in: what programs made for themselves
const PASSED: [&str; 6] = [
    "node_modules",
    "target",
    "__pycache__",
    "result",
    "dist",
    "build",
];

fn find(path: &Path, words: &str, inside: bool, shared: &Shared) -> Answer {
    let (counter, mine) = shared.turn("find");
    let words: Vec<String> = words
        .to_lowercase()
        .split_whitespace()
        .map(str::to_owned)
        .collect();
    if words.is_empty() {
        return Ok(json!({ "hits": [], "whole": true }));
    }
    let until = Instant::now() + Duration::from_secs(20);
    let mut hits = Vec::new();
    let mut open = std::collections::VecDeque::from([path.to_owned()]);
    let mut whole = true;
    while let Some(next) = open.pop_front() {
        if counter.load(Ordering::SeqCst) != mine {
            return Ok(Value::Null);
        }
        if hits.len() >= 300 || Instant::now() > until {
            whole = false;
            break;
        }
        let mut here = Vec::new();
        for child in fs::read_dir(&next).into_iter().flatten().flatten() {
            let name = child.file_name().to_string_lossy().into_owned();
            let Ok(sort) = child.file_type() else {
                continue;
            };
            if name.starts_with('.') || sort.is_dir() && PASSED.contains(&name.as_str()) {
                continue;
            }
            let lower = name.to_lowercase();
            let mut line = None;
            let named = words.iter().all(|w| lower.contains(w));
            if !named && inside && sort.is_file() && matches!(kind(&name), "code" | "text") {
                line = said(&child.path(), &words);
            }
            if named || line.is_some() {
                if let Some(mut hit) = entry(&child.path()) {
                    hit["line"] = line.map_or(
                        Value::Null,
                        |(number, text)| json!({ "number": number, "text": text }),
                    );
                    here.push(hit);
                }
            }
            if sort.is_dir() {
                open.push_back(child.path());
            }
        }
        // The nearest folder first, and what lies in one in the order of the names
        order::by_name(&mut here);
        hits.append(&mut here);
    }
    Ok(json!({ "hits": hits, "whole": whole }))
}

/// The first line of a file that has all the words
fn said(path: &Path, words: &[String]) -> Option<(usize, String)> {
    if fs::metadata(path).ok()?.len() > 2_000_000 {
        return None;
    }
    let text = fs::read_to_string(path).ok()?;
    text.lines()
        .enumerate()
        .find(|(_, line)| {
            let lower = line.to_lowercase();
            words.iter().all(|w| lower.contains(w))
        })
        .map(|(n, line)| (n + 1, line.trim().chars().take(160).collect()))
}

/// The beginning of a file as text, null where it is none
fn read(path: &Path) -> Answer {
    let mut held = Vec::new();
    fs::File::open(path)
        .and_then(|f| f.take(65_536).read_to_end(&mut held))
        .map_err(|e| plain(&e, path))?;
    if held.contains(&0) {
        return Ok(Value::Null);
    }
    let text = match std::str::from_utf8(&held) {
        Ok(text) => text,
        // Cut in the middle of a letter at the end is still text
        Err(e) if held.len() - e.valid_up_to() < 4 => {
            std::str::from_utf8(&held[..e.valid_up_to()]).unwrap_or_default()
        }
        Err(_) => return Ok(Value::Null),
    };
    Ok(json!({ "text": text, "whole": held.len() < 65_536 }))
}

/// What one wants to know about a thing beside its name
fn facts(path: &Path) -> Answer {
    let meta = fs::symlink_metadata(path).map_err(|e| plain(&e, path))?;
    let mode = meta.mode();
    let rights: String = (0..9)
        .map(|i| {
            if mode & (0o400 >> i) == 0 {
                '-'
            } else {
                ['r', 'w', 'x'][i % 3]
            }
        })
        .collect();
    let users = fs::read_to_string("/etc/passwd").unwrap_or_default();
    let owner = users.lines().find_map(|l| {
        let parts: Vec<&str> = l.split(':').collect();
        (parts.get(2)?.parse() == Ok(meta.uid())).then(|| parts[0].to_owned())
    });
    let made = meta
        .created()
        .ok()
        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
        .map(|d| d.as_secs());
    Ok(
        json!({ "rights": rights, "owner": owner.unwrap_or_else(|| meta.uid().to_string()), "made": made, "link": fs::read_link(path).ok().map(as_text) }),
    )
}

#[cfg(test)]
mod tests;
