//! `<id>-link`, the desktop's end of the link to the phone.
//!
//!   <id>-link serve               the user service
//!   <id>-link serve --trial PORT DIR   a trial beside it, which changes nothing on the machine
//!                                 (trial.rs)
//!   <id>-link send FILE...        send files to the phone
//!   <id>-link pair                print a pairing code for a phone (the QR code is in Settings)
//!   <id>-link clipboard-changed   called by `wl-paste --watch` with the copied text on stdin
//!   <id>-link done STATUS SECONDS COMMAND   called by zsh when a command that ran long ended
//!   <id>-link ssh-login           called by sshd (pam_exec) when a session opens
//!
//! Started from Files as a script ("Send to phone"), it sends the selected files.

mod clipboard;
mod clips;
mod daemon;
mod desks;
mod evening;
mod facts;
mod find;
mod focus;
mod hypr;
mod inbox;
mod input;
mod layout;
mod locked;
mod macros;
mod media;
mod monitor;
mod net;
mod notices;
mod paths;
mod scan;
mod sound;
mod store;
mod system;
mod trial;
mod update;
mod waiting;

use std::io::{BufRead, BufReader, Read, Write};
use std::os::unix::net::UnixStream;
use std::path::Path;
use std::process::ExitCode;
use std::time::Duration;

use serde_json::{Value, json};

fn main() -> ExitCode {
    if let Ok(selected) = std::env::var("NAUTILUS_SCRIPT_SELECTED_FILE_PATHS") {
        let paths: Vec<&str> = selected.lines().filter(|l| !l.is_empty()).collect();
        return report(call("send.files", json!({ "paths": paths })));
    }
    let args: Vec<String> = std::env::args().skip(1).collect();
    match args.first().map(String::as_str) {
        Some("serve") => {
            let port = match args.get(1..) {
                Some([]) | None => None,
                Some([flag, port, dir]) if flag == "--trial" && port.parse::<u16>().is_ok() => {
                    trial::begin(Path::new(dir));
                    port.parse().ok()
                }
                _ => return fail("serve takes nothing, or --trial PORT DIR"),
            };
            let runtime = tokio::runtime::Builder::new_multi_thread()
                .worker_threads(2)
                .enable_all()
                .build()
                .expect("a runtime");
            runtime.block_on(daemon::run(port))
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
        Some("done") if args.len() > 3 => {
            let params = json!({
                "status": args[1].parse::<i64>().unwrap_or(0),
                "seconds": args[2].parse::<u64>().unwrap_or(0),
                "command": args[3..].join(" "),
                "focused": focus::terminal_in_front(),
            });
            // the prompt that called is long back: nobody reads what this prints
            let _ = call("notice.command", params);
            ExitCode::SUCCESS
        }
        Some("ssh-login") => {
            ssh_login();
            ExitCode::SUCCESS
        }
        _ => {
            eprintln!("usage: {} serve | send FILE... | pair", paths::program());
            ExitCode::from(2)
        }
    }
}

/// Tells the link of every user that somebody logged in over SSH. sshd runs this as root when
/// a session opens (PAM_TYPE, PAM_USER and PAM_RHOST come from pam_exec); a link only listens
/// to its own user, so each is called as that user. Nothing here fails or holds up the login:
/// whether the phone has heard of it is not waited for.
fn ssh_login() {
    if std::env::var("PAM_TYPE").as_deref() != Ok("open_session") {
        return;
    }
    let params = json!({
        "user": std::env::var("PAM_USER").unwrap_or_default(),
        "host": std::env::var("PAM_RHOST").unwrap_or_default(),
    });
    let root = unsafe { libc::geteuid() } == 0;
    for (uid, socket) in paths::sockets() {
        // SAFETY: seteuid changes only this short-lived process, which is root again right after
        if root && unsafe { libc::seteuid(uid) } != 0 {
            continue;
        }
        let _ = ask(&socket, "notice.login", params.clone());
        if root {
            unsafe { libc::seteuid(0) };
        }
    }
}

/// One call to the running service of this user.
fn call(method: &str, params: Value) -> Result<Value, String> {
    answer(ask(&paths::socket(), method, params)?)
}

/// Asks the service behind `path`.
fn ask(path: &Path, method: &str, params: Value) -> Result<UnixStream, String> {
    let mut stream = UnixStream::connect(path)
        .map_err(|_| format!("the link service is not running ({})", path.display()))?;
    let patience = Some(Duration::from_secs(5));
    let _ = stream.set_read_timeout(patience);
    let _ = stream.set_write_timeout(patience);
    let request = json!({ "id": 1, "method": method, "params": params });
    stream
        .write_all(format!("{request}\n").as_bytes())
        .map_err(|e| e.to_string())?;
    Ok(stream)
}

/// What it answers; it gives up after a few seconds without one.
fn answer(stream: UnixStream) -> Result<Value, String> {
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
