//! The socket and who is connected to it. Every call runs in a thread of its own, so a slow one
//! holds up nobody, and every client has a writer of its own, so one that does not read what it is
//! sent holds up nobody either.

use super::{Params, Res, Service};
use crate::config;
use serde_json::{Value, json};
use std::{
    fs,
    io::{BufRead, BufReader, Write},
    os::unix::{
        fs::PermissionsExt,
        net::{UnixListener, UnixStream},
    },
    sync::{Arc, mpsc::channel},
    thread,
};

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
    let (out, lines) = channel::<String>();
    thread::spawn(move || {
        for line in lines {
            if writer.write_all(line.as_bytes()).is_err() {
                break;
            }
        }
    });
    for line in BufReader::new(stream).lines() {
        let Ok(line) = line else { break };
        if line.trim().is_empty() {
            continue;
        }
        let (service, out) = (Arc::clone(service), out.clone());
        thread::spawn(move || {
            let _ = out.send(format!("{}\n", answer(&service, &line)));
        });
    }
}

fn answer(service: &Arc<Service>, line: &str) -> Value {
    let call: Value = match serde_json::from_str(line) {
        Ok(v) => v,
        Err(e) => return json!({ "error": format!("not JSON: {e}") }),
    };
    let id = &call["id"];
    let method = call["method"].as_str().unwrap_or("");
    let given = call.get("params").cloned().unwrap_or(json!({}));
    match service.handle(&Params::new(method, given)) {
        Ok(result) => json!({ "id": id, "result": result }),
        Err(error) => json!({ "id": id, "error": error }),
    }
}

/// One call to the service, for scripts
pub fn call(method: &str, params: Value) -> Res {
    let socket = config::socket().ok_or("XDG_RUNTIME_DIR is not set")?;
    let mut stream = UnixStream::connect(&socket).map_err(|_| {
        format!(
            "the service does not run ({}); systemctl --user start {}-assistant",
            socket.display(),
            config::id()
        )
    })?;
    let call = json!({ "id": 1, "method": method, "params": params });
    stream
        .write_all(format!("{call}\n").as_bytes())
        .map_err(|e| e.to_string())?;
    let mut line = String::new();
    match BufReader::new(stream).read_line(&mut line) {
        Ok(0) => return Err("the service went away".into()),
        Ok(_) => {}
        Err(e) => return Err(e.to_string()),
    }
    let mut v: Value = serde_json::from_str(&line).map_err(|e| format!("bad answer: {e}"))?;
    match v["error"].as_str() {
        Some(e) => Err(e.into()),
        None => Ok(v["result"].take()),
    }
}
