//! A task on Livio's desktop, as one of the staff would do it (docs/desktop.md): one question for
//! the whole of it, then a call after the other, each answered by the desktop before the next
//! comes. What it touches is named in the question: "click in ghostty". "click in wev, then foot"
//! reaches for a second window that is not in the task, which the desktop refuses. "write much in
//! foot" writes for a while, long enough to be stopped.

use serde_json::{Value, json};

/// What it writes when there is to be much of it: 4000 letters, the most there can be
fn much() -> String {
    "There is a lot to say about backups. "
        .chars()
        .cycle()
        .take(4000)
        .collect()
}

/// The question. "in ghostty and wev" says which programs; without it, it is the browser
pub fn task(who: &str, question: &str) -> Value {
    let (question, beyond) = question.split_once(", then ").unwrap_or((question, ""));
    let writes = if question.contains("much") {
        much()
    } else {
        "Livio".into()
    };
    let named: Vec<&str> = question
        .rsplit_once(" in ")
        .map(|(_, rest)| {
            rest.trim_end_matches(['.', '!', '?'])
                .split([' ', ','])
                .filter(|w| !w.is_empty() && !["the", "and", "browser"].contains(w))
                .collect()
        })
        .unwrap_or_default();
    let (goal, apps) = if named.is_empty() {
        (
            "Fill in the form in the browser".into(),
            json!(["zen", "firefox"]),
        )
    } else {
        (
            format!("Write a line in {}", named.join(" and ")),
            json!(named),
        )
    };
    let name = if who == "wheatley" {
        "Wheatley"
    } else {
        "GLaDOS"
    };
    let text = format!(
        "{name} clicks and types in {}, and nowhere else, for ten minutes at most. Stop it at any time with Super Shift Escape.",
        apps.as_array()
            .into_iter()
            .flatten()
            .filter_map(Value::as_str)
            .collect::<Vec<_>>()
            .join(", ")
    );
    let input = json!({ "goal": goal, "apps": apps, "beyond": beyond, "text": writes });
    let call = call(
        0,
        "desktop_task",
        input,
        &format!("Began on the desktop: {goal}"),
        false,
    );
    json!({ "title": goal, "text": text, "verb": format!("Let {name} do it"), "client": true, "calls": [call] })
}

/// The address of the first window of these programs in what `desktop_look` said
fn window_of(look: &Value, apps: &[&str]) -> Option<Value> {
    let seen: Value = serde_json::from_str(look.as_str()?).ok()?;
    let window = seen["windows"].as_array()?.iter().find(|w| {
        let class = w["class"].as_str().unwrap_or("").to_lowercase();
        apps.iter().any(|a| class.ends_with(a))
    });
    window.map(|w| w["address"].clone())
}

/// As the service says it: what was typed, or how it begins
fn typed(text: &Value) -> String {
    let text = text.as_str().unwrap_or("");
    let begins: String = text.chars().take(60).collect();
    let more = if text.chars().count() > 60 { "…" } else { "" };
    format!("Typed \"{begins}{more}\"")
}

/// A call as the desktop gets it. Its words are those of the service, which says a step as done
pub fn call(n: usize, tool: &str, input: Value, summary: &str, granted: bool) -> Value {
    json!({ "id": format!("t_{n}"), "tool": tool, "input": input, "summary": summary, "granted": granted })
}

fn round(n: usize, tool: &str, input: Value, summary: &str) -> Option<Value> {
    // Looking needs no yes, not even within a task
    Some(call(n, tool, input, summary, tool != "desktop_look"))
}

/// What comes after a call, from what the desktop gave for it; nothing when the task is over
pub fn after(task: &Value, call: &Value, result: &Value, worked: bool) -> Option<Value> {
    let n = call["id"]
        .as_str()
        .and_then(|i| i.strip_prefix("t_")?.parse::<usize>().ok())?;
    let input = &call["input"];
    let window = input["window"].clone();
    let beyond = task["input"]["beyond"].as_str().filter(|b| !b.is_empty());
    if !worked {
        // It gives up what it holds, and says why in its answer
        return (call["tool"] != "desktop_done")
            .then(|| round(n + 1, "desktop_done", json!({}), "Finished on the desktop"))?;
    }
    match call["tool"].as_str()? {
        "desktop_task" if task["input"]["open"].is_string() => round(
            n + 1,
            "desktop_workspace",
            json!({ "number": 4 }),
            "Went to workspace 4",
        ),
        "desktop_workspace" => {
            let open = json!({ "command": task["input"]["open"] });
            round(n + 1, "desktop_open", open, "Started ghostty")
        }
        "desktop_task" => round(n + 1, "desktop_look", json!({}), "Looked at the screens"),
        "desktop_look" => {
            let apps = task["input"]["apps"].as_array()?;
            let apps: Vec<&str> = apps.iter().filter_map(Value::as_str).collect();
            let second = beyond.filter(|_| n > 1);
            match window_of(result, second.as_ref().map_or(&apps, std::slice::from_ref)) {
                Some(w) if second.is_some() => {
                    let input = json!({ "window": w, "x": 120, "y": 90 });
                    round(n + 1, "desktop_click", input, "Clicked")
                }
                Some(w) => {
                    let input = json!({ "window": w });
                    round(n + 1, "desktop_see", input, "Looked at a window")
                }
                None => round(n + 1, "desktop_done", json!({}), "Finished on the desktop"),
            }
        }
        "desktop_see" => {
            let input = json!({ "window": window, "x": 120, "y": 90 });
            round(n + 1, "desktop_click", input, "Clicked")
        }
        "desktop_click" => {
            let input = json!({ "window": window, "text": task["input"]["text"] });
            round(n + 1, "desktop_type", input, &typed(&task["input"]["text"]))
        }
        "desktop_type" => {
            let input = json!({ "window": window, "keys": "Tab" });
            round(n + 1, "desktop_keys", input, "Pressed Tab")
        }
        "desktop_keys" => {
            let input = json!({ "window": window, "x": 120, "y": 90, "down": 3 });
            round(n + 1, "desktop_scroll", input, "Scrolled")
        }
        "desktop_scroll" if beyond.is_some() => {
            round(n + 1, "desktop_look", json!({}), "Looked at the screens")
        }
        "desktop_scroll" | "desktop_open" => {
            round(n + 1, "desktop_done", json!({}), "Finished on the desktop")
        }
        _ => None,
    }
}
