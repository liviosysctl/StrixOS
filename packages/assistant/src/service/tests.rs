//! The service against servers that behave badly: nothing here reaches the lab. What it does when
//! all is well is in tests/service.rs.

use super::{
    Service,
    account::Account,
    desk::tests::decide,
    http::{Call, refused},
};
use crate::{auth::Token, config::Config};
use serde_json::{Value, json};
use std::{
    io::{BufRead, BufReader, Read, Write},
    net::TcpListener,
    sync::{
        Arc,
        mpsc::{Receiver, channel},
    },
    thread,
    time::{Duration, Instant},
};

pub fn service(staff: &str, issuer: Option<String>, until: u64) -> Arc<Service> {
    let cfg = Config {
        glados: Some(staff.into()),
        issuer,
        ..Config::default()
    };
    let token = Token {
        access: "a".into(),
        refresh: Some("r".into()),
        until,
        user: "Livio".into(),
    };
    Arc::new(Service::new(cfg, Account::with(Some(token))))
}

/// Answers one request after the other with these, then it is gone; what was asked can be heard
pub fn server(answers: Vec<String>) -> (String, Receiver<Value>) {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let url = format!("http://{}", listener.local_addr().unwrap());
    let (tell, hear) = channel();
    thread::spawn(move || {
        for a in answers {
            let (mut stream, _) = listener.accept().unwrap();
            let mut reader = BufReader::new(stream.try_clone().unwrap());
            let (mut length, mut line) = (0, String::new());
            while reader.read_line(&mut line).unwrap() > 0 && !line.trim().is_empty() {
                if let Some(n) = line.to_lowercase().strip_prefix("content-length:") {
                    length = n.trim().parse().unwrap();
                }
                line.clear();
            }
            let mut body = vec![0; length];
            reader.read_exact(&mut body).unwrap();
            let _ = tell.send(serde_json::from_slice(&body).unwrap_or(Value::Null));
            stream.write_all(a.as_bytes()).unwrap();
        }
    });
    (url, hear)
}

/// An answer as a server sends it
pub fn http(status: &str, body: &str) -> String {
    let length = body.len();
    format!("HTTP/1.1 {status}\r\nContent-Length: {length}\r\nConnection: close\r\n\r\n{body}")
}

pub const LATER: u64 = u64::MAX / 2;

#[test]
fn what_goes_wrong_is_one_short_sentence() {
    let page = "<html></html>";
    let half = http("200 OK", &"x".repeat(900)).replace(&"x".repeat(880), "");
    for (answer, said) in [
        (
            http("502 Bad Gateway", page),
            "the staff service is in trouble (502)",
        ),
        (
            http("200 OK", page),
            "the staff service gave an answer that cannot be read",
        ),
        (half, "the answer of the staff service was cut off"),
        (
            http("500 X", r#"{"error":"The model does not hear"}"#),
            "The model does not hear",
        ),
    ] {
        let s = service(&server(vec![answer]).0, None, LATER);
        assert_eq!(s.staff(&Call::new("GET", "/talks")).unwrap_err(), said);
    }
    // Nobody there at all
    let gone = TcpListener::bind("127.0.0.1:0").unwrap().local_addr();
    let s = service(&format!("http://{}", gone.unwrap()), None, LATER);
    assert_eq!(
        s.staff(&Call::new("GET", "/talks")).unwrap_err(),
        "the staff service does not answer"
    );
    let long = json!({ "error": "x".repeat(900) }).to_string();
    assert_eq!(refused("it", 500, &long).chars().count(), 160);
    assert_eq!(refused("it", 403, ""), "it refused that (403)");
}

#[test]
fn a_silent_sign_in_server_does_not_hold_up_the_rest() {
    // It takes the call and never answers
    let silent = TcpListener::bind("127.0.0.1:0").unwrap();
    let issuer = format!("http://{}", silent.local_addr().unwrap());
    let s = service("http://127.0.0.1:9", Some(issuer), 0);
    let asking = Arc::clone(&s);
    thread::spawn(move || asking.token());
    let _held = silent.accept().unwrap();
    let since = Instant::now();
    assert_eq!(s.status()["signed_in"], true);
    assert!(since.elapsed() < Duration::from_secs(1));
}

#[test]
fn what_ran_is_told_again_and_not_done_twice() {
    let (url, told) = server(vec![http("503 X", ""), http("202 X", "null")]);
    let s = service(&url, None, LATER);
    let task = json!({ "id": "a", "tool": "desktop_task", "summary": "",
        "input": { "goal": "Fill in the form", "apps": ["zen"] } });
    s.happened("message", asking("t", 7, task));
    assert!(decide(&s, "t", 7, true).is_err());
    let first = told.recv().unwrap();
    // The task has ended meanwhile; asked again it would begin once more
    s.desk.end("t");
    decide(&s, "t", 7, true).unwrap();
    assert_eq!(told.recv().unwrap(), first);
    assert!(first["results"]["a"].as_str().unwrap().contains("yes"));
}

/// A question about something on this desktop: the answer ends with it, and Livio decides
pub fn asking(talk: &str, id: i64, call: Value) -> Value {
    json!({ "id": id, "talk": talk, "who": "glados", "decided": null, "state": "done",
        "asks": { "title": "Do it", "text": "", "verb": "", "client": true, "calls": [call] } })
}

/// A call in the middle of an answer that is no question
pub fn calling(talk: &str, id: i64, call: Value) -> Value {
    json!({ "id": id, "talk": talk, "who": "glados", "decided": null, "state": "writing",
        "asks": { "title": "", "text": "", "verb": "", "client": true, "calls": [call] } })
}
