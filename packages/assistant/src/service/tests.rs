//! The service against servers that behave badly: nothing here reaches the lab. What it does when
//! all is well is in tests/service.rs.

use super::{
    Service,
    account::Account,
    http::{Call, refused},
};
use crate::{auth::Token, config::Config};
use serde_json::json;
use std::{
    io::{BufRead, BufReader, Write},
    net::TcpListener,
    sync::Arc,
    thread,
    time::{Duration, Instant},
};

fn service(app: &str, issuer: Option<String>, until: u64) -> Arc<Service> {
    let cfg = Config {
        app: Some(app.into()),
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

/// Answers one request with this, then it is gone
fn server(answer: String) -> String {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let url = format!("http://{}", listener.local_addr().unwrap());
    thread::spawn(move || {
        let (mut stream, _) = listener.accept().unwrap();
        let mut reader = BufReader::new(stream.try_clone().unwrap());
        let mut line = String::new();
        while reader.read_line(&mut line).unwrap() > 0 && !line.trim().is_empty() {
            line.clear();
        }
        stream.write_all(answer.as_bytes()).unwrap();
    });
    url
}

/// An answer as a server sends it
fn http(status: &str, body: &str) -> String {
    let length = body.len();
    format!("HTTP/1.1 {status}\r\nContent-Length: {length}\r\nConnection: close\r\n\r\n{body}")
}

const LATER: u64 = u64::MAX / 2;

#[test]
fn what_goes_wrong_is_one_short_sentence() {
    let page = "<html></html>";
    let half = http("200 OK", &"x".repeat(900)).replace(&"x".repeat(880), "");
    for (answer, said) in [
        (
            http("502 Bad Gateway", page),
            "the Strix app is in trouble (502)",
        ),
        (
            http("200 OK", page),
            "the Strix app gave an answer that cannot be read",
        ),
        (half, "the answer of the Strix app was cut off"),
        (
            http("500 X", r#"{"error":"There is no such item"}"#),
            "There is no such item",
        ),
    ] {
        let s = service(&server(answer), None, LATER);
        assert_eq!(s.app(&Call::new("GET", "/items")).unwrap_err(), said);
    }
    // Nobody there at all
    let gone = TcpListener::bind("127.0.0.1:0").unwrap().local_addr();
    let s = service(&format!("http://{}", gone.unwrap()), None, LATER);
    assert_eq!(
        s.app(&Call::new("GET", "/items")).unwrap_err(),
        "the Strix app does not answer"
    );
    let long = json!({ "error": "x".repeat(900) }).to_string();
    assert_eq!(refused(500, &long).chars().count(), 160);
    assert_eq!(refused(403, ""), "the Strix app refused that (403)");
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
