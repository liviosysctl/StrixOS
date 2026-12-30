//! The sessions of Claude Code. Which ones run it says itself (`claude agents --json --all`). The old ones are read from
//! the ends of its files, and nobody promises their form: what cannot be read there is left out.

use crate::place;
use serde_json::{Value, json};
use std::{
    fs::{self, File},
    io::{Read, Seek, SeekFrom},
    os::unix::process::CommandExt,
    path::{Path, PathBuf},
    process::{Command, Stdio},
    sync::Mutex,
    thread,
    time::{Duration, Instant, UNIX_EPOCH},
};

/// How many old ones are shown
const SHOWN: usize = 60;
/// How much of the end of a file is read
const END: u64 = 512 * 1024;

/// The ones that run. Nothing where Claude Code does not say it: then nobody knows, and none may be opened
pub fn running() -> Option<Vec<Value>> {
    let out = Command::new("claude")
        .args(["agents", "--json", "--all"])
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output()
        .ok()?;
    list(&String::from_utf8_lossy(&out.stdout)).filter(|_| out.status.success())
}

/// The list, also where a word to the person stands before it. Those that are done stand in it too, without a program
pub fn list(text: &str) -> Option<Vec<Value>> {
    let starts = text.match_indices('[').map(|(at, _)| at);
    let all: Vec<Value> = starts
        .filter(|at| *at == 0 || text[..*at].ends_with('\n'))
        .find_map(|at| serde_json::from_str(&text[at..]).ok())?;
    let lives = |r: &Value| {
        let pid = r["pid"].as_u64();
        pid.is_none_or(|p| Path::new(&format!("/proc/{p}")).exists())
            && (pid.is_some() || matches!(r["state"].as_str(), Some("working" | "blocked")))
    };
    Some(all.into_iter().filter(lives).collect())
}

/// Goes on with an old session in a terminal. It is looked anew whether it runs: two programs would write into one file
pub fn go(id: &str) -> Result<(), String> {
    static OPENED: Mutex<Vec<(String, Instant)>> = Mutex::new(Vec::new());
    // Held until the end, so a second press waits for the first one
    let mut opened = OPENED.lock().map_err(|e| e.to_string())?;
    // Until Claude Code lists it itself
    opened.retain(|(_, at)| at.elapsed() < Duration::from_secs(20));
    if opened.iter().any(|(o, _)| o == id) {
        return Err("It is being opened already".to_owned());
    }
    let running = running()
        .ok_or("Claude Code does not say which sessions run, so this one is not opened twice")?;
    if running.iter().any(|r| r["sessionId"] == id) {
        return Err("It runs already".to_owned());
    }
    let (_, file) = files()
        .into_iter()
        .find(|(_, p)| p.file_stem().is_some_and(|s| s == id))
        .ok_or("There is no such session any more")?;
    let end = part(&file, |length| length.saturating_sub(END)).unwrap_or_default();
    let folder = told(&end)["folder"].as_str().map(PathBuf::from);
    let folder = folder.ok_or("It is not known which folder it belongs to")?;
    if !folder.is_dir() {
        return Err(format!("Its folder {} is gone", folder.display()));
    }
    let mut terminal = Command::new("ghostty");
    terminal
        .arg(format!("--working-directory={}", folder.display()))
        .args(["-e", "claude", "--resume", id])
        .current_dir(&folder)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .process_group(0);
    for name in [
        "WORKSHOP_HELPER",
        "WORKSHOP_WINDOW",
        "WORKSHOP_PAGE",
        "QS_APP_ID",
    ] {
        terminal.env_remove(name);
    }
    let mut child = terminal.spawn().map_err(|e| format!("ghostty: {e}"))?;
    thread::spawn(move || child.wait());
    opened.push((id.to_owned(), Instant::now()));
    Ok(())
}

/// Newest first
fn files() -> Vec<(u64, PathBuf)> {
    let folders = fs::read_dir(place::home().join(".claude/projects"));
    let folders = folders.into_iter().flatten().flatten().map(|e| e.path());
    let mut all: Vec<(u64, PathBuf)> = folders
        .flat_map(|f| fs::read_dir(f).into_iter().flatten().flatten())
        .map(|e| e.path())
        .filter(|p| p.extension().is_some_and(|e| e == "jsonl"))
        .filter_map(|p| {
            let at = fs::metadata(&p)
                .ok()?
                .modified()
                .ok()?
                .duration_since(UNIX_EPOCH)
                .ok()?;
            Some((u64::try_from(at.as_millis()).ok()?, p))
        })
        .collect();
    all.sort_by(|a, b| b.cmp(a));
    all
}

fn part(path: &Path, from: impl Fn(u64) -> u64) -> Option<String> {
    let mut file = File::open(path).ok()?;
    let length = file.metadata().ok()?.len();
    file.seek(SeekFrom::Start(from(length))).ok()?;
    let mut bytes = Vec::new();
    file.take(END).read_to_end(&mut bytes).ok()?;
    Some(String::from_utf8_lossy(&bytes).into_owned())
}

/// What the end of a file tells: the title, the last question, the last words of the answer, folder and branch
pub fn told(end: &str) -> Value {
    let mut told = json!({});
    for line in end
        .lines()
        .rev()
        .filter_map(|l| serde_json::from_str::<Value>(l).ok())
    {
        let mut put = |name: &str, value: &Value| {
            if told[name].is_null() && value.as_str().is_some_and(|s| !s.trim().is_empty()) {
                told[name] = value.clone();
            }
        };
        put("title", &line["aiTitle"]);
        put("asked", &line["lastPrompt"]);
        put("folder", &line["cwd"]);
        put("branch", &line["gitBranch"]);
        if line["type"] == "assistant" {
            let parts = line["message"]["content"].as_array();
            let last = parts
                .into_iter()
                .flatten()
                .rev()
                .find(|p| p["type"] == "text");
            put("last", &last.map_or(Value::Null, |p| p["text"].clone()));
        }
    }
    told
}

/// A program and those it was started from: one of them has the window
fn from(pid: u64) -> Vec<u64> {
    let mut all = vec![pid];
    while let Some(up) = all
        .last()
        .and_then(|p| above(*p))
        .filter(|p| *p > 1 && all.len() < 20)
    {
        all.push(up);
    }
    all
}

fn above(pid: u64) -> Option<u64> {
    let text = fs::read_to_string(format!("/proc/{pid}/stat")).ok()?;
    // The name of the program stands in brackets and may hold anything
    text.rsplit_once(')')?
        .1
        .split_whitespace()
        .nth(1)?
        .parse()
        .ok()
}

/// What a session does: `runs`, `waits` for the person, is `open`, or is `old`
pub fn does(now: Option<&Value>) -> &'static str {
    let Some(r) = now else { return "old" };
    if r["state"] == "blocked" || r["status"] == "waiting" || !r["waitingFor"].is_null() {
        "waits"
    } else if r["status"] == "busy" || r["state"] == "working" {
        "runs"
    } else {
        "open"
    }
}

/// What a session is about, for the list: running ones with what they do
pub fn all(running: Option<&[Value]>) -> Vec<Value> {
    let live = |id: &str| running?.iter().find(|r| r["sessionId"] == id);
    let one = |(at, path): (u64, PathBuf)| {
        let id = path.file_stem()?.to_str()?.to_owned();
        let mut session = told(&part(&path, |length| length.saturating_sub(END))?);
        let now = live(&id);
        session["state"] = if running.is_some() {
            does(now)
        } else {
            "unknown"
        }
        .into();
        if session["title"].is_null() {
            session["title"] = now.map_or(Value::Null, |r| r["name"].clone());
        }
        session["id"] = id.into();
        session["at"] = at.into();
        session["from"] = now.and_then(|r| r["pid"].as_u64()).map(from).into();
        // One without a word of a person is no session anybody looks for
        (!session["title"].is_null() || !session["asked"].is_null()).then_some(session)
    };
    files().into_iter().filter_map(one).take(SHOWN).collect()
}
