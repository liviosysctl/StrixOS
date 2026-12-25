//! One request to a server of the lab, with the token of the sign-in.

use super::{Res, Service};
use serde_json::Value;
use std::{io::Read, time::Duration};

/// Who is asked
#[derive(Clone, Copy, PartialEq)]
pub enum Server {
    /// The staff service (docs/talks.md of StrixApp)
    Staff,
    /// The backend of the Strix app; its routes begin with /api
    App,
}

impl Server {
    /// How the sentence that says what went wrong names it
    fn name(self) -> &'static str {
        match self {
            Self::Staff => "the staff service",
            Self::App => "the Strix app",
        }
    }
}

pub enum Body {
    None,
    Json(Value),
    Bytes(String, Vec<u8>),
}

pub struct Call<'a> {
    pub method: &'a str,
    pub path: &'a str,
    pub query: Vec<(&'a str, String)>,
    pub header: Option<(&'a str, String)>,
    pub body: Body,
    pub limit: Duration,
    /// For an answer that has no end: how long nothing may come before the line counts as broken
    pub silence: Option<Duration>,
}

/// The servers only look something up or take something in: who writes an answer writes it on the
/// stream. A window that waits should soon hear that the lab is away.
pub const QUICK: Duration = Duration::from_secs(20);
/// Twenty megabytes over a slow line
pub const FILE: Duration = Duration::from_secs(180);
/// The most a file may have
pub const LARGEST: u64 = 20 * 1024 * 1024;

impl<'a> Call<'a> {
    pub fn new(method: &'a str, path: &'a str) -> Self {
        Self {
            method,
            path,
            query: vec![],
            header: None,
            body: Body::None,
            limit: QUICK,
            silence: None,
        }
    }

    pub fn query(mut self, query: Vec<(&'a str, String)>) -> Self {
        self.query = query;
        self
    }

    pub fn json(mut self, body: Value) -> Self {
        self.body = Body::Json(body);
        self
    }

    pub fn bytes(mut self, kind: &str, bytes: Vec<u8>) -> Self {
        self.body = Body::Bytes(kind.into(), bytes);
        self.limit = FILE;
        self
    }
}

fn open(call: &Call, url: &str) -> ureq::Request {
    match call.silence {
        Some(silence) => ureq::AgentBuilder::new()
            .timeout_connect(QUICK)
            .timeout_read(silence)
            .build()
            .request(call.method, url),
        None => ureq::request(call.method, url).timeout(call.limit),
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

/// What a server answered. Both speak JSON: anything else is a page of a proxy in front of them
fn read(who: &str, text: &str) -> Res {
    if text.trim().is_empty() {
        return Ok(Value::Null);
    }
    serde_json::from_str(text).map_err(|_| format!("{who} gave an answer that cannot be read"))
}

/// Why a server refused, in one short sentence: its own words where it has some, else its number
pub fn refused(who: &str, code: u16, text: &str) -> String {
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
        None if code >= 500 => format!("{who} is in trouble ({code})"),
        None => format!("{who} refused that ({code})"),
    }
}

impl Service {
    /// The answer of a server, not yet read; asked once more after a new token on 401
    pub fn send(&self, server: Server, call: &Call) -> Result<ureq::Response, String> {
        let who = server.name();
        let base = match server {
            Server::Staff => self.cfg.glados.clone(),
            Server::App => self.cfg.app.as_ref().map(|a| format!("{a}/api")),
        }
        .ok_or("the homelab is not set up in assistant.toml")?;
        for attempt in 0..2 {
            let token = self.token()?;
            let mut req = open(call, &format!("{base}{}", call.path))
                .set("Authorization", &format!("Bearer {token}"));
            for (k, v) in &call.query {
                req = req.query(k, v);
            }
            if let Some((k, v)) = &call.header {
                req = req.set(k, v);
            }
            let answer = match &call.body {
                Body::None => req.call(),
                Body::Json(v) => req.send_json(v),
                Body::Bytes(kind, bytes) => req.set("Content-Type", kind).send_bytes(bytes),
            };
            match answer {
                Ok(r) => {
                    if server == Server::Staff && call.silence.is_none() {
                        self.link.reached();
                    }
                    return Ok(r);
                }
                // The token may have run out early: a new one for the next round
                Err(ureq::Error::Status(401, _)) if attempt == 0 => self.account.outdated(),
                Err(ureq::Error::Status(code, r)) => {
                    return Err(refused(who, code, &r.into_string().unwrap_or_default()));
                }
                Err(e) => {
                    eprintln!("{} {}: {e}", call.method, call.path);
                    return Err(format!("{who} does not answer"));
                }
            }
        }
        Err("not signed in; run `glados login`".into())
    }

    pub fn ask(&self, server: Server, call: &Call) -> Res {
        let who = server.name();
        let text = self.send(server, call)?.into_string().map_err(|e| {
            eprintln!("{} {}: {e}", call.method, call.path);
            format!("the answer of {who} was cut off")
        })?;
        read(who, &text)
    }

    pub fn staff(&self, call: &Call) -> Res {
        self.ask(Server::Staff, call)
    }

    pub fn app(&self, call: &Call) -> Res {
        self.ask(Server::App, call)
    }

    /// The bytes of a file, and the name the server gives it
    pub fn fetch(&self, server: Server, call: &Call) -> Result<(Option<String>, Vec<u8>), String> {
        let answer = self.send(server, call)?;
        let name = answer.header("Content-Disposition").and_then(name_in);
        let mut bytes = vec![];
        answer
            .into_reader()
            .take(LARGEST + 1)
            .read_to_end(&mut bytes)
            .map_err(|_| format!("the answer of {} was cut off", server.name()))?;
        Ok((name, bytes))
    }
}

/// The name in `attachment; filename="backup-plan.md"`; the form with its own encoding wins
fn name_in(header: &str) -> Option<String> {
    let part = |key: &str| {
        header.split(';').find_map(|p| {
            let value = p.trim().strip_prefix(key)?;
            Some(value.trim_matches('"').to_string())
        })
    };
    part("filename*=")
        .and_then(|v| v.split_once("''").map(|(_, n)| super::files::unescaped(n)))
        .or_else(|| part("filename="))
        .filter(|n| !n.is_empty())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_id_leads_nowhere_else() {
        assert_eq!(piece("5f0c1a10-0000"), "5f0c1a10-0000");
        assert_eq!(piece("../staff?x=1"), "..%2Fstaff%3Fx%3D1");
        assert_eq!(piece(".."), "%2E%2E");
        assert_eq!(piece("Plan für Mai.md"), "Plan%20f%C3%BCr%20Mai.md");
    }

    #[test]
    fn the_name_a_server_gives() {
        assert_eq!(
            name_in("attachment; filename=\"backup-plan.md\"").as_deref(),
            Some("backup-plan.md")
        );
        assert_eq!(
            name_in("attachment; filename=\"x\"; filename*=UTF-8''B%C3%BCro.md").as_deref(),
            Some("Büro.md")
        );
        assert_eq!(name_in("inline"), None);
    }
}
