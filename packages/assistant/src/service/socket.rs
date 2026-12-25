//! The socket and who is connected to it. Every call runs in a thread of its own, so a slow one
//! holds up nobody, and every client has a writer of its own, so one that does not read what it is
//! sent holds up nobody either: it is let go, and comes back by itself.

use super::{Params, Res, Service};
use crate::config;
use serde_json::{Value, json};
use std::{
    collections::HashMap,
    fs,
    io::{BufRead, BufReader, Write},
    net::Shutdown,
    os::unix::{
        fs::PermissionsExt,
        net::{UnixListener, UnixStream},
    },
    sync::{
        Arc, Mutex,
        atomic::{AtomicU64, Ordering},
        mpsc::{Receiver, SyncSender, sync_channel},
    },
    thread,
};

/// How many lines may wait for a client: a long answer, word by word
const WAITING: usize = 4096;

type Lines = Receiver<Arc<str>>;

struct Client {
    out: SyncSender<Arc<str>>,
    stream: UnixStream,
}

#[derive(Default)]
pub struct Clients {
    all: Mutex<HashMap<u64, Client>>,
    last: AtomicU64,
}

fn event(name: &str, data: &Value) -> Arc<str> {
    format!("{}\n", json!({ "event": name, "data": data })).into()
}

impl Clients {
    /// An event for everyone who is connected
    pub fn tell(&self, name: &str, data: &Value) {
        let line = event(name, data);
        if let Ok(mut all) = self.all.lock() {
            all.retain(|_, c| {
                let reads = c.out.try_send(Arc::clone(&line)).is_ok();
                if !reads {
                    let _ = c.stream.shutdown(Shutdown::Both);
                }
                reads
            });
        }
    }

    fn add(&self, stream: &UnixStream) -> Option<(u64, SyncSender<Arc<str>>, Lines)> {
        let (out, lines) = sync_channel(WAITING);
        let client = Client {
            out: out.clone(),
            stream: stream.try_clone().ok()?,
        };
        let id = self.last.fetch_add(1, Ordering::Relaxed) + 1;
        self.all.lock().ok()?.insert(id, client);
        Some((id, out, lines))
    }

    fn remove(&self, id: u64) {
        if let Ok(mut all) = self.all.lock() {
            all.remove(&id);
        }
    }
}

pub fn listen() -> Result<UnixListener, String> {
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
    eprintln!("listening on {}", socket.display());
    Ok(listener)
}

pub fn serve(service: &Arc<Service>, listener: UnixListener) {
    for stream in listener.incoming().flatten() {
        let service = Arc::clone(service);
        thread::spawn(move || client(&service, stream));
    }
}

fn client(service: &Arc<Service>, stream: UnixStream) {
    let Ok(mut writer) = stream.try_clone() else {
        return;
    };
    let Some((id, out, lines)) = service.clients.add(&stream) else {
        return;
    };
    thread::spawn(move || {
        for line in lines {
            if writer.write_all(line.as_bytes()).is_err() {
                break;
            }
        }
    });
    // Whether the stream stands is known from the start
    let _ = out.send(event("link", &json!({ "up": service.link.is_up() })));
    for line in BufReader::new(stream).lines() {
        let Ok(line) = line else { break };
        if line.trim().is_empty() {
            continue;
        }
        let (service, out) = (Arc::clone(service), out.clone());
        thread::spawn(move || {
            let _ = out.send(format!("{}\n", answer(&service, id, &line)).into());
        });
    }
    service.clients.remove(id);
    // Nobody is left to end it: the microphone does not stay open
    service.dictation.forget(id);
}

fn answer(service: &Arc<Service>, client: u64, line: &str) -> Value {
    let call: Value = match serde_json::from_str(line) {
        Ok(v) => v,
        Err(e) => return json!({ "error": format!("not JSON: {e}") }),
    };
    let id = &call["id"];
    let method = call["method"].as_str().unwrap_or("");
    let given = call.get("params").cloned().unwrap_or(json!({}));
    match service.handle(&Params::new(method, client, given)) {
        Ok(result) => json!({ "id": id, "result": result }),
        Err(error) => json!({ "id": id, "error": error }),
    }
}

/// The line of the terminal to the service: calls, and between them what happens
pub struct Line {
    stream: UnixStream,
    lines: BufReader<UnixStream>,
    last: u64,
    /// Events that came while an answer was waited for
    heard: std::collections::VecDeque<(String, Value)>,
}

impl Line {
    pub fn open() -> Result<Self, String> {
        let socket = config::socket().ok_or("XDG_RUNTIME_DIR is not set")?;
        let stream = UnixStream::connect(&socket).map_err(|_| {
            format!(
                "the assistant does not run ({}); systemctl --user start {}-assistant",
                socket.display(),
                config::id()
            )
        })?;
        let lines = BufReader::new(stream.try_clone().map_err(|e| e.to_string())?);
        Ok(Self {
            stream,
            lines,
            last: 0,
            heard: Default::default(),
        })
    }

    fn next(&mut self) -> Result<Value, String> {
        let mut line = String::new();
        match self.lines.read_line(&mut line) {
            Ok(0) => Err("the assistant went away".into()),
            Ok(_) => serde_json::from_str(&line).map_err(|e| format!("bad answer: {e}")),
            Err(e) => Err(e.to_string()),
        }
    }

    pub fn call(&mut self, method: &str, params: Value) -> Res {
        self.last += 1;
        let call = json!({ "id": self.last, "method": method, "params": params });
        self.stream
            .write_all(format!("{call}\n").as_bytes())
            .map_err(|e| e.to_string())?;
        loop {
            let mut v = self.next()?;
            if let Some(name) = v["event"].as_str() {
                self.heard.push_back((name.into(), v["data"].take()));
            } else if let Some(e) = v["error"].as_str() {
                return Err(e.into());
            } else {
                return Ok(v["result"].take());
            }
        }
    }

    /// The next thing that happens
    pub fn event(&mut self) -> Result<(String, Value), String> {
        if let Some(e) = self.heard.pop_front() {
            return Ok(e);
        }
        loop {
            let mut v = self.next()?;
            if let Some(name) = v["event"].as_str() {
                return Ok((name.into(), v["data"].take()));
            }
        }
    }
}

/// One call to the service, for scripts
pub fn call(method: &str, params: Value) -> Res {
    Line::open()?.call(method, params)
}
