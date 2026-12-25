//! What Livio does with a talk: write, change a message, have an answer written once more, stop,
//! say yes or no, and let a member go on that paused at its limit.

use crate::{
    hands::Hands,
    house::{House, message},
    http::Reply,
    script::{self, Script},
    writer::{Work, put_to_work},
};
use serde_json::{Value, json};
use std::sync::Arc;

const NO_TALK: &str = "there is no such talk";
const NO_MESSAGE: &str = "there is no such message";

pub fn say(house: &Arc<House>, id: &str, asked: &Value) -> Reply {
    let text = asked["text"].as_str().unwrap_or("").trim().to_string();
    let list = |k: &str| asked[k].as_array().cloned().unwrap_or_default();
    let (files, passages) = (list("files"), list("passages"));
    let mut t = house.things();
    if t.talk(id).is_none() {
        return Reply::error(404, NO_TALK);
    }
    if text.is_empty() && files.is_empty() && passages.is_empty() {
        return Reply::error(400, "the message is empty");
    }
    let mut taken = vec![];
    for f in &files {
        let Some(f) = f.as_i64().and_then(|f| t.file(f)) else {
            return Reply::error(404, "one of the files is not there");
        };
        f.talk = Some(id.to_string());
        taken.push(f.shown(f.versions.len()));
    }
    let mut one = message(t.next_id(), id, "me", &text);
    one["state"] = json!("queued");
    one["passages"] = passages
        .iter()
        .map(|p| json!({ "message": p["message"], "file": p["file"], "quote": p["quote"], "note": p["note"] }))
        .collect();
    one["files"] = json!(taken);
    if asked["desktop"] == true {
        t.offered.extend(one["id"].as_i64());
    }
    t.messages.push(one.clone());
    if let Some(talk) = t.talk(id)
        && talk["title"] == ""
    {
        talk["title"] = json!(text.chars().take(60).collect::<String>());
    }
    drop(t);
    house.tell("message", &one);
    put_to_work(house, id, Work::Read);
    Reply::Json(202, one)
}

/// What came after a message goes; gives who had answered it besides
fn take_back(house: &House, id: &str, m: i64) -> Vec<String> {
    let mut t = house.things();
    let later = |x: &Value| x["talk"] == id && x["id"].as_i64() > Some(m);
    let gone: Vec<Value> = t.messages.iter().filter(|x| later(x)).cloned().collect();
    t.messages.retain(|x| !later(x));
    drop(t);
    for g in &gone {
        house.tell("gone", &json!({ "talk": id, "message": g["id"] }));
    }
    gone.iter()
        .map_while(|g| g["who"].as_str().filter(|w| *w != "me"))
        .map(str::to_string)
        .collect()
}

/// A message of Livio's says something else now, and is answered anew
pub fn change(house: &Arc<House>, id: &str, m: Option<i64>, text: &str) -> Reply {
    let Some(m) = m.filter(|m| house.things().message(*m).is_some()) else {
        return Reply::error(404, NO_MESSAGE);
    };
    halt(house, id);
    take_back(house, id, m);
    let changed = house.things().message(m).map(|one| {
        one["text"] = json!(text);
        one["state"] = json!("queued");
        one.clone()
    });
    house.tell_message(m);
    put_to_work(house, id, Work::Read);
    Reply::Json(202, changed.unwrap_or(Value::Null))
}

/// An answer is written once more, under its number; who answered beside it does so again
pub fn again(house: &Arc<House>, id: &str, m: Option<i64>) -> Reply {
    let (who, question) = {
        let t = house.things();
        let of = |x: &&Value| x["talk"] == id && x["id"].as_i64() <= m;
        let mut before = t.messages.iter().filter(of).rev();
        let Some(one) = before.next().filter(|x| x["id"].as_i64() == m) else {
            return Reply::error(404, NO_MESSAGE);
        };
        if one["who"] == "me" {
            return Reply::error(400, "only an answer can be written again");
        }
        let asked = before.find(|x| x["who"] == "me").cloned();
        let who = one["who"].as_str().unwrap_or("").to_string();
        (who, asked.unwrap_or(Value::Null))
    };
    halt(house, id);
    let others = take_back(house, id, m.unwrap_or(0));
    let offers = |q| house.things().offered.contains(&q);
    let desktop = question["id"].as_i64().is_some_and(offers);
    let write = |who: &str| script::answer(who, question["text"].as_str().unwrap_or(""), desktop);
    let first = Work::Again(m.unwrap_or(0), who.clone(), write(&who));
    put_to_work(house, id, first);
    for who in others {
        let script = write(&who);
        put_to_work(house, id, Work::Write(who, script));
    }
    Reply::Json(202, Value::Null)
}

/// Whoever works in the talk stops; what was written stays
fn halt(house: &House, talk: &str) {
    let mut t = house.things();
    if t.line.contains_key(talk) {
        t.stopped.insert(talk.into());
    }
}

pub fn stop(house: &House, talk: &str) -> Reply {
    halt(house, talk);
    // One that paused is not at work, but it would go on later
    let paused: Vec<i64> = {
        let mut t = house.things();
        let theirs = t.paused.iter().filter(|(_, p)| p.0 == talk);
        let theirs: Vec<i64> = theirs.map(|(id, _)| *id).collect();
        for id in &theirs {
            t.paused.remove(id);
            if let Some(m) = t.message(*id) {
                m["state"] = json!("stopped");
            }
        }
        theirs
    };
    for id in paused {
        house.tell_message(id);
    }
    house.settle(talk);
    Reply::nothing()
}

/// What stands in the log of the stand-in: a picture by its size
fn short(results: &Value) -> Value {
    let mut results = results.clone();
    for r in results
        .as_object_mut()
        .into_iter()
        .flat_map(|r| r.values_mut())
    {
        if let Some(data) = r["image"]["data"].as_str() {
            r["image"]["data"] = json!(format!("{} letters", data.len()));
        }
    }
    results
}

/// Livio's yes or no, or what the desktop did without a question
pub fn decide(house: &Arc<House>, talk: &str, said: &Value) -> Reply {
    let (yes, results) = (said["approve"] == true, &said["results"]);
    let id = said["message"].as_i64().unwrap_or(0);
    let mut t = house.things();
    let Some(m) = t.message(id).filter(|m| m["talk"] == talk) else {
        return Reply::error(404, NO_MESSAGE);
    };
    eprintln!("decided {id}: {yes} {}", short(results));
    if m["state"] == "writing" && m["asks"].is_object() {
        m["asks"] = Value::Null;
        let told = t.reports.remove(&id).map(|r| r.send(results.clone()));
        return match told {
            Some(Ok(())) => Reply::nothing(),
            _ => Reply::error(404, "nothing waits there"),
        };
    }
    if !m["asks"].is_object() {
        return Reply::error(404, "nothing waits there");
    }
    if !m["decided"].is_null() {
        return Reply::error(404, "this was decided already");
    }
    m["decided"] = json!(if yes { "yes" } else { "no" });
    let who = m["who"].as_str().unwrap_or("glados").to_string();
    let call = m["asks"]["calls"][0].clone();
    drop(t);
    let script = if yes && call["tool"] == "desktop_task" {
        let said = results.get(call["id"].as_str().unwrap_or("")).cloned();
        // From the phone there is no word of the desktop, and nothing moves on it
        let said = said.unwrap_or(json!("error: no result came back from the PC"));
        Script {
            hands: Some(Hands::Task { call, said }),
            ..Script::saying("")
        }
    } else if yes {
        Script::saying("Done. That was all of it.")
    } else {
        Script::saying("Then it stays as it is.")
    };
    house.tell_message(id);
    put_to_work(house, talk, Work::Write(who, script));
    Reply::nothing()
}

/// The limit of the day is raised, and what the member had begun goes on in the same message
pub fn go_on(house: &Arc<House>, id: &str) -> Reply {
    let mut t = house.things();
    let one = t.member(id).map(|s| {
        s["limit"] = json!(s["limit"].as_f64().unwrap_or(7.0) + 7.0);
        s["state"] = json!("idle");
        s["left"] = json!("");
        crate::staff::brief(s)
    });
    let Some(one) = one else {
        return Reply::error(404, &format!("nobody of the staff is called {id}"));
    };
    let left: Vec<_> = t.paused.extract_if(|_, p| p.1 == id).collect();
    drop(t);
    house.tell("staff", &one);
    for (message, (talk, who, script)) in left {
        put_to_work(house, &talk, Work::GoOn(message, who, script));
    }
    Reply::ok(one)
}
