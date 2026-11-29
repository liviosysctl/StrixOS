//! What both halves of an activation share: the mode, and the files in /run/<id>/activate the
//! detached switch reports through.

use crate::Call;
use std::fs;
use std::path::PathBuf;
use std::time::{SystemTime, UNIX_EPOCH};

pub const PROFILE: &str = "/nix/var/nix/profiles/system";

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Mode {
    Switch,
    Test,
    Boot,
}

impl Mode {
    pub fn parse(text: &str) -> Option<Mode> {
        match text {
            "switch" => Some(Mode::Switch),
            "test" => Some(Mode::Test),
            "boot" => Some(Mode::Boot),
            _ => None,
        }
    }

    pub fn name(self) -> &'static str {
        match self {
            Mode::Switch => "switch",
            Mode::Test => "test",
            Mode::Boot => "boot",
        }
    }
}

pub struct Paths {
    pub dir: PathBuf,
}

impl Paths {
    pub fn new(call: &Call) -> Paths {
        Paths {
            dir: PathBuf::from(format!("/run/{}/activate", call.id)),
        }
    }
    pub fn state(&self) -> PathBuf {
        self.dir.join("state")
    }
    pub fn confirmed(&self) -> PathBuf {
        self.dir.join("confirmed")
    }
    pub fn previous(&self) -> PathBuf {
        self.dir.join("previous")
    }
}

pub fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_secs())
}

pub fn read_state(paths: &Paths) -> Option<String> {
    fs::read_to_string(paths.state())
        .ok()
        .map(|text| text.trim().to_string())
}

pub fn write_state(paths: &Paths, text: &str) {
    let _ = fs::write(paths.state(), format!("{text}\n"));
}

#[cfg(test)]
mod tests {
    use super::Mode;

    #[test]
    fn the_modes() {
        assert_eq!(Mode::parse("switch"), Some(Mode::Switch));
        assert_eq!(Mode::parse("test"), Some(Mode::Test));
        assert_eq!(Mode::parse("boot"), Some(Mode::Boot));
        assert_eq!(Mode::parse("dry"), None);
        for mode in [Mode::Switch, Mode::Test, Mode::Boot] {
            assert_eq!(Mode::parse(mode.name()), Some(mode));
        }
    }
}
