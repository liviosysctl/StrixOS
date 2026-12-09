//! The update of the distribution as the phone sees it: what the desktop runs, what is newer,
//! the versions still installed, and how an update goes while it runs.

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct UpdateState {
    /// The commit the desktop runs.
    pub rev: String,
    /// The newest commit of the branch it follows, when that is another one.
    pub newer: Option<String>,
    /// The first lines of the commits in between, newest first.
    pub changes: Vec<String>,
    /// The versions still installed, newest first.
    pub generations: Vec<Generation>,
    /// The update that runs, or the last one that ran since the desktop started.
    pub run: Option<UpdateRun>,
}

/// A version of the system that is still installed.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Generation {
    pub number: u64,
    /// When it was built, as the desktop prints it.
    pub date: String,
    /// The version of NixOS it was built from.
    pub version: String,
    pub current: bool,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct UpdateRun {
    /// The commit it started from and the one it goes to.
    pub from: String,
    pub to: String,
    /// The step it is at: themes, fetch, build, switch, check or firmware.
    pub stage: Option<String>,
    /// How far the build is: what is built on the desktop and what is fetched ready-made.
    pub built: u64,
    pub builds: u64,
    pub fetched: u64,
    pub fetches: u64,
    pub bytes: u64,
    pub total_bytes: u64,
    /// What it works on right now.
    pub running: Vec<String>,
    /// The last line it printed.
    pub line: String,
    pub end: Option<UpdateEnd>,
}

/// How an update ended: 0 is done, everything else is the exit code of the update tool.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct UpdateEnd {
    pub code: u8,
    pub message: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "action", rename_all = "snake_case")]
pub enum UpdateControl {
    /// Update to the newest commit of the branch the desktop follows.
    Start,
    /// Go to another version that is still installed.
    Switch { generation: u64 },
    /// Look for a newer version now.
    Look,
}
