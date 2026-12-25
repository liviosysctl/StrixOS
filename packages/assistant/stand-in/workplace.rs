//! The workplaces of docs/workplace.md: Wheatley is in one whose screen changes every few seconds,
//! Atlas waits for the next. Stopped, one is gone and the one that waited is let in.

use crate::{
    house::{House, ago, talk_id},
    http::{Reply, Request},
};
use serde_json::{Value, json};
use std::{
    thread,
    time::{Duration, Instant},
};

const SCREENS: [&[u8]; 3] = [
    include_bytes!("screen/1.jpg"),
    include_bytes!("screen/2.jpg"),
    include_bytes!("screen/3.jpg"),
];
const STEPS: [&str; 3] = [
    "Opens example.org/disks",
    "Reads the prices",
    "Compares the last two",
];
/// How long a screen stays
const STILL: Duration = Duration::from_secs(4);
/// How long a question for the next screen is held
const HELD: Duration = Duration::from_secs(20);

pub struct Workplaces {
    all: Vec<Value>,
    since: Instant,
}

fn one(id: &str, kind: &str, who: &str, talk: Value, state: &str) -> Value {
    json!({ "id": id, "kind": kind, "who": who, "talk": talk, "state": state,
        "ahead": u8::from(state == "waiting"), "screen": kind == "workplace", "step": "",
        "asked_at": ago(6), "ready_at": if state == "ready" { json!(ago(5)) } else { Value::Null },
        "ends_at": ago(-84), "why": null, "error": null })
}

impl Workplaces {
    pub fn new() -> Self {
        Self {
            all: vec![
                one(
                    "5b0c1a10-0000-4000-8000-000000000001",
                    "workplace",
                    "wheatley",
                    json!(talk_id(2)),
                    "ready",
                ),
                one(
                    "5b0c1a10-0000-4000-8000-000000000002",
                    "workshop",
                    "atlas",
                    Value::Null,
                    "waiting",
                ),
            ],
            since: Instant::now(),
        }
    }

    /// The number of the screen that is shown now, from 1 on
    fn frame(&self) -> usize {
        1 + (self.since.elapsed().as_secs() / STILL.as_secs()) as usize
    }

    fn shown(&self) -> Value {
        let mut all = self.all.clone();
        for w in all.iter_mut().filter(|w| w["state"] == "ready") {
            w["step"] = json!(match w["kind"].as_str() {
                Some("workshop") => "Runs the tests",
                _ => STEPS[(self.frame() - 1) % STEPS.len()],
            });
        }
        let (waiting, open): (Vec<Value>, Vec<Value>) =
            all.into_iter().partition(|w| w["state"] == "waiting");
        json!({ "open": open, "waiting": waiting })
    }

    fn stop(&mut self, id: &str) -> Option<Value> {
        let at = self.all.iter().position(|w| w["id"] == id)?;
        let mut gone = self.all.remove(at);
        gone["state"] = json!("stopping");
        gone["why"] = json!("stopped");
        if let Some(next) = self.all.first_mut() {
            next["state"] = json!("ready");
            next["ahead"] = json!(0);
            next["ready_at"] = json!(ago(0));
        }
        Some(gone)
    }
}

pub fn route(house: &House, r: &Request, rest: &[&str]) -> Reply {
    let gone = || Reply::error(410, "The workplace is gone");
    match (r.method.as_str(), rest) {
        ("GET", []) => Reply::ok(house.things().workplaces.shown()),
        ("GET", [id, "frame"]) => {
            let after = r.asked("after").and_then(|a| a.parse().ok()).unwrap_or(0);
            let until = Instant::now() + HELD;
            loop {
                let (state, frame) = {
                    let t = house.things();
                    let one = t.workplaces.all.iter().find(|w| w["id"] == **id);
                    (one.map(|w| w["state"].clone()), t.workplaces.frame())
                };
                match state {
                    None => return gone(),
                    Some(s) if s != "ready" => {
                        return Reply::error(409, "The workplace is not ready");
                    }
                    Some(_) => {}
                }
                if frame != after {
                    return Reply::Frame(frame, SCREENS[(frame - 1) % SCREENS.len()]);
                }
                if Instant::now() > until {
                    return Reply::Json(204, Value::Null);
                }
                thread::sleep(Duration::from_millis(200));
            }
        }
        ("GET", [_, "log"]) => {
            let after = r.asked("after").and_then(|a| a.parse().ok()).unwrap_or(0);
            let done = house.things().workplaces.frame();
            let log = (after + 1..=done).map(|n| {
                json!({ "n": n, "at": ago(0), "text": STEPS[(n - 1) % STEPS.len()], "took": 900, "ok": true })
            });
            Reply::ok(log.collect())
        }
        ("POST", [id, "stop"]) => {
            let (stopped, now) = {
                let mut t = house.things();
                (t.workplaces.stop(id), t.workplaces.shown())
            };
            house.tell("workplace", &now);
            stopped.map_or_else(gone, |w| Reply::Json(202, w))
        }
        _ => Reply::error(404, "The stand-in does not know that route"),
    }
}

/// Whoever listens is told of each step, as the staff service does
pub fn work(house: &House) {
    loop {
        thread::sleep(STILL);
        let now = house.things().workplaces.shown();
        house.tell("workplace", &now);
    }
}
