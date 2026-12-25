//! How an answer comes about: steps first, then the words one after the other, then what waits for
//! a yes. Everything is told on the stream while it happens.

use crate::{
    house::{House, ago, message},
    http::Reply,
    script::{self, Script},
};
use serde_json::{Value, json};
use std::{
    sync::Arc,
    thread,
    time::{Duration, Instant},
};

/// Answers a message of Livio's, and then those that came in the meantime
pub fn answer(house: &Arc<House>, talk: &str, asked: i64) {
    let (house, talk) = (Arc::clone(house), talk.to_string());
    {
        let mut t = house.things();
        t.busy.insert(talk.clone());
        t.stopped.remove(&talk);
    }
    house.settle(&talk);
    thread::spawn(move || {
        let mut next = Some(asked);
        while let Some(m) = next {
            for who in speakers(&house, &talk, m) {
                let question = text_of(&house, m);
                write(&house, &talk, &who, script::answer(&who, &question));
            }
            next = queued(&house, &talk);
        }
        house.things().busy.remove(&talk);
        house.settle(&talk);
    });
}

fn text_of(house: &House, m: i64) -> String {
    let mut t = house.things();
    let text = t.message(m).and_then(|m| m["text"].as_str());
    text.unwrap_or("").to_string()
}

/// The next message that waits for its turn; it is read now
fn queued(house: &House, talk: &str) -> Option<i64> {
    let id = {
        let mut t = house.things();
        t.stopped.remove(talk);
        let m = t
            .messages
            .iter_mut()
            .find(|m| m["talk"] == talk && m["state"] == "queued")?;
        m["state"] = json!("done");
        m["id"].as_i64()?
    };
    house.tell_message(id);
    Some(id)
}

/// Those named with @, in that order, else everyone in the talk
fn speakers(house: &House, talk: &str, m: i64) -> Vec<String> {
    let text = text_of(house, m).to_lowercase();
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
fn wait(house: &House, talk: &str, long: Duration) -> bool {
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

fn change(house: &House, id: i64, with: impl FnOnce(&mut Value)) {
    if let Some(m) = house.things().message(id) {
        with(m);
    }
    house.tell_message(id);
}

fn write(house: &House, talk: &str, who: &str, script: Script) {
    let began = Instant::now();
    let id = {
        let mut t = house.things();
        let id = t.next_id();
        let mut m = message(id, talk, who, "");
        m["state"] = json!("writing");
        t.messages.push(m);
        id
    };
    house.tell_message(id);
    let went = work(house, talk, id, &script);
    let file = script
        .file
        .filter(|_| went)
        .map(|f| keep(house, talk, who, f));
    change(house, id, |m| {
        m["took"] = json!(began.elapsed().as_millis() as u64);
        m["cost"] = json!(0.03);
        m["at"] = json!(ago(0));
        if !went {
            m["state"] = json!("stopped");
        } else if script.fails {
            m["state"] = json!("failed");
            m["error"] = json!("The model does not answer");
        } else {
            m["state"] = json!("done");
            m["sources"] = script.sources;
            m["asks"] = script.asks.unwrap_or(Value::Null);
            m["files"] = file.map_or_else(|| json!([]), |f| json!([f]));
        }
    });
    if let Some(s) = house.things().member(who) {
        s["cost"] = json!(((s["cost"].as_f64().unwrap_or(0.0) + 0.03) * 100.0).round() / 100.0);
    }
}

/// The steps and the words; false when it was stopped
fn work(house: &House, talk: &str, id: i64, script: &Script) -> bool {
    let quick = house.pace.is_zero();
    for (i, (text, ms)) in script.steps.iter().enumerate() {
        // Without a time it still runs
        change(house, id, |m| {
            if let Some(steps) = m["steps"].as_array_mut() {
                steps.push(json!({ "text": text, "took": null, "ok": null }));
            }
        });
        let long = Duration::from_millis(if quick { 0 } else { *ms });
        let went = wait(house, talk, long);
        change(house, id, |m| {
            m["steps"][i]["took"] = json!(ms);
            m["steps"][i]["ok"] = json!(went);
        });
        if !went {
            return false;
        }
    }
    speak(house, talk, id, &script.text)
}

/// Word after word, as a model writes
fn speak(house: &House, talk: &str, id: i64, text: &str) -> bool {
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

/// Livio's yes or no, with what the desktop did for it
pub fn decide(house: &Arc<House>, talk: &str, said: &Value) -> Reply {
    let yes = said["approve"] == true;
    let id = said["message"].as_i64().unwrap_or(0);
    let asked = {
        let mut t = house.things();
        let m = t.message(id);
        let Some(m) = m.filter(|m| m["asks"].is_object() && m["decided"].is_null()) else {
            return Reply::error(404, "Nothing waits for a yes there");
        };
        m["decided"] = json!(if yes { "yes" } else { "no" });
        t.busy.insert(talk.to_string());
        t.message(id).map(|m| m.clone()).unwrap_or(Value::Null)
    };
    eprintln!("decided {id}: {} {}", asked["decided"], said["results"]);
    house.tell("message", &asked);
    house.settle(talk);
    let who = asked["who"].as_str().unwrap_or("glados").to_string();
    let (house, talk, results) = (Arc::clone(house), talk.to_string(), said["results"].clone());
    thread::spawn(move || {
        if asked["asks"]["calls"][0]["granted"] == true
            || (yes && asked["asks"]["calls"][0]["tool"] == "desktop_task")
        {
            task(&house, &talk, &who, &asked);
        } else {
            let looked = asked["asks"]["calls"][0]["tool"] == "desktop_look";
            let text = match (yes, looked) {
                (true, true) => seen(&results["call_1"]),
                (true, false) => "Done. That was all of it.".into(),
                (false, _) => "Then it stays as it is.".into(),
            };
            write(
                &house,
                &talk,
                &who,
                Script {
                    text,
                    sources: json!([]),
                    ..Script::default()
                },
            );
        }
        if queued(&house, &talk).is_none() {
            house.things().busy.remove(&talk);
        }
        house.settle(&talk);
    });
    Reply::Json(202, Value::Null)
}

fn seen(result: &Value) -> String {
    let windows = result
        .as_str()
        .and_then(|r| serde_json::from_str::<Value>(r).ok())
        .and_then(|r| r["windows"].as_array().map(Vec::len));
    match windows {
        Some(n) => format!("There are {n} windows open."),
        None => format!("I could not see it: {result}"),
    }
}

/// The next round of a task on the desktop; the question it stands in is the message's own
fn task(house: &House, talk: &str, who: &str, asked: &Value) {
    let rounds = script::rounds();
    let done = rounds
        .iter()
        .position(|r| r["calls"][0]["id"] == asked["asks"]["calls"][0]["id"])
        .map_or(0, |i| i + 1);
    let Some(next) = rounds.get(done) else {
        write(
            house,
            talk,
            who,
            Script {
                text: "The form is filled in. Sending it is yours.".into(),
                sources: json!([]),
                ..Script::default()
            },
        );
        return;
    };
    let id = {
        let mut t = house.things();
        let id = t.next_id();
        let mut m = message(id, talk, who, "");
        m["asks"] = next.clone();
        m["state"] = json!("writing");
        t.messages.push(m);
        id
    };
    house.tell_message(id);
}
