//! How big something is before it is there: what Nix would fetch and build for it, read from
//! `nix build --dry-run`.

use serde_json::{Value, json};
use std::process::{Command, Stdio};

#[derive(Debug, Default, PartialEq)]
pub struct Size {
    /// Bytes to download, and what they take on the disk
    pub download: u64,
    pub unpacked: u64,
    /// Builds on this machine
    pub builds: u64,
}

impl Size {
    pub fn json(&self) -> Value {
        json!({ "download": self.download, "unpacked": self.unpacked, "builds": self.builds })
    }
}

/// `34.5 MiB download` as bytes
fn bytes(text: &str) -> u64 {
    let mut words = text.split_whitespace();
    let number = words.next().and_then(|word| word.parse::<f64>().ok());
    let unit = match words.next() {
        Some("KiB") => 1024.0,
        Some("MiB") => 1024.0 * 1024.0,
        Some("GiB") => 1024.0 * 1024.0 * 1024.0,
        Some("TiB") => 1024.0 * 1024.0 * 1024.0 * 1024.0,
        _ => 1.0,
    };
    (number.unwrap_or_default() * unit) as u64
}

/// Reads the two headings: `these 3 derivations will be built:` and `these 12 paths will be
/// fetched (34.5 MiB download, 120.1 MiB unpacked):`, or `this derivation` and `this path`
fn parse(said: &str) -> Size {
    let mut size = Size::default();
    for line in said.lines().map(str::trim) {
        if line.contains("will be built") {
            let count = line.split_whitespace().nth(1);
            size.builds = count.and_then(|word| word.parse().ok()).unwrap_or(1);
        } else if line.contains("will be fetched") {
            let inside = line
                .split_once('(')
                .and_then(|(_, rest)| rest.split_once(')'));
            if let Some((download, unpacked)) = inside.and_then(|(sizes, _)| sizes.split_once(','))
            {
                size.download = bytes(download);
                size.unpacked = bytes(unpacked);
            }
        }
    }
    size
}

/// Asks Nix. The arguments name what would be built; an error when it does not evaluate.
pub fn size(args: &[String]) -> Result<Size, String> {
    let output = Command::new("nix")
        .args(["build", "--dry-run"])
        .args(args)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .output()
        .map_err(|e| format!("nix: {e}"))?;
    let said = String::from_utf8_lossy(&output.stderr);
    if output.status.success() {
        Ok(parse(&said))
    } else {
        Err(said.trim().to_string())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn what_nix_says_it_would_do_becomes_numbers() {
        let said = "warning: x\nthese 3 derivations will be built:\n  /nix/store/a.drv\n\
            these 12 paths will be fetched (1.5 GiB download, 512.0 MiB unpacked):\n  /nix/store/b";
        assert_eq!(
            parse(said),
            Size {
                download: 1_610_612_736,
                unpacked: 536_870_912,
                builds: 3
            }
        );
        let one = "this derivation will be built:\n  /nix/store/a.drv\n\
            this path will be fetched (34.0 KiB download, 1.0 MiB unpacked):";
        assert_eq!(
            parse(one),
            Size {
                download: 34_816,
                unpacked: 1_048_576,
                builds: 1
            }
        );
        assert_eq!(parse(""), Size::default());
    }
}
