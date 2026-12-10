//! What Settings › Keys speaks with the machine's side. pkexec starts it as root after the
//! password; one JSON object goes each way per line, until Settings closes stdin because the
//! page was left. The first line comes unasked: {"ready": true, "keys": [...]}.
//!
//!   {"op": "list"}                                        {"keys": [{name, note, nix, changed, uses}]}
//!   {"op": "show", "name": N}                             {"name": N, "value": V}
//!   {"op": "set", "name": N, "value": V, "note", "nix"}   {"ok": true}
//!   {"op": "delete", "name": N}                           {"ok": true}
//!
//! What fails answers {"error": "..."}. After set and delete the tokens for Nix are written again.

use crate::machine::{self, Key};
use crate::{Result, nix};
use serde_json::{Value, json};
use std::io::{BufRead, Write};

fn keys() -> Result<Value> {
    let keys: Vec<Value> = machine::load(&machine::folder())?
        .iter()
        .map(Key::json)
        .collect();
    Ok(json!({ "keys": keys }))
}

fn answer(request: &Value) -> Result<Value> {
    let dir = machine::folder();
    let field = |f: &str| request[f].as_str().unwrap_or_default();
    match field("op") {
        "list" => keys(),
        "show" => {
            let value = machine::reveal(&dir, field("name"))?;
            Ok(json!({ "name": field("name"), "value": String::from_utf8_lossy(&value) }))
        }
        "set" => {
            if field("value").is_empty() {
                return Err("A key needs a value.".into());
            }
            machine::store(
                &dir,
                field("name"),
                field("note"),
                field("nix"),
                field("value"),
            )?;
            nix::export()?;
            Ok(json!({ "ok": true }))
        }
        "delete" => {
            machine::forget(&dir, field("name"))?;
            nix::export()?;
            Ok(json!({ "ok": true }))
        }
        other => Err(format!("\"{other}\" is not something to ask.")),
    }
}

pub fn run() -> Result<()> {
    machine::root()?;
    let mut out = std::io::stdout();
    let mut say = |line: Value| -> Result<()> {
        writeln!(out, "{line}")
            .and_then(|()| out.flush())
            .map_err(|e| format!("Settings is gone: {e}"))
    };
    let mut first = keys().unwrap_or_else(|e| json!({ "error": e }));
    first["ready"] = json!(true);
    say(first)?;
    for line in std::io::stdin().lock().lines() {
        let line = line.map_err(|e| format!("cannot read: {e}"))?;
        if line.trim().is_empty() {
            continue;
        }
        let reply = serde_json::from_str::<Value>(&line)
            .map_err(|e| format!("not JSON: {e}"))
            .and_then(|request| answer(&request))
            .unwrap_or_else(|e| json!({ "error": e }));
        say(reply)?;
    }
    Ok(())
}
