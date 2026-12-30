//! What is written behind a run that has ended: what the fresh check found, and that a yes was given.

use crate::{
    fold::{CHECK, Line, Outcome, YES},
    place,
    run::git,
    runs,
    said::State,
};
use std::{
    fs::OpenOptions,
    io::{self, Write},
    path::Path,
};

/// What the fresh check found: written behind the run of this commit
pub fn checked(folder: &Path, state: State, why: Option<String>) -> Result<(), String> {
    let folder = git(folder, &["rev-parse", "--show-toplevel"])?;
    let commit = git(Path::new(&folder), &["rev-parse", "--short", "HEAD"])?;
    behind(&commit, CHECK, state, why, |r| r.head.folder == folder)
}

/// A yes was given to this commit
pub fn agreed(commit: &str) -> Result<(), String> {
    behind(commit, YES, State::Ok, None, |r| {
        r.result == Some(Outcome::Green)
    })
}

/// Whether two short hashes mean the same commit. One may be shorter than the other
fn means(a: &str, b: &str) -> bool {
    a.len() >= 7 && b.len() >= 7 && (a.starts_with(b) || b.starts_with(a))
}

fn behind(
    commit: &str,
    node: &str,
    state: State,
    why: Option<String>,
    fits: impl Fn(&runs::Past) -> bool,
) -> Result<(), String> {
    let runs = runs::all();
    let mut of = runs
        .iter()
        .rev()
        .filter(|r| means(&r.head.commit, commit) && fits(r))
        .filter(|r| r.fields.iter().any(|n| n.head.id == node))
        .peekable();
    if of.peek().is_none() {
        return Err(format!("no run of {commit} has a field for that"));
    }
    let run = of
        .find(|r| r.tested)
        .ok_or_else(|| format!("no run of {commit} is green"))?;
    let line = Line::Node {
        id: node.to_owned(),
        state,
        at: place::now(),
        why,
    };
    append(&run.head.id, &line).map_err(|e| e.to_string())
}

fn append(id: &str, line: &Line) -> io::Result<()> {
    let mut file = OpenOptions::new().append(true).open(runs::path(id)?)?;
    writeln!(file, "{}", serde_json::to_string(line)?)
}
