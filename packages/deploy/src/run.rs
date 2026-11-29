//! Starting the programs the deployment is made of (nix, ssh, systemd-run, switch-to-configuration).

use std::process::{Command, Stdio};

/// What went wrong: wrong arguments (exit code 64, the usage) or a failure
#[derive(Debug)]
pub enum Failure {
    Usage(String),
    Error(String),
}

pub type Outcome = Result<(), Failure>;

impl From<String> for Failure {
    fn from(text: String) -> Failure {
        Failure::Error(text)
    }
}

/// The command as people would type it, for messages
pub fn shown(program: &str, args: &[&str]) -> String {
    std::iter::once(program)
        .chain(args.iter().copied())
        .collect::<Vec<_>>()
        .join(" ")
}

/// Runs a program with the terminal attached; an exit code other than 0 is an error
pub fn status(program: &str, args: &[&str]) -> Result<(), String> {
    let status = Command::new(program)
        .args(args)
        .status()
        .map_err(|e| format!("cannot start {program}: {e}"))?;
    if status.success() {
        Ok(())
    } else {
        Err(format!("{} failed ({status})", shown(program, args)))
    }
}

/// Runs a program and returns what it printed, without the line break at the end. Its errors
/// go to the terminal.
pub fn output(program: &str, args: &[&str]) -> Result<String, String> {
    let out = Command::new(program)
        .args(args)
        .stderr(Stdio::inherit())
        .output()
        .map_err(|e| format!("cannot start {program}: {e}"))?;
    if out.status.success() {
        Ok(String::from_utf8_lossy(&out.stdout).trim_end().to_string())
    } else {
        Err(format!("{} failed ({})", shown(program, args), out.status))
    }
}

/// Runs a program quietly and says whether it succeeded
pub fn succeeds(program: &str, args: &[&str]) -> bool {
    Command::new(program)
        .args(args)
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .is_ok_and(|status| status.success())
}

/// Runs a program with the terminal attached and returns its exit code
pub fn code(program: &str, args: &[&str]) -> Result<i32, String> {
    let status = Command::new(program)
        .args(args)
        .status()
        .map_err(|e| format!("cannot start {program}: {e}"))?;
    status
        .code()
        .ok_or_else(|| format!("{} was ended by a signal", shown(program, args)))
}
