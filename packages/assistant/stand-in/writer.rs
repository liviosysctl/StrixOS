//! How an answer comes about: steps first, then the words one after the other, then what waits for
//! a yes. Everything is told on the stream while it happens. In each talk one thing is done after
//! the other, as in the service: what comes meanwhile stands in line.

use crate::{
    hands,
    house::{House, ago, lay, message},
    script::{self, Script},
};
use serde_json::{Value, json};
use std::{
    collections::VecDeque,
    sync::Arc,
    thread,
    time::{Duration, Instant},
};

/// Something to do in a talk
pub enum Work {
    /// Livio wrote something that waits
    Read,
    /// A member writes this in a new message
    Write(String, Script),
    /// It writes this instead of what stands in that message
    Again(i64, String, Script),
    /// It paused in that message, and writes this below what stands there
    GoOn(i64, String, Script),
}

/// How the writing of a message ended
#[derive(Clone, Copy, PartialEq)]
pub enum End {
    Done,
    Stopped,
    /// Livio wrote something for this member meanwhile
    Between,
}

/// Does it now, or after what is being done in this talk
pub fn put_to_work(house: &Arc<House>, talk: &str, work: Work) {
    {
        let mut t = house.things();
        if let Some(line) = t.line.get_mut(talk) {
            line.push_back(work);
            return;
        }
        t.line.insert(talk.into(), VecDeque::from([work]));
    }
    // From now on somebody works in it, for whoever asks how the talk stands
    house.settle(talk);
    let (house, talk) = (Arc::clone(house), talk.to_string());
    thread::spawn(move || {
        while let Some(work) = next(&house, &talk) {
            match work {
                Work::Read => read(&house, &talk),
                Work::Write(who, script) => write(&house, &talk, &who, None, script),
                Work::GoOn(id, who, script) => write(&house, &talk, &who, Some(id), script),
                Work::Again(id, who, script) => {
                    if let Some(m) = house.things().message(id) {
                        lay(m, &empty());
                    }
                    write(&house, &talk, &who, Some(id), script);
                }
            }
            house.things().stopped.remove(&talk);
        }
        house.settle(&talk);
    });
}

fn next(house: &House, talk: &str) -> Option<Work> {
    let mut t = house.things();
    let work = t.line.get_mut(talk).and_then(VecDeque::pop_front);
    if work.is_none() {
        t.line.remove(talk);
    }
    work
}

/// Everyone Livio's waiting messages are for answers, and those that come in the meantime
fn read(house: &House, talk: &str) {
    let mut line: VecDeque<(String, String, bool)> = VecDeque::new();
    loop {
        for (id, text) in queued(house, talk) {
            let offered = house.things().offered.contains(&id);
            change(house, id, |m| m["state"] = json!("done"));
            for who in speakers(house, talk, &text) {
                line.retain(|l| l.0 != who);
                line.push_back((who, text.clone(), offered));
            }
        }
        if house.things().stopped.contains(talk) {
            return;
        }
        let Some((who, question, desktop)) = line.pop_front() else {
            return;
        };
        let script = script::answer(&who, &question, desktop);
        write(house, talk, &who, None, script);
    }
}

/// What Livio wrote and nobody has read yet
fn queued(house: &House, talk: &str) -> Vec<(i64, String)> {
    let t = house.things();
    let waits = |m: &&Value| m["talk"] == talk && m["state"] == "queued";
    let one = |m: &Value| Some((m["id"].as_i64()?, m["text"].as_str()?.to_string()));
    t.messages.iter().filter(waits).filter_map(one).collect()
}

/// Whether Livio wrote something for this member while it works
pub fn between(house: &House, talk: &str, who: &str) -> bool {
    let all = queued(house, talk);
    all.iter()
        .any(|(_, text)| speakers(house, talk, text).iter().any(|w| w == who))
}

/// Those named with @, in that order, else everyone in the talk
fn speakers(house: &House, talk: &str, text: &str) -> Vec<String> {
    let text = text.to_lowercase().replace('-', "");
    let mut t = house.things();
    let who: Vec<String> = t
        .talk(talk)
        .and_then(|t| t["who"].as_array().cloned())
        .unwrap_or_default()
        .iter()
        .filter_map(|w| w.as_str().map(str::to_string))
        .collect();
    let mut named: Vec<(usize, String)> = who
        .iter()
        .filter_map(|w| Some((text.find(&format!("@{w}"))?, w.clone())))
        .collect();
    named.sort();
    if named.is_empty() {
        who
    } else {
        named.into_iter().map(|n| n.1).collect()
    }
}

/// Waits, but not longer than until somebody presses stop; false when that happened
pub fn wait(house: &House, talk: &str, long: Duration) -> bool {
    let until = Instant::now() + long;
    loop {
        if house.things().stopped.contains(talk) {
            return false;
        }
        let left = until.saturating_duration_since(Instant::now());
        if left.is_zero() {
            return true;
        }
        thread::sleep(left.min(Duration::from_millis(50)));
    }
}

pub fn change(house: &House, id: i64, with: impl FnOnce(&mut Value)) {
    if let Some(m) = house.things().message(id) {
        with(m);
    }
    house.tell_message(id);
}

/// A step stands there once it is done
pub fn did(house: &House, id: i64, text: &str, took: u64, ok: bool) {
    change(house, id, |m| {
        if let Some(steps) = m["steps"].as_array_mut() {
            steps.push(json!({ "text": text, "took": took, "ok": ok }));
        }
    });
}

/// What an answer is before its first word
fn empty() -> Value {
    json!({ "text": "", "files": [], "steps": [], "took": 0, "sources": [], "asks": null,
        "decided": null, "state": "writing", "error": null, "cost": 0.0, "at": ago(0) })
}

fn new(house: &House, talk: &str, who: &str) -> i64 {
    let mut t = house.things();
    let id = t.next_id();
    let mut m = message(id, talk, who, "");
    lay(&mut m, &empty());
    t.messages.push(m);
    id
}

fn write(house: &House, talk: &str, who: &str, id: Option<i64>, script: Script) {
    let began = Instant::now();
    unanswered(house, talk, who);
    let id = id.unwrap_or_else(|| new(house, talk, who));
    house.tell_message(id);
    if house.things().is_paused(who) {
        // It stays as it is until Livio lets it go on (staff_continue)
        let left = (talk.to_string(), who.to_string(), script);
        house.things().paused.insert(id, left);
        house.settle(talk);
        return;
    }
    house.settle(talk);
    let end = work(house, talk, who, id, &script);
    let file = script
        .file
        .filter(|_| end == End::Done)
        .map(|f| keep(house, talk, who, f));
    change(house, id, |m| {
        m["took"] = json!(m["took"].as_u64().unwrap_or(0) + began.elapsed().as_millis() as u64);
        m["cost"] = json!(m["cost"].as_f64().unwrap_or(0.0) + 0.03);
        m["state"] = json!(match end {
            End::Stopped => "stopped",
            End::Done if script.fails => "failed",
            _ => "done",
        });
        if end == End::Done && script.fails {
            m["error"] = json!("The model does not answer.");
        } else if end == End::Done {
            m["sources"] = script.sources;
            m["asks"] = script.asks.unwrap_or(Value::Null);
            m["files"] = file.map_or_else(|| json!([]), |f| json!([f]));
        }
    });
    let mut t = house.things();
    if let Some(s) = t.member(who) {
        s["cost"] = json!(((s["cost"].as_f64().unwrap_or(0.0) + 0.03) * 100.0).round() / 100.0);
    }
    if let Some(talk) = t.talk(talk) {
        talk["unread"] = json!(true);
        talk["updated_at"] = json!(ago(0));
    }
    drop(t);
    house.settle(talk);
}

/// Livio wrote on instead of answering what this member asked: that is a no
fn unanswered(house: &House, talk: &str, who: &str) {
    let open: Vec<i64> = {
        let mut t = house.things();
        let asks = |m: &&mut Value| {
            m["talk"] == talk && m["who"] == who && m["asks"].is_object() && m["decided"].is_null()
        };
        let open = t.messages.iter_mut().filter(asks);
        open.filter_map(|m| {
            m["decided"] = json!("no");
            m["id"].as_i64()
        })
        .collect()
    };
    for id in open {
        house.tell_message(id);
    }
}

/// The steps, the words, and what it does on the desktop
fn work(house: &House, talk: &str, who: &str, id: i64, script: &Script) -> End {
    for (text, ms) in &script.steps {
        let long = Duration::from_millis(if house.pace.is_zero() { 0 } else { *ms });
        let went = wait(house, talk, long);
        did(house, id, text, *ms, went);
        if !went {
            return End::Stopped;
        }
        if between(house, talk, who) {
            return End::Between;
        }
    }
    if !speak(house, talk, id, &script.text) {
        return End::Stopped;
    }
    match &script.hands {
        None => End::Done,
        Some(what) => match hands::run(house, talk, who, id, what) {
            Err(end) => end,
            Ok(text) if speak(house, talk, id, &text) => End::Done,
            Ok(_) => End::Stopped,
        },
    }
}

/// Word after word, as a model writes, below what is there already
fn speak(house: &House, talk: &str, id: i64, text: &str) -> bool {
    let below = house
        .things()
        .message(id)
        .is_some_and(|m| m["text"] != "" && !text.is_empty());
    let text = format!("{}{text}", if below { "\n\n" } else { "" });
    for word in text.split_inclusive([' ', '\n']) {
        if !wait(house, talk, house.pace) {
            return false;
        }
        {
            let mut t = house.things();
            let Some(m) = t.message(id) else { return false };
            let so_far = format!("{}{word}", m["text"].as_str().unwrap_or(""));
            m["text"] = json!(so_far);
        }
        house.tell(
            "delta",
            &json!({ "talk": talk, "message": id, "text": word }),
        );
    }
    true
}

/// A file of an answer: a new one, or a new version of the one with that name in the talk
fn keep(house: &House, talk: &str, who: &str, (name, kind, text): (&str, &str, &str)) -> Value {
    let mut t = house.things();
    let there = t
        .files
        .iter()
        .position(|f| f.name == name && f.talk.as_deref() == Some(talk));
    let at = there.unwrap_or_else(|| {
        let id = t.next_id();
        t.files.push(crate::house::Stored {
            id,
            name: name.into(),
            kind: kind.into(),
            talk: Some(talk.into()),
            versions: vec![],
        });
        t.files.len() - 1
    });
    let f = &mut t.files[at];
    let version = f.versions.len() + 1;
    let note = if version == 1 {
        "First version"
    } else {
        "Wrote it again"
    };
    let what =
        json!({ "version": version, "who": who, "at": ago(0), "size": text.len(), "note": note });
    f.versions.push((what, text.as_bytes().to_vec()));
    f.shown(version)
}
