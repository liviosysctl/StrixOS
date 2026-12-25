//! A talk with the staff in the terminal. `@atlas` at the start says who it is with; without a
//! name it is GLaDOS. The answer is written while it comes, and what needs a yes asks for one.

use super::{bold, live::Live};
use crate::{names, service::Line};
use serde_json::{Value, json};
use std::{
    collections::BTreeMap,
    io::{self, Write},
};

pub struct Talk {
    line: Line,
    pub id: String,
    who: Vec<String>,
}

/// The names at the start of a text, and the text after them
fn named(text: &str) -> (Vec<&str>, &str) {
    let mut names = vec![];
    let mut rest = text.trim();
    while let Some(after) = rest.strip_prefix('@') {
        let end = after.find(char::is_whitespace).unwrap_or(after.len());
        names.push(after[..end].trim_end_matches([',', ':']));
        rest = after[end..].trim_start();
    }
    (names, rest)
}

/// "@P-body" is `pbody`, "@anger" is the Anger Core
fn member(name: &str) -> Result<String, String> {
    let plain = |s: &str| -> String {
        let letters = s.chars().filter(|c| c.is_alphanumeric());
        letters.flat_map(char::to_lowercase).collect()
    };
    let name = plain(name);
    names::STAFF
        .iter()
        .find(|(id, shown)| *id == name || plain(shown) == name)
        .map(|(id, _)| (*id).to_string())
        .ok_or_else(|| {
            let all: Vec<String> = names::STAFF
                .iter()
                .map(|(id, _)| format!("@{id}"))
                .collect();
            format!("Nobody is called that. There are {}.", all.join(", "))
        })
}

fn members(names: &[&str]) -> Result<Vec<String>, String> {
    names.iter().map(|n| member(n)).collect()
}

impl Talk {
    /// A new one with those the text names, and the text without the names
    pub fn new(text: &str) -> Result<(Self, String), String> {
        let (names, rest) = named(text);
        let mut who = members(&names)?;
        if who.is_empty() {
            who.push("glados".into());
        }
        if rest.is_empty() {
            return Err("There is nothing to say to them yet: glados @atlas <text>".into());
        }
        let mut line = Line::open()?;
        let talk = line.call("talk_new", json!({ "who": who }))?;
        let id = talk["id"]
            .as_str()
            .ok_or("the staff service gave no talk")?;
        let id = id.to_string();
        Ok((Self { line, id, who }, rest.to_string()))
    }

    pub fn on(id: &str) -> Result<Self, String> {
        let mut line = Line::open()?;
        let talk = line.call("talk", json!({ "id": id }))?;
        let who = talk["who"].as_array().into_iter().flatten();
        let who = who.filter_map(|w| w.as_str().map(str::to_string)).collect();
        let id = id.to_string();
        Ok(Self { line, id, who })
    }

    /// Says something and shows what comes back, until nobody writes and nothing waits
    pub fn say(&mut self, text: &str) -> Result<(), String> {
        // Who is named and not in the talk yet joins it
        let (names, _) = named(text);
        let mut who = self.who.clone();
        who.extend(members(&names)?);
        who.dedup();
        let new: Vec<&String> = who.iter().filter(|w| !self.who.contains(w)).collect();
        if !new.is_empty() {
            let change = json!({ "id": self.id, "who": who });
            self.line.call("talk_change", change)?;
            self.who = who;
        }
        let asked = self
            .line
            .call("say", json!({ "talk": self.id, "text": text }))?;
        let mut after = asked["id"].as_i64().unwrap_or(0);
        loop {
            let Some(question) = self.answers(&mut after)? else {
                return Ok(());
            };
            let yes = ask(&question["asks"])?;
            let decision = json!({ "talk": self.id, "message": question["id"], "approve": yes });
            self.line.call("decide", decision)?;
        }
    }

    /// Shows the messages after `after` until the talk rests; gives the one that waits for a yes
    fn answers(&mut self, after: &mut i64) -> Result<Option<Value>, String> {
        let mut open: BTreeMap<i64, Value> = BTreeMap::new();
        let mut live = Live::new();
        loop {
            let (event, data) = self.line.event()?;
            let mut rests = false;
            match event.as_str() {
                "message" if data["talk"] == *self.id => {
                    if let Some(id) = data["id"].as_i64() {
                        open.insert(id, data);
                    }
                }
                "delta" if data["talk"] == *self.id => {
                    let m = data["message"].as_i64().and_then(|id| open.get_mut(&id));
                    if let (Some(m), Some(more)) = (m, data["text"].as_str()) {
                        let text = format!("{}{more}", m["text"].as_str().unwrap_or(""));
                        m["text"] = json!(text);
                    }
                }
                // Nothing is told again after a break, and a talk that rests may have rested before
                // it was asked something: the talk itself says how it is
                "talk" if data["id"] == *self.id && data["state"] != "working" => rests = true,
                "link" if data["up"] == true => rests = true,
                _ => continue,
            }
            if rests {
                let talk = self.line.call("talk", json!({ "id": self.id }))?;
                let all = talk["messages"].as_array().cloned().unwrap_or_default();
                let last = all.last().map_or(&Value::Null, |m| &m["who"]);
                rests = talk["state"] != "working" && *last != "me";
                open = all
                    .into_iter()
                    .filter_map(|m| Some((m["id"].as_i64()?, m)))
                    .collect();
            }
            // One after the other: the next begins when the one before is whole
            while let Some(m) = open
                .range(*after + 1..)
                .map(|(_, m)| m)
                .find(|m| m["who"] != "me")
            {
                let who = m["who"].as_str().unwrap_or("");
                let name = (self.who.len() > 1).then(|| names::display(who));
                live.show(m, name.as_deref());
                if m["state"] == "writing" {
                    break;
                }
                live.done();
                live = Live::new();
                *after = m["id"].as_i64().unwrap_or(i64::MAX);
            }
            if rests {
                live.clear();
                let waits = |m: &&Value| m["asks"].is_object() && m["decided"].is_null();
                return Ok(open.values().rev().find(waits).cloned());
            }
        }
    }
}

fn ask(asks: &Value) -> Result<bool, String> {
    println!("{}", bold(asks["title"].as_str().unwrap_or("")));
    if let Some(text) = asks["text"].as_str().filter(|t| !t.is_empty()) {
        println!("{text}");
    }
    print!("Go ahead? [y/N] ");
    io::stdout().flush().ok();
    let mut line = String::new();
    io::stdin()
        .read_line(&mut line)
        .map_err(|e| e.to_string())?;
    Ok(matches!(
        line.trim().to_lowercase().as_str(),
        "y" | "yes" | "j" | "ja"
    ))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn who_is_meant() {
        assert_eq!(
            named("@atlas what do you build?"),
            (vec!["atlas"], "what do you build?")
        );
        assert_eq!(
            named("@Anger, @P-body: los"),
            (vec!["Anger", "P-body"], "los")
        );
        assert_eq!(named("frag @atlas"), (vec![], "frag @atlas"));
        assert_eq!(member("P-body").unwrap(), "pbody");
        assert_eq!(member("Anger").unwrap(), "anger");
        assert!(member("chell").unwrap_err().contains("@atlas"));
    }
}
