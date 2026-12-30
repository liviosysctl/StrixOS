//! Speaks with the window. It says by itself what has changed, `{"ev":"runs",…}`, and answers a request,
//! `{"id":1,"do":"stop",…}`, with one line of the same id. When the window closes it ends; a run it started goes on.

use crate::{cards, fold::Outcome, place, plan::Kind, runs, said, sessions, usage};
use serde_json::{Value, json};
use std::{
    env,
    io::{self, BufRead, Write},
    os::unix::process::CommandExt,
    process::{Command, Stdio},
    thread,
    time::{Duration, Instant},
};

fn say(value: &Value) {
    let mut out = io::stdout().lock();
    if writeln!(out, "{value}").and_then(|()| out.flush()).is_err() {
        // Nobody listens any more
        std::process::exit(0);
    }
}

pub fn speak() -> Result<(), String> {
    thread::spawn(|| watch("runs", Duration::from_millis(300), the_runs));
    thread::spawn(|| watch("cards", Duration::from_millis(400), || json!(cards::all())));
    thread::spawn(|| watch("usage", Duration::from_secs(5), usage::read));
    thread::spawn(|| {
        watch("sessions", Duration::from_secs(8), || {
            json!(sessions::all(&sessions::running()))
        })
    });
    for line in io::stdin().lock().lines() {
        let line = line.map_err(|e| e.to_string())?;
        let Ok(ask) = serde_json::from_str::<Value>(&line) else {
            continue;
        };
        // A yes waits for the password, and nothing else has to wait with it
        thread::spawn(move || match answer(&ask) {
            Ok(value) => say(&json!({ "id": ask["id"], "ok": value })),
            Err(error) => say(&json!({ "id": ask["id"], "error": error })),
        });
    }
    Ok(())
}

/// Says something when it is another thing than the last time
fn watch(name: &str, every: Duration, look: impl Fn() -> Value) {
    let mut last = None;
    loop {
        let began = Instant::now();
        let now = look();
        if last.as_ref() != Some(&now) {
            say(&json!({ "ev": name, "now": now }));
            last = Some(now);
        }
        thread::sleep(every.max(began.elapsed() * 4));
    }
}

/// The newest run of each repository whole, and the last fifty with what a stroke needs
fn the_runs() -> Value {
    let all = runs::all();
    let mut whole: Vec<&runs::Past> = Vec::new();
    for run in all.iter().rev() {
        if !whole.iter().any(|r| r.head.name == run.head.name) {
            whole.push(run);
        }
    }
    let brief: Vec<Value> = all
        .iter()
        .filter_map(|r| Some(json!({ "id": r.head.id, "at": r.head.at, "name": r.head.name, "kind": r.head.kind, "end": r.end?, "result": r.result })))
        .collect();
    // The names of the steps that are still to come, from the last time a machine went through all of them
    let steps: Vec<Value> = whole
        .iter()
        .flat_map(|run| run.fields.iter().filter(|n| !n.steps.is_empty()).map(move |n| (run, n)))
        .filter_map(|(run, node)| {
            let before = all.iter().rev().filter(|r| r.head.name == run.head.name && r.result == Some(Outcome::Green));
            let last = before.flat_map(|r| &r.fields).find(|n| n.head.id == node.head.id && !n.steps.is_empty())?;
            Some(json!({ "name": run.head.name, "node": node.head.id, "steps": last.steps.iter().map(|s| &s.title).collect::<Vec<_>>() }))
        })
        .collect();
    json!({ "whole": whole, "brief": brief, "steps": steps })
}

fn answer(ask: &Value) -> Result<Value, String> {
    let word = |name: &str| ask[name].as_str().unwrap_or_default();
    match word("do") {
        "start" => start(word("name"), word("kind")),
        "stop" => stop(word("run")),
        "answer" => cards::answer(word("card"), word("word"), word("why")).map(|()| Value::Null),
        "key" => cards::key(word("card"), word("value")).map(|()| Value::Null),
        "log" => log(word("run")),
        other => Err(format!("{other}: nobody knows how")),
    }
}

/// Tests the worktree the last run of this repository was in once more
fn start(name: &str, kind: &str) -> Result<Value, String> {
    let kind = Kind::of(kind).ok_or("there is no such run")?;
    let all = runs::all();
    if all.iter().any(|r| r.head.name == name && r.end.is_none()) {
        return Err(format!("{name} is being tested already"));
    }
    let last = all
        .iter()
        .rev()
        .find(|r| r.head.name == name)
        .ok_or_else(|| format!("{name} was never tested"))?;
    let kind = serde_json::to_value(kind).map_err(|e| e.to_string())?;
    let program = env::current_exe().map_err(|e| e.to_string())?;
    let mut run = Command::new(program);
    run.args([
        "run",
        kind.as_str().unwrap_or_default(),
        &last.head.folder,
        "--again",
    ]);
    run.stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    // SAFETY: setsid may be called between fork and exec. Without the window's session the run outlives it
    unsafe {
        run.pre_exec(|| {
            if libc::setsid() < 0 {
                Err(io::Error::last_os_error())
            } else {
                Ok(())
            }
        })
    };
    let mut child = run.spawn().map_err(|e| e.to_string())?;
    thread::spawn(move || child.wait());
    Ok(Value::Null)
}

fn stop(id: &str) -> Result<Value, String> {
    let path = place::plain(id)
        .then(|| runs::path(id))
        .ok_or("there is no such run")?
        .map_err(|e| e.to_string())?;
    let run = runs::read(&path).ok_or("there is no such run")?;
    // Only while its program holds the file is the number still its own
    if !runs::at_work(&path) {
        return Err("it has ended already".to_owned());
    }
    let pid = i32::try_from(run.head.pid).map_err(|e| e.to_string())?;
    // SAFETY: plain call
    if pid > 1 && unsafe { libc::kill(pid, libc::SIGTERM) } == 0 {
        Ok(Value::Null)
    } else {
        Err("it could not be stopped".to_owned())
    }
}

/// The end of what the programs of a run wrote
fn log(id: &str) -> Result<Value, String> {
    let path = place::plain(id)
        .then(|| runs::path(id))
        .ok_or("there is no such run")?
        .map_err(|e| e.to_string())?;
    let bytes = std::fs::read(path.with_extension("log")).map_err(|e| e.to_string())?;
    let text = String::from_utf8_lossy(&bytes[bytes.len().saturating_sub(200_000)..]).into_owned();
    let lines: Vec<&str> = text
        .lines()
        .filter(|l| !l.trim().is_empty() && !l.contains(said::MARK))
        .collect();
    Ok(json!(lines[lines.len().saturating_sub(400)..]))
}
