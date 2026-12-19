//! `glados`: GLaDOS in the terminal, through the assistant of the session.
//!
//!   glados                    a conversation; an empty line or Ctrl-D ends it
//!   glados was steht heute an  one question, in a new conversation
//!   glados -c <text>          on in the last conversation
//!   glados login | logout | status
//!   glados todo               the open to-dos
//!   glados news               what the staff said lately

use crate::{config, names, server::call};
use serde_json::{Value, json};
use std::{
    fs,
    io::{self, BufRead, IsTerminal, Write},
    thread,
    time::Duration,
};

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

/// Shows an answer; asks for what waits; returns the conversation
fn show(mut r: Value) -> Result<String, String> {
    loop {
        let conv = r["conversation"].as_str().unwrap_or("").to_string();
        for a in r["actions"].as_array().cloned().unwrap_or_default() {
            println!("{}", dim(a.as_str().unwrap_or("")));
        }
        let reply = r["reply"].as_str().unwrap_or("");
        if !reply.is_empty() {
            println!("{}", crate::render::markdown(reply));
        }
        let pending = r["pending"].as_array().cloned().unwrap_or_default();
        if pending.is_empty() {
            let _ = fs::create_dir_all(config::state_dir());
            let _ = fs::write(last_file(), &conv);
            return Ok(conv);
        }
        for p in &pending {
            println!(
                "{} {}",
                bold("Bestätigen:"),
                p["summary"].as_str().unwrap_or("")
            );
        }
        print!("Ausführen? [j/N] ");
        io::stdout().flush().ok();
        let mut line = String::new();
        io::stdin().lock().read_line(&mut line).ok();
        let approve = matches!(
            line.trim().to_lowercase().as_str(),
            "j" | "ja" | "y" | "yes"
        );
        r = call(
            "confirm",
            json!({ "conversation": conv, "approve": approve }),
        )?;
    }
}

fn say(conversation: Option<&str>, text: &str) -> Result<String, String> {
    let mut params = json!({ "text": text });
    if let Some(c) = conversation.filter(|c| !c.is_empty()) {
        params["conversation"] = json!(c);
    }
    eprint!("{}", dim("…"));
    let r = call("chat", params);
    eprint!("\r \r");
    show(r?)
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
    let mut conversation = if cont {
        fs::read_to_string(last_file()).ok()
    } else {
        None
    };
    if !words.is_empty() {
        say(conversation.as_deref(), &words.join(" "))?;
        return Ok(());
    }
    // A conversation
    let stdin = io::stdin();
    loop {
        print!("{} ", bold("›"));
        io::stdout().flush().ok();
        let mut line = String::new();
        if stdin
            .lock()
            .read_line(&mut line)
            .map_err(|e| e.to_string())?
            == 0
            || line.trim().is_empty()
        {
            return Ok(());
        }
        match say(conversation.as_deref(), line.trim()) {
            Ok(c) => conversation = Some(c),
            Err(e) => eprintln!("{e}"),
        }
    }
}
