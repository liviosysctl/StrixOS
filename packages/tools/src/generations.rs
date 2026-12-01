//! `<id>-generations [list|switch N|clean|diff [N]]`: the versions of the system that are still
//! installed. Every update and every rebuild leaves the version before it; the boot menu starts
//! them too.
//!
//!   list      all of them as JSON, for Settings › Versions (no root needed)
//!   switch N  go back (or forward) to generation N, now and for the next start
//!   clean     keep the last five and free the space of the rest
//!   diff [N]  what generation N changed against the one before it, package by package; without
//!             N, the running one. --json gives it to Settings (no root needed)

use crate::machine::{Machine, require_root};
use crate::{Call, Failure, Outcome, help, lock, run, wrong_call};
use std::fs;
use std::path::Path;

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

fn missing(number: u64) -> Failure {
    Failure::new(2, format!("There is no generation {number}."))
}

pub fn run(call: &Call, args: &[String]) -> Outcome {
    match args.first().map_or("list", String::as_str) {
        "list" => run::become_it("nixos-rebuild", &["list-generations", "--json"]),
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
    let running = || {
        fs::read_link(PROFILE)
            .ok()
            .and_then(|link| number_of(&link.to_string_lossy()))
    };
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
