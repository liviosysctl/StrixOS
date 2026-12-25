//! `glados`: the staff in the terminal, through the assistant of the session.
//!
//!   glados                    a conversation; an empty line or Ctrl-D ends it
//!   glados was steht heute an  one question, in a new conversation
//!   glados @atlas <text>      the same with somebody else of the staff, or several
//!   glados -c <text>          on in the last conversation
//!   glados login | logout | status
//!   glados todo               the open to-dos
//!   glados news               what the staff said lately

mod live;
mod talk;

use crate::{config, names, service::call};
use serde_json::json;
use std::{
    fs,
    io::{self, BufRead, IsTerminal, Write},
    thread,
    time::Duration,
};
use talk::Talk;

fn dim(s: &str) -> String {
    if io::stdout().is_terminal() {
        format!("\x1b[2m{s}\x1b[0m")
    } else {
        s.to_string()
    }
}

fn bold(s: &str) -> String {
    if io::stdout().is_terminal() {
        format!("\x1b[1m{s}\x1b[0m")
    } else {
        s.to_string()
    }
}

fn last_file() -> std::path::PathBuf {
    config::state_dir().join("last-conversation")
}

fn login() -> Result<(), String> {
    let r = call("login", json!({}))?;
    if r["signed_in"] == true {
        println!("Angemeldet als {}.", r["user"].as_str().unwrap_or("?"));
        return Ok(());
    }
    println!(
        "Öffne {} und bestätige den Code {}.",
        r["url_complete"].as_str().unwrap_or(""),
        bold(r["code"].as_str().unwrap_or(""))
    );
    let _ = std::process::Command::new("xdg-open")
        .arg(r["url_complete"].as_str().unwrap_or(""))
        .stdout(std::process::Stdio::null())
        .stderr(std::process::Stdio::null())
        .spawn();
    for _ in 0..200 {
        thread::sleep(Duration::from_secs(3));
        let s = call("status", json!({}))?;
        if s["signed_in"] == true {
            println!("Angemeldet als {}.", s["user"].as_str().unwrap_or("?"));
            return Ok(());
        }
        if s["login"].is_null() {
            return Err("Die Anmeldung ist abgelaufen oder wurde abgelehnt.".into());
        }
    }
    Err("Keine Bestätigung bekommen.".into())
}

fn ensure_signed_in() -> Result<(), String> {
    let s = call("status", json!({}))?;
    if s["configured"] != true {
        return Err(format!(
            "{} fehlt oder ist unvollständig.",
            s["config_file"].as_str().unwrap_or("assistant.toml")
        ));
    }
    if s["signed_in"] != true {
        login()?;
    }
    Ok(())
}

pub fn run(args: Vec<String>) -> Result<(), String> {
    match args.first().map(String::as_str) {
        Some("login") => return login(),
        Some("logout") => {
            call("logout", json!({}))?;
            println!("Abgemeldet.");
            return Ok(());
        }
        Some("status") => {
            let s = call("status", json!({}))?;
            if s["signed_in"] == true {
                println!("Angemeldet als {}.", s["user"].as_str().unwrap_or("?"));
            } else {
                println!("Nicht angemeldet: glados login");
            }
            return Ok(());
        }
        Some("todo") => {
            ensure_signed_in()?;
            let list = call(
                "items",
                json!({ "kind": "todo", "status": "open", "limit": 200 }),
            )?;
            for t in list.as_array().cloned().unwrap_or_default() {
                let due = t["due"]
                    .as_str()
                    .map(|d| format!("  {}", dim(&d[..d.len().min(10)])))
                    .unwrap_or_default();
                println!(
                    "{}  {}{}",
                    bold(t["key"].as_str().unwrap_or("")),
                    t["title"].as_str().unwrap_or(""),
                    due
                );
            }
            return Ok(());
        }
        Some("news") => {
            ensure_signed_in()?;
            let list = call("messages", json!({ "limit": 15 }))?;
            for m in list.as_array().cloned().unwrap_or_default().iter().rev() {
                let when = m["created_at"]
                    .as_str()
                    .map(|d| d.get(5..16).unwrap_or("").replace('T', " "))
                    .unwrap_or_default();
                println!(
                    "{} {}  {}",
                    dim(&when),
                    bold(&names::display(m["channel"].as_str().unwrap_or(""))),
                    m["text"].as_str().unwrap_or("")
                );
                if let Some(d) = m["detail"].as_str().filter(|d| !d.is_empty()) {
                    println!("  {}", dim(d));
                }
            }
            return Ok(());
        }
        _ => {}
    }
    ensure_signed_in()?;
    let (cont, words) = match args.first().map(String::as_str) {
        Some("-c") => (true, &args[1..]),
        _ => (false, &args[..]),
    };
    let last = fs::read_to_string(last_file()).ok().filter(|_| cont);
    let mut talk = match last.as_deref().map(str::trim).filter(|l| !l.is_empty()) {
        Some(id) => Some(Talk::on(id)?),
        None => None,
    };
    if !words.is_empty() {
        return say(&mut talk, &words.join(" "));
    }
    // A conversation
    let stdin = io::stdin();
    loop {
        print!("{} ", bold("›"));
        io::stdout().flush().ok();
        let mut line = String::new();
        let read = stdin.lock().read_line(&mut line);
        if read.map_err(|e| e.to_string())? == 0 || line.trim().is_empty() {
            return Ok(());
        }
        if let Err(e) = say(&mut talk, line.trim()) {
            eprintln!("{e}");
        }
    }
}

/// Goes on in the talk there is, or begins one, which is the last one from then on
fn say(talk: &mut Option<Talk>, text: &str) -> Result<(), String> {
    if let Some(t) = talk {
        return t.say(text);
    }
    let (new, text) = Talk::new(text)?;
    let _ = fs::create_dir_all(config::state_dir());
    let _ = fs::write(last_file(), &new.id);
    talk.insert(new).say(&text)
}
