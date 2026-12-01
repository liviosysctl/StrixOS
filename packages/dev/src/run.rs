//! Other programs: what one prints, and the root of the repository.

use std::path::PathBuf;
use std::process::{Command, Stdio};

/// What a program prints, without the line end; an error when it failed (what it complains
/// about stays on the terminal)
pub fn read(program: &str, args: &[&str]) -> Result<String, String> {
    let output = Command::new(program)
        .args(args)
        .stderr(Stdio::inherit())
        .output()
        .map_err(|e| format!("{program}: {e}"))?;
    if !output.status.success() {
        return Err(format!("{program} {} failed", args.join(" ")));
    }
    Ok(String::from_utf8_lossy(&output.stdout)
        .trim_end()
        .to_string())
}

/// The folder of the checkout this is run in
pub fn repository() -> Result<PathBuf, String> {
    read("git", &["rev-parse", "--show-toplevel"]).map(PathBuf::from)
}
