//! `<id>-rebuild [switch|boot|test|build|dry-build] [more nixos-rebuild options]`

use crate::machine::{Machine, require_root};
use crate::scratch::Scratch;
use crate::{Call, Failure, Outcome, help, lock, run, wrong_call};
use std::fs;
use std::io::IsTerminal;
use std::os::fd::OwnedFd;
use std::process::{Command, Stdio};

const ARGUMENTS: &str = "[switch|boot|test|build|dry-build] [nixos-rebuild options]";

pub fn run(call: &Call, args: &[String]) -> Outcome {
    let mode = args.first().map_or("switch", String::as_str);
    let options: Vec<&str> = args.iter().skip(1).map(String::as_str).collect();
    match mode {
        "switch" | "boot" | "test" | "build" | "dry-build" => {}
        "-h" | "--help" => return help(call, ARGUMENTS),
        _ => {
            eprintln!("Unknown mode: {mode}");
            return wrong_call(call, ARGUMENTS);
        }
    }

    require_root()?;
    let machine = Machine::from_env()?;
    let _lock = lock::take(&machine)?;

    // When someone watches: the build with a tree of what is built and fetched
    // (nix-output-monitor), then what changes against the running system, package by package
    // (dix). nixos-rebuild finds the system built and only has to switch to it. With more
    // options (--rollback, --show-trace) and without a terminal it runs as it always did.
    let watched = options.is_empty() && std::io::stderr().is_terminal();
    if watched && matches!(mode, "switch" | "boot" | "test") {
        preview(&machine)?;
    }

    // Becoming nixos-rebuild keeps the lock until it is done
    let flake = machine.flake();
    let mut command = vec![mode, "--flake", &flake];
    command.extend(options);
    run::become_it("nixos-rebuild", &command)
}

/// Builds the system where the build can be watched and says what it changes
fn preview(machine: &Machine) -> Result<(), Failure> {
    let built = Scratch::new()?;
    let link = built.path().join("system");
    let link = link.to_string_lossy();

    let mut monitor = Command::new("nom")
        .arg("--json")
        .stdin(Stdio::piped())
        .spawn()
        .map_err(|e| Failure::new(1, format!("nom: {e}")))?;
    let pipe: OwnedFd = monitor.stdin.take().expect("stdin was piped").into();
    let errors = pipe.try_clone()?;
    let build = Command::new("nix")
        .args(["build", &machine.system(".config.system.build.toplevel")])
        .args(["--out-link", &link])
        .args(["--log-format", "internal-json", "--verbose"])
        .stdout(Stdio::from(pipe))
        .stderr(Stdio::from(errors))
        .status()
        .map_err(|e| Failure::new(1, format!("nix: {e}")))?;
    let shown = monitor.wait()?;
    if !shown.success() {
        return Err(Failure::quiet(run::code(shown.code())));
    }
    if !build.success() {
        return Err(Failure::quiet(run::code(build.code())));
    }

    let current = "/run/current-system";
    if let Ok(running) = fs::canonicalize(current) {
        if fs::canonicalize(&*link).is_ok_and(|new| new == running) {
            println!("Nothing changes: this is the system that is running.");
        } else {
            run::ok("dix", &["diff", current, &link]);
        }
    }
    Ok(())
}
