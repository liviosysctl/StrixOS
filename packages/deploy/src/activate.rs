//! `<id>-activate`, on the server and as root: switches to a system that was copied here and goes
//! back to the one before unless the deploying machine confirms within the deadline. It can only
//! confirm once it reaches the server again after the switch, so a switch that cuts the network
//! or SSH undoes itself.
//!
//! The switch runs detached (systemd-run), because a new network or a restarted sshd may end the
//! connection it was started from. It reports through a state file in /run/<id>/activate.

use crate::Call;
use crate::args::Args;
use crate::detached::detached;
use crate::run::{self, Failure, Outcome};
use crate::state::{Mode, PROFILE, Paths, read_state, write_state};
use std::fs;
use std::path::Path;
use std::thread::sleep;
use std::time::{Duration, Instant};

const USAGE: &str = "\
Usage: {name} SYSTEM [--mode switch|test|boot] [--confirm SECONDS]
       {name} confirm | status | rollback

  SYSTEM     A system in the store (its toplevel). switch makes it the running one and the
             default at boot, test only the running one (a reboot brings back the default), boot
             only the default at the next boot. After switch and test it goes back by itself
             unless `confirm` comes within SECONDS (60).
  confirm    The deploying machine reached the server again: keep the new system
  status     The state of the last activation
  rollback   Back to the generation before the current one";

fn usage(call: &Call) -> Failure {
    Failure::Usage(USAGE.replace("{name}", &format!("{}-activate", call.id)))
}

pub fn run(call: &Call, args: &[String]) -> Outcome {
    let parsed = Args::parse(args, &["mode", "confirm"])?;
    let words: Vec<&str> = parsed.words.iter().map(String::as_str).collect();
    let paths = Paths::new(call);
    match words.as_slice() {
        ["confirm"] => confirm(&paths),
        ["status"] => {
            println!(
                "{}",
                read_state(&paths).unwrap_or_else(|| "none".to_string())
            );
            Ok(())
        }
        ["rollback"] => rollback(),
        ["detached", system, mode, seconds] => {
            let mode = Mode::parse(mode).ok_or_else(|| usage(call))?;
            let seconds = seconds.parse().map_err(|_| usage(call))?;
            detached(&paths, Path::new(system), mode, seconds);
            Ok(())
        }
        [system] if system.starts_with("/nix/store/") => {
            let mode = match parsed.option("mode") {
                None => Mode::Switch,
                Some(text) => Mode::parse(text).ok_or_else(|| usage(call))?,
            };
            let seconds = parsed.seconds("confirm", 60)?;
            start(call, &paths, Path::new(system), mode, seconds)
        }
        _ => Err(usage(call)),
    }
}

/// Starts the detached switch and waits until it is done and waits for the confirmation (or
/// failed and went back)
fn start(call: &Call, paths: &Paths, system: &Path, mode: Mode, seconds: u64) -> Outcome {
    let switch = system.join("bin/switch-to-configuration");
    if !switch.exists() {
        return Err(Failure::Error(format!(
            "{} is no system: it has no bin/switch-to-configuration",
            system.display()
        )));
    }
    fs::create_dir_all(&paths.dir)
        .map_err(|e| format!("cannot create {}: {e}", paths.dir.display()))?;
    let _ = fs::remove_file(paths.confirmed());
    // What to go back to: the default at boot for switch, the running system for test
    let before = match mode {
        Mode::Test => "/run/current-system",
        Mode::Switch | Mode::Boot => PROFILE,
    };
    let previous = fs::canonicalize(before).map_err(|e| format!("cannot read {before}: {e}"))?;
    fs::write(paths.previous(), previous.to_string_lossy().as_bytes())
        .map_err(|e| format!("cannot write {}: {e}", paths.previous().display()))?;
    write_state(paths, "activating");

    let unit = format!("{}-activate", call.id);
    let seconds = seconds.to_string();
    let system_text = system.to_string_lossy();
    run::status(
        "systemd-run",
        &[
            "--unit",
            &unit,
            "--collect",
            "--quiet",
            "--",
            &call.program,
            "detached",
            &system_text,
            mode.name(),
            &seconds,
        ],
    )?;

    println!("{}: {}", mode.name(), system.display());
    let started = Instant::now();
    loop {
        sleep(Duration::from_millis(500));
        let state = read_state(paths).unwrap_or_default();
        if state.starts_with("waiting") {
            if let Some((_, units)) = state.split_once(", failed units: ") {
                println!("Active, but these units failed: {units}");
            }
            println!("Active. It stays only if confirmed within {seconds} s.");
            return Ok(());
        }
        if state == "done" {
            println!("Done: the default at the next boot.");
            return Ok(());
        }
        if state.starts_with("failed") || state.starts_with("rolled-back") {
            return Err(Failure::Error(format!(
                "{state} (journalctl -u {unit} shows why)"
            )));
        }
        if started.elapsed() > Duration::from_secs(30 * 60) {
            return Err(Failure::Error(format!(
                "no answer from {unit} after 30 minutes"
            )));
        }
    }
}

fn confirm(paths: &Paths) -> Outcome {
    let state = read_state(paths).unwrap_or_default();
    if !state.starts_with("waiting") {
        return Err(Failure::Error(format!(
            "nothing waits for a confirmation (state: {state})"
        )));
    }
    fs::write(paths.confirmed(), b"")
        .map_err(|e| format!("cannot write {}: {e}", paths.confirmed().display()))?;
    for _ in 0..10 {
        sleep(Duration::from_millis(500));
        if read_state(paths).as_deref() == Some("confirmed") {
            println!("Confirmed: the new system stays.");
            return Ok(());
        }
    }
    Err(Failure::Error(
        "the confirmation was not taken in time".to_string(),
    ))
}

fn rollback() -> Outcome {
    run::status("nix-env", &["-p", PROFILE, "--rollback"])?;
    let current = fs::canonicalize(PROFILE).map_err(|e| format!("cannot read {PROFILE}: {e}"))?;
    let switch = current.join("bin/switch-to-configuration");
    run::status(&switch.to_string_lossy(), &["switch"])?;
    println!("Back at {}", current.display());
    Ok(())
}
