//! Other programs: run one, read what it prints, or become it.

use crate::{Failure, Outcome};
use std::fs::File;
use std::os::unix::process::CommandExt;
use std::path::Path;
use std::process::{Command, Stdio};

/// Runs a program and waits; true when it ended well. One that is missing counts as failed.
pub fn ok(program: &str, args: &[&str]) -> bool {
    Command::new(program)
        .args(args)
        .status()
        .is_ok_and(|status| status.success())
}

/// The same without anything on the terminal
pub fn quiet(program: &str, args: &[&str]) -> bool {
    Command::new(program)
        .args(args)
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .is_ok_and(|status| status.success())
}

/// Runs a program that must end well: its exit code stops the tool otherwise
pub fn must(program: &str, args: &[&str]) -> Result<(), Failure> {
    let status = Command::new(program)
        .args(args)
        .status()
        .map_err(|e| Failure::new(1, format!("{program}: {e}")))?;
    if status.success() {
        Ok(())
    } else {
        Err(Failure::quiet(code(status.code())))
    }
}

/// An exit code as this program can pass it on
pub fn code(status: Option<i32>) -> u8 {
    status
        .and_then(|code| u8::try_from(code).ok())
        .filter(|code| *code != 0)
        .unwrap_or(1)
}

/// What a program prints, without the line end, whether it ended well or not. Nothing when it
/// is missing.
pub fn read(program: &str, args: &[&str]) -> String {
    Command::new(program)
        .args(args)
        .stderr(Stdio::null())
        .output()
        .map(|output| {
            String::from_utf8_lossy(&output.stdout)
                .trim_end()
                .to_string()
        })
        .unwrap_or_default()
}

/// What a program prints and complains about, into a file. A program that is missing or fails
/// leaves what it got that far.
pub fn into_file(program: &str, args: &[&str], path: &Path) {
    let Ok(file) = File::create(path) else {
        return;
    };
    let Ok(errors) = file.try_clone() else {
        return;
    };
    let _ = Command::new(program)
        .args(args)
        .stdout(file)
        .stderr(errors)
        .status();
}

/// Becomes the program: only an error comes back
pub fn become_it(program: &str, args: &[&str]) -> Outcome {
    Err(Failure::new(
        1,
        format!("{program}: {}", Command::new(program).args(args).exec()),
    ))
}
