//! `<id>-update [check | standing | size REV | --themes [REPO]]`: fetch the new version of the distro and of every connected
//! theme repository, and switch to it.
//!
//! In a terminal it opens the interface (tui): what is new, the versions still installed, and
//! the update as it runs. The update itself then runs as a service of the machine, which goes
//! on when the terminal is closed. Without a terminal (a script) it updates right away and
//! prints what it does.
//!
//!   --themes [REPO]  only the theme repositories, or the one named (address or name), as
//!                    "Update now" in Settings › Themes
//!   --service [REV]  what the service runs (<id>-update.service, <id>-update@REV.service):
//!                    the update to the newest commit, or to REV, telling how it goes in
//!                    EVENTS_FILE for whoever follows it (job.rs)
//!   --ended          what the service of a job calls after it
//!   check, standing, size REV
//!                    what the shell shows before an update runs (check.rs); no root needed
//!
//! If the build fails, the old flake.lock stays, and with it the old version. The same when the
//! desktop does not come up with the new version: the system goes back by itself (exit 7). At
//! the end it notes what the new version brought for the desktop (news.rs) and says whether
//! there is new firmware (fwupd). A theme repository that fails keeps
//! its commit and never stops the update.

use crate::events::Stage;
use crate::job::Kind;
use crate::machine::{Machine, require_root};
use crate::world::{System, World};
use crate::{Call, Failure, Outcome, check, help, teller, tui, wrong_call};
use serde_json::{Value, json};
use std::fs;
use std::io::IsTerminal;
use std::path::{Path, PathBuf};

const ARGUMENTS: &str = "[check | standing | size REV | --themes [REPO]]";

#[derive(Debug, PartialEq)]
pub enum Mode {
    /// The distribution and the theme repositories
    Everything,
    /// Only the theme repositories, or the one named
    Themes(Option<String>),
    /// As the service, to the newest commit or to the one named
    Service(Option<String>),
    Ended,
    Check,
    Standing,
    Size(String),
    Help,
}

/// A commit by its full name
pub fn is_commit(text: &str) -> bool {
    text.len() == 40 && text.bytes().all(|byte| byte.is_ascii_hexdigit())
}

pub fn mode(args: &[String]) -> Option<Mode> {
    let second = args.get(1).filter(|arg| !arg.is_empty());
    match args.first().map_or("", String::as_str) {
        "" => Some(Mode::Everything),
        "--themes" => Some(Mode::Themes(second.cloned())),
        "--service" => match second {
            Some(commit) if !is_commit(commit) => None,
            commit => Some(Mode::Service(commit.cloned())),
        },
        "--ended" => Some(Mode::Ended),
        "check" => Some(Mode::Check),
        "standing" => Some(Mode::Standing),
        "size" => second.filter(|rev| is_commit(rev)).cloned().map(Mode::Size),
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
    pub fn of(machine: &Machine) -> Files {
        Files {
            lock: machine.config_dir.join("flake.lock"),
            repos: machine.config_dir.join("themes.json"),
        }
    }

    fn saved(&self) -> PathBuf {
        PathBuf::from(format!("{}.prev", self.lock.display()))
    }
}

pub fn run(call: &Call, args: &[String]) -> Outcome {
    let (themes, target, service) = match mode(args) {
        Some(Mode::Everything) => {
            if std::io::stdin().is_terminal() && std::io::stdout().is_terminal() {
                return tui::run(call);
            }
            (None, None, false)
        }
        Some(Mode::Themes(only)) => (Some(only), None, false),
        Some(Mode::Service(target)) => (None, target, true),
        Some(Mode::Ended) => return teller::ended(),
        Some(Mode::Check) => return check::check(&call.id),
        Some(Mode::Standing) => return check::standing(&call.id),
        Some(Mode::Size(rev)) => return check::size(&call.id, &rev),
        Some(Mode::Help) => return help(call, ARGUMENTS),
        None => return wrong_call(call, ARGUMENTS),
    };
    require_root()?;
    let machine = Machine::from_env()?;
    let (_lock, teller) = teller::begin(&machine, service.then_some((Kind::Update, "")))?;
    let files = Files::of(&machine);
    let mut system = System::from_env(machine, &files, teller);
    let themes = themes.as_ref().map(Option::as_deref);
    let outcome = update(&mut system, &files, themes, target.as_deref());
    system.end(&outcome);
    outcome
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

/// `themes`: None for the whole update, else only the theme repositories (or the one named).
/// `target`: the commit to go to instead of the newest.
pub fn update(
    world: &mut impl World,
    files: &Files,
    themes: Option<Option<&str>>,
    target: Option<&str>,
) -> Outcome {
    let themes_only = themes.is_some();

    // Theme repositories first; their themes come with the same rebuild
    let mut themes_changed = false;
    let mut themes_failed = false;
    if world.has_themes() && (themes_only || files.repos.exists()) {
        let before = pins(&files.repos);
        world.stage(Stage::Themes);
        world.say("Theme repositories:");
        if !world.update_themes(themes.flatten()) {
            themes_failed = true;
            world.say("Not every theme repository could be updated, those keep their commit.");
        }
        themes_changed = pins(&files.repos) != before;
    } else if themes_only {
        return Err(Failure::new(64, "Themes are switched off on this system."));
    }

    if themes_only {
        if !themes_changed {
            world.say("The themes are already up to date.");
        } else if !world.rebuild(&["switch"]) {
            let message = world.because("The new themes come with the next rebuild.");
            return Err(Failure::new(3, message));
        }
        return Ok(if themes_failed { 6 } else { 0 });
    }

    // An interrupted run left flake.lock.prev behind: the state before it counts
    let saved = files.saved();
    if saved.exists() {
        fs::rename(&saved, &files.lock)?;
        world.say(&format!(
            "Restored {} from an interrupted update.",
            files.lock.display()
        ));
    }
    fs::copy(&files.lock, &saved)?;
    world.watch_interrupts();
    let back = |code: u8, message: &str| -> Outcome {
        fs::rename(&saved, &files.lock)?;
        Err(Failure::new(code, message))
    };

    world.stage(Stage::Fetch);
    let Ok(pin) = world.newest(&files.lock, target) else {
        return back(5, "The update server cannot be reached. Check the network.");
    };
    let fetched = world.fetch(&pin);
    if world.interrupted() {
        return back(130, "The version that runs stays.");
    }
    if !fetched {
        return back(5, &world.because("The update could not be fetched."));
    }

    if !themes_changed && fs::read(&files.lock)? == fs::read(&saved)? {
        fs::remove_file(&saved)?;
        world.say("Already up to date.");
        world.stage(Stage::Firmware);
        world.firmware();
        return Ok(0);
    }

    let built = world.rebuild(&["switch"]);
    if world.interrupted() {
        return back(130, "The version that runs stays.");
    }
    if !built {
        return back(3, &world.because("The version that runs stays."));
    }

    world.stage(Stage::Check);
    if !world.desktop_works() {
        world.say(
            "The desktop does not come up with the new version: going back to the previous one.",
        );
        fs::rename(&saved, &files.lock)?;
        if !world.rebuild(&["switch", "--rollback"]) {
            world.say("Could not go back. Start the previous version from the boot menu.");
        }
        world.restart_desktops();
        return Ok(7);
    }

    let before = fs::read_to_string(&saved).unwrap_or_default();
    fs::remove_file(&saved)?;
    world.news(
        &before,
        &fs::read_to_string(&files.lock).unwrap_or_default(),
    );
    world.stage(Stage::Firmware);
    world.firmware();
    Ok(0)
}

#[cfg(test)]
#[path = "update_tests.rs"]
mod tests;
