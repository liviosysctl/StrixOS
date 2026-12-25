//! What the stand-in knows: data.json made into the things of docs/talks.md, and who listens to
//! the stream. Times in the data are minutes ago, so that it always looks like today.

use crate::{
    script::{self, Script},
    workplace::Workplaces,
    writer::Work,
};
use serde_json::{Value, json};
use std::{
    collections::{HashMap, HashSet, VecDeque},
    sync::{
        Mutex, MutexGuard,
        mpsc::{Receiver, Sender, channel},
    },
    time::{Duration, SystemTime, UNIX_EPOCH},
};

/// A file with the bytes of every version
pub struct Stored {
    pub id: i64,
    pub name: String,
    pub kind: String,
    pub talk: Option<String>,
    pub versions: Vec<(Value, Vec<u8>)>,
}

impl Stored {
    /// The file as a message shows it
    pub fn shown(&self, version: usize) -> Value {
        json!({ "id": self.id, "name": self.name, "type": self.kind, "version": version, "versions": self.versions.len() })
    }
}

pub struct Things {
    pub staff: Vec<Value>,
    pub talks: Vec<Value>,
    pub messages: Vec<Value>,
    pub files: Vec<Stored>,
    pub memory: Vec<Value>,
    pub commands: Vec<Value>,
    pub jobs: Vec<Value>,
    pub projects: Vec<Value>,
    /// What only the Strix app has: its messages, items and machines
    pub app: Value,
    pub workplaces: Workplaces,
    /// The talks somebody writes in now, with what comes next there, and those told to stop
    pub line: HashMap<String, VecDeque<Work>>,
    pub stopped: HashSet<String>,
    /// The messages whose member paused: the talk, the member, and what it was about to write
    pub paused: HashMap<i64, (String, String, Script)>,
    /// The messages that wait for what the desktop says to a call
    pub reports: HashMap<i64, Sender<Value>>,
    /// The messages of Livio's that came with the desktop on offer
    pub offered: HashSet<i64>,
    last: i64,
}

impl Things {
    pub fn next_id(&mut self) -> i64 {
        self.last += 1;
        self.last
    }

    pub fn talk(&mut self, id: &str) -> Option<&mut Value> {
        self.talks.iter_mut().find(|t| t["id"] == id)
    }

    pub fn message(&mut self, id: i64) -> Option<&mut Value> {
        self.messages.iter_mut().find(|m| m["id"] == id)
    }

    pub fn member(&mut self, id: &str) -> Option<&mut Value> {
        self.staff.iter_mut().find(|s| s["id"] == id)
    }

    pub fn file(&mut self, id: i64) -> Option<&mut Stored> {
        self.files.iter_mut().find(|f| f.id == id)
    }

    /// Whether a member reached its limit of the day
    pub fn is_paused(&self, who: &str) -> bool {
        self.staff
            .iter()
            .any(|s| s["id"] == who && s["state"] == "paused")
    }

    /// How many questions wait for a yes: of a member over all talks, and in a talk
    fn waiting(&self, of: impl Fn(&Value) -> bool) -> usize {
        self.messages
            .iter()
            // Without a title it is a call for the desktop, and no question
            .filter(|m| m["asks"]["title"].as_str().is_some_and(|t| !t.is_empty()))
            .filter(|m| m["decided"].is_null() && of(m))
            .count()
    }

    /// Whether something is being written, or about to be
    fn working(&self, of: impl Fn(&Value) -> bool) -> bool {
        let writes = |m: &&Value| m["state"] == "writing" || m["state"] == "queued";
        self.messages.iter().filter(writes).any(of)
    }
}

pub struct House {
    things: Mutex<Things>,
    listeners: Mutex<Vec<Sender<String>>>,
    /// Between two words of an answer
    pub pace: Duration,
}

impl House {
    pub fn new(pace: Duration) -> Self {
        let data = serde_json::from_str(include_str!("data.json")).expect("data.json");
        Self {
            things: Mutex::new(things(&data)),
            listeners: Mutex::default(),
            pace,
        }
    }

    pub fn things(&self) -> MutexGuard<'_, Things> {
        self.things
            .lock()
            .unwrap_or_else(|broken| broken.into_inner())
    }

    pub fn listen(&self) -> Receiver<String> {
        let (tell, hear) = channel();
        if let Ok(mut all) = self.listeners.lock() {
            all.push(tell);
        }
        hear
    }

    pub fn tell(&self, event: &str, data: &Value) {
        if let Ok(mut all) = self.listeners.lock() {
            all.retain(|l| l.send(format!("event: {event}\ndata: {data}\n\n")).is_ok());
        }
    }

    pub fn tell_message(&self, id: i64) {
        let message = self.things().message(id).map(|m| m.clone());
        if let Some(m) = message {
            self.tell("message", &m);
        }
    }

    /// A talk and its staff after something changed in it: their state, what waits, the time
    pub fn settle(&self, id: &str) {
        let (talk, staff) = {
            let mut t = self.things();
            let works = t.line.contains_key(id) || t.working(|m| m["talk"] == id);
            let waits = t.waiting(|m| m["talk"] == id) > 0;
            let cost: f64 = t
                .messages
                .iter()
                .filter(|m| m["talk"] == id)
                .filter_map(|m| m["cost"].as_f64())
                .sum();
            let Some(talk) = t.talk(id) else { return };
            talk["state"] = json!(state(works, waits));
            talk["cost"] = json!((cost * 100.0).round() / 100.0);
            let talk = talk.clone();
            let who: Vec<Value> = talk["who"].as_array().cloned().unwrap_or_default();
            let mut staff = vec![];
            for w in &who {
                let waiting = t.waiting(|m| m["who"] == *w);
                let works = t.working(|m| m["who"] == *w);
                if let Some(s) = t.member(w.as_str().unwrap_or("")) {
                    s["waiting"] = json!(waiting);
                    if s["state"] != "paused" {
                        s["state"] = json!(state(works, waiting > 0));
                    }
                    staff.push(s.clone());
                }
            }
            (talk, staff)
        };
        self.tell("talk", &talk);
        for s in staff {
            self.tell("staff", &s);
        }
    }
}

fn state(works: bool, waits: bool) -> &'static str {
    match (works, waits) {
        (true, _) => "working",
        (_, true) => "waiting",
        _ => "idle",
    }
}

/// So many minutes ago, as RFC 3339
pub fn ago(minutes: i64) -> String {
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_secs() as i64);
    let at = now - minutes * 60;
    let (days, rest) = (at.div_euclid(86400), at.rem_euclid(86400));
    // The day of the civil calendar (Howard Hinnant's days_from_civil, backwards)
    let z = days + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z.rem_euclid(146_097);
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let month = if mp < 10 { mp + 3 } else { mp - 9 };
    let year = yoe + era * 400 + i64::from(month <= 2);
    format!(
        "{year:04}-{month:02}-{:02}T{:02}:{:02}:{:02}Z",
        doy - (153 * mp + 2) / 5 + 1,
        rest / 3600,
        rest % 3600 / 60,
        rest % 60
    )
}

pub fn talk_id(n: i64) -> String {
    format!("5f0c1a10-0000-4000-8000-{n:012}")
}

/// A message with every field there is
pub fn message(id: i64, talk: &str, who: &str, text: &str) -> Value {
    json!({
        "id": id, "talk": talk, "at": ago(0), "who": who, "text": text, "passages": [], "files": [],
        "steps": [], "took": 0, "sources": [], "asks": null, "decided": null, "state": "done",
        "error": null, "model": if who == "me" { Value::Null } else { json!("small") }, "cost": 0.0
    })
}

fn list(v: &Value) -> &[Value] {
    v.as_array().map_or(&[], Vec::as_slice)
}

/// Lays the fields of `over` onto `base`
pub fn lay(base: &mut Value, over: &Value) {
    if let (Some(b), Some(o)) = (base.as_object_mut(), over.as_object()) {
        for (k, v) in o {
            b.insert(k.clone(), v.clone());
        }
    }
}

fn things(data: &Value) -> Things {
    let mut t = Things {
        staff: vec![],
        talks: vec![],
        messages: vec![],
        files: list(&data["files"]).iter().map(file).collect(),
        memory: vec![],
        commands: list(&data["commands"]).to_vec(),
        jobs: vec![],
        projects: vec![],
        app: json!({ "messages": data["messages"], "items": data["items"], "machines": data["machines"] }),
        workplaces: Workplaces::new(),
        line: HashMap::new(),
        stopped: HashSet::new(),
        paused: HashMap::new(),
        reports: HashMap::new(),
        offered: HashSet::new(),
        last: 10_000,
    };
    for s in list(&data["staff"]) {
        for text in list(&s["memory"]) {
            let id = t.next_id();
            t.memory.push(json!({ "id": id, "who": s["id"], "text": text, "talk": null, "at": ago(3000 + id % 7 * 900) }));
        }
        let mut one = json!({ "state": "idle", "waiting": 0, "limit": 7.0, "left": "" });
        lay(&mut one, s);
        t.staff.push(one);
    }
    for j in list(&data["jobs"]) {
        let id = t.next_id();
        let mut one = json!({ "id": id });
        lay(&mut one, j);
        one["last"] = j["last"].as_i64().map_or(Value::Null, |m| json!(ago(m)));
        one["next"] = j["next"].as_i64().map_or(Value::Null, |m| json!(ago(-m)));
        t.jobs.push(one);
    }
    for p in list(&data["projects"]) {
        let mut one = p.clone();
        one["updated_at"] = json!(ago(p["ago"].as_i64().unwrap_or(0)));
        t.projects.push(one);
    }
    for talk in list(&data["talks"]) {
        add_talk(&mut t, talk);
    }
    for i in 0..t.staff.len() {
        let id = t.staff[i]["id"].clone();
        let waiting = t.waiting(|m| m["who"] == id);
        t.staff[i]["waiting"] = json!(waiting);
        if waiting > 0 {
            t.staff[i]["state"] = json!("waiting");
        }
    }
    t
}

fn file(f: &Value) -> Stored {
    let versions = list(&f["versions"]).iter().enumerate().map(|(i, v)| {
        let bytes = if v["picture"] == true {
            include_bytes!("rack.png").to_vec()
        } else {
            v["text"].as_str().unwrap_or("").as_bytes().to_vec()
        };
        let what = json!({ "version": i + 1, "who": v["who"], "at": ago(v["ago"].as_i64().unwrap_or(0)), "size": bytes.len(), "note": v["note"] });
        (what, bytes)
    });
    Stored {
        id: f["id"].as_i64().unwrap_or(0),
        name: f["name"].as_str().unwrap_or("").into(),
        kind: f["type"].as_str().unwrap_or("").into(),
        talk: f["talk"].as_i64().map(talk_id),
        versions: versions.collect(),
    }
}

fn add_talk(t: &mut Things, talk: &Value) {
    let n = talk["id"].as_i64().unwrap_or(0);
    let id = talk_id(n);
    let mut one = json!({ "project": null, "pinned": false, "archived": false, "private": false, "model": "auto", "parent": null, "unread": false, "cost": 0.0 });
    lay(&mut one, talk);
    one["id"] = json!(id);
    if let Some(p) = talk["parent"]["talk"].as_i64() {
        one["parent"]["talk"] = json!(talk_id(p));
    }
    if let Some(o) = one.as_object_mut() {
        o.remove("messages");
    }
    let messages = list(&talk["messages"]);
    for (i, said) in messages.iter().enumerate() {
        let who = said["who"].as_str().unwrap_or("me");
        let mut m = message(n * 100 + i as i64 + 1, &id, who, "");
        lay(&mut m, said);
        m["at"] = json!(ago(said["ago"].as_i64().unwrap_or(0)));
        m["steps"] = list(&said["steps"])
            .iter()
            .map(|s| json!({ "text": s[0], "took": s[1], "ok": true }))
            .collect();
        m["files"] = list(&said["files"])
            .iter()
            .filter_map(|f| {
                let version = f[1].as_u64()? as usize;
                Some(t.file(f[0].as_i64()?)?.shown(version))
            })
            .collect();
        for p in m["passages"].as_array_mut().into_iter().flatten() {
            p["file"] = Value::Null;
        }
        if let Some(o) = m.as_object_mut() {
            o.remove("ago");
        }
        if m["state"] == "writing" {
            let left = (id.clone(), who.to_string(), script::left(who));
            t.paused.insert(m["id"].as_i64().unwrap_or(0), left);
        }
        t.messages.push(m);
    }
    let newest = messages.last().and_then(|m| m["ago"].as_i64()).unwrap_or(0);
    one["updated_at"] = json!(ago(newest));
    let waits = t.waiting(|m| m["talk"] == *id) > 0;
    one["state"] = json!(state(t.working(|m| m["talk"] == *id), waits));
    t.talks.push(one);
}
