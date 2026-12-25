//! What the shell knows about updates before one runs.
//!
//!   check       whether the branch this machine follows has moved on and what changed, in words:
//!               into $XDG_RUNTIME_DIR/<id>/update.json, for the bar, the Strix app, Settings and
//!               the phone. A timer of the session runs it (modules/desktop/update-check.nix).
//!   standing    the version that runs, the one before it, and whether a restart is due
//!   size REV    how much an update to REV downloads. Nix evaluates the whole system for that,
//!               which takes a while: asked once per commit.

use crate::history::{self, Commit, Commits};
use crate::job::{now, write_whole};
use crate::machine::{Machine, setting};
use crate::source::{Source, pinned};
use crate::update::Files;
use crate::{Failure, Outcome, dry, generations, news, restart};
use serde_json::{Value, json};
use std::collections::HashSet;
use std::fs;
use std::path::{Path, PathBuf};

/// update.json from what the history says, with the scopes it had until now; `at` is when the
/// branch answered
fn told(source: &Source, commits: &Commits, scopes: &HashSet<String>, at: u64) -> Value {
    let newest = commits
        .new
        .first()
        .filter(|commit| commit.rev != source.rev);
    let mut state = json!({
        "available": newest.is_some(),
        "offline": commits.offline,
        "checked": at,
        "from": source.rev,
        "rev": newest.map(|commit| commit.rev.as_str()).unwrap_or_default(),
    });
    // From another branch or a fork there is no way to say what changed
    let changed: &[Commit] = if commits.old.is_empty() {
        &[]
    } else {
        &commits.new
    };
    let groups = news::groups(changed, scopes);
    // The phone reads them in one list
    let lists = ["added", "changed", "fixed"].map(|group| groups[group].as_array());
    state["changes"] = lists.into_iter().flatten().flatten().cloned().collect();
    if let (Some(state), Value::Object(groups)) = (state.as_object_mut(), groups) {
        state.extend(groups);
    }
    state
}

/// When the branch answered last, as update.json has it; 0 when it has not since the start
fn answered(file: &Path) -> u64 {
    let state: Value = fs::read(file)
        .ok()
        .and_then(|text| serde_json::from_slice(&text).ok())
        .unwrap_or_default();
    state["checked"].as_u64().unwrap_or_default()
}

pub fn check(id: &str) -> Outcome {
    let machine = Machine::from_env()?;
    let runtime = setting("XDG_RUNTIME_DIR")
        .ok_or_else(|| Failure::new(1, "XDG_RUNTIME_DIR is not set".to_string()))?;
    let file = Path::new(&runtime).join(id).join("update.json");
    let Some(source) = Source::of(&machine, &Files::of(&machine).lock) else {
        // A machine that follows no branch has no updates
        write_whole(&file, "{\"available\": false}\n")?;
        return Ok(0);
    };
    let copy = history::path(id, &source);
    let commits = history::commits(&copy, &source.urls(), &source.branch, &source.rev);
    let at = if commits.offline {
        answered(&file)
    } else {
        now()
    };
    let scopes = history::scopes(&copy, &source.rev);
    let state = told(&source, &commits, &scopes, at);
    write_whole(&file, &format!("{state}\n"))?;
    Ok(if commits.offline { 5 } else { 0 })
}

pub fn standing(id: &str) -> Outcome {
    let machine = Machine::from_env()?;
    let lock = fs::read_to_string(Files::of(&machine).lock).unwrap_or_default();
    let lock: Value = serde_json::from_str(&lock).unwrap_or_default();
    let key = lock["nodes"]["root"]["inputs"][id].as_str().unwrap_or(id);
    let locked = &lock["nodes"][key]["locked"];
    let release = fs::read_to_string("/etc/os-release").unwrap_or_default();
    let mut state = generations::standing();
    state["version"] = json!(news::version(&release));
    state["rev"] = locked["rev"].clone();
    state["made"] = locked["lastModified"].clone();
    state["restart"] = json!(restart::needed());
    println!("{state}");
    Ok(0)
}

/// Where the sizes are kept: beside the copy of the history
fn sizes(id: &str, source: &Source) -> PathBuf {
    history::path(id, source).with_extension("size.json")
}

pub fn size(id: &str, rev: &str) -> Outcome {
    let machine = Machine::from_env()?;
    let source = Source::of(&machine, &Files::of(&machine).lock)
        .ok_or_else(|| Failure::new(1, "This machine follows no branch."))?;
    let file = sizes(id, &source);
    // It also depends on what runs now: what is there already is not fetched
    let system = fs::read_link("/run/current-system").unwrap_or_default();
    let key = json!([rev, system]);
    let kept = fs::read_to_string(&file).unwrap_or_default();
    let kept: Value = serde_json::from_str(&kept).unwrap_or_default();
    if kept["of"] == key {
        println!("{}", kept["size"]);
        return Ok(0);
    }
    let mut said = String::new();
    for flake in std::iter::once(&source.flake).chain(&source.mirror) {
        let args = [
            machine.system(".config.system.build.toplevel"),
            "--override-input".into(),
            machine.attr.clone(),
            pinned(flake, &source.branch, rev),
            "--no-write-lock-file".into(),
        ];
        match dry::size(&args) {
            Ok(size) => {
                let size = size.json();
                let _ = write_whole(&file, &json!({ "of": key, "size": size }).to_string());
                println!("{size}");
                return Ok(0);
            }
            Err(why) => said = why,
        }
    }
    Err(Failure::new(1, said))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scratch::Scratch;

    fn commit(rev: &str, subject: &str) -> Commit {
        Commit {
            rev: rev.into(),
            date: "Dec 25".into(),
            subject: subject.into(),
        }
    }

    fn source() -> Source {
        Source {
            owner: "apps".into(),
            repo: "StrixOS".into(),
            branch: "main".into(),
            rev: "aaa".into(),
            flake: "git+ssh://forgejo@host/apps/StrixOS.git".into(),
            mirror: None,
        }
    }

    #[test]
    fn what_is_new_is_told_in_words() {
        let commits = Commits {
            new: vec![
                commit("ddd", "fix(shell): keep the window"),
                commit("ccc", "feat(shell): add a window"),
                commit("bbb", "chore: tidy"),
            ],
            old: vec![commit("aaa", "feat(shell): one")],
            offline: false,
        };
        let scopes = HashSet::from(["shell".to_string()]);
        let state = told(&source(), &commits, &scopes, 7);
        assert_eq!(state["available"], true);
        assert_eq!(state["rev"], "ddd");
        assert_eq!(state["changes"], json!(["Add a window", "Keep the window"]));
        assert_eq!(state["fixed"], json!(["Keep the window"]));
        assert_eq!(state["inside"], 1);
        assert_eq!(state["checked"], 7);
    }

    #[test]
    fn without_the_network_the_time_of_the_last_answer_stays() {
        let scratch = Scratch::new().unwrap();
        let file = scratch.path().join("update.json");
        assert_eq!(answered(&file), 0, "it never answered");
        fs::write(&file, r#"{"available": true, "checked": 41}"#).unwrap();
        assert_eq!(answered(&file), 41);
        fs::write(&file, "half a fi").unwrap();
        assert_eq!(answered(&file), 0);
    }

    #[test]
    fn nothing_new_and_an_unknown_history() {
        let mut commits = Commits {
            new: Vec::new(),
            old: vec![commit("aaa", "feat: one")],
            offline: true,
        };
        let state = told(&source(), &commits, &HashSet::new(), 7);
        assert_eq!(state["available"], false);
        assert_eq!(state["offline"], true);

        // The commit that runs is not on the branch: there is a newer one, and no way to it
        commits = Commits {
            new: vec![commit("ccc", "feat: three")],
            old: Vec::new(),
            offline: false,
        };
        let state = told(&source(), &commits, &HashSet::new(), 7);
        assert_eq!(state["available"], true);
        assert_eq!(state["changes"], json!([]));
    }
}
