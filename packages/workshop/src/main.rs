//! Strix Workshop: what is being tested and how far it is, and what waits for a yes.
//!
//!   <id>-workshop [PAGE]                           opens the window: tests, waiting, sessions, past or usage
//!   <id>-workshop run KIND [FOLDER] [--again]      tests a worktree: working, main, rollout or large
//!   <id>-workshop checked ok|failed [WHY]          what the fresh check of this commit found
//!   <id>-workshop ask                              brings a card to the window (JSON on stdin) and waits for the answer
//!   <id>-workshop usage                            the status line of Claude Code: keeps what it says of the subscription
//!   <id>-workshop window                           speaks with the window, one object of JSON a line

mod after;
mod ask;
mod cards;
mod desk;
mod fold;
mod game;
mod open;
mod place;
mod plan;
mod run;
mod runs;
mod said;
mod sessions;
mod step;
#[cfg(test)]
mod tests;
mod usage;
mod wait;
mod window;

use fold::Outcome;
use plan::Kind;
use said::State;
use std::{
    io::{self, Write},
    path::Path,
    process::ExitCode,
};

const USAGE: &str =
    "[PAGE] | run KIND [FOLDER] [--again] | checked ok | checked failed WHY | ask | usage | window";

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let words: Vec<&str> = args
        .iter()
        .map(String::as_str)
        .filter(|a| *a != "--again")
        .collect();
    let again = words.len() < args.len();
    let done = match words[..] {
        [] => open::open(""),
        ["run", kind] => start(kind, ".", again),
        ["run", kind, folder] => start(kind, folder, again),
        ["checked", "ok"] => after::checked(Path::new("."), State::Ok, None),
        ["checked", "failed", why] => {
            after::checked(Path::new("."), State::Failed, Some(why.to_owned()))
        }
        ["ask"] => cards::ask(),
        ["usage"] => usage::keep(),
        ["window"] => window::speak(),
        [page] if !page.starts_with('-') => open::open(page),
        _ => Err(USAGE.to_owned()),
    };
    match done {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            let _ = writeln!(io::stderr(), "{e}");
            ExitCode::FAILURE
        }
    }
}

fn start(kind: &str, folder: &str, again: bool) -> Result<(), String> {
    let kind = Kind::of(kind).ok_or("the kinds are working, main, rollout and large")?;
    match run::run(Path::new(folder), kind, again)? {
        Outcome::Green => Ok(()),
        _ => Err("not green".to_owned()),
    }
}
