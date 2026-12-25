//! The routes of docs/talks.md, as the staff service answers them.

use crate::{
    house::{House, Stored, ago, lay, message, talk_id},
    http::{Reply, Request},
    writer,
};
use serde_json::{Value, json};
use std::sync::Arc;

const NOT_THERE: &str = "That is not there any more";

fn found(v: Option<Value>) -> Reply {
    v.map_or_else(|| Reply::error(404, NOT_THERE), Reply::ok)
}

pub fn route(house: &Arc<House>, r: &Request) -> Reply {
    let path: Vec<&str> = r.path.iter().map(String::as_str).collect();
    match (r.method.as_str(), path.as_slice()) {
        ("GET", ["staff"]) => {
            let staff = house.things().staff.iter().map(brief).collect();
            Reply::ok(Value::Array(staff))
        }
        ("GET", ["staff", id]) => found(house.things().member(id).map(|s| whole(s))),
        ("POST", ["staff", id, "continue"]) => go_on(house, id),
        ("GET", ["staff", id, "memory"]) => {
            let t = house.things();
            let theirs = t.memory.iter().filter(|m| m["who"] == **id).cloned();
            Reply::ok(theirs.collect())
        }
        ("POST", ["staff", id, "memory"]) => {
            let mut t = house.things();
            let one = json!({ "id": t.next_id(), "who": id, "text": r.json()["text"], "talk": null, "at": ago(0) });
            t.memory.push(one.clone());
            Reply::Json(201, one)
        }
        ("PATCH", ["memory", id]) => {
            let mut t = house.things();
            found(number(id).and_then(|id| {
                let m = t.memory.iter_mut().find(|m| m["id"] == id)?;
                m["text"] = r.json()["text"].clone();
                Some(m.clone())
            }))
        }
        ("DELETE", ["memory", id]) => {
            house
                .things()
                .memory
                .retain(|m| Some(&m["id"]) != number(id).map(Value::from).as_ref());
            Reply::ok(Value::Null)
        }
        ("GET", ["talks"]) => Reply::ok(talks(house, r)),
        ("POST", ["talks"]) => new_talk(house, &r.json()),
        ("GET", ["talks", id]) => read(house, id),
        ("PATCH", ["talks", id]) => {
            let changed = house.things().talk(id).map(|t| {
                lay(t, &r.json());
                t.clone()
            });
            if let Some(t) = &changed {
                house.tell("talk", t);
            }
            found(changed)
        }
        ("DELETE", ["talks", id]) => {
            let mut t = house.things();
            t.talks.retain(|t| t["id"] != **id);
            t.messages.retain(|m| m["talk"] != **id);
            t.stopped.insert((*id).to_string());
            drop(t);
            house.tell("gone", &json!({ "talk": id }));
            Reply::ok(Value::Null)
        }
        ("POST", ["talks", id, "messages"]) => say(house, id, &r.json()),
        ("PATCH", ["talks", id, "messages", m]) => {
            let Some(m) = number(m) else {
                return Reply::error(404, NOT_THERE);
            };
            if let Some(one) = house.things().message(m) {
                one["text"] = r.json()["text"].clone();
            }
            after(house, id, m);
            house.tell_message(m);
            writer::answer(house, id, m);
            found(house.things().message(m).cloned_now())
        }
        ("POST", ["talks", id, "messages", m, "again"]) => again(house, id, m),
        ("POST", ["talks", id, "stop"]) => {
            let mut t = house.things();
            if t.busy.contains(*id) {
                t.stopped.insert((*id).to_string());
            }
            Reply::ok(Value::Null)
        }
        ("POST", ["talks", id, "decide"]) => writer::decide(house, id, &r.json()),
        ("GET", ["talks", id, "export"]) => export(house, id),
        ("GET", ["files"]) => {
            let t = house.things();
            let of = r.asked("talk").unwrap_or("").to_string();
            let files = t.files.iter().filter(|f| f.talk.as_ref() == Some(&of));
            Reply::ok(files.map(|f| f.shown(f.versions.len())).collect())
        }
        ("POST", ["files"]) => new_file(house, r),
        ("GET", ["files", id]) => file(house, id, r),
        ("PUT", ["files", id]) => {
            let mut t = house.things();
            found(number(id).and_then(|id| {
                let f = t.file(id)?;
                let what = json!({ "version": f.versions.len() + 1, "who": "me", "at": ago(0), "size": r.body.len(), "note": "Changed by hand" });
                f.versions.push((what, r.body.clone()));
                Some(f.shown(f.versions.len()))
            }))
        }
        ("GET", ["files", id, "versions"]) => {
            let mut t = house.things();
            found(
                number(id).and_then(|id| {
                    Some(t.file(id)?.versions.iter().map(|v| v.0.clone()).collect())
                }),
            )
        }
        ("GET", ["commands"]) => Reply::ok(Value::Array(house.things().commands.clone())),
        ("PUT", ["commands", name]) => {
            let mut one = json!({ "name": name });
            lay(&mut one, &r.json());
            let mut t = house.things();
            t.commands.retain(|c| c["name"] != **name);
            t.commands.push(one.clone());
            Reply::ok(one)
        }
        ("DELETE", ["commands", name]) => {
            house.things().commands.retain(|c| c["name"] != **name);
            Reply::ok(Value::Null)
        }
        ("GET", ["jobs"]) => Reply::ok(Value::Array(house.things().jobs.clone())),
        ("POST", ["jobs"]) => {
            let mut t = house.things();
            let mut one = json!({ "id": t.next_id(), "project": null, "on": true, "last": null, "next": ago(-600) });
            lay(&mut one, &r.json());
            t.jobs.push(one.clone());
            Reply::Json(201, one)
        }
        ("PATCH", ["jobs", id]) => {
            let mut t = house.things();
            found(number(id).and_then(|id| {
                let j = t.jobs.iter_mut().find(|j| j["id"] == id)?;
                lay(j, &r.json());
                Some(j.clone())
            }))
        }
        ("DELETE", ["jobs", id]) => {
            house
                .things()
                .jobs
                .retain(|j| Some(&j["id"]) != number(id).map(Value::from).as_ref());
            Reply::ok(Value::Null)
        }
        _ => Reply::error(404, "The stand-in does not know that route"),
    }
}

trait ClonedNow {
    fn cloned_now(self) -> Option<Value>;
}
impl ClonedNow for Option<&mut Value> {
    fn cloned_now(self) -> Option<Value> {
        self.map(|v| v.clone())
    }
}

fn number(id: &str) -> Option<i64> {
    id.parse().ok()
}

/// A member in the list: without what only its own page shows
fn brief(s: &Value) -> Value {
    let keep = [
        "id", "name", "job", "state", "waiting", "cost", "limit", "left",
    ];
    keep.iter()
        .map(|k| ((*k).to_string(), s[*k].clone()))
        .collect::<serde_json::Map<_, _>>()
        .into()
}

fn whole(s: &Value) -> Value {
    let mut one = brief(s);
    let name = s["name"].as_str().unwrap_or("");
    let tools = s["tools"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(Value::as_str);
    one["tools"] = tools
        .map(|t| match t.strip_prefix('!') {
            Some(name) => json!({ "name": name, "level": "confirm" }),
            None => json!({ "name": t, "level": "free" }),
        })
        .collect();
    one["file"] = json!(format!(
        "# {name}\n\n{}\n\nSpeaks in its own voice, briefly.\n",
        s["job"].as_str().unwrap_or("")
    ));
    one["jobs"] = json!([]);
    let today = s["cost"].as_f64().unwrap_or(0.0);
    one["days"] = (0..30)
        .map(|d: i64| {
            let cost = if d == 0 {
                today
            } else {
                ((d * 37 + name.len() as i64 * 13) % 90) as f64 / 20.0
            };
            json!({ "day": ago(d * 1440)[..10], "cost": cost })
        })
        .collect();
    one
}

fn go_on(house: &Arc<House>, id: &str) -> Reply {
    let one = house.things().member(id).map(|s| {
        s["limit"] = json!(s["limit"].as_f64().unwrap_or(7.0) + 7.0);
        s["state"] = json!("idle");
        s["left"] = json!("");
        brief(s)
    });
    if let Some(s) = &one {
        house.tell("staff", s);
    }
    found(one)
}

fn talks(house: &House, r: &Request) -> Value {
    let t = house.things();
    let archived = r.asked("archived") == Some("true");
    let words = r.asked("q").map(str::to_lowercase);
    let mut hits: Vec<Value> = vec![];
    for talk in &t.talks {
        let of = |k: &str, wanted: Option<&str>| wanted.is_none_or(|w| talk[k] == w);
        let who = r.asked("staff").is_none_or(|w| {
            talk["who"]
                .as_array()
                .is_some_and(|a| a.iter().any(|x| x == w))
        });
        if talk["archived"] != archived || !who || !of("project", r.asked("project")) {
            continue;
        }
        let mut hit = talk.clone();
        if let Some(q) = &words {
            let said = t
                .messages
                .iter()
                .filter(|m| m["talk"] == talk["id"])
                .find_map(|m| piece(m["text"].as_str()?, q));
            let titled = talk["title"]
                .as_str()
                .is_some_and(|n| n.to_lowercase().contains(q));
            if !titled && said.is_none() {
                continue;
            }
            hit["found"] = json!(said);
        }
        hits.push(hit);
    }
    hits.sort_by(|a, b| b["updated_at"].as_str().cmp(&a["updated_at"].as_str()));
    hits.truncate(r.asked("limit").and_then(|l| l.parse().ok()).unwrap_or(200));
    Value::Array(hits)
}

/// The words around a hit
fn piece(text: &str, q: &str) -> Option<String> {
    let line = text.lines().find(|l| l.to_lowercase().contains(q))?;
    Some(line.chars().take(120).collect())
}

fn new_talk(house: &House, asked: &Value) -> Reply {
    let mut one = json!({ "title": "", "who": ["glados"], "project": null, "pinned": false, "archived": false, "private": false,
        "model": "auto", "parent": null, "state": "idle", "unread": false, "cost": 0.0, "updated_at": ago(0) });
    lay(&mut one, asked);
    let mut t = house.things();
    one["id"] = json!(talk_id(t.next_id()));
    t.talks.push(one.clone());
    drop(t);
    house.tell("talk", &one);
    Reply::Json(201, one)
}

fn read(house: &House, id: &str) -> Reply {
    let mut t = house.things();
    let messages: Vec<Value> = t
        .messages
        .iter()
        .filter(|m| m["talk"] == id)
        .cloned()
        .collect();
    let one = t.talk(id).map(|talk| {
        let was = talk["unread"] == true;
        talk["unread"] = json!(false);
        (was, talk.clone())
    });
    drop(t);
    let Some((was, mut talk)) = one else {
        return Reply::error(404, NOT_THERE);
    };
    if was {
        house.tell("talk", &talk);
    }
    talk["messages"] = Value::Array(messages);
    Reply::ok(talk)
}

fn say(house: &Arc<House>, id: &str, asked: &Value) -> Reply {
    let text = asked["text"].as_str().unwrap_or("").to_string();
    let mut t = house.things();
    if t.talk(id).is_none() {
        return Reply::error(404, NOT_THERE);
    }
    let mut one = message(t.next_id(), id, "me", &text);
    if t.busy.contains(id) {
        one["state"] = json!("queued");
    }
    if asked["passages"].is_array() {
        one["passages"] = asked["passages"].clone();
    }
    let files = asked["files"].as_array().cloned().unwrap_or_default();
    one["files"] = files
        .iter()
        .filter_map(|f| {
            let f = t.file(f.as_i64()?)?;
            f.talk = Some(id.to_string());
            Some(f.shown(f.versions.len()))
        })
        .collect();
    t.messages.push(one.clone());
    if let Some(talk) = t.talk(id)
        && talk["title"] == ""
    {
        talk["title"] = json!(text.chars().take(48).collect::<String>());
    }
    drop(t);
    house.tell("message", &one);
    if one["state"] != "queued" {
        writer::answer(house, id, one["id"].as_i64().unwrap_or(0));
    }
    Reply::Json(202, one)
}

/// What came after a message goes
fn after(house: &House, id: &str, m: i64) {
    let mut t = house.things();
    let gone: Vec<i64> = t
        .messages
        .iter()
        .filter(|x| x["talk"] == id)
        .filter_map(|x| x["id"].as_i64())
        .filter(|x| *x > m)
        .collect();
    t.messages
        .retain(|x| !x["id"].as_i64().is_some_and(|x| gone.contains(&x)));
    drop(t);
    for g in gone {
        house.tell("gone", &json!({ "talk": id, "message": g }));
    }
}

/// The answer and what followed it go, and the message before it is answered once more
fn again(house: &Arc<House>, id: &str, m: &str) -> Reply {
    let before = number(m).and_then(|m| {
        let t = house.things();
        let mine = t
            .messages
            .iter()
            .rev()
            .filter(|x| x["talk"] == id && x["who"] == "me");
        mine.filter_map(|x| x["id"].as_i64()).find(|x| *x < m)
    });
    let Some(before) = before else {
        return Reply::error(404, NOT_THERE);
    };
    after(house, id, before);
    writer::answer(house, id, before);
    Reply::Json(202, Value::Null)
}

fn export(house: &House, id: &str) -> Reply {
    let mut t = house.things();
    let said: Vec<String> = t
        .messages
        .iter()
        .filter(|m| m["talk"] == id)
        .map(|m| {
            format!(
                "**{}**\n\n{}\n",
                m["who"].as_str().unwrap_or(""),
                m["text"].as_str().unwrap_or("")
            )
        })
        .collect();
    let Some(talk) = t.talk(id) else {
        return Reply::error(404, NOT_THERE);
    };
    let title = talk["title"].as_str().unwrap_or("Talk");
    Reply::Bytes {
        name: format!("{title}.md"),
        kind: "text/markdown".into(),
        bytes: format!("# {title}\n\n{}", said.join("\n")).into_bytes(),
    }
}

fn new_file(house: &House, r: &Request) -> Reply {
    let Some(name) = r.asked("name") else {
        return Reply::error(400, "The file has no name");
    };
    if r.body.len() > 20 * 1024 * 1024 {
        return Reply::error(413, "The file is larger than 20 MB");
    }
    let mut t = house.things();
    let what = json!({ "version": 1, "who": "me", "at": ago(0), "size": r.body.len(), "note": "" });
    let file = Stored {
        id: t.next_id(),
        name: name.into(),
        kind: r
            .header("content-type")
            .unwrap_or("application/octet-stream")
            .into(),
        talk: r.asked("talk").map(Into::into),
        versions: vec![(what, r.body.clone())],
    };
    let shown = file.shown(1);
    t.files.push(file);
    Reply::Json(201, shown)
}

fn file(house: &House, id: &str, r: &Request) -> Reply {
    let mut t = house.things();
    let Some(f) = number(id).and_then(|id| t.file(id)) else {
        return Reply::error(404, NOT_THERE);
    };
    let version = r
        .asked("version")
        .and_then(|v| v.parse().ok())
        .unwrap_or(f.versions.len());
    match version.checked_sub(1).and_then(|v| f.versions.get(v)) {
        Some((_, bytes)) => Reply::Bytes {
            name: f.name.clone(),
            kind: f.kind.clone(),
            bytes: bytes.clone(),
        },
        None => Reply::error(404, "The file has no such version"),
    }
}
