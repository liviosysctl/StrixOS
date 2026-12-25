//! A stand-in for the machine in the tests of the update: it does what a case says and notes
//! what was asked of it.

use crate::events::Stage;
use crate::world::World;
use serde_json::{Value, json};
use std::fs;
use std::path::{Path, PathBuf};

/// What the machine does in one case, and what was asked of it
#[derive(Default)]
pub struct Stand {
    pub repos: PathBuf,
    pub lock: PathBuf,
    pub no_themes: bool,
    /// The theme repository moves to this commit
    pub theme_rev: Option<&'static str>,
    /// The theme repository gets a problem note
    pub theme_problem: Option<&'static str>,
    pub theme_fails: bool,
    /// `nix flake update` finds a new version
    pub nix_changes: bool,
    pub nix_fails: bool,
    pub rebuild_fails: bool,
    pub desktop_fails: bool,
    pub asked: Vec<String>,
    /// The steps it was told of
    pub stages: Vec<Stage>,
}

impl Stand {
    fn edit_repo(&self, key: &str, value: &str) {
        let mut list: Value =
            serde_json::from_str(&fs::read_to_string(&self.repos).unwrap()).unwrap();
        list["repos"][0][key] = json!(value);
        fs::write(&self.repos, list.to_string()).unwrap();
    }
}

impl World for Stand {
    fn has_themes(&self) -> bool {
        !self.no_themes
    }

    fn update_themes(&mut self, only: Option<&str>) -> bool {
        let words = ["theme repos update"].into_iter().chain(only);
        self.asked.push(words.collect::<Vec<_>>().join(" "));
        if let Some(rev) = self.theme_rev {
            self.edit_repo("rev", rev);
        }
        if let Some(problem) = self.theme_problem {
            self.edit_repo("problem", problem);
        }
        !self.theme_fails
    }

    fn newest(&mut self, _lock: &Path, target: Option<&str>) -> Result<Vec<String>, ()> {
        Ok(target.into_iter().map(str::to_string).collect())
    }

    fn fetch(&mut self, pin: &[String]) -> bool {
        self.asked.push(
            ["nix"]
                .into_iter()
                .chain(pin.iter().map(String::as_str))
                .collect::<Vec<_>>()
                .join(" "),
        );
        if self.nix_fails {
            return false;
        }
        if self.nix_changes {
            fs::write(&self.lock, "old\nnew\n").unwrap();
        }
        true
    }

    fn rebuild(&mut self, args: &[&str]) -> bool {
        self.asked.push(
            ["rebuild"]
                .iter()
                .chain(&args[1..])
                .copied()
                .collect::<Vec<_>>()
                .join(" "),
        );
        !self.rebuild_fails
    }

    fn desktop_works(&mut self) -> bool {
        !self.desktop_fails
    }

    fn restart_desktops(&mut self) {}
    fn firmware(&mut self) {}
    fn news(&mut self, _before: &str, _after: &str) {}
    fn watch_interrupts(&mut self) {}

    fn interrupted(&self) -> bool {
        false
    }

    fn stage(&mut self, stage: Stage) {
        self.stages.push(stage);
    }

    fn say(&mut self, _text: &str) {}

    fn because(&self, rest: &str) -> String {
        rest.to_string()
    }
}
