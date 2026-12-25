//! What the chat window, the terminal and the desktop get from the service, over its socket.

mod lab;

#[path = "../stand-in/app.rs"]
mod app;
#[path = "../stand-in/desk.rs"]
mod desk;
#[path = "../stand-in/hands.rs"]
mod hands;
#[path = "../stand-in/house.rs"]
mod house;
#[path = "../stand-in/http.rs"]
mod http;
#[path = "../stand-in/livio.rs"]
mod livio;
#[path = "../stand-in/script.rs"]
mod script;
#[path = "../stand-in/server.rs"]
mod server;
#[path = "../stand-in/staff.rs"]
mod staff;
#[path = "../stand-in/workplace.rs"]
mod workplace;
#[path = "../stand-in/writer.rs"]
mod writer;

use lab::{Desktop, until};
use serde_json::{Value, json};
use std::{
    fs,
    net::TcpListener,
    time::{Duration, Instant},
};

fn lab(pace: u64) -> String {
    server::start(0, Duration::from_millis(pace)).unwrap().url
}

fn rests(talk: &str) -> impl Fn(&str, &Value) -> bool + '_ {
    move |event, data| event == "talk" && data["id"] == talk && data["state"] == "idle"
}

#[test]
fn an_answer_comes_word_by_word_to_everyone() {
    let desktop = Desktop::new("words", &lab(2), true);
    let (mut one, mut two) = (desktop.connect(), desktop.connect());
    for c in [&mut one, &mut two] {
        c.heard(|event, data| event == "link" && data["up"] == true);
    }
    let talk = one.begin(&["wheatley", "anxiety"], "How is it going?");
    for c in [&mut one, &mut two] {
        let mut events = c.heard(|event, _| event == "delta");
        events.extend(c.heard(rests(&talk)));
        let mut whole = 0;
        for (_, m) in events
            .iter()
            .filter(|(e, m)| e == "message" && m["state"] == "done")
        {
            if m["who"] == "me" {
                continue;
            }
            whole += 1;
            let words: Vec<&str> = events
                .iter()
                .filter(|(e, d)| e == "delta" && d["message"] == m["id"])
                .filter_map(|(_, d)| d["text"].as_str())
                .collect();
            assert!(words.len() > 10);
            assert_eq!(m["text"], words.concat());
        }
        assert_eq!(whole, 2);
    }
}

#[test]
fn no_call_waits_for_another() {
    let desktop = Desktop::new("beside", &lab(0), true);
    let mut c = desktop.connect();
    let work = c.call("workplace", json!({})).unwrap();
    let id = &work["open"][0]["id"];
    let first = c.call("workplace_frame", json!({ "id": id })).unwrap();
    assert!(fs::metadata(first["path"].as_str().unwrap()).unwrap().len() > 1000);
    // Held by the server until the screen changes, which takes seconds
    let held = c.send(
        "workplace_frame",
        json!({ "id": id, "after": first["frame"] }),
    );
    let since = Instant::now();
    let quick = c.send("staff", json!({}));
    let answer = c.answer();
    assert_eq!(answer["id"], quick);
    assert_eq!(answer["result"].as_array().unwrap().len(), 11);
    assert!(since.elapsed() < Duration::from_secs(1));
    let next = c.answer();
    assert_eq!(next["id"], held);
    assert_ne!(next["result"]["frame"], first["frame"]);
    // Stopped, it is gone and the one that waited has its place
    c.call("workplace_stop", json!({ "id": id })).unwrap();
    let gone = c.call("workplace_frame", json!({ "id": id }));
    assert_eq!(gone.unwrap_err(), "The workplace is gone");
}

#[test]
fn the_stream_comes_back_by_itself() {
    let port = {
        let free = TcpListener::bind("127.0.0.1:0").unwrap();
        free.local_addr().unwrap().port()
    };
    let desktop = Desktop::new("link", &format!("http://127.0.0.1:{port}"), true);
    let mut c = desktop.connect();
    let first = c.heard(|event, _| event == "link");
    assert_eq!(first[0].1["up"], false);
    let away = c.call("talks", json!({})).unwrap_err();
    assert_eq!(away, "the staff service does not answer");
    assert_eq!(c.call("status", json!({})).unwrap()["link"], false);
    server::start(port, Duration::ZERO).unwrap();
    c.heard(|event, data| event == "link" && data["up"] == true);
    assert!(
        !c.call("talks", json!({}))
            .unwrap()
            .as_array()
            .unwrap()
            .is_empty()
    );
    // Signed out, nothing more comes in
    c.call("logout", json!({})).unwrap();
    c.heard(|event, data| event == "link" && data["up"] == false);
    assert!(
        c.call("talks", json!({}))
            .unwrap_err()
            .contains("not signed in")
    );
}

#[test]
fn files_go_in_and_come_out() {
    let desktop = Desktop::new("files", &lab(0), true);
    let mut c = desktop.connect();
    let plan = desktop.dir.join("Plan für Mai.md");
    fs::write(&plan, "# Mai\n").unwrap();
    let sent = c.call("file_send", json!({ "path": plan })).unwrap();
    assert_eq!(sent["name"], "Plan für Mai.md");
    let id = &sent["id"];
    let got = c.call("file_get", json!({ "id": id })).unwrap();
    assert_eq!(got["text"], "# Mai\n");
    c.call("file_change", json!({ "id": id, "text": "# Juni\n" }))
        .unwrap();
    assert_eq!(
        c.call("file_versions", json!({ "id": id }))
            .unwrap()
            .as_array()
            .unwrap()
            .len(),
        2
    );
    let newest = c.call("file_get", json!({ "id": id })).unwrap();
    assert_eq!(newest["text"], "# Juni\n");
    let first = c
        .call("file_get", json!({ "id": id, "version": 1 }))
        .unwrap();
    assert_eq!(first["text"], "# Mai\n");
    let saved = |c: &mut lab::Client| {
        let saved = c.call("file_save", json!({ "id": id })).unwrap();
        saved["path"].as_str().unwrap().to_string()
    };
    assert!(saved(&mut c).ends_with("/Downloads/Plan für Mai.md"));
    assert!(saved(&mut c).ends_with("/Downloads/Plan für Mai (2).md"));
    let gone = c
        .call("file_send", json!({ "path": "/nowhere/x.md" }))
        .unwrap_err();
    assert_eq!(gone, "x.md is not there any more");
    // A picture of the window that is not the chat
    let shot = c.call("window_send", json!({})).unwrap();
    assert_eq!(shot["name"], "Terminal.png");
    // Into the folder of a project
    let kept = c.call("file_keep", json!({ "id": id, "project": "backup" }));
    assert!(kept.is_ok(), "{kept:?}");
}

#[test]
fn a_task_runs_after_one_yes() {
    let desktop = Desktop::new("task", &lab(0), true);
    let mut c = desktop.connect();
    c.heard(|event, data| event == "link" && data["up"] == true);
    let talk = c.begin(&["glados"], "Click through the form");
    let asked = c.heard(|event, m| event == "message" && m["asks"].is_object());
    let m = &asked.last().unwrap().1;
    assert_eq!(m["asks"]["calls"][0]["tool"], "desktop_task");
    // It waits, and says so with its cursor
    let cursor = &desktop.cursors()["glados"];
    assert_eq!(
        (&cursor["asks"], &cursor["label"]),
        (&json!(true), &m["asks"]["title"])
    );
    let yes = json!({ "talk": talk, "message": m["id"], "approve": true });
    c.call("decide", yes).unwrap();
    let after = c.heard(rests(&talk));
    // What belongs to the task is never shown as a question
    let waits = |m: &Value| m["asks"].is_object() && m["decided"].is_null();
    assert!(!after.iter().any(|(e, m)| e == "message" && waits(m)));
    let steps = after
        .iter()
        .filter(|(e, _)| e == "message")
        .filter_map(|(_, m)| m["steps"].as_array())
        .max_by_key(|s| s.len())
        .unwrap();
    // The click ends it: there is no Wayland here for a stroke
    let did: Vec<&str> = steps.iter().filter_map(|s| s["text"].as_str()).collect();
    let expected = [
        "Began on the desktop: Fill in the form in the browser",
        "Looked at the screens",
        "Looked at a window",
        "Clicked",
        "Finished on the desktop",
    ];
    assert_eq!(did, expected);
    until("the cursor to go", || desktop.cursors()["glados"].is_null());
}

#[test]
fn a_look_is_no_question() {
    let desktop = Desktop::new("look", &lab(0), true);
    let mut c = desktop.connect();
    c.heard(|event, data| event == "link" && data["up"] == true);
    c.begin(&["glados"], "Have a look");
    let events =
        c.heard(|event, m| event == "message" && m["who"] == "glados" && m["state"] != "writing");
    let messages: Vec<&Value> = events
        .iter()
        .filter(|(e, m)| e == "message" && m["who"] == "glados")
        .map(|(_, m)| m)
        .collect();
    assert!(
        messages
            .iter()
            .all(|m| m["asks"].is_null() && m["id"] == messages[0]["id"])
    );
    let last = messages.last().unwrap();
    assert_eq!(last["text"], "One moment.\n\nThere are 2 windows open.");
}

#[test]
fn what_livio_does_with_a_talk() {
    let desktop = Desktop::new("talk", &lab(0), true);
    let mut c = desktop.connect();
    c.heard(|event, data| event == "link" && data["up"] == true);
    let messages = |c: &mut lab::Client, talk: &str| -> Vec<Value> {
        let talk = c.call("talk", json!({ "id": talk })).unwrap();
        talk["messages"].as_array().unwrap().clone()
    };
    // Written on instead of answered: that is a no
    let talk = c.begin(&["wheatley"], "Delete the old ones");
    c.heard(|event, m| event == "message" && m["asks"].is_object());
    let said = json!({ "talk": talk, "text": "Which ones?" });
    assert_eq!(c.call("say", said).unwrap()["state"], "queued");
    c.heard(|event, m| event == "message" && m["decided"] == "no");
    c.heard(rests(&talk));
    let before = messages(&mut c, &talk);
    let yes = json!({ "talk": talk, "message": before[1]["id"], "approve": true });
    assert_eq!(
        c.call("decide", yes).unwrap_err(),
        "this was decided already"
    );
    // Written again, an answer keeps its number, and what came after it goes
    let again = json!({ "talk": talk, "message": before[1]["id"] });
    c.call("again", again).unwrap();
    c.heard(|event, data| event == "gone" && data["message"] == before[3]["id"]);
    c.heard(|event, m| event == "message" && m["asks"].is_object());
    let after = messages(&mut c, &talk);
    assert_eq!((after.len(), &after[1]["id"]), (2, &before[1]["id"]));
    // One that paused goes on in the message it had begun
    let all = c.call("talks", json!({ "staff": "adventure" })).unwrap();
    let talk = all[0]["id"].as_str().unwrap();
    let left = messages(&mut c, talk).pop().unwrap();
    assert_eq!(left["state"], "writing");
    c.call("staff_continue", json!({ "id": "adventure" }))
        .unwrap();
    c.heard(rests(talk));
    let whole = messages(&mut c, talk).pop().unwrap();
    assert_eq!(
        (&whole["id"], &whole["state"]),
        (&left["id"], &json!("done"))
    );
    let begins = left["text"].as_str().unwrap();
    assert!(whole["text"].as_str().unwrap().starts_with(begins));
}

#[test]
fn stop_ends_a_task_at_once() {
    let desktop = Desktop::new("stop", &lab(30), true);
    let mut c = desktop.connect();
    c.heard(|event, data| event == "link" && data["up"] == true);
    let talk = c.begin(&["glados"], "Click through the form");
    let asked = c.heard(|event, m| event == "message" && m["asks"].is_object());
    let m = &asked.last().unwrap().1;
    let yes = json!({ "talk": talk, "message": m["id"], "approve": true });
    c.call("decide", yes).unwrap();
    until("the task", || {
        desktop.cursors()["glados"]["acting"] == "Fill in the form in the browser"
    });
    let stopped = c.call("cursors_stop", json!({})).unwrap();
    assert_eq!(stopped["stopped"], json!([talk]));
    assert_eq!(desktop.cursors(), json!({}));
    c.heard(rests(&talk));
    assert_eq!(
        c.call("cursors_stop", json!({})).unwrap()["stopped"],
        json!([])
    );
}

#[test]
fn the_lock_ends_a_task() {
    let desktop = Desktop::new("lock", &lab(30), true);
    let mut c = desktop.connect();
    c.heard(|event, data| event == "link" && data["up"] == true);
    let talk = c.begin(&["glados"], "Click through the form");
    let asked = c.heard(|event, m| event == "message" && m["asks"].is_object());
    let m = &asked.last().unwrap().1;
    let yes = json!({ "talk": talk, "message": m["id"], "approve": true });
    c.call("decide", yes).unwrap();
    until("the task", || {
        !desktop.cursors()["glados"]["acting"].is_null()
    });
    fs::write(desktop.dir.join("locked"), "{\"locked\": true}").unwrap();
    until("the cursor to go", || desktop.cursors()["glados"].is_null());
}

#[test]
fn the_terminal() {
    let desktop = Desktop::new("terminal", &lab(1), true);
    let said = desktop.glados(&["@atlas", "How", "is", "the", "branch?"], "");
    assert!(said.starts_with("The tests pass."), "{said}");
    assert!(said.ends_with("again.\n"), "{said}");
    // The talk goes on; a question is asked, and "no" is told
    let said = desktop.glados(&["-c", "delete them"], "n\n");
    assert!(said.contains("Delete 6 snapshots of DEG-DOC-01"), "{said}");
    assert!(said.contains("Go ahead? [y/N]"), "{said}");
    assert!(said.ends_with("Then it stays as it is.\n"), "{said}");
    assert!(
        desktop
            .glados(&["@chell", "hi"], "")
            .contains("Nobody is called that.")
    );
    assert!(desktop.glados(&["todo"], "").lines().count() > 1);
}

#[test]
fn signing_in() {
    let desktop = Desktop::new("sign-in", &lab(0), false);
    let mut c = desktop.connect();
    assert_eq!(c.call("status", json!({})).unwrap()["signed_in"], false);
    let code = c.call("login", json!({})).unwrap();
    assert_eq!(code["code"], "WDJB-MJHT");
    // The stream stands as soon as Livio confirmed it
    c.heard(|event, data| event == "link" && data["up"] == true);
    let status = c.call("status", json!({})).unwrap();
    assert_eq!(
        (&status["signed_in"], &status["user"]),
        (&json!(true), &json!("Livio"))
    );
}
