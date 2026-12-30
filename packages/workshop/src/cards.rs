//! What waits for Livio. Whoever asks puts a card down and waits; the window shows it and writes the answer beside it.
//!
//! A yes that brings something to `main`, to a server or into the system (`"sealed": true`) counts only with the password:
//! the window of polkit asks for it. What a card is about never holds a command: it is words, and whoever asked acts on
//! the answer.

use crate::place;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::{
    fs,
    io::{self, Read, Write},
    path::PathBuf,
    process::{Command, Stdio},
    thread,
    time::Duration,
};

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(tag = "kind", rename_all = "lowercase", deny_unknown_fields)]
pub enum Ask {
    /// The four lines of every approval
    Yes {
        title: String,
        changes: String,
        notice: String,
        checked: String,
        back: String,
        /// Hash and subject
        #[serde(default)]
        commits: Vec<(String, String)>,
        #[serde(default)]
        sealed: bool,
        #[serde(default)]
        from: String,
        #[serde(default)]
        session: String,
    },
    /// A secret that goes straight into the keyring under this name
    Key {
        title: String,
        what: String,
        made: String,
        goes: String,
        name: String,
        #[serde(default)]
        from: String,
        #[serde(default)]
        session: String,
    },
    Question {
        title: String,
        #[serde(default)]
        text: String,
        options: Vec<Choice>,
        #[serde(default)]
        from: String,
        #[serde(default)]
        session: String,
    },
    Look {
        title: String,
        pictures: Vec<Picture>,
        #[serde(default)]
        from: String,
        #[serde(default)]
        session: String,
    },
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Choice {
    pub title: String,
    #[serde(default)]
    pub note: String,
    #[serde(default)]
    pub recommended: bool,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Picture {
    pub title: String,
    pub path: String,
}

impl Ask {
    pub fn parse(text: &str) -> Result<Self, String> {
        let ask: Self = serde_json::from_str(text).map_err(|e| e.to_string())?;
        match &ask {
            Self::Question { options, .. } if !(2..=4).contains(&options.len()) => {
                Err("a question has two to four answers".to_owned())
            }
            Self::Key { name, .. } if !place::plain(name) => {
                Err("the name of a key has letters, digits and hyphens".to_owned())
            }
            Self::Look { pictures, .. } if pictures.is_empty() => {
                Err("there is no picture to look at".to_owned())
            }
            _ => Ok(ask),
        }
    }

    pub fn title(&self) -> &str {
        match self {
            Self::Yes { title, .. }
            | Self::Key { title, .. }
            | Self::Question { title, .. }
            | Self::Look { title, .. } => title,
        }
    }

    /// Whether this word answers it. A key is answered only by being kept, which `window` does
    pub fn takes(&self, word: &str) -> bool {
        match self {
            Self::Yes { .. } => matches!(word, "yes" | "no"),
            Self::Key { .. } => word == "no",
            Self::Question { options, .. } => {
                word.parse::<usize>().is_ok_and(|n| n < options.len())
            }
            Self::Look { .. } => matches!(word, "good" | "wrong"),
        }
    }
}

fn path(id: &str) -> Result<PathBuf, String> {
    if !place::plain(id) {
        return Err("there is no such card".to_owned());
    }
    Ok(place::folder("cards").map_err(|e| e.to_string())?.join(id))
}

/// `ask`: puts the card down and waits. Prints the answer as JSON; without the program the card goes too
pub fn ask() -> Result<(), String> {
    let mut text = String::new();
    io::stdin()
        .read_to_string(&mut text)
        .map_err(|e| e.to_string())?;
    let ask = Ask::parse(&text)?;
    let id = place::now().to_string();
    let card = path(&id)?.with_extension("json");
    let answer = path(&id)?.with_extension("answer");
    let whole = json!({ "id": id, "at": place::now(), "pid": std::process::id(), "ask": ask });
    place::write(&card, &whole.to_string()).map_err(|e| e.to_string())?;
    tell(ask.title());
    loop {
        if let Ok(said) = fs::read_to_string(&answer) {
            let _ = writeln!(io::stdout(), "{said}");
            return Ok(());
        }
        if !card.exists() {
            return Err("the card was taken away".to_owned());
        }
        thread::sleep(Duration::from_millis(400));
    }
}

/// Every card that is kept, the newest first, each with its answer
pub fn all() -> Vec<Value> {
    let Ok(folder) = place::folder("cards") else {
        return Vec::new();
    };
    let files = fs::read_dir(folder)
        .into_iter()
        .flatten()
        .flatten()
        .map(|e| e.path());
    let mut cards: Vec<Value> = files
        .filter(|p| p.extension().is_some_and(|e| e == "json"))
        .filter_map(|p| {
            let mut card: Value = serde_json::from_str(&fs::read_to_string(&p).ok()?).ok()?;
            let answer = fs::read_to_string(p.with_extension("answer")).ok();
            card["answer"] = answer
                .and_then(|a| serde_json::from_str(&a).ok())
                .unwrap_or(Value::Null);
            Some(card)
        })
        .collect();
    cards.sort_by_key(|c| std::cmp::Reverse(c["at"].as_u64()));
    cards
}

/// The answer from the window
pub fn answer(id: &str, word: &str, why: &str) -> Result<(), String> {
    let ask = open(id)?;
    if !ask.takes(word) {
        return Err("that is no answer to this card".to_owned());
    }
    if word == "yes" && matches!(ask, Ask::Yes { sealed: true, .. }) {
        seal()?;
    }
    close(id, word, why)
}

/// Puts a key into the keyring. It goes from the window through a pipe into the program that keeps it, and nowhere else
pub fn key(id: &str, value: &str) -> Result<(), String> {
    let Ask::Key { name, title, .. } = open(id)? else {
        return Err("this card asks for no key".to_owned());
    };
    if value.trim().is_empty() {
        return Err("the field is empty".to_owned());
    }
    let program = format!("{}-keys", place::ID);
    let mut child = Command::new(&program)
        .args(["set", &name, &title])
        .stdin(Stdio::piped())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|e| format!("{program}: {e}"))?;
    let mut to = child.stdin.take().ok_or("the keyring does not listen")?;
    to.write_all(value.trim().as_bytes())
        .map_err(|_| "the keyring does not listen")?;
    drop(to);
    if !child.wait().map_err(|e| e.to_string())?.success() {
        return Err("the keyring did not take it".to_owned());
    }
    close(id, "kept", "")
}

fn open(id: &str) -> Result<Ask, String> {
    let gone = |_| "there is no such card".to_owned();
    let text = fs::read_to_string(path(id)?.with_extension("json")).map_err(gone)?;
    if path(id)?.with_extension("answer").exists() {
        return Err("it is answered already".to_owned());
    }
    let card: Value = serde_json::from_str(&text).map_err(|e| e.to_string())?;
    Ask::parse(&card["ask"].to_string())
}

fn close(id: &str, word: &str, why: &str) -> Result<(), String> {
    let answer = json!({ "word": word, "why": why, "at": place::now() });
    place::write(&path(id)?.with_extension("answer"), &answer.to_string())
        .map_err(|e| e.to_string())
}

/// The password, in the window the system asks with everywhere
fn seal() -> Result<(), String> {
    let action = format!("{}.workshop.yes", place::ID);
    let me = std::process::id().to_string();
    let words = [
        "--action-id",
        &action,
        "--process",
        &me,
        "--allow-user-interaction",
    ];
    let out = Command::new("pkcheck")
        .args(words)
        .stdin(Stdio::null())
        .output();
    let out = out.map_err(|e| format!("pkcheck: {e}"))?;
    if out.status.success() {
        Ok(())
    } else {
        Err("Without the password it is no yes".to_owned())
    }
}

/// A message on the desktop
fn tell(line: &str) {
    let name = format!("{}-workshop", place::ID);
    let hint = format!("string:desktop-entry:{name}");
    let words = [
        "--app-name",
        "Workshop",
        "--icon",
        &name,
        "--hint",
        &hint,
        "Waits for you",
        line,
    ];
    let _ = Command::new("notify-send")
        .args(words)
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .status();
}
