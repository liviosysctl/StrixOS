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

/// The desktop's calls that wait for Livio's yes
#[derive(Default)]
struct Waiting {
    conversation: String,
    calls: Vec<Value>,
    /// What they gave, once they ran and GLaDOS could not be told
    results: Option<Value>,
}

pub struct State {
    cfg: Config,
    token: Mutex<Option<Token>>,
    /// Held while the token is refreshed
    refreshing: Mutex<()>,
    pending: Mutex<Option<Pending>>,
    waiting: Mutex<Option<Waiting>>,
}

type Res = Result<Value, String>;

/// One request to a server of the lab
struct Call<'a> {
    method: &'a str,
    path: &'a str,
    query: &'a [(&'a str, String)],
    body: Option<&'a Value>,
    limit: Duration,
}

/// What a server answered. Both speak JSON: anything else is a page of a proxy in front of them,
/// and not to be shown as if GLaDOS had said it.
fn read(who: &str, text: &str) -> Res {
    if text.trim().is_empty() {
        return Ok(Value::Null);
    }
    serde_json::from_str(text).map_err(|_| format!("{who} gave an answer that cannot be read"))
}

/// GLaDOS's answer after the desktop's part, with what she had said and done before it: her
/// service gives only what is new in each round
fn joined(before: &Value, mut after: Value) -> Value {
    let said: Vec<&str> = [before, &after]
        .iter()
        .filter_map(|r| r["reply"].as_str())
        .filter(|t| !t.trim().is_empty())
        .collect();
    let said = said.join("\n\n");
    let done: Vec<Value> = [before, &after]
        .iter()
        .filter_map(|r| r["actions"].as_array())
        .flatten()
        .cloned()
        .collect();
    if after.is_object() {
        after["reply"] = json!(said);
        after["actions"] = Value::Array(done);
    }
    after
}

/// Why a server refused, in one short sentence: its own words where it has some, else its number
fn refused(who: &str, code: u16, text: &str) -> String {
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

/// How long a call may take. GLaDOS thinks and works before she answers; the app only looks
/// something up, and a sheet that waits for it should soon hear that it is away.
const THINKING: Duration = Duration::from_secs(300);
const LOOKING_UP: Duration = Duration::from_secs(20);

impl State {
    fn signed_in(&self) -> Result<Token, String> {
        let slot = self.token.lock().map_err(|_| "broken lock")?;
        Ok(slot.clone().ok_or("not signed in; run `glados login`")?)
    }

    fn token(&self) -> Result<String, String> {
        let fresh = |t: &Token| auth::now() + 30 < t.until;
        let t = self.signed_in()?;
        if fresh(&t) {
            return Ok(t.access);
        }
        // One refresh at a time: the refresh token is good for one. The token itself is not
        // locked meanwhile, so `status` answers although the sign-in server does not.
        let _one = self.refreshing.lock().map_err(|_| "broken lock")?;
        let t = self.signed_in()?;
        if fresh(&t) {
            return Ok(t.access);
        }
        match auth::refresh(&self.cfg, &t) {
            Ok(n) => {
                let mut slot = self.token.lock().map_err(|_| "broken lock")?;
                if slot.is_none() {
                    return Err("signed out; run `glados login`".into());
                }
                // Kept here even when it cannot be written: the old one is used up
                if let Err(e) = auth::store(&n) {
                    eprintln!("warning: the sign-in is not kept: {e}");
                }
                *slot = Some(n.clone());
                Ok(n.access)
            }
            // Only a refresh token the server refuses ends the sign-in. Without an answer (the
            // network not up yet after a start, the server down) it stays, and the next call
            // tries again: forgetting it there signed Livio out at every other start.
            Err(e) if e.rejected => {
                if let Ok(mut slot) = self.token.lock() {
                    *slot = None;
                }
                auth::forget();
                Err(format!("signed out ({}); run `glados login`", e.message))
            }
            Err(e) => {
                eprintln!("sign-in server: {}", e.message);
                Err("the sign-in server does not answer".into())
            }
        }
    }

    /// A call to GLaDOS or to the app, with the token; once more after a refresh on 401. `who` is
    /// the one that is asked, for the sentence that says what went wrong.
    fn http(&self, who: &str, base: Option<&String>, call: Call) -> Res {
        let base = base.ok_or("the homelab is not set up in assistant.toml")?;
        for attempt in 0..2 {
            let token = self.token()?;
            let mut req = ureq::request(call.method, &format!("{base}{}", call.path))
                .set("Authorization", &format!("Bearer {token}"))
                .timeout(call.limit);
            for (k, v) in call.query {
                req = req.query(k, v);
            }
            let r = match call.body {
                Some(b) => req.send_json(b.clone()),
                None => req.call(),
            };
            match r {
                Ok(resp) => {
                    let text = resp.into_string().map_err(|e| {
                        eprintln!("{} {}: {e}", call.method, call.path);
                        format!("the answer of {who} was cut off")
                    })?;
                    return read(who, &text);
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
                    return Err(refused(who, code, &resp.into_string().unwrap_or_default()));
                }
                Err(e) => {
                    eprintln!("{} {}: {e}", call.method, call.path);
                    return Err(format!("{who} does not answer"));
                }
            }
        }
        Err("not signed in; run `glados login`".into())
    }

    fn glados(&self, method: &str, path: &str, body: Option<&Value>) -> Res {
        let limit = if method == "POST" {
            THINKING
        } else {
            LOOKING_UP
        };
        let call = Call {
            method,
            path,
            query: &[],
            body,
            limit,
        };
        self.http("GLaDOS", self.cfg.glados.as_ref(), call)
    }

    fn app(&self, method: &str, path: &str, query: &[(&str, String)], body: Option<&Value>) -> Res {
        let call = Call {
            method,
            path: &format!("/api{path}"),
            query,
            body,
            limit: LOOKING_UP,
        };
        self.http("the Strix app", self.cfg.app.as_ref(), call)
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

    /// What waits in a conversation, taken out
    fn take_waiting(&self, conversation: &str) -> Option<Waiting> {
        let mut slot = self.waiting.lock().ok()?;
        slot.take_if(|w| w.conversation == conversation)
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
                    *slot = Some(Waiting {
                        conversation,
                        calls: pending,
                        results: None,
                    });
                }
                return Ok(reply);
            }
            let results = Self::run_desktop(&pending, true);
            let after = self.glados(
                "POST",
                &format!("/chat/{conversation}/confirm"),
                Some(&json!({ "approve": true, "results": results, "desktop": true })),
            )?;
            reply = joined(&reply, after);
        }
        // She goes round in circles: what she still wants needs no yes of his, so he is not
        // asked for one; her service drops it when he writes on
        reply["pending"] = json!([]);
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
                    // He writes on instead of answering: what waited there runs no more
                    // (GLaDOS's service drops it as well), and her cursor stops asking
                    if self.take_waiting(&c).is_some() {
                        desktop::hide();
                    }
                    body["conversation"] = json!(c);
                }
                let reply = self.glados("POST", "/chat", Some(&body))?;
                self.drive(reply)
            }
            "confirm" => {
                let id = need("conversation")?;
                let approve = p.get("approve").and_then(Value::as_bool).unwrap_or(false);
                let waiting = self.take_waiting(&id).unwrap_or_default();
                let results = match waiting.results {
                    Some(ran) => ran,
                    None => Self::run_desktop(&waiting.calls, approve),
                };
                desktop::hide();
                let reply = self.glados(
                    "POST",
                    &format!("/chat/{id}/confirm"),
                    Some(&json!({ "approve": approve, "results": results, "desktop": desktop::present() })),
                );
                match reply {
                    Ok(reply) => self.drive(reply),
                    // It was delivered before: nothing is left to tell
                    Err(e) if e.contains("nothing waits") => Err(e),
                    Err(e) => {
                        // The sheet asks again: then what ran is told, and does not run twice
                        if let Ok(mut slot) = self.waiting.lock() {
                            *slot = Some(Waiting {
                                conversation: id,
                                calls: waiting.calls,
                                results: Some(results),
                            });
                        }
                        Err(e)
                    }
                }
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
            // The docs (Markdown in repositories on Forgejo) and the repositories themselves
            "docs" => self.app("GET", "/docs", &[], None),
            "doc" => self.app(
                "GET",
                "/docs/page",
                &[("repo", need("repo")?), ("path", need("path")?)],
                None,
            ),
            "git" => self.app("GET", "/homelab/git", &[], None),
            "repo" => {
                let repo = need("repo")?;
                if repo.split('/').count() != 2
                    || repo.contains(['?', '#', '%'])
                    || repo.contains("..")
                {
                    return Err(format!("no repository {repo}"));
                }
                self.app("GET", &format!("/homelab/git/{repo}"), &[], None)
            }
            // One thing points to another
            "link" | "unlink" => self.app(
                if method == "link" { "POST" } else { "DELETE" },
                "/links",
                &[],
                Some(&json!({ "src": need("src")?, "dst": need("dst")? })),
            ),
            "incident_resolve" => {
                let key = need("key")?;
                let mut body = p.clone();
                if let Some(o) = body.as_object_mut() {
                    o.remove("key");
                }
                self.app(
                    "POST",
                    &format!("/incidents/{key}/resolve"),
                    &[],
                    Some(&body),
                )
            }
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
        refreshing: Mutex::new(()),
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

#[cfg(test)]
mod tests {
    use super::*;
    use std::net::TcpListener;

    /// The service against a server of the test's own: nothing here reaches the lab
    fn state(glados: Option<String>, issuer: Option<String>, until: u64) -> Arc<State> {
        Arc::new(State {
            cfg: Config {
                glados,
                issuer,
                ..Config::default()
            },
            token: Mutex::new(Some(Token {
                access: "a".into(),
                refresh: Some("r".into()),
                until,
                user: "Livio".into(),
            })),
            refreshing: Mutex::new(()),
            pending: Mutex::new(None),
            waiting: Mutex::new(None),
        })
    }

    /// Answers one request after the other with these; then it is gone
    fn server(answers: Vec<String>) -> String {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let url = format!("http://{}", listener.local_addr().unwrap());
        thread::spawn(move || {
            for a in answers {
                let (mut stream, _) = listener.accept().unwrap();
                let mut reader = BufReader::new(stream.try_clone().unwrap());
                let mut length = 0;
                let mut line = String::new();
                while reader.read_line(&mut line).unwrap() > 0 && line.trim() != "" {
                    if let Some(n) = line.to_lowercase().strip_prefix("content-length:") {
                        length = n.trim().parse().unwrap();
                    }
                    line.clear();
                }
                std::io::Read::read_exact(&mut reader, &mut vec![0; length]).unwrap();
                stream.write_all(a.as_bytes()).unwrap();
            }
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
            (http("502 Bad Gateway", page), "GLaDOS is in trouble (502)"),
            (
                http("200 OK", page),
                "GLaDOS gave an answer that cannot be read",
            ),
            (half, "the answer of GLaDOS was cut off"),
            (
                http("500 X", r#"{"error":"The model does not hear"}"#),
                "The model does not hear",
            ),
        ] {
            let s = state(Some(server(vec![answer])), None, LATER);
            assert_eq!(s.glados("GET", "/actions", None).unwrap_err(), said);
        }
        // Nobody there at all
        let gone = TcpListener::bind("127.0.0.1:0").unwrap().local_addr();
        let s = state(Some(format!("http://{}", gone.unwrap())), None, LATER);
        assert_eq!(
            s.glados("GET", "/actions", None).unwrap_err(),
            "GLaDOS does not answer"
        );
        let long = refused(
            "GLaDOS",
            500,
            &json!({ "error": "x".repeat(900) }).to_string(),
        );
        assert_eq!(long.chars().count(), 160);
        assert_eq!(refused("GLaDOS", 403, ""), "GLaDOS refused that (403)");
    }

    #[test]
    fn a_silent_sign_in_server_does_not_hold_up_the_rest() {
        // It takes the call and never answers
        let silent = TcpListener::bind("127.0.0.1:0").unwrap();
        let issuer = format!("http://{}", silent.local_addr().unwrap());
        let s = state(Some("http://127.0.0.1:9".into()), Some(issuer), 0);
        let asking = Arc::clone(&s);
        thread::spawn(move || asking.token());
        let _held = silent.accept().unwrap();
        let since = std::time::Instant::now();
        assert_eq!(s.status()["signed_in"], true);
        assert!(since.elapsed() < Duration::from_secs(1));
    }

    #[test]
    fn what_ran_is_told_again_and_not_done_twice() {
        let ok = http(
            "200 OK",
            r#"{"conversation":"c","reply":"Done.","pending":[]}"#,
        );
        let bad = http("503 X", "");
        let s = state(Some(server(vec![bad, ok])), None, LATER);
        let call = json!({ "id": "t1", "tool": "desktop_nothing", "client": true, "input": {} });
        *s.waiting.lock().unwrap() = Some(Waiting {
            conversation: "c".into(),
            calls: vec![call],
            results: None,
        });
        let yes = json!({ "conversation": "c", "approve": true });
        assert!(s.dispatch("confirm", &yes).is_err());
        let kept = s.take_waiting("c").unwrap();
        assert_eq!(
            kept.results.as_ref().unwrap()["t1"],
            "error: this desktop does not know desktop_nothing"
        );
        // Another conversation leaves it alone
        *s.waiting.lock().unwrap() = Some(kept);
        assert!(s.take_waiting("d").is_none());
        assert_eq!(s.dispatch("confirm", &yes).unwrap()["reply"], "Done.");
        assert!(s.take_waiting("c").is_none());
    }

    #[test]
    fn what_was_delivered_is_not_told_for_ever() {
        let gone = http(
            "404 Not Found",
            r#"{"error":"nothing waits in this conversation"}"#,
        );
        let s = state(Some(server(vec![gone])), None, LATER);
        *s.waiting.lock().unwrap() = Some(Waiting {
            conversation: "c".into(),
            calls: vec![],
            results: Some(json!({ "t1": "done" })),
        });
        let yes = json!({ "conversation": "c", "approve": true });
        assert_eq!(
            s.dispatch("confirm", &yes).unwrap_err(),
            "nothing waits in this conversation"
        );
        assert!(s.take_waiting("c").is_none());
    }

    #[test]
    fn what_she_said_before_she_looked_stays() {
        let before = json!({ "reply": "It is down.", "actions": ["one"], "pending": [1] });
        let after = json!({ "reply": "", "actions": ["two"], "pending": [] });
        assert_eq!(
            joined(&before, after),
            json!({ "reply": "It is down.", "actions": ["one", "two"], "pending": [] })
        );
        assert_eq!(joined(&before, Value::Null), Value::Null);
    }
}
