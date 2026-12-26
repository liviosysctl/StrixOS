//! One request to the backend of the Strix app, with the token of the sign-in.

use super::{Res, Service};
use serde_json::Value;
use std::time::Duration;

/// How the sentence that says what went wrong names the backend
const WHO: &str = "the Strix app";

/// A window that waits should soon hear that the lab is away
const QUICK: Duration = Duration::from_secs(20);

pub struct Call<'a> {
    pub method: &'a str,
    /// Below `/api`
    pub path: &'a str,
    pub query: Vec<(&'a str, String)>,
    pub body: Option<Value>,
}

impl<'a> Call<'a> {
    pub fn new(method: &'a str, path: &'a str) -> Self {
        Self {
            method,
            path,
            query: vec![],
            body: None,
        }
    }

    pub fn query(mut self, query: Vec<(&'a str, String)>) -> Self {
        self.query = query;
        self
    }

    pub fn json(mut self, body: Value) -> Self {
        self.body = Some(body);
        self
    }
}

/// A piece of a path as it may stand in one: an id of a caller does not lead anywhere else
pub fn piece(text: &str) -> String {
    let mut out = String::new();
    for b in text.bytes() {
        if b.is_ascii_alphanumeric() || b"-_~".contains(&b) || (b == b'.' && text.len() > 2) {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{b:02X}"));
        }
    }
    out
}

/// What the backend answered. It speaks JSON: anything else is a page of a proxy in front of it
fn read(text: &str) -> Res {
    if text.trim().is_empty() {
        return Ok(Value::Null);
    }
    serde_json::from_str(text).map_err(|_| format!("{WHO} gave an answer that cannot be read"))
}

/// Why the backend refused, in one short sentence: its own words where it has some, else its number
pub fn refused(code: u16, text: &str) -> String {
    let said = serde_json::from_str::<Value>(text)
        .ok()
        .and_then(|v| v["error"].as_str().map(str::to_string))
        .and_then(|e| e.lines().next().map(|l| l.trim().to_string()))
        .filter(|e| !e.is_empty());
    match said {
        Some(e) if e.chars().count() > 160 => {
            format!("{}…", e.chars().take(159).collect::<String>().trim_end())
        }
        Some(e) => e,
        None if code >= 500 => format!("{WHO} is in trouble ({code})"),
        None => format!("{WHO} refused that ({code})"),
    }
}

impl Service {
    /// What the backend says to a call; asked once more after a new token on 401
    pub fn app(&self, call: &Call) -> Res {
        let base = self
            .cfg
            .app
            .as_ref()
            .ok_or("the homelab is not set up in assistant.toml")?;
        for attempt in 0..2 {
            let token = self.token()?;
            let mut req = ureq::request(call.method, &format!("{base}/api{}", call.path))
                .timeout(QUICK)
                .set("Authorization", &format!("Bearer {token}"));
            for (k, v) in &call.query {
                req = req.query(k, v);
            }
            let answer = match &call.body {
                None => req.call(),
                Some(v) => req.send_json(v),
            };
            match answer {
                Ok(r) => {
                    let text = r.into_string().map_err(|e| {
                        eprintln!("{} {}: {e}", call.method, call.path);
                        format!("the answer of {WHO} was cut off")
                    })?;
                    return read(&text);
                }
                // The token may have run out early: a new one for the next round
                Err(ureq::Error::Status(401, _)) if attempt == 0 => self.account.outdated(),
                Err(ureq::Error::Status(code, r)) => {
                    return Err(refused(code, &r.into_string().unwrap_or_default()));
                }
                Err(e) => {
                    eprintln!("{} {}: {e}", call.method, call.path);
                    return Err(format!("{WHO} does not answer"));
                }
            }
        }
        Err("not signed in; sign in in the Strix app".into())
    }
}

#[test]
fn an_id_leads_nowhere_else() {
    assert_eq!(piece("5f0c1a10-0000"), "5f0c1a10-0000");
    assert_eq!(piece("../items?x=1"), "..%2Fitems%3Fx%3D1");
    assert_eq!(piece(".."), "%2E%2E");
    assert_eq!(piece("Plan für Mai.md"), "Plan%20f%C3%BCr%20Mai.md");
}
