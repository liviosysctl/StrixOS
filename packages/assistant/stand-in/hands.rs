//! What a member does on Livio's desktop in the middle of an answer (desk.rs says what): each call
//! goes out with the message that is being written, without a title, so nobody is asked, and the
//! next one comes when the desktop has said what became of it.

use crate::{
    desk,
    house::House,
    writer::{End, between, change, did, wait},
};
use serde_json::{Value, json};
use std::{
    sync::mpsc::channel,
    time::{Duration, Instant},
};

/// How long the desktop may take, as in the service
const PATIENCE: Duration = Duration::from_secs(120);
const NO_REPORT: &str = "No result came back from the PC. Look before you do it again.";
/// As long as a model thinks before the next call
const THINKS: Duration = Duration::from_millis(700);

pub enum Hands {
    /// It only looks, for which it needs no yes
    Look,
    /// Livio said yes to this call, and the desktop said that to it
    Task { call: Value, said: Value },
}

/// Whether the desktop did it: a refusal begins with this word
fn worked(said: &Value) -> bool {
    said != NO_REPORT && !said.as_str().is_some_and(|s| s.starts_with("error"))
}

/// Lets the desktop run a call, and gives what it said
fn call(house: &House, talk: &str, id: i64, call: &Value) -> Result<Value, End> {
    let (tell, told) = channel();
    let begun = Instant::now();
    house.things().reports.insert(id, tell);
    change(house, id, |m| {
        m["asks"] = json!({ "title": "", "text": "", "verb": "", "client": true, "calls": [call] });
    });
    let said = loop {
        if let Ok(results) = told.recv_timeout(Duration::from_millis(20)) {
            let name = call["id"].as_str().unwrap_or("");
            break results.get(name).cloned().unwrap_or(json!(NO_REPORT));
        }
        let stopped = !wait(house, talk, Duration::ZERO);
        if stopped || begun.elapsed() > PATIENCE {
            house.things().reports.remove(&id);
            change(house, id, |m| m["asks"] = Value::Null);
            if stopped {
                return Err(End::Stopped);
            }
            break json!(NO_REPORT);
        }
    };
    let step = call["summary"].as_str().unwrap_or("");
    did(
        house,
        id,
        step,
        begun.elapsed().as_millis() as u64,
        worked(&said),
    );
    Ok(said)
}

/// All of it; gives the words it ends with
pub fn run(house: &House, talk: &str, who: &str, id: i64, what: &Hands) -> Result<String, End> {
    let (task, mut said) = match what {
        Hands::Look => {
            let look = desk::call(0, "desktop_look", json!({}), "Looks at the desktop", false);
            return Ok(seen(&call(house, talk, id, &look)?));
        }
        Hands::Task { call, said } => (call, said.clone()),
    };
    let goal = task["input"]["goal"].as_str().unwrap_or("");
    did(
        house,
        id,
        &format!("Began on the desktop: {goal}"),
        0,
        worked(&said),
    );
    if !worked(&said) {
        return Ok("Your desktop did not take it up, so nothing happened there.".into());
    }
    let (mut last, mut whole) = (task.clone(), true);
    while let Some(next) = desk::after(task, &last, &said, worked(&said)) {
        if !house.pace.is_zero() && !wait(house, talk, THINKS) {
            return Err(End::Stopped);
        }
        said = call(house, talk, id, &next)?;
        whole &= worked(&said);
        last = next;
        // The service gives the desktop back when Livio writes in between
        if between(house, talk, who) {
            return Err(End::Between);
        }
    }
    Ok(if whole {
        "That was all of it. Sending it is yours.".into()
    } else {
        "Your desktop did not let me finish it, so I stopped there.".into()
    })
}

fn seen(said: &Value) -> String {
    let windows = said
        .as_str()
        .and_then(|r| serde_json::from_str::<Value>(r).ok())
        .and_then(|r| r["windows"].as_array().map(Vec::len));
    match windows {
        Some(n) => format!("There are {n} windows open."),
        None => format!("I could not see it: {said}"),
    }
}
