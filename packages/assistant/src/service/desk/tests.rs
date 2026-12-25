//! What the desktop does without Livio, and what it refuses.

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
        s.happened("talk", json!({ "id": "t", "state": "working" }));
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
