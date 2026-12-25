//! What the staff ask of this desktop (desktop.rs runs it): `decide`, `cursors_stop`, and what
//! needs no yes any more because it only looks, or because Livio said yes to the task it belongs
//! to. The service sends that without a title: it is no question, runs as soon as the stream
//! brings it, and the chat does not hear of it.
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
    time::{Duration, Instant},
};

/// How often a running task looks whether it has to end: the lock, its time
const WATCH: Duration = Duration::from_millis(500);
/// Between a yes and the first word of the answer to it the talk may look as if nobody worked in it
const BEGINNING: Duration = Duration::from_secs(3);
/// The seconds before the service is told once more what the desktop did. It waits two minutes.
const TELLING: [u64; 5] = [0, 1, 4, 15, 30];

/// A task Livio said yes to
struct Task {
    /// The message that asked for it: the answer it belongs to comes after that one
    asked: i64,
    since: Instant,
    grant: Arc<Grant>,
}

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
    tasks: HashMap<String, Task>,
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

/// It has no title, so it is no question: Livio is neither asked nor told
fn by_itself(m: &Value) -> bool {
    m["asks"]["title"].as_str().is_none_or(str::is_empty)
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
        let task = self.known().tasks.remove(talk);
        if let Some(t) = task {
            t.grant.end();
            cursors::leave(&t.grant.who);
        }
    }

    /// A task ends with the answer it belongs to, and when Livio writes in between
    fn end_with(&self, m: &Value) {
        let over = self.known().tasks.get(talk_of(m)).is_some_and(|t| {
            let ended = match m["who"].as_str() {
                Some("me") => m["state"] == "queued",
                who => who == Some(&t.grant.who) && m["state"] != "writing",
            };
            ended && m["id"].as_i64() > Some(t.asked)
        });
        if over {
            self.end(talk_of(m));
        }
    }

    /// Nobody works in a talk any more
    fn rests(&self, talk: &str) {
        let begun = |t: &Task| t.since.elapsed() > BEGINNING;
        if self.known().tasks.get(talk).is_some_and(begun) {
            self.end(talk);
        }
    }

    /// Livio said yes to a task: from now on its calls run
    fn begin(&self, service: &Arc<Service>, m: &Value, call: &Value) -> Result<Value, String> {
        let grant = Arc::new(Grant::new(who(m), &call["input"])?);
        self.end(talk_of(m));
        cursors::acts(&grant.who, &grant.goal);
        let talk = talk_of(m).to_string();
        let task = Task {
            asked: m["id"].as_i64().unwrap_or(i64::MAX),
            since: Instant::now(),
            grant: Arc::clone(&grant),
        };
        self.known().tasks.insert(talk.clone(), task);
        let service = Arc::clone(service);
        thread::spawn(move || {
            while !grant.ended() && !hyprland::locked() {
                thread::sleep(WATCH);
            }
            let mut known = service.desk.known();
            // Another task may run in this talk by now
            if known
                .tasks
                .get(&talk)
                .is_some_and(|t| Arc::ptr_eq(&t.grant, &grant))
            {
                known.tasks.remove(&talk);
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
            "talk" if data["state"] == "idle" => {
                self.desk.rests(data["id"].as_str().unwrap_or(""));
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
        self.desk.end_with(m);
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

    /// What runs without Livio is not shown, on whichever computer it runs
    pub fn unasked(&self, m: &mut Value) {
        if asks_the_desktop(m) && by_itself(m) {
            m["asks"] = Value::Null;
        }
    }

    fn do_by_itself(self: &Arc<Self>, m: Value) {
        let mut last = String::new();
        for wait in TELLING {
            thread::sleep(Duration::from_secs(wait));
            match self.answer(&m, true) {
                Ok(_) => return,
                Err(e) => last = e,
            }
            // Livio stopped it, or it took too long: nobody waits for it any more
            let mut known = self.desk.known();
            let asked = m["id"].as_i64().and_then(|id| known.asking.get(&id));
            if asked.map(key) != Some(key(&m)) {
                known.ran.remove(&key(&m));
                return;
            }
        }
        self.desk.known().ran.remove(&key(&m));
        eprintln!("{} could not be told what the desktop did: {last}", who(&m));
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
            _ if !yes => return None,
            None => Err(format!("this desktop does not know {tool}")),
            Some(Needs::Nothing) => desktop::look(who(m), tool, input, label),
            // The yes has to be Livio's, to a question that was put to them
            Some(Needs::Yes) if by_itself(m) => Err("Livio was not asked about this task".into()),
            Some(Needs::Yes) => self.desk.begin(self, m, call),
            Some(Needs::Grant) => {
                let known = self.desk.known();
                let grant = known.tasks.get(talk_of(m)).map(|t| Arc::clone(&t.grant));
                drop(known);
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
        let talks: Vec<String> = self.desk.known().tasks.keys().cloned().collect();
        for talk in &talks {
            self.desk.end(talk);
        }
        cursors::clear();
        for talk in &talks {
            let path = format!("/talks/{}/stop", piece(talk));
            self.staff(&Call::new("POST", &path))?;
        }
        Ok(json!({ "stopped": talks }))
    }
}

#[cfg(test)]
pub mod tests {
    use super::super::tests::{LATER, asking, calling, http, server, service};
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

    const NONE: &str = "error: Livio said yes to no such task here; ask with desktop_task";

    fn focus(granted: bool) -> Value {
        json!({ "id": "a", "tool": "desktop_focus", "granted": granted, "input": { "window": "0xa1" } })
    }

    fn task() -> Value {
        json!({ "id": "t", "tool": "desktop_task", "input": { "goal": "Look at it", "apps": ["zen"] } })
    }

    fn runs(s: &Service) -> bool {
        s.desk.known().tasks.contains_key("t")
    }

    #[test]
    fn nothing_acts_without_the_yes_of_this_desktop() {
        let answers = (0..7).map(|_| http("204 X", "")).collect();
        let (url, told) = server(answers);
        let s = service(&url, None, LATER);
        // Whatever the service marks, and even with a yes to this one call
        for granted in [true, false] {
            let got = answered(&s, &told, asking("t", 1, focus(granted)), true);
            assert_eq!(got["a"], NONE);
        }
        // No to the task is no grant, and nothing is told as if it had run
        let got = answered(&s, &told, asking("t", 2, task()), false);
        assert_eq!(got, json!({}));
        // This talk is known to be Livio's by now: a call is answered without a press. A task that
        // comes this way was put to nobody, and pressing for it makes it no question either
        let ask = |m: Value| {
            s.happened("message", m);
            told.recv().unwrap()["results"].clone()
        };
        assert_eq!(ask(calling("t", 3, focus(true)))["a"], NONE);
        let nobody = "error: Livio was not asked about this task";
        assert_eq!(ask(calling("t", 3, task()))["t"], nobody);
        assert!(!runs(&s));
        answered(&s, &told, asking("t", 4, task()), true);
        assert!(runs(&s));
        // Without the mark it is refused with a grant as well
        assert_eq!(ask(calling("t", 5, focus(false)))["a"], NONE);
        assert!(runs(&s));
    }

    #[test]
    fn a_no_looks_at_nothing() {
        let (url, told) = server(vec![http("204 X", "")]);
        let s = service(&url, None, LATER);
        let look = json!({ "id": "a", "tool": "desktop_look", "input": {} });
        assert_eq!(answered(&s, &told, asking("t", 1, look), false), json!({}));
    }

    #[test]
    fn a_task_ends_with_its_answer() {
        let (url, _told) = server((0..4).map(|_| http("204 X", "")).collect());
        let s = service(&url, None, LATER);
        let says = |who: &str, id: i64, state: &str| {
            s.happened(
                "message",
                json!({ "id": id, "talk": "t", "who": who, "state": state }),
            );
        };
        for (id, who, state) in [
            (10, "glados", "done"),
            (20, "glados", "stopped"),
            (30, "me", "queued"),
        ] {
            s.happened("message", asking("t", id, task()));
            decide(&s, "t", id, true).unwrap();
            // Nobody works in the talk between the yes and the answer
            s.happened("talk", json!({ "id": "t", "state": "idle" }));
            // The question itself, now that it is decided, the answer, and what was said before
            says("glados", id, "done");
            says("glados", id + 1, "writing");
            says("me", id - 1, "queued");
            says("wheatley", id + 1, "done");
            assert!(runs(&s));
            says(who, id + 2, state);
            assert!(!runs(&s), "{who} {state}");
        }
        s.happened("message", asking("t", 40, task()));
        decide(&s, "t", 40, true).unwrap();
        s.desk.known().tasks.get_mut("t").unwrap().since -= BEGINNING;
        s.happened("talk", json!({ "id": "t", "state": "idle" }));
        assert!(!runs(&s));
    }

    #[test]
    fn what_was_stopped_is_not_told_again() {
        let (url, told) = server(vec![http(
            "404 Not Found",
            "{\"error\": \"nothing waits there\"}",
        )]);
        let s = service(&url, None, LATER);
        let done = json!({ "id": "b", "tool": "desktop_done", "granted": true });
        s.desk.known().asking.insert(1, calling("t", 1, done));
        s.do_by_itself(calling("t", 1, focus(true)));
        told.recv().unwrap();
        assert!(s.desk.known().ran.is_empty());
    }

    #[test]
    fn only_questions_for_livio_are_shown() {
        // Nothing listens there: nothing is told, whatever comes
        let s = service("http://127.0.0.1:9", None, LATER);
        let look = json!({ "id": "a", "tool": "desktop_look", "input": {} });
        // Written on another computer, which answers it. Here it is not taken up, and not shown
        let shown = s.happened("message", calling("t", 1, look.clone()));
        assert!(shown["asks"].is_null());
        assert!(s.desk.known().taken.is_empty());
        // The service may ask about anything, if that is how Livio set it
        s.desk.here("t");
        for call in [look, focus(true), task()] {
            assert!(s.happened("message", asking("t", 2, call))["asks"].is_object());
        }
        assert!(s.desk.known().taken.is_empty());
    }
}
