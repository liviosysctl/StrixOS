//! `<id>-generations [list|switch N|clean|diff [N]]`: the versions of the system that are still
//! installed. Every update and every rebuild leaves the version before it; the boot menu starts
//! them too.
//!
//!   list      all of them as JSON, for Settings › Versions (no root needed)
//!   switch N  go back (or forward) to generation N, now and for the next start. --service N is
//!             what the service <id>-generation@N.service runs: the same, telling how it goes
//!             (job.rs), and with the shells of the desktop started again
//!   clean     keep the last five and free the space of the rest
//!   diff [N]  what generation N changed against the one before it, package by package; without
//!             N, the running one. --json gives it to Settings (no root needed)

use crate::events::Stage;
use crate::job::Kind;
use crate::machine::{Machine, require_root};
use crate::update::Files;
use crate::world::{System, World};
use crate::{Call, Failure, Outcome, help, lock, news, run, teller, wrong_call};
use serde_json::{Value, json};
use std::fs;
use std::path::Path;
use std::process::Command;
use std::time::UNIX_EPOCH;

const ARGUMENTS: &str = "[list|switch N|clean|diff [N] [--json]]";
const PROFILES: &str = "/nix/var/nix/profiles";
const PROFILE: &str = "/nix/var/nix/profiles/system";

/// The number of a generation from its link (system-42-link)
fn number_of(link: &str) -> Option<u64> {
    let name = link.rsplit('/').next()?;
    name.strip_prefix("system-")?
        .strip_suffix("-link")?
        .parse()
        .ok()
}

fn link_of(number: u64) -> String {
    format!("{PROFILE}-{number}-link")
}

/// Only digits: a generation's number as it was typed
fn typed_number(text: &str) -> Option<u64> {
    if text.is_empty() || !text.bytes().all(|byte| byte.is_ascii_digit()) {
        return None;
    }
    text.parse().ok()
}

/// The newest of `installed` that is older than `number`
fn before(installed: &[u64], number: u64) -> Option<u64> {
    installed.iter().copied().filter(|n| *n < number).max()
}

fn installed() -> Vec<u64> {
    let Ok(entries) = fs::read_dir(PROFILES) else {
        return Vec::new();
    };
    entries
        .flatten()
        .filter_map(|entry| number_of(&entry.file_name().to_string_lossy()))
        .collect()
}

fn running() -> Option<u64> {
    number_of(&fs::read_link(PROFILE).ok()?.to_string_lossy())
}

/// What a generation is, for the shell: its number, since when it is there and its version
fn about(number: u64) -> Value {
    let link = link_of(number);
    let made = fs::symlink_metadata(&link).and_then(|meta| meta.modified());
    let at = made.ok().and_then(|at| at.duration_since(UNIX_EPOCH).ok());
    let release = fs::read_to_string(format!("{link}/etc/os-release")).unwrap_or_default();
    json!({
        "number": number,
        "at": at.map_or(0, |at| at.as_secs()),
        "version": news::version(&release),
    })
}

/// The generation that runs, the one before it and, after going back, the newest one
pub fn standing() -> Value {
    let installed = installed();
    let Some(running) = running() else {
        return json!({});
    };
    json!({
        "running": about(running),
        "before": before(&installed, running).map(about),
        "newer": installed.iter().copied().max().filter(|newest| *newest > running).map(about),
    })
}

/// Goes to a generation as the service of the machine, followed by the shell
fn switch(number: u64) -> Outcome {
    let machine = Machine::from_env()?;
    let (_lock, teller) = teller::begin(&machine, Some((Kind::Back, &number.to_string())))?;
    let files = Files::of(&machine);
    let mut system = System::from_env(machine, &files, teller);
    let outcome = to(&mut system, number);
    system.end(&outcome);
    outcome
}

fn to(system: &mut System, number: u64) -> Outcome {
    if !Path::new(&link_of(number)).exists() {
        return Err(missing(number));
    }
    system.stage(Stage::Switch);
    let mut profile = Command::new("nix-env");
    profile
        .args(["--profile", PROFILE, "--switch-generation"])
        .arg(number.to_string());
    let mut activate = Command::new(format!("{PROFILE}/bin/switch-to-configuration"));
    activate.arg("switch");
    if !system.run(profile) || !system.run(activate) {
        return Err(Failure::new(
            3,
            format!("Not everything of version {number} started."),
        ));
    }
    system.stage(Stage::Check);
    if system.desktop_works() {
        Ok(0)
    } else {
        Err(Failure::new(
            1,
            "The desktop did not start again. Restart the computer.",
        ))
    }
}

fn missing(number: u64) -> Failure {
    Failure::new(2, format!("There is no generation {number}."))
}

pub fn run(call: &Call, args: &[String]) -> Outcome {
    match args.first().map_or("list", String::as_str) {
        "list" => run::become_it("nixos-rebuild", &["list-generations", "--json"]),
        "switch" if args.get(1).is_some_and(|arg| arg == "--service") => {
            let Some(number) = args.get(2).and_then(|text| typed_number(text)) else {
                return wrong_call(call, ARGUMENTS);
            };
            require_root()?;
            switch(number)
        }
        "switch" => {
            let Some(number) = args.get(1).and_then(|text| typed_number(text)) else {
                return wrong_call(call, ARGUMENTS);
            };
            require_root()?;
            let _lock = lock::take(&Machine::from_env()?)?;
            if !Path::new(&link_of(number)).exists() {
                return Err(missing(number));
            }
            let number = number.to_string();
            run::must(
                "nix-env",
                &["--profile", PROFILE, "--switch-generation", &number],
            )?;
            run::become_it(
                &format!("{PROFILE}/bin/switch-to-configuration"),
                &["switch"],
            )
        }
        "clean" => {
            require_root()?;
            let _lock = lock::take(&Machine::from_env()?)?;
            run::must(
                "nix-env",
                &["--profile", PROFILE, "--delete-generations", "+5"],
            )?;
            run::must("nix-collect-garbage", &[])?;
            // The boot menu lists the generations: write it again without the ones that went
            run::become_it(&format!("{PROFILE}/bin/switch-to-configuration"), &["boot"])
        }
        "diff" => diff(call, &args[1..]),
        "-h" | "--help" => help(call, ARGUMENTS),
        _ => wrong_call(call, ARGUMENTS),
    }
}

fn diff(call: &Call, args: &[String]) -> Outcome {
    let mut format = "human";
    let mut number = None;
    for arg in args {
        if arg == "--json" {
            format = "json";
        } else if let Some(typed) = typed_number(arg) {
            number = Some(typed);
        } else {
            return wrong_call(call, ARGUMENTS);
        }
    }
    let Some(number) = number.or_else(running) else {
        return Err(Failure::new(2, "There is no running generation."));
    };
    if !Path::new(&link_of(number)).exists() {
        return Err(missing(number));
    }
    let Some(before) = before(&installed(), number) else {
        if format == "json" {
            println!("{{}}");
        } else {
            println!("Generation {number} is the oldest still installed.");
        }
        return Ok(0);
    };
    let output = format!("--output={format}");
    run::become_it(
        "dix",
        &["diff", &output, &link_of(before), &link_of(number)],
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_link_names_its_generation() {
        assert_eq!(number_of("system-42-link"), Some(42));
        assert_eq!(number_of("/nix/var/nix/profiles/system-7-link"), Some(7));
        assert_eq!(number_of("system"), None);
        assert_eq!(number_of("per-user"), None);
        assert_eq!(number_of("system-x-link"), None);
    }

    #[test]
    fn only_digits_are_a_number() {
        assert_eq!(typed_number("12"), Some(12));
        assert_eq!(typed_number(""), None);
        assert_eq!(typed_number("-3"), None);
        assert_eq!(typed_number("+3"), None);
        assert_eq!(typed_number("3a"), None);
    }

    #[test]
    fn the_one_before_is_the_newest_older_one() {
        assert_eq!(before(&[40, 38, 42, 41], 42), Some(41));
        assert_eq!(before(&[40, 38, 42], 40), Some(38));
        assert_eq!(before(&[38, 42], 38), None);
        assert_eq!(before(&[], 1), None);
    }
}
