//! The service of the session: one socket, `$XDG_RUNTIME_DIR/<id>/assistant.sock`, one JSON object
//! per line, as every service of Strix.
//!
//! A call: `{"id": 7, "method": "chat", "params": {"text": "was steht heute an?"}}`.
//! Its answer: `{"id": 7, "result": ...}` or `{"id": 7, "error": "..."}`.
//!
//! Methods: `status`, `login`, `logout`; `chat`, `confirm`, `conversations`, `transcript`,
//! `actions` (GLaDOS); `items`, `item`, `item_create`, `item_update`, `item_delete`, `calendar`,
//! `messages`, `ack` (the Strix app). GLaDOS's desktop tools run here (desktop.rs).

use crate::{
    auth::{self, Pending, Poll, Token},
    config::{self, Config},
    desktop,
};
use serde_json::{Value, json};
use std::{
    fs,
    io::{BufRead, BufReader, Write},
    os::unix::{
        fs::PermissionsExt,
        net::{UnixListener, UnixStream},
    },
    sync::{Arc, Mutex},
    thread,
    time::Duration,
};

pub struct State {
    cfg: Config,
    token: Mutex<Option<Token>>,
    pending: Mutex<Option<Pending>>,
    /// The desktop's calls that wait for Livio's yes: the conversation and the calls
    waiting: Mutex<Option<(String, Vec<Value>)>>,
}

type Res = Result<Value, String>;

impl State {
    fn token(&self) -> Result<String, String> {
        let mut slot = self.token.lock().map_err(|_| "broken lock")?;
        let t = slot.clone().ok_or("not signed in; run `glados login`")?;
        if auth::now() + 30 < t.until {
            return Ok(t.access);
        }
        match auth::refresh(&self.cfg, &t) {
            Ok(n) => {
                auth::store(&n)?;
                *slot = Some(n.clone());
                Ok(n.access)
            }
            // Only a refresh token the server refuses ends the sign-in. Without an answer (the
            // network not up yet after a start, the server down) it stays, and the next call
            // tries again: forgetting it there signed Livio out at every other start.
            Err(e) if e.rejected => {
                *slot = None;
                auth::forget();
                Err(format!("signed out ({}); run `glados login`", e.message))
            }
            Err(e) => Err(format!(
                "the sign-in server does not answer ({})",
                e.message
            )),
        }
    }

    /// A call to GLaDOS or to the app, with the token; once more after a refresh on 401
    fn http(
        &self,
        base: Option<&String>,
        method: &str,
        path: &str,
        query: &[(&str, String)],
        body: Option<&Value>,
    ) -> Res {
        let base = base.ok_or("the homelab is not set up in assistant.toml")?;
        for attempt in 0..2 {
            let token = self.token()?;
            let mut req = ureq::request(method, &format!("{base}{path}"))
                .set("Authorization", &format!("Bearer {token}"))
                .timeout(Duration::from_secs(300));
            for (k, v) in query {
                req = req.query(k, v);
            }
            let r = match body {
                Some(b) => req.send_json(b.clone()),
                None => req.call(),
            };
            match r {
                Ok(resp) => {
                    let text = resp.into_string().map_err(|e| e.to_string())?;
                    return Ok(if text.is_empty() {
                        Value::Null
                    } else {
                        serde_json::from_str(&text).unwrap_or(Value::String(text))
                    });
                }
                Err(ureq::Error::Status(401, _)) if attempt == 0 => {
                    // The token may have run out early: refresh on the next round
                    if let Ok(mut slot) = self.token.lock()
                        && let Some(t) = slot.as_mut()
                    {
                        t.until = 0;
                    }
                }
                Err(ureq::Error::Status(code, resp)) => {
                    let text = resp.into_string().unwrap_or_default();
                    let msg = serde_json::from_str::<Value>(&text)
                        .ok()
                        .and_then(|v| v["error"].as_str().map(str::to_string))
                        .unwrap_or(text);
                    return Err(format!("{code}: {msg}"));
                }
                Err(e) => return Err(e.to_string()),
            }
        }
        Err("not signed in; run `glados login`".into())
    }

    fn glados(&self, method: &str, path: &str, body: Option<&Value>) -> Res {
        self.http(self.cfg.glados.as_ref(), method, path, &[], body)
    }

    fn app(&self, method: &str, path: &str, query: &[(&str, String)], body: Option<&Value>) -> Res {
        self.http(
            self.cfg.app.as_ref(),
            method,
            &format!("/api{path}"),
            query,
            body,
        )
    }

    fn status(&self) -> Value {
        let token = self.token.lock().ok().and_then(|t| t.clone());
        let pending = self.pending.lock().ok().and_then(|p| p.clone());
        json!({
            "signed_in": token.is_some(),
            "user": token.map(|t| t.user),
            "login": pending,
            "configured": self.cfg.glados.is_some() && self.cfg.app.is_some() && self.cfg.issuer.is_some(),
            "config_file": config::file(),
        })
    }

    fn login(self: &Arc<Self>) -> Res {
        if self.token.lock().map(|t| t.is_some()).unwrap_or(false) {
            return Ok(self.status());
        }
        if let Some(p) = self.pending.lock().ok().and_then(|p| p.clone())
            && auth::now() < p.until
        {
            return Ok(json!({ "code": p.code, "url": p.url, "url_complete": p.url_complete }));
        }
        let p = auth::start(&self.cfg)?;
        *self.pending.lock().map_err(|_| "broken lock")? = Some(p.clone());
        let me = Arc::clone(self);
        let waiting = p.clone();
        thread::spawn(move || {
            let mut interval = waiting.interval;
            loop {
                thread::sleep(Duration::from_secs(interval));
                match auth::poll(&me.cfg, &waiting) {
                    Poll::Waiting => {}
                    Poll::SlowDown => interval += 5,
                    Poll::Done(t) => {
                        if let Err(e) = auth::store(&t) {
                            eprintln!("warning: the sign-in is not kept: {e}");
                        }
                        eprintln!("signed in as {}", t.user);
                        if let Ok(mut slot) = me.token.lock() {
                            *slot = Some(t);
                        }
                        break;
                    }
                    Poll::Failed(e) => {
                        eprintln!("sign-in failed: {e}");
                        break;
                    }
                }
            }
            if let Ok(mut slot) = me.pending.lock() {
                *slot = None;
            }
        });
        Ok(json!({ "code": p.code, "url": p.url, "url_complete": p.url_complete }))
    }

    /// GLaDOS's answer, after the desktop's calls that need no yes ran; the rest waits for Livio
    fn drive(&self, mut reply: Value) -> Res {
        for _ in 0..12 {
            let pending: Vec<Value> = reply["pending"].as_array().cloned().unwrap_or_default();
            let conversation = reply["conversation"].as_str().unwrap_or("").to_string();
            if pending.is_empty() {
                return Ok(reply);
            }
            let all_free = pending
                .iter()
                .all(|w| w["client"] == true && desktop::free(w["tool"].as_str().unwrap_or("")));
            if !all_free {
                if let Some(w) = pending.iter().find(|w| w["client"] == true) {
                    desktop::point(
                        w["tool"].as_str().unwrap_or(""),
                        &w["input"],
                        w["summary"].as_str().unwrap_or(""),
                        true,
                    );
                }
                if let Ok(mut slot) = self.waiting.lock() {
                    *slot = Some((conversation, pending));
                }
                return Ok(reply);
            }
            let results = Self::run_desktop(&pending, true);
            let earlier = reply["actions"].clone();
            reply = self.glados(
                "POST",
                &format!("/chat/{conversation}/confirm"),
                Some(&json!({ "approve": true, "results": results, "desktop": true })),
            )?;
            // What GLaDOS did before she looked stays in the list
            if let (Some(before), Some(after)) = (earlier.as_array(), reply["actions"].as_array()) {
                let all: Vec<Value> = before.iter().chain(after.iter()).cloned().collect();
                reply["actions"] = Value::Array(all);
            }
        }
        Ok(reply)
    }

    /// The desktop's calls among those waiting: all of them with a yes, else only the free ones
    fn run_desktop(waiting: &[Value], approve: bool) -> Value {
        let mut results = serde_json::Map::new();
        for w in waiting.iter().filter(|w| w["client"] == true) {
            let tool = w["tool"].as_str().unwrap_or("");
            if approve || desktop::free(tool) {
                let out = desktop::run(tool, &w["input"], w["summary"].as_str().unwrap_or(""));
                results.insert(w["id"].as_str().unwrap_or("").to_string(), json!(out));
            }
        }
        Value::Object(results)
    }

    fn dispatch(self: &Arc<Self>, method: &str, p: &Value) -> Res {
        let s = |k: &str| p.get(k).and_then(Value::as_str).map(str::to_string);
        let need = |k: &str| s(k).ok_or(format!("{method} needs {k}"));
        match method {
            "status" => Ok(self.status()),
            "login" => self.login(),
            "logout" => {
                if let Ok(mut t) = self.token.lock() {
                    *t = None;
                }
                auth::forget();
                Ok(self.status())
            }
            // GLaDOS
            "chat" => {
                let mut body = json!({ "text": need("text")?, "desktop": desktop::present() });
                if let Some(c) = s("conversation") {
                    body["conversation"] = json!(c);
                }
                let reply = self.glados("POST", "/chat", Some(&body))?;
                self.drive(reply)
            }
            "confirm" => {
                let id = need("conversation")?;
                let approve = p.get("approve").and_then(Value::as_bool).unwrap_or(false);
                let waiting = match self.waiting.lock().ok().and_then(|mut w| w.take()) {
                    Some((conv, calls)) if conv == id => calls,
                    _ => vec![],
                };
                let results = Self::run_desktop(&waiting, approve);
                desktop::hide();
                let reply = self.glados(
                    "POST",
                    &format!("/chat/{id}/confirm"),
                    Some(&json!({ "approve": approve, "results": results, "desktop": desktop::present() })),
                )?;
                self.drive(reply)
            }
            "conversations" => self.glados("GET", "/conversations", None),
            "transcript" => self.glados("GET", &format!("/conversations/{}", need("id")?), None),
            "actions" => self.glados("GET", "/actions", None),
            // The Strix app
            "items" => {
                let mut q = vec![];
                for k in ["kind", "status", "list", "q", "limit"] {
                    match p.get(k) {
                        Some(Value::String(v)) => q.push((k, v.clone())),
                        Some(Value::Number(n)) => q.push((k, n.to_string())),
                        _ => {}
                    }
                }
                self.app("GET", "/items", &q, None)
            }
            "item" => self.app("GET", &format!("/items/{}", need("key")?), &[], None),
            "item_create" => self.app("POST", "/items", &[], Some(p)),
            "item_update" => {
                let key = need("key")?;
                let mut body = p.clone();
                if let Some(o) = body.as_object_mut() {
                    o.remove("key");
                }
                self.app("PATCH", &format!("/items/{key}"), &[], Some(&body))
            }
            "item_delete" => self.app("DELETE", &format!("/items/{}", need("key")?), &[], None),
            "calendar" => self.app(
                "GET",
                "/calendar",
                &[("from", need("from")?), ("to", need("to")?)],
                None,
            ),
            "messages" => {
                let mut q = vec![(
                    "limit",
                    p.get("limit")
                        .and_then(Value::as_i64)
                        .unwrap_or(50)
                        .to_string(),
                )];
                if let Some(a) = p.get("after").and_then(Value::as_i64) {
                    q.push(("after", a.to_string()));
                }
                self.app("GET", "/messages", &q, None)
            }
            "ack" => {
                let id = p.get("id").and_then(Value::as_i64).ok_or("ack needs id")?;
                self.app("POST", &format!("/messages/{id}/ack"), &[], None)
            }
            // Aperture: the plates of the board, and the facility (every machine of the inventory
            // with what the monitoring says about it)
            "board" => self.app("GET", "/board", &[], None),
            "homelab" => self.app("GET", "/homelab/assets", &[], None),
            "board_remove" => {
                let id = p
                    .get("id")
                    .and_then(Value::as_i64)
                    .ok_or("board_remove needs id")?;
                self.app("DELETE", &format!("/board/{id}"), &[], None)
            }
            "search" => self.app(
                "GET",
                "/search",
                &[("q", need("q")?), ("limit", "8".into())],
                None,
            ),
            other => Err(format!("unknown method {other}")),
        }
    }
}

fn answer(state: &Arc<State>, line: &str) -> Value {
    let call: Value = match serde_json::from_str(line) {
        Ok(v) => v,
        Err(e) => return json!({ "error": format!("not JSON: {e}") }),
    };
    let id = call.get("id").cloned().unwrap_or(Value::Null);
    let method = call.get("method").and_then(Value::as_str).unwrap_or("");
    let params = call.get("params").cloned().unwrap_or(json!({}));
    match state.dispatch(method, &params) {
        Ok(result) => json!({ "id": id, "result": result }),
        Err(error) => json!({ "id": id, "error": error }),
    }
}

fn client(state: Arc<State>, stream: UnixStream) {
    let Ok(mut out) = stream.try_clone() else {
        return;
    };
    // Every call in its own thread: a long answer of GLaDOS must not hold up the others; the
    // answers carry the id of their call
    let out_lock = Arc::new(Mutex::new(()));
    for line in BufReader::new(stream).lines() {
        let Ok(line) = line else { break };
        if line.trim().is_empty() {
            continue;
        }
        let state = Arc::clone(&state);
        let Ok(mut out) = out.try_clone() else { break };
        let lock = Arc::clone(&out_lock);
        thread::spawn(move || {
            let reply = format!("{}\n", answer(&state, &line));
            if let Ok(_guard) = lock.lock() {
                let _ = out.write_all(reply.as_bytes());
            }
        });
    }
    let _ = out.flush();
}

/// The messages of the staff as notifications of the desktop, from the last one seen on
fn watch_messages(state: Arc<State>) {
    let seen_file = config::state_dir().join("last-message");
    let mut seen: Option<i64> = fs::read_to_string(&seen_file)
        .ok()
        .and_then(|s| s.trim().parse().ok());
    loop {
        if state.token.lock().map(|t| t.is_some()).unwrap_or(false) {
            let mut q = vec![("limit", "20".to_string())];
            if let Some(s) = seen {
                q.push(("after", s.to_string()));
            }
            if let Ok(Value::Array(list)) = state.app("GET", "/messages", &q, None) {
                // newest first; the first round only remembers where it stands
                let newest = list.iter().filter_map(|m| m["id"].as_i64()).max();
                if seen.is_some() {
                    for m in list.iter().rev() {
                        let title = crate::names::display(m["channel"].as_str().unwrap_or(""));
                        let mut body = m["text"].as_str().unwrap_or("").to_string();
                        if let Some(d) = m["detail"].as_str().filter(|d| !d.is_empty()) {
                            body.push('\n');
                            body.push_str(d);
                        }
                        let urgency = if m["channel"] == "anger" || m["channel"] == "turrets" {
                            "critical"
                        } else {
                            "normal"
                        };
                        // The shell shows the face of who sent it (Staff.qml reads the hint);
                        // other readers get the portrait as the icon where one is installed
                        let channel = m["channel"].as_str().unwrap_or("glados");
                        let mut cmd = std::process::Command::new("notify-send");
                        cmd.args(["--app-name", "GLaDOS", "--urgency", urgency]);
                        cmd.arg(format!("--hint=string:x-strix-staff:{channel}"));
                        if let Some(icon) = std::env::var_os("XDG_DATA_HOME")
                            .map(std::path::PathBuf::from)
                            .or_else(|| {
                                std::env::var_os("HOME")
                                    .map(|h| std::path::PathBuf::from(h).join(".local/share"))
                            })
                            .map(|d| d.join("strix/icons").join(format!("{channel}.png")))
                            .filter(|p| p.is_file())
                        {
                            cmd.arg(format!("--icon={}", icon.display()));
                        }
                        let _ = cmd.args([&title, &body]).status();
                    }
                }
                if let Some(n) = newest.or(seen.or(Some(0))) {
                    seen = Some(n);
                    let _ = fs::create_dir_all(config::state_dir());
                    let _ = fs::write(&seen_file, n.to_string());
                }
            }
        }
        thread::sleep(Duration::from_secs(30));
    }
}

pub fn serve() -> Result<(), String> {
    let cfg = Config::load()?;
    let socket = config::socket()
        .ok_or("XDG_RUNTIME_DIR is not set, so there is no place for the socket")?;
    if let Some(dir) = socket.parent() {
        fs::create_dir_all(dir).map_err(|e| format!("{}: {e}", dir.display()))?;
        let _ = fs::set_permissions(dir, fs::Permissions::from_mode(0o700));
    }
    if UnixStream::connect(&socket).is_ok() {
        return Err(format!(
            "{} is already served by another instance",
            socket.display()
        ));
    }
    let _ = fs::remove_file(&socket);
    let listener = UnixListener::bind(&socket).map_err(|e| format!("{}: {e}", socket.display()))?;
    if cfg.glados.is_none() {
        eprintln!(
            "warning: {} does not say where the homelab is; signing in is not possible",
            config::file().display()
        );
    }
    let state = Arc::new(State {
        token: Mutex::new(auth::load()),
        pending: Mutex::new(None),
        waiting: Mutex::new(None),
        cfg,
    });
    eprintln!("listening on {}", socket.display());
    let watcher = Arc::clone(&state);
    thread::spawn(move || watch_messages(watcher));
    for stream in listener.incoming().flatten() {
        let s = Arc::clone(&state);
        thread::spawn(move || client(s, stream));
    }
    Ok(())
}

/// One call to the service, for the terminal
pub fn call(method: &str, params: Value) -> Res {
    let socket = config::socket().ok_or("XDG_RUNTIME_DIR is not set")?;
    let mut stream = UnixStream::connect(&socket).map_err(|_| {
        format!(
            "the assistant does not run ({}); systemctl --user start {}-assistant",
            socket.display(),
            config::id()
        )
    })?;
    let line = format!(
        "{}\n",
        json!({ "id": 1, "method": method, "params": params })
    );
    stream
        .write_all(line.as_bytes())
        .map_err(|e| e.to_string())?;
    let mut reply = String::new();
    BufReader::new(stream)
        .read_line(&mut reply)
        .map_err(|e| e.to_string())?;
    let v: Value = serde_json::from_str(&reply).map_err(|e| format!("bad answer: {e}"))?;
    if let Some(e) = v.get("error").and_then(Value::as_str) {
        return Err(e.to_string());
    }
    Ok(v.get("result").cloned().unwrap_or(Value::Null))
}
