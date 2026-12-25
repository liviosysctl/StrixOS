//! A task on Livio's desktop, as one of the staff would do it (docs/desktop.md): one question for
//! the whole of it, then a call after the other, each answered by the desktop before the next
//! comes. What it touches is named in the question: "click in ghostty".

use serde_json::{Value, json};

/// The question. "in ghostty and wev" says which programs; without it, it is the browser
pub fn task(question: &str) -> Value {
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
    json!({ "title": goal, "verb": "Let GLaDOS do it", "client": true,
        "text": "It touches these windows and no others. The yes is good for ten minutes at most.",
        "calls": [{ "id": "t_0", "tool": "desktop_task", "input": { "goal": goal, "apps": apps }, "summary": goal }] })
}

fn round(n: usize, tool: &str, input: Value, summary: &str) -> Option<Value> {
    Some(
        json!({ "title": summary, "text": "", "verb": "", "client": true, "calls": [{ "id": format!("t_{n}"),
        "tool": tool, "input": input, "summary": summary, "granted": true }] }),
    )
}

/// What comes after a call, from what the desktop gave for it; nothing when the task is over
pub fn after(task: &Value, call: &Value, result: &Value) -> Option<Value> {
    let n = call["id"]
        .as_str()
        .and_then(|i| i.strip_prefix("t_")?.parse::<usize>().ok())?;
    let input = &call["input"];
    let window = input["window"].clone();
    let failed = result.as_str().is_some_and(|r| r.starts_with("error"));
    if failed {
        // It gives up what it holds, and says why in its answer
        return (call["tool"] != "desktop_done")
            .then(|| round(n + 1, "desktop_done", json!({}), "Lets go"))?;
    }
    match call["tool"].as_str()? {
        "desktop_task" if task["input"]["open"].is_string() => round(
            n + 1,
            "desktop_workspace",
            json!({ "number": 4 }),
            "Goes to workspace 4",
        ),
        "desktop_workspace" => {
            let open = json!({ "command": task["input"]["open"] });
            round(n + 1, "desktop_open", open, "Opens a terminal")
        }
        "desktop_task" => round(
            n + 1,
            "desktop_look",
            json!({}),
            "Looks where the window is",
        ),
        "desktop_look" => {
            let seen: Value = serde_json::from_str(result.as_str()?).ok()?;
            let apps = task["input"]["apps"].as_array()?;
            let window = seen["windows"].as_array()?.iter().find(|w| {
                let class = w["class"].as_str().unwrap_or("").to_lowercase();
                apps.iter()
                    .filter_map(Value::as_str)
                    .any(|a| class.ends_with(a))
            });
            match window {
                Some(w) => {
                    let input = json!({ "window": w["address"] });
                    round(n + 1, "desktop_see", input, "Looks at the window")
                }
                None => round(n + 1, "desktop_done", json!({}), "Finds no window for it"),
            }
        }
        "desktop_see" => {
            let input = json!({ "window": window, "x": 120, "y": 90 });
            round(n + 1, "desktop_click", input, "Clicks into the first field")
        }
        "desktop_click" => {
            let input = json!({ "window": window, "text": "Livio" });
            round(n + 1, "desktop_type", input, "Writes the name")
        }
        "desktop_type" => {
            let input = json!({ "window": window, "keys": "Tab" });
            round(n + 1, "desktop_keys", input, "Goes to the next field")
        }
        "desktop_keys" => {
            let input = json!({ "window": window, "x": 120, "y": 90, "down": 3 });
            round(n + 1, "desktop_scroll", input, "Looks further down")
        }
        "desktop_scroll" | "desktop_open" => round(n + 1, "desktop_done", json!({}), "Is done"),
        _ => None,
    }
}
