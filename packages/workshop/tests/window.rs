//! What the window asks its program for.

mod common;

use common::*;
use serde_json::json;
use std::{fs, io::Write, process::Stdio, thread, time::Duration};

#[test]
fn the_window_hears_why_a_run_does_not_begin() {
    let place = Place::new("start", &plan("sleep 1", "true"));
    assert!(place.run(&["run", "main"]).status.success());
    let start = json!({ "do": "start", "name": "Trial", "kind": "main" });
    assert!(window(&place, std::slice::from_ref(&start))[0]["error"].is_null());
    place.until(|l| l.last().is_some_and(|l| l["ev"] == "ends"));
    fs::write(place.repo().join("workshop.toml"), "name = 1").unwrap();
    let said = window(&place, std::slice::from_ref(&start));
    assert!(
        said[0]["error"]
            .as_str()
            .is_some_and(|e| !e.trim().is_empty()),
        "{said:?}"
    );
    fs::remove_dir_all(place.repo()).unwrap();
    assert!(window(&place, &[start])[0]["error"].is_string());
}

#[test]
fn a_session_is_opened_once_and_only_when_it_is_known_that_it_rests() {
    let place = Place::new("session", &plan("true", "true"));
    let files = place.0.join(".claude/projects/x");
    fs::create_dir_all(&files).unwrap();
    let line = json!({ "cwd": place.repo(), "lastPrompt": "Hello" }).to_string();
    for id in ["rests", "runs"] {
        fs::write(files.join(format!("{id}.jsonl")), &line).unwrap();
    }
    program(&place, "ghostty", "echo \"$@\" >> \"$HOME/opened\"");
    let ask = |claude: &str| {
        program(&place, "claude", claude);
        let mut helper = place
            .command(&["window"])
            .stdin(Stdio::piped())
            .stdout(Stdio::null())
            .spawn()
            .unwrap();
        let mut to = helper.stdin.take().unwrap();
        for id in ["rests", "rests", "runs"] {
            writeln!(to, "{}", json!({ "id": 1, "do": "go", "session": id })).unwrap();
        }
        thread::sleep(Duration::from_millis(1200));
        drop(to);
        helper.wait().unwrap();
        fs::read_to_string(place.0.join("opened")).unwrap_or_default()
    };
    // It cannot be asked: nothing is opened
    assert_eq!(ask("exit 1"), "");
    let me = std::process::id();
    let opened = ask(&format!(
        "echo 'A word before it'; echo '[{{\"sessionId\":\"runs\",\"pid\":{me},\"status\":\"busy\"}}]'"
    ));
    assert_eq!(opened.lines().count(), 1, "{opened}");
    assert!(opened.contains("--resume rests"));
}
