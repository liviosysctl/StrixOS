//! `<id>-doctor --report`: the checks and the logs of this start in one archive in the home
//! folder.

use crate::machine::Machine;
use crate::scratch::Scratch;
use crate::{Failure, Outcome, checks, run};
use std::fs::{self, File};
use std::io::Write;
use std::path::PathBuf;

/// Now, as the name of the archive has it: 2026-12-01_13-41
fn stamp() -> String {
    let mut text = [0u8; 32];
    // SAFETY: localtime_r fills the zeroed struct it is given, strftime writes at most
    // `text.len()` bytes into `text` and says how many, and the format ends in NUL
    let length = unsafe {
        let now = libc::time(std::ptr::null_mut());
        let mut local: libc::tm = std::mem::zeroed();
        libc::localtime_r(&now, &mut local);
        let format = c"%Y-%m-%d_%H-%M";
        libc::strftime(
            text.as_mut_ptr().cast(),
            text.len(),
            format.as_ptr(),
            &local,
        )
    };
    String::from_utf8_lossy(&text[..length]).to_string()
}

pub fn write(id: &str, machine: &Machine) -> Outcome {
    let work = Scratch::new()?;
    let name = format!("{id}-report-{}", stamp());
    let dir = work.path().join(&name);
    fs::create_dir(&dir)?;

    let checks = dir.join("checks.txt");
    checks::all(&mut File::create(&checks)?, id, machine);
    run::into_file("nixos-version", &[], &dir.join("version.txt"));
    let _ = fs::copy(
        machine.config_dir.join("flake.lock"),
        dir.join("flake.lock"),
    );
    let log = ["--boot", "--no-pager"];
    run::into_file("journalctl", &log, &dir.join("log-system.txt"));
    let session = [&["--user"], &log[..]].concat();
    run::into_file("journalctl", &session, &dir.join("log-session.txt"));
    run::into_file("hyprctl", &["systeminfo"], &dir.join("hyprland.txt"));

    let home = PathBuf::from(std::env::var_os("HOME").unwrap_or_default());
    let archive = home.join(format!("{name}.tar.gz"));
    let archive = archive.to_string_lossy();
    let work_dir = work.path().to_string_lossy();
    if !run::ok("tar", &["-C", &work_dir, "-czf", &archive, &name]) {
        return Err(Failure::new(1, format!("Could not write {archive}.")));
    }

    std::io::stdout().write_all(&fs::read(&checks)?)?;
    println!();
    println!("The report is {archive}: these checks, the version, flake.lock, the logs of the");
    println!(
        "system and of the session since the start, and what Hyprland knows about the machine."
    );
    println!(
        "Logs can hold names of networks, devices and files: look through them before you send it."
    );
    Ok(0)
}
