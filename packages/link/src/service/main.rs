//! `<id>-link`, the desktop's end of the link to the phone.
//!
//!   <id>-link serve               the user service
//!   <id>-link send FILE...        send files to the phone
//!   <id>-link pair                print a pairing code for a phone (the QR code is in Settings)
//!   <id>-link clipboard-changed   called by `wl-paste --watch` with the copied text on stdin
//!
//! Started from Files as a script ("Send to phone"), it sends the selected files.

mod clipboard;
mod daemon;
mod input;
mod layout;
mod media;
mod net;
mod paths;
mod store;
mod system;

use std::io::{BufRead, BufReader, Read, Write};
use std::os::unix::net::UnixStream;
use std::process::ExitCode;

use serde_json::{Value, json};

fn main() -> ExitCode {
    if let Ok(selected) = std::env::var("NAUTILUS_SCRIPT_SELECTED_FILE_PATHS") {
        let paths: Vec<&str> = selected.lines().filter(|l| !l.is_empty()).collect();
        return report(call("send.files", json!({ "paths": paths })));
    }
    let args: Vec<String> = std::env::args().skip(1).collect();
    match args.first().map(String::as_str) {
        Some("serve") => {
            let runtime = tokio::runtime::Builder::new_multi_thread()
                .worker_threads(2)
                .enable_all()
                .build()
                .expect("a runtime");
            runtime.block_on(daemon::run())
        }
        Some("send") if args.len() > 1 => {
            let paths: Vec<String> = args[1..]
                .iter()
                .map(|p| {
                    std::path::absolute(p).map_or_else(|_| p.clone(), |a| a.display().to_string())
                })
                .collect();
            report(call("send.files", json!({ "paths": paths })))
        }
        Some("pair") => match call("pair.start", Value::Null) {
            Ok(result) => {
                println!("{}", result["uri"].as_str().unwrap_or_default());
                ExitCode::SUCCESS
            }
            Err(e) => fail(&e),
        },
        Some("clipboard-changed") => {
            let mut text = String::new();
            if std::io::stdin()
                .take(1 << 20)
                .read_to_string(&mut text)
                .is_err()
            {
                return ExitCode::SUCCESS;
            }
            let _ = call("clipboard.changed", json!({ "text": text }));
            ExitCode::SUCCESS
        }
        _ => {
            eprintln!("usage: {} serve | send FILE... | pair", paths::program());
            ExitCode::from(2)
        }
    }
}

/// One call to the running service.
fn call(method: &str, params: Value) -> Result<Value, String> {
    let path = paths::socket();
    let mut stream = UnixStream::connect(&path)
        .map_err(|_| format!("the link service is not running ({})", path.display()))?;
    let request = json!({ "id": 1, "method": method, "params": params });
    stream
        .write_all(format!("{request}\n").as_bytes())
        .map_err(|e| e.to_string())?;
    for line in BufReader::new(stream).lines() {
        let line = line.map_err(|e| e.to_string())?;
        let Ok(answer) = serde_json::from_str::<Value>(&line) else {
            continue;
        };
        if answer.get("id") != Some(&json!(1)) {
            continue;
        }
        if let Some(error) = answer.get("error").and_then(Value::as_str) {
            return Err(error.to_owned());
        }
        return Ok(answer.get("result").cloned().unwrap_or(Value::Null));
    }
    Err("the link service closed the connection".into())
}

fn report(result: Result<Value, String>) -> ExitCode {
    match result {
        Ok(_) => ExitCode::SUCCESS,
        Err(e) => fail(&e),
    }
}

fn fail(message: &str) -> ExitCode {
    eprintln!("{}: {message}", paths::program());
    ExitCode::FAILURE
}
