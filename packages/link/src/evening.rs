//! "The PC is still on": late, when nobody is there, the desktop asks the phone once whether it
//! should turn itself off, and tells how that goes (feature "evening").

use serde::{Deserialize, Serialize};

/// The question of this evening, or how its plan stands. The desktop sends it whenever it
/// changes and after every connection, never later than it holds.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Evening {
    /// Which question it is; the answer names it.
    pub id: u64,
    pub state: EveningState,
    pub why: Why,
    /// The sentence under the title, e.g. "Its backup is running."
    pub text: String,
    /// `Counts`: when it turns off, in seconds since 1970.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub until: Option<u64>,
    /// `Off`: how the backup it waited for ended; `None` when it waited for none.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub backup: Option<BackupEnd>,
    /// `Stays`: a yes with `anyway` turns it off all the same ("Turn off anyway").
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub anyway: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum EveningState {
    /// The question, still without an answer.
    Asks,
    /// Yes: it waits until what runs is done.
    Waits,
    /// The last minute; any key at the desktop stops it.
    Counts,
    /// The windows are asked to close.
    Closes,
    /// It stays on after all, `text` says why.
    Stays,
    /// It turns off now: the connection ends, and "The PC is off" once it does not come back.
    Off,
}

/// What it was still on for when it asked.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Why {
    Update,
    Backup,
    /// "Stay awake" is on.
    Awake,
    /// A program in a terminal.
    Terminal,
    Nothing,
}

impl Why {
    /// It ends by itself, so the desktop can wait for it: "Turn off when it is done".
    pub fn ends(self) -> bool {
        matches!(self, Self::Update | Self::Backup | Self::Terminal)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum BackupEnd {
    Done,
    /// It did not work, or waits for a disk or the network.
    Failed,
    /// It took too long and goes on the next day.
    Unfinished,
}
