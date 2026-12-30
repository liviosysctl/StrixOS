//! The files of the runs: finding them, reading them, and seeing which one is still at work.

use crate::{
    fold::{self, Outcome},
    place,
    said::State,
};
use std::{
    fs::{self, File, TryLockError},
    io,
    path::{Path, PathBuf},
};

pub use crate::fold::Run as Past;

pub const ENDING: &str = "jsonl";

pub fn path(id: &str) -> io::Result<PathBuf> {
    Ok(place::folder("runs")?.join(id).with_extension(ENDING))
}

/// All of them, the oldest first: the name is the time it began
pub fn files() -> io::Result<Vec<PathBuf>> {
    let mut all: Vec<PathBuf> = fs::read_dir(place::folder("runs")?)?
        .filter_map(|e| Some(e.ok()?.path()))
        .filter(|p| p.extension().is_some_and(|e| e == ENDING))
        .collect();
    all.sort();
    Ok(all)
}

/// The program of a run holds its file for as long as it lives
pub fn at_work(path: &Path) -> bool {
    File::open(path).is_ok_and(|f| matches!(f.try_lock_shared(), Err(TryLockError::WouldBlock)))
}

pub fn read(path: &Path) -> Option<Past> {
    let mut run = fold::fold(&fs::read_to_string(path).ok()?)?;
    // Looked at once more: it may have ended between the reading and the look
    if run.end.is_none() && !at_work(path) {
        run = fold::fold(&fs::read_to_string(path).ok()?)?;
        if run.end.is_none() {
            run.result = Some(Outcome::Lost);
            run.waits = None;
            let last = run.fields.iter().filter_map(|n| n.end.or(n.begin)).max();
            run.end = Some(last.unwrap_or(run.head.at));
        }
    }
    Some(run)
}

pub fn all() -> Vec<Past> {
    files().map_or_else(
        |_| Vec::new(),
        |f| f.iter().filter_map(|p| read(p)).collect(),
    )
}

/// How long a field took when it was last green, in seconds. What was only taken from the store of Nix does not count
pub fn took(runs: &[Past], name: &str, node: &str) -> Option<u64> {
    let mut fields = runs.iter().rev().filter(|r| r.head.name == name);
    fields.find_map(|run| {
        let n = run.fields.iter().find(|n| n.head.id == node)?;
        let seconds = n.end?.saturating_sub(n.begin?) / 1000;
        (n.state == Some(State::Ok) && seconds > 0).then_some(seconds)
    })
}

/// Takes away the oldest ones, with their logs
pub fn tidy() -> io::Result<()> {
    let all = files()?;
    let old = &all[..all.len().saturating_sub(place::KEPT)];
    for path in old.iter().filter(|p| !at_work(p)) {
        fs::remove_file(path)?;
        let _ = fs::remove_file(path.with_extension("log"));
    }
    Ok(())
}
