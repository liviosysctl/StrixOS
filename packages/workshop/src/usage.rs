//! How much of the subscription is used. Claude Code says it to its status line after every answer; `usage` is that
//! status line: it keeps the figures and prints them in one short line.

use crate::place;
use serde_json::{Value, json};
use std::{
    fs,
    io::{self, Read},
};

const HOUR: u64 = 3_600_000;
const WEEK: u64 = 7 * 24 * HOUR;

/// What is kept, with what was said now
pub fn with(kept: &Value, said: &Value, now: u64) -> Value {
    let part = |name: &str| {
        let limit = &said["rate_limits"][name];
        let used = limit["used_percentage"].as_f64();
        used.map(|used| json!({ "used": used, "resets": limit["resets_at"] }))
    };
    let mut new = kept.clone();
    if !new.is_object() {
        new = json!({});
    }
    for (name, from) in [("hours", "five_hour"), ("week", "seven_day")] {
        if let Some(part) = part(from) {
            new[name] = part;
            new["at"] = json!(now);
        }
    }
    // One figure an hour for the curve of the week
    let mut way = new["way"].as_array().cloned().unwrap_or_default();
    way.retain(|p| p[0].as_u64().is_some_and(|at| at + WEEK > now));
    if let Some(used) = new["week"]["used"]
        .as_f64()
        .filter(|_| new["at"] == json!(now))
    {
        if way
            .last()
            .is_some_and(|p| p[0].as_u64().unwrap_or(0) / HOUR == now / HOUR)
        {
            way.pop();
        }
        way.push(json!([now, used]));
    }
    new["way"] = json!(way);
    // What each session has cost, to see which one used most
    let mut most = new["sessions"].as_object().cloned().unwrap_or_default();
    most.retain(|_, s| s["at"].as_u64().is_some_and(|at| at + WEEK > now));
    if let (Some(id), Some(cost)) = (
        said["session_id"].as_str(),
        said["cost"]["total_cost_usd"].as_f64(),
    ) {
        most.insert(id.to_owned(), json!({ "at": now, "cost": cost }));
    }
    new["sessions"] = json!(most);
    new
}

pub fn read() -> Value {
    let text = fs::read_to_string(place::state().join("usage.json"));
    text.ok()
        .and_then(|t| serde_json::from_str(&t).ok())
        .unwrap_or(Value::Null)
}

pub fn line(kept: &Value) -> String {
    let part = |name: &str, title: &str| {
        kept[name]["used"]
            .as_f64()
            .map(|used| format!("{title} {used:.0}%"))
    };
    let parts = [part("hours", "5 hours"), part("week", "week")];
    parts.into_iter().flatten().collect::<Vec<_>>().join(", ")
}

pub fn keep() -> Result<(), String> {
    let mut text = String::new();
    io::stdin()
        .read_to_string(&mut text)
        .map_err(|e| e.to_string())?;
    let said = serde_json::from_str(&text).map_err(|e| e.to_string())?;
    let new = with(&read(), &said, place::now());
    let path = place::folder("")
        .map_err(|e| e.to_string())?
        .join("usage.json");
    place::write(&path, &new.to_string()).map_err(|e| e.to_string())?;
    println!("{}", line(&new));
    Ok(())
}
