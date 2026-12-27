//! <id>-unlock: the service of root, and what asks it.
//!
//! ```text
//! <id>-unlock             whether a phone unlocks the lock screen
//! <id>-unlock withdraw    no phone does any more
//! <id>-unlock serve       the service, on the socket systemd opened
//! <id>-unlock ask         for PAM (<id>-lock-phone): succeeds when the owner's finger did
//! <id>-unlock password    the lock screen took the password
//! <id>-unlock login       for PAM (greetd): PAM_USER logged in
//! <id>-unlock enrol       root alone, through pkexec: the phone as JSON on stdin
//! ```

use std::io::Read;
use std::process::ExitCode;

use nix::sys::prctl;
use nix::sys::signal::Signal;
use nix::unistd::{User, getppid, getuid};
use serde_json::{Value, json};
use unlock::client::{ask, call, link_of, socket};
use unlock::machine::Real;
use unlock::state::Folder;
use unlock::verify::Verifier;
use unlock::{ID, serve};

fn main() -> ExitCode {
    let command = std::env::args().nth(1);
    let done = match command.as_deref() {
        None | Some("status") => status(),
        Some("withdraw") => call(&socket(), "withdraw", &Value::Null).map(|_| ()),
        Some("serve") => serve_here(),
        Some("ask") => ask_for_pam(),
        Some("password") => call(&socket(), "password", &Value::Null).map(|_| ()),
        Some("login") => login(),
        Some("enrol") => enrol(),
        Some(_) => Err("status, withdraw, serve, ask, password, login or enrol?".into()),
    };
    match done {
        Ok(()) => ExitCode::SUCCESS,
        Err(why) => {
            eprintln!("{ID}-unlock: {why}");
            ExitCode::FAILURE
        }
    }
}

fn serve_here() -> Result<(), String> {
    let listener = serve::from_systemd().ok_or("systemd starts this, with its socket")?;
    let folder = Folder::new(format!("/var/lib/{ID}/unlock"));
    serve::serve(&listener, Verifier::new(Real, folder)).map_err(|e| e.to_string())
}

fn ask_for_pam() -> Result<(), String> {
    // the lock screen took the password meanwhile and stopped PAM: this ends with it, and the
    // verifier sees the connection go
    let parent = getppid();
    prctl::set_pdeathsig(Signal::SIGTERM).map_err(|e| e.to_string())?;
    if getppid() != parent {
        return Err("nobody waits any more".into());
    }
    ask(&socket(), &link_of(getuid().as_raw()))
}

/// Whoever logs in passes here, and it must never stand in the way.
fn login() -> Result<(), String> {
    let is = |name: &str| std::env::var(name).unwrap_or_default();
    if is("PAM_TYPE") != "open_session" {
        return Ok(());
    }
    let user = User::from_name(&is("PAM_USER")).ok().flatten();
    let user = user.ok_or("which user?")?;
    call(&socket(), "login", &json!({ "uid": user.uid.as_raw() })).map(|_| ())
}

fn enrol() -> Result<(), String> {
    if !getuid().is_root() {
        return Err("Settings › Phone sets it up; it asks for the password.".into());
    }
    let mut text = String::new();
    std::io::stdin()
        .take(4096)
        .read_to_string(&mut text)
        .map_err(|e| e.to_string())?;
    let mut phone: Value = serde_json::from_str(&text).map_err(|e| e.to_string())?;
    // for whom says pkexec, not the one who asks
    let uid = std::env::var("PKEXEC_UID").ok();
    let uid = uid.and_then(|uid| uid.parse::<u32>().ok());
    phone["uid"] = json!(uid.ok_or("pkexec starts this")?);
    call(&socket(), "enrol", &phone).map(|_| ())
}

fn status() -> Result<(), String> {
    let status = call(&socket(), "status", &Value::Null)?;
    let says = if status["on"] != json!(true) {
        "No phone unlocks this desktop. Settings › Phone sets it up.".to_owned()
    } else {
        let name = status["name"].as_str().unwrap_or_default();
        match status["closed"].as_str() {
            None => format!("{name} unlocks this desktop."),
            Some(_) => format!("{name} unlocks this desktop again after the password."),
        }
    };
    println!("{says}");
    Ok(())
}
