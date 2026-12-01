//! `<id>-update [--themes [REPO]]`: fetch the new version of the distro and of every connected
//! theme repository, and switch to it.
//!
//!   --themes [REPO]  only the theme repositories, or the one named (address or name), as
//!                    "Update now" in Settings › Themes
//!   --watch SINCE    not as root: the update the shell started as a service
//!                    (<id>-update.service, after the password in its own window) since SINCE
//!                    (seconds since 1970), shown as it runs, in the terminal the shell opens;
//!                    ends with the update's exit status
//!
//! If the build fails, the old flake.lock stays, and with it the old version. The same when the
//! desktop does not come up with the new version: the system goes back by itself (exit 7). At
//! the end it says whether there is new firmware (fwupd). A theme repository that fails keeps
//! its commit and never stops the update.

use crate::machine::{Machine, require_root};
use crate::world::{System, World};
use crate::{Call, Failure, Outcome, help, lock, watch, wrong_call};
use serde_json::{Value, json};
use std::fs;
use std::path::{Path, PathBuf};

const ARGUMENTS: &str = "[--themes [REPO] | --watch SINCE]";

#[derive(Debug, PartialEq)]
pub enum Mode {
    /// The distribution and the theme repositories
    Everything,
    /// Only the theme repositories, or the one named
    Themes(Option<String>),
    Watch(u64),
    Help,
}

pub fn mode(args: &[String]) -> Option<Mode> {
    let second = args.get(1).filter(|arg| !arg.is_empty());
    match args.first().map_or("", String::as_str) {
        "" => Some(Mode::Everything),
        "--themes" => Some(Mode::Themes(second.cloned())),
        "--watch" => {
            let since = second.filter(|arg| arg.bytes().all(|byte| byte.is_ascii_digit()))?;
            since.parse().ok().map(Mode::Watch)
        }
        "-h" | "--help" => Some(Mode::Help),
        _ => None,
    }
}

/// The files an update reads and changes
pub struct Files {
    /// flake.lock of the machine: the version it runs
    pub lock: PathBuf,
    /// themes.json: the connected theme repositories and their commits
    pub repos: PathBuf,
}

impl Files {
    fn saved(&self) -> PathBuf {
        PathBuf::from(format!("{}.prev", self.lock.display()))
    }
}

pub fn run(call: &Call, args: &[String]) -> Outcome {
    let themes = match mode(args) {
        Some(Mode::Everything) => None,
        Some(Mode::Themes(only)) => Some(only),
        Some(Mode::Watch(since)) => return watch::run(since),
        Some(Mode::Help) => return help(call, ARGUMENTS),
        None => return wrong_call(call, ARGUMENTS),
    };
    require_root()?;
    let machine = Machine::from_env()?;
    let _lock = lock::take(&machine)?;
    let files = Files {
        lock: machine.config_dir.join("flake.lock"),
        repos: machine.config_dir.join("themes.json"),
    };
    let mut system = System::from_env(machine, &files)?;
    update(&mut system, &files, themes.as_ref().map(Option::as_deref))
}

/// The commits of the theme repositories, without the problem notes: only a new commit needs a
/// rebuild
fn pins(repos: &Path) -> Option<String> {
    if !repos.exists() {
        return None;
    }
    let read = fs::read_to_string(repos).ok();
    let Some(list) = read.and_then(|text| serde_json::from_str::<Value>(&text).ok()) else {
        return Some("broken".to_string());
    };
    let pins: Vec<Value> = list["repos"]
        .as_array()
        .map_or(&[][..], Vec::as_slice)
        .iter()
        .map(|repo| json!({ "url": repo["url"], "rev": repo["rev"], "themes": repo["themes"] }))
        .collect();
    Some(Value::Array(pins).to_string())
}

/// `themes`: None for the whole update, else only the theme repositories (or the one named)
pub fn update(world: &mut impl World, files: &Files, themes: Option<Option<&str>>) -> Outcome {
    let themes_only = themes.is_some();

    // Theme repositories first; their themes come with the same rebuild
    let mut themes_changed = false;
    let mut themes_failed = false;
    if world.has_themes() && (themes_only || files.repos.exists()) {
        let before = pins(&files.repos);
        println!("Theme repositories:");
        if !world.update_themes(themes.flatten()) {
            themes_failed = true;
            eprintln!("Not every theme repository could be updated, those keep their commit.");
        }
        themes_changed = pins(&files.repos) != before;
    } else if themes_only {
        return Err(Failure::new(64, "Themes are switched off on this system."));
    }

    if themes_only {
        if !themes_changed {
            println!("The themes are already up to date.");
        } else if !world.rebuild(&["switch"]) {
            let message = "Rebuild failed, the new themes come with the next one.";
            return Err(Failure::new(3, message));
        }
        return Ok(if themes_failed { 6 } else { 0 });
    }

    // An interrupted run left flake.lock.prev behind: the state before it counts
    let saved = files.saved();
    if saved.exists() {
        fs::rename(&saved, &files.lock)?;
        eprintln!(
            "Restored {} from an interrupted update.",
            files.lock.display()
        );
    }
    fs::copy(&files.lock, &saved)?;
    world.watch_interrupts();
    let back = |code: u8, message: &str| -> Outcome {
        fs::rename(&saved, &files.lock)?;
        Err(Failure::new(code, message))
    };

    let Ok(pin) = world.newest(&files.lock) else {
        return back(5, "Could not reach GitHub. Check the network.");
    };
    let fetched = world.fetch(&pin);
    if world.interrupted() {
        return back(130, "");
    }
    if !fetched {
        return back(5, "Could not fetch the update. Check the network.");
    }

    if !themes_changed && fs::read(&files.lock)? == fs::read(&saved)? {
        fs::remove_file(&saved)?;
        println!("Already up to date.");
        world.firmware();
        return Ok(0);
    }

    let built = world.rebuild(&["switch"]);
    if world.interrupted() {
        return back(130, "");
    }
    if !built {
        return back(3, "Update failed, the previous version stays active.");
    }

    if !world.desktop_works() {
        eprintln!(
            "The desktop does not come up with the new version: going back to the previous one."
        );
        fs::rename(&saved, &files.lock)?;
        if !world.rebuild(&["switch", "--rollback"]) {
            eprintln!("Could not go back. Start the previous version from the boot menu.");
        }
        world.restart_desktops();
        return Ok(7);
    }

    fs::remove_file(&saved)?;
    world.firmware();
    Ok(0)
}

#[cfg(test)]
#[path = "update_tests.rs"]
mod tests;
