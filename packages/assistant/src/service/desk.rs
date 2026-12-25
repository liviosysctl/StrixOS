//! What the staff ask of this desktop (desktop.rs runs it): `decide`, `cursors_stop`, and what
//! needs no yes any more because it only looks, or because Livio said yes to the task it belongs
//! to. That runs as soon as the stream brings it, and the chat does not show it as a question.
//!
//! It only runs for talks Livio wrote in here: with two computers signed in, the other one leaves
//! them alone.

use super::{
    Params, Res, Service,
    http::{Call, piece},
};
use crate::desktop::{self, Needs, cursors, grant::Grant, hyprland};
use serde_json::{Map, Value, json};
use std::{
    collections::{HashMap, HashSet},
    sync::{Arc, Mutex, MutexGuard},
    thread,
    time::Duration,
};

/// How often a running task looks whether it has to end: the lock, its time
const WATCH: Duration = Duration::from_millis(500);

#[derive(Default)]
struct Known {
    /// The talks Livio wrote in on this computer
    here: HashSet<String>,
    /// The messages that ask this desktop for something, by their number
    asking: HashMap<i64, Value>,
    /// What the calls of a question gave, in case the service could not be told
    ran: HashMap<String, Value>,
    /// The questions that were taken up without Livio, the last one of each message
    taken: HashMap<i64, String>,
    /// Those that are being answered: pressed twice, a thing is still done once
    busy: HashSet<String>,
    /// The tasks Livio said yes to, by their talk
    grants: HashMap<String, Arc<Grant>>,
}

#[derive(Default)]
pub struct Desk {
    known: Mutex<Known>,
}

pub fn handle(service: &Arc<Service>, p: &Params) -> Option<Res> {
    Some(match p.method.as_str() {
        "decide" => service.decide(p),
        "cursors_stop" => service.stop_cursors(),
        _ => return None,
    })
}

fn who(m: &Value) -> &str {
    m["who"].as_str().unwrap_or("glados")
}

fn talk_of(m: &Value) -> &str {
    m["talk"].as_str().unwrap_or("")
}

fn calls(m: &Value) -> &[Value] {
    m["asks"]["calls"].as_array().map_or(&[], Vec::as_slice)
}

fn name(call: &Value) -> &str {
    call["tool"].as_str().unwrap_or("")
}

/// It waits for something only this desktop can do
fn asks_the_desktop(m: &Value) -> bool {
    m["asks"]["client"] == true && m["decided"].is_null() && !calls(m).is_empty()
}

/// Nothing in it is Livio's to decide
fn by_itself(m: &Value) -> bool {
    calls(m).iter().all(|c| match desktop::needs(name(c)) {
        Some(Needs::Nothing) => true,
        Some(Needs::Grant) => c["granted"] == true,
        _ => false,
    })
}

/// A question by its calls: the same message may ask again
fn key(m: &Value) -> String {
    let ids: Vec<&str> = calls(m).iter().filter_map(|c| c["id"].as_str()).collect();
    format!("{}:{}", m["id"], ids.join(","))
}

fn label(m: &Value) -> &str {
    calls(m)
        .first()
        .and_then(|c| c["summary"].as_str())
        .unwrap_or("")
}

impl Desk {
    fn known(&self) -> MutexGuard<'_, Known> {
        self.known.lock().unwrap_or_else(|b| b.into_inner())
    }

    /// Livio writes in this talk on this computer
    pub fn here(&self, talk: &str) {
        self.known().here.insert(talk.into());
    }

    /// The task of a talk is over
    pub fn end(&self, talk: &str) {
        let grant = self.known().grants.remove(talk);
        if let Some(g) = grant {
            g.end();
            cursors::leave(&g.who);
        }
    }

    /// Livio said yes to a task: from now on its calls run
    fn begin(&self, service: &Arc<Service>, m: &Value, call: &Value) -> Result<Value, String> {
        let grant = Arc::new(Grant::new(who(m), &call["input"])?);
        self.end(talk_of(m));
        cursors::acts(&grant.who, &grant.goal);
        let talk = talk_of(m).to_string();
        self.known().grants.insert(talk.clone(), Arc::clone(&grant));
        let service = Arc::clone(service);
        thread::spawn(move || {
            while !grant.ended() && !hyprland::locked() {
                thread::sleep(WATCH);
            }
            let mut known = service.desk.known();
            // Another task may run in this talk by now
            if known
                .grants
                .get(&talk)
                .is_some_and(|g| Arc::ptr_eq(g, &grant))
            {
                known.grants.remove(&talk);
                grant.end();
                cursors::leave(&grant.who);
            }
        });
        Ok(json!(
            "Livio said yes. It is good for this task, for ten minutes at most"
        ))
    }
}

impl Service {
    /// Looks at an event of the stream before the clients get it
    pub fn happened(self: &Arc<Self>, event: &str, mut data: Value) -> Value {
        match event {
            "message" => self.heard(&mut data),
            // The answer has ended, and the task with it
            "talk" if data["state"] == "idle" => {
                self.desk.end(data["id"].as_str().unwrap_or(""));
            }
            "gone" if data["message"].is_null() => {
                let talk = data["talk"].as_str().unwrap_or("");
                self.desk.end(talk);
                let mut known = self.desk.known();
                known.here.remove(talk);
                known.asking.retain(|_, m| talk_of(m) != talk);
            }
            _ => {}
        }
        data
    }

    fn heard(self: &Arc<Self>, m: &mut Value) {
        let Some(id) = m["id"].as_i64() else { return };
        if !asks_the_desktop(m) {
            // Decided here or on the phone
            let was = self.desk.known().asking.remove(&id);
            if let Some(was) = was {
                self.desk.known().ran.remove(&key(&was));
                cursors::asks(who(&was), "", false);
            }
            return;
        }
        let (here, first) = {
            let mut known = self.desk.known();
            known.asking.insert(id, m.clone());
            let here = known.here.contains(talk_of(m));
            let first = here && by_itself(m) && known.taken.insert(id, key(m)) != Some(key(m));
            (here, first)
        };
        if first {
            let (service, asked) = (Arc::clone(self), m.clone());
            thread::spawn(move || service.do_by_itself(asked));
        } else if here && !by_itself(m) {
            cursors::asks(who(m), label(m), true);
        }
        self.unasked(m);
    }

    /// What runs without Livio is not shown as a question
    pub fn unasked(&self, m: &mut Value) {
        let here = |talk: &str| self.desk.known().here.contains(talk);
        if asks_the_desktop(m) && by_itself(m) && here(talk_of(m)) {
            m["asks"] = Value::Null;
        }
    }

    fn do_by_itself(self: &Arc<Self>, mut m: Value) {
        let mut last = String::new();
        for wait in [0, 1, 4] {
            thread::sleep(Duration::from_secs(wait));
            match self.answer(&m, true) {
                Ok(_) => return,
                Err(e) => last = e,
            }
            // Livio stopped the talk meanwhile: nobody waits for it any more
            let mut known = self.desk.known();
            let asked = m["id"].as_i64().and_then(|id| known.asking.get(&id));
            if asked.map(key) != Some(key(&m)) {
                known.ran.remove(&key(&m));
                return;
            }
        }
        eprintln!("{} could not be told what the desktop did: {last}", who(&m));
        // Nobody would press for it: the chat shows it after all, and Livio can
        m["asks"]["title"] = json!(label(&m));
        self.desk.known().here.remove(talk_of(&m));
        self.clients.tell("message", &m);
    }

    fn decide(self: &Arc<Self>, p: &Params) -> Res {
        let (talk, id) = (p.need("talk")?, p.number("message")?);
        self.desk.here(talk);
        let known = self.desk.known().asking.get(&id).cloned();
        let m = match known {
            Some(m) => m,
            None => self.message(talk, id)?,
        };
        self.answer(&m, p.yes("approve"))
    }

    /// A message this service has not heard of: it asked before the service ran
    fn message(&self, talk: &str, id: i64) -> Res {
        let talk = self.staff(&Call::new("GET", &format!("/talks/{}", piece(talk))))?;
        let all = talk["messages"].as_array().into_iter().flatten();
        let m = all.into_iter().find(|m| m["id"] == id).cloned();
        let mut m = m.ok_or("that message is not there any more")?;
        m["talk"] = talk["id"].clone();
        Ok(m)
    }

    fn answer(self: &Arc<Self>, m: &Value, yes: bool) -> Res {
        if !self.desk.known().busy.insert(key(m)) {
            return Err("that is being answered already".into());
        }
        let answer = self.do_and_tell(m, yes);
        self.desk.known().busy.remove(&key(m));
        answer
    }

    /// Does what was asked, where this desktop has to, and tells the service
    fn do_and_tell(self: &Arc<Self>, m: &Value, yes: bool) -> Res {
        let mut body = json!({ "message": m["id"], "approve": yes });
        if asks_the_desktop(m) {
            // What ran is told again, and not done twice, when the service could not be reached
            let before = self.desk.known().ran.get(&key(m)).cloned();
            let results = before.unwrap_or_else(|| self.run(m, yes));
            self.desk.known().ran.insert(key(m), results.clone());
            body["results"] = results;
            cursors::asks(who(m), "", false);
        }
        let path = format!("/talks/{}/decide", piece(talk_of(m)));
        let told = self.staff(&Call::new("POST", &path).json(body));
        if told.is_ok() {
            // A picture is not small
            self.desk.known().ran.remove(&key(m));
        }
        told
    }

    /// The calls of a question, each with what it gave
    fn run(self: &Arc<Self>, m: &Value, yes: bool) -> Value {
        let mut results = Map::new();
        for call in calls(m) {
            if let Some(result) = self.run_one(m, call, yes) {
                let id = call["id"].as_str().unwrap_or("");
                results.insert(
                    id.into(),
                    result.unwrap_or_else(|e| json!(format!("error: {e}"))),
                );
            }
        }
        Value::Object(results)
    }

    /// Nothing for a call Livio said no to
    fn run_one(
        self: &Arc<Self>,
        m: &Value,
        call: &Value,
        yes: bool,
    ) -> Option<Result<Value, String>> {
        let (tool, input) = (name(call), &call["input"]);
        let label = call["summary"].as_str().unwrap_or("");
        Some(match desktop::needs(tool) {
            Some(Needs::Nothing) => desktop::look(who(m), tool, input, label),
            _ if !yes => return None,
            None => Err(format!("this desktop does not know {tool}")),
            Some(Needs::Yes) => self.desk.begin(self, m, call),
            Some(Needs::Grant) => {
                let grant = self.desk.known().grants.get(talk_of(m)).cloned();
                match grant.filter(|g| g.who == who(m) && call["granted"] == true) {
                    None => {
                        Err("Livio said yes to no such task here; ask with desktop_task".into())
                    }
                    Some(_) if tool == "desktop_done" => {
                        self.desk.end(talk_of(m));
                        Ok(json!("done"))
                    }
                    Some(grant) => desktop::act(&grant, tool, input, label),
                }
            }
        })
    }

    /// Everything the staff do on this desktop ends, between two strokes
    fn stop_cursors(&self) -> Res {
        let grants: Vec<String> = self.desk.known().grants.keys().cloned().collect();
        for talk in &grants {
            self.desk.end(talk);
        }
        cursors::clear();
        for talk in &grants {
            let path = format!("/talks/{}/stop", piece(talk));
            self.staff(&Call::new("POST", &path))?;
        }
        Ok(json!({ "stopped": grants }))
    }
}

#[cfg(test)]
pub mod tests {
    use super::super::tests::{LATER, asking, http, server, service};
    use super::*;

    pub fn decide(s: &Arc<Service>, talk: &str, message: i64, yes: bool) -> Res {
        let given = json!({ "talk": talk, "message": message, "approve": yes });
        s.handle(&Params::new("decide", 0, given))
    }

    /// What the desktop answers to a call, once Livio decided
    fn answered(
        s: &Arc<Service>,
        told: &std::sync::mpsc::Receiver<Value>,
        m: Value,
        yes: bool,
    ) -> Value {
        let id = m["id"].as_i64().unwrap();
        s.happened("message", m);
        decide(s, "t", id, yes).unwrap();
        told.recv().unwrap()["results"].clone()
    }

    #[test]
    fn nothing_acts_without_the_yes_of_this_desktop() {
        let answers = (0..6).map(|_| http("202 X", "null")).collect();
        let (url, told) = server(answers);
        let s = service(&url, None, LATER);
        let none = "error: Livio said yes to no such task here; ask with desktop_task";
        let focus = |granted: bool| json!({ "id": "a", "tool": "desktop_focus", "granted": granted, "input": { "window": "0xa1" } });
        // Whatever the service marks, and even with a yes to this one call
        for granted in [true, false] {
            let got = answered(&s, &told, asking("t", 1, focus(granted)), true);
            assert_eq!(got["a"], none);
        }
        // No to the task is no grant, and nothing is told as if it had run
        let task = || json!({ "id": "t", "tool": "desktop_task", "input": { "goal": "Look at it", "apps": ["zen"] } });
        assert_eq!(
            answered(&s, &told, asking("t", 2, task()), false),
            json!({})
        );
        // This talk is known to be Livio's by now: a marked call is answered without a press
        s.happened("message", asking("t", 3, focus(true)));
        assert_eq!(told.recv().unwrap()["results"]["a"], none);
        answered(&s, &told, asking("t", 4, task()), true);
        assert!(s.desk.known().grants.contains_key("t"));
        // Without the mark it is refused with a grant as well
        assert_eq!(
            answered(&s, &told, asking("t", 5, focus(false)), true)["a"],
            none
        );
        // The answer ends, and with it the task
        s.happened("talk", json!({ "id": "t", "state": "idle" }));
        assert!(!s.desk.known().grants.contains_key("t"));
    }

    #[test]
    fn what_was_stopped_is_not_asked_again() {
        let (url, told) = server(vec![http(
            "404 Not Found",
            "{\"error\": \"nothing waits\"}",
        )]);
        let s = service(&url, None, LATER);
        s.desk.here("t");
        let look = json!({ "id": "a", "tool": "desktop_focus", "granted": true, "input": {} });
        let m = asking("t", 1, look);
        s.desk.known().asking.insert(
            1,
            asking("t", 1, json!({ "id": "b", "tool": "desktop_done" })),
        );
        s.do_by_itself(m);
        told.recv().unwrap();
        // Given up for good: it is neither kept nor put before Livio as a question
        assert!(s.desk.known().ran.is_empty());
        assert!(s.desk.known().here.contains("t"));
    }

    #[test]
    fn only_questions_for_livio_are_shown() {
        let s = service("http://127.0.0.1:9", None, LATER);
        let look = json!({ "id": "a", "tool": "desktop_look", "input": {} });
        // Written on another computer: that one answers, and this one leaves it as it is
        let shown = s.happened("message", asking("t", 1, look.clone()));
        assert!(shown["asks"].is_object());
        s.desk.here("t");
        assert!(s.happened("message", asking("t", 2, look))["asks"].is_null());
        let task = json!({ "id": "b", "tool": "desktop_task", "input": {} });
        assert!(s.happened("message", asking("t", 3, task))["asks"].is_object());
    }
}
