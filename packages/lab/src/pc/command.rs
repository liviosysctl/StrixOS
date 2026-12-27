//! The command in a terminal: asks the running service and prints what it says.

use std::io::{BufRead, BufReader};
use std::os::unix::net::UnixStream;
use std::time::Duration;

use link::control;
use serde_json::{Value, json};

use crate::{paths, words};

/// A question that has to go to the homelab may take this long.
const PATIENCE: Duration = Duration::from_secs(45);

fn call(method: &str, params: Value) -> Result<Value, String> {
    control::ask(&paths::socket(), method, params, PATIENCE)
}

/// Prints a list, and first why it is not the newest.
fn print(answer: &Value, documents: &Value) {
    if let Some(old) = words::old(answer) {
        println!("{old}");
    }
    for document in documents.as_array().into_iter().flatten() {
        println!("{}", words::line(document));
    }
}

pub fn status() -> Result<(), String> {
    let account = call("account", Value::Null)?;
    if account["signed_in"] != true {
        println!("Not signed in. Begin with: {} sign-in", paths::program());
        return Ok(());
    }
    let home = call("home", Value::Null)?;
    // the name comes with the first page
    let account = call("account", Value::Null)?;
    match account["user"].as_str().unwrap_or_default() {
        "" => println!("Signed in."),
        user => println!("Signed in as {user}."),
    }
    if let Some(problem) = home["data"]["problem"].as_str() {
        println!("{problem}");
    }
    let bills = &home["data"]["bills"];
    if home["error"].is_null() && bills.as_array().is_some_and(Vec::is_empty) {
        println!("No bill is open.");
    }
    print(&home, bills);
    Ok(())
}

pub fn sign_in() -> Result<(), String> {
    call("account.sign_in", Value::Null)?;
    let mut shown = false;
    loop {
        let account = call("account", Value::Null)?;
        if let Some(error) = account["error"].as_str() {
            return Err(error.to_owned());
        }
        if account["waiting"] != true {
            return if account["signed_in"] == true {
                println!("Signed in.");
                Ok(())
            } else {
                Err("the sign-in was given up".into())
            };
        }
        if let (Some(code), Some(url), false) =
            (account["code"].as_str(), account["url"].as_str(), shown)
        {
            println!("Open {url}\nand confirm the code {code}.");
            shown = true;
        }
        std::thread::sleep(Duration::from_millis(500));
    }
}

pub fn sign_out() -> Result<(), String> {
    call("account.sign_out", Value::Null).map(|_| println!("Signed out."))
}

pub fn documents(view: &str, sought: &str) -> Result<(), String> {
    let answer = call("documents", json!({ "view": view, "q": sought }))?;
    let documents = &answer["data"]["documents"];
    print(&answer, documents);
    if answer["error"].is_null() && documents.as_array().is_some_and(Vec::is_empty) {
        println!("Nothing found.");
    }
    Ok(())
}

pub fn document(id: i64) -> Result<(), String> {
    let answer = call("document", json!({ "id": id }))?;
    if answer["gone"] == true {
        return Err("this document is gone".into());
    }
    if answer["data"].is_null() {
        return Err(words::old(&answer).unwrap_or("this document is not known".into()));
    }
    let text = serde_json::to_string_pretty(&answer["data"]).map_err(|e| e.to_string())?;
    println!("{text}");
    Ok(())
}

pub fn paid(id: i64, on: bool) -> Result<(), String> {
    let document = call("paid", json!({ "id": id, "on": on }))?;
    println!("{}", words::line(&document));
    Ok(())
}

pub fn watch() -> Result<(), String> {
    let path = paths::socket();
    let stream = UnixStream::connect(&path)
        .map_err(|_| format!("the service is not running ({})", path.display()))?;
    for line in BufReader::new(stream).lines() {
        println!("{}", line.map_err(|e| e.to_string())?);
    }
    Err("the service ended".into())
}
