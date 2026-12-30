//! What is tested, and in which order. Each repository says it itself, in `workshop.toml` at its top, so a commit always
//! brings the order it is tested in.
//!
//!   name = "Garden"
//!
//!   [[step]]
//!   id = "clippy"
//!   title = "Format and Clippy"
//!   for = ["working", "main", "rollout"]     # without it: always
//!   lock = "cargo"                           # nothing else that takes this lock runs beside it
//!   command = ["cargo", "clippy"]
//!   takes = 45                               # seconds, until it was measured
//!
//!   [[step]]
//!   id = "machines"
//!   machines = [{ id = "papers", title = "Papers", takes = 320 }]
//!   command = ["nix", "build", ".#checks.x86_64-linux.e2e"]
//!
//! The commit before them and the yes behind them belong to every run and stand in no file.

use crate::{
    fold::{CHECK, COMMIT, YES},
    place,
};
use serde::{Deserialize, Serialize};
use std::{collections::HashSet, fs, path::Path};

pub const FILE: &str = "workshop.toml";

/// How far a run goes
#[derive(Clone, Copy, Debug, Deserialize, Eq, Hash, PartialEq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Kind {
    Working,
    Main,
    Rollout,
    Large,
}

impl Kind {
    pub fn of(word: &str) -> Option<Self> {
        serde_json::from_value(word.into()).ok()
    }
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Plan {
    pub name: String,
    #[serde(rename = "step")]
    pub steps: Vec<Step>,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Step {
    pub id: String,
    #[serde(default)]
    pub title: String,
    #[serde(default, rename = "for")]
    pub kinds: Vec<Kind>,
    pub lock: Option<String>,
    pub command: Vec<String>,
    #[serde(default)]
    pub takes: u64,
    #[serde(default)]
    pub machines: Vec<Machine>,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Machine {
    pub id: String,
    pub title: String,
    #[serde(default)]
    pub takes: u64,
}

impl Plan {
    pub fn read(repository: &Path) -> Result<Self, String> {
        let path = repository.join(FILE);
        let text = fs::read_to_string(&path).map_err(|e| format!("{}: {e}", path.display()))?;
        Self::parse(&text).map_err(|e| format!("{}: {e}", path.display()))
    }

    pub fn parse(text: &str) -> Result<Self, String> {
        let plan: Self = toml::from_str(text).map_err(|e| e.to_string())?;
        let mut seen = HashSet::from([COMMIT, CHECK, YES]);
        for step in &plan.steps {
            if step.command.is_empty() {
                return Err(format!("the step {} has no command", step.id));
            }
            if step.machines.is_empty() && step.title.is_empty() {
                return Err(format!("the step {} has no title", step.id));
            }
            // It is the name of a file
            if step.lock.as_ref().is_some_and(|l| !place::plain(l)) {
                return Err(format!(
                    "the lock of {} has letters, digits and hyphens",
                    step.id
                ));
            }
            // A step with machines is shown by them and not by itself
            let shown = step.machines.iter().map(|m| m.id.as_str());
            let own = step.machines.is_empty().then_some(step.id.as_str());
            for id in shown.chain(own) {
                if !seen.insert(id) {
                    return Err(format!("{id} is there twice, or a field every run has"));
                }
            }
        }
        Ok(plan)
    }

    /// The steps of a run of this kind, in their order
    pub fn steps(&self, kind: Kind) -> Vec<&Step> {
        let fits = |s: &&Step| s.kinds.is_empty() || s.kinds.contains(&kind);
        self.steps.iter().filter(fits).collect()
    }

    /// The kinds this repository has. The large one only where a step is made for it: without one it is no larger
    pub fn kinds(&self) -> Vec<Kind> {
        let made = |kind| self.steps.iter().any(|s| s.kinds.contains(&kind));
        [Kind::Working, Kind::Main, Kind::Rollout, Kind::Large]
            .into_iter()
            .filter(|k| !self.steps(*k).is_empty() && (*k != Kind::Large || made(*k)))
            .collect()
    }
}
