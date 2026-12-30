//! What waits for the person. Whoever asks puts a card down and waits; the window shows it and writes beside it what was
//! pressed. The one who waits judges that, and alone says what the answer is:
//!
//!   <id>.json      the card, held by the program that waits
//!   <id>.press     what was pressed in the window, until it is judged
//!   <id>.refused   why that was no answer: the password was missing
//!   <id>.answer    the answer
//!
//! A yes brings something to `main`, to a server or into the system, so it counts only with the password: the window of
//! polkit asks for it. A card for less than that says `"sealed": false`. The password proves to the one who asked that a
//! person was there. It holds nobody back who never asks. What a card is about never holds a command: it is words, and
//! whoever asked acts on the answer.

use crate::{after, ask::Ask, desk, place, runs};
use serde_json::{Value, json};
use std::{
    fs,
    io::{self, Read, Write},
    path::{Path, PathBuf},
    thread,
    time::Duration,
};

/// How many cards are shown, with those that are answered
const SHOWN: usize = 30;

fn path(id: &str) -> Result<PathBuf, String> {
    if !place::plain(id) {
        return Err("there is no such card".to_owned());
    }
    Ok(place::folder("cards").map_err(|e| e.to_string())?.join(id))
}

fn read(path: &Path) -> Option<Value> {
    serde_json::from_str(&fs::read_to_string(path).ok()?).ok()
}

/// `ask`: puts the card down and waits. Prints the answer as JSON; without the program the card goes too
pub fn ask() -> Result<(), String> {
    let mut text = String::new();
    io::stdin()
        .read_to_string(&mut text)
        .map_err(|e| e.to_string())?;
    let ask = Ask::parse(&text)?;
    if let Ask::Look { pictures, .. } = &ask
        && let Some(gone) = pictures.iter().find(|p| {
            let path = Path::new(&p.path);
            !path.is_absolute() || !path.is_file()
        })
    {
        return Err(format!("{}: there is no such picture", gone.path));
    }
    tidy();
    // Held for as long as somebody waits for the answer: a card nobody waits for is not shown
    let (id, mut held) = place::new("cards", "json").map_err(|e| e.to_string())?;
    let there = match &ask {
        Ask::Key { name, .. } => desk::has_key(name),
        _ => false,
    };
    let card = json!({ "id": id, "at": place::now(), "ask": ask, "there": there });
    writeln!(held, "{card}").map_err(|e| e.to_string())?;
    let told = desk::tell(ask.title());
    let answer = wait(&ask, &path(&id)?)?;
    drop(told);
    if let Ask::Yes { commits, .. } = &ask
        && answer["word"] == "yes"
    {
        for (commit, _) in commits {
            // Not every commit was tested here, and the yes counts without that
            let _ = after::agreed(commit);
        }
    }
    let _ = writeln!(io::stdout(), "{answer}");
    Ok(())
}

/// Until what was pressed is an answer
fn wait(ask: &Ask, card: &Path) -> Result<Value, String> {
    let press = card.with_extension("press");
    while card.with_extension("json").exists() {
        thread::sleep(Duration::from_millis(150));
        let Some(pressed) = read(&press) else {
            continue;
        };
        let word = pressed["word"].as_str().unwrap_or_default();
        let judged = match ask {
            Ask::Key { .. } if word == "kept" => Ok(()),
            _ if !ask.takes(word) => Err("that is no answer to this card".to_owned()),
            Ask::Yes { sealed: true, .. } if word == "yes" => desk::seal(),
            _ => Ok(()),
        };
        match judged {
            Ok(()) => {
                let answer = json!({ "word": word, "why": pressed["why"], "at": place::now() });
                let written = place::write(&card.with_extension("answer"), &answer.to_string());
                let _ = fs::remove_file(&press);
                return written.map(|()| answer).map_err(|e| e.to_string());
            }
            Err(why) => {
                let _ = fs::remove_file(&press);
                let _ = place::write(&card.with_extension("refused"), &why);
            }
        }
    }
    Err("the card was taken away".to_owned())
}

/// Takes away what nobody waits for any more, and all but the last answered ones
fn tidy() {
    let Ok(folder) = place::folder("cards") else {
        return;
    };
    let files = fs::read_dir(folder).into_iter().flatten().flatten();
    let mut cards: Vec<PathBuf> = files
        .map(|e| e.path())
        .filter(|p| p.extension().is_some_and(|e| e == "json"))
        .collect();
    cards.sort_by(|a, b| b.cmp(a));
    let mut answered = 0;
    for card in cards {
        // One that was put down this moment may not be held yet
        let young = card
            .file_stem()
            .and_then(|s| s.to_str()?.parse::<u64>().ok())
            .is_some_and(|at| at + 10_000 > place::now());
        let done = card.with_extension("answer").exists();
        answered += usize::from(done);
        if young || runs::at_work(&card) || done && answered <= SHOWN {
            continue;
        }
        for ending in ["json", "press", "refused", "answer"] {
            let _ = fs::remove_file(card.with_extension(ending));
        }
    }
}

/// Every card somebody waits for, the newest first, and behind them those that are answered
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
            let mut card = read(&p)?;
            card["answer"] = read(&p.with_extension("answer")).unwrap_or(Value::Null);
            card["pressed"] = p.with_extension("press").exists().into();
            (!card["answer"].is_null() || runs::at_work(&p)).then_some(card)
        })
        .collect();
    cards.sort_by_key(|c| (!c["answer"].is_null(), std::cmp::Reverse(c["at"].as_u64())));
    cards.truncate(SHOWN);
    cards
}

/// What was pressed in the window. It comes back when it is judged
pub fn answer(id: &str, word: &str, why: &str) -> Result<(), String> {
    if !open(id)?.takes(word) {
        return Err("that is no answer to this card".to_owned());
    }
    press(id, word, why)
}

fn press(id: &str, word: &str, why: &str) -> Result<(), String> {
    let base = path(id)?;
    let (press, refused) = (base.with_extension("press"), base.with_extension("refused"));
    let _ = fs::remove_file(&refused);
    let half = base.with_extension(format!("half-{}", place::now()));
    let text = json!({ "word": word, "why": why }).to_string();
    let put = place::private(&half)
        .and_then(|mut f| f.write_all(text.as_bytes()))
        // Whole or not at all, and only where nothing else was pressed before
        .and_then(|()| fs::hard_link(&half, &press));
    let _ = fs::remove_file(&half);
    put.map_err(|e| match e.kind() {
        io::ErrorKind::AlreadyExists => "it was answered a moment ago".to_owned(),
        _ => e.to_string(),
    })?;
    loop {
        let waits = runs::at_work(&base.with_extension("json"));
        if base.with_extension("answer").exists() {
            return Ok(());
        }
        if let Ok(why) = fs::read_to_string(&refused) {
            let _ = fs::remove_file(&refused);
            return Err(why);
        }
        if !waits {
            let _ = fs::remove_file(&press);
            return Err("Nobody waits for this answer any more".to_owned());
        }
        thread::sleep(Duration::from_millis(100));
    }
}

/// Puts a key into the keyring. It goes from the window through a pipe into the program that keeps it, and nowhere else
pub fn key(id: &str, value: &str) -> Result<(), String> {
    let Ask::Key { name, title, .. } = open(id)? else {
        return Err("this card asks for no key".to_owned());
    };
    if value.trim().is_empty() {
        return Err("the field is empty".to_owned());
    }
    if !runs::at_work(&path(id)?.with_extension("json")) {
        return Err("Nobody waits for this key any more".to_owned());
    }
    desk::keep(&name, &title, value.trim())?;
    press(id, "kept", "")
}

fn open(id: &str) -> Result<Ask, String> {
    let base = path(id)?;
    let card = read(&base.with_extension("json")).ok_or("there is no such card")?;
    if base.with_extension("answer").exists() {
        return Err("it is answered already".to_owned());
    }
    Ask::parse(&card["ask"].to_string())
}
