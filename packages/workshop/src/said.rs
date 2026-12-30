//! What a test says about its steps: `strix-step` and one object of JSON, anywhere in a line of its output.

use serde::{Deserialize, Serialize};

pub const MARK: &str = "strix-step ";

#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum State {
    Begins,
    Ok,
    Failed,
}

#[derive(Clone, Debug, Deserialize, PartialEq, Serialize)]
pub struct Said {
    /// `strix-app/papers`: whose test, and which machine
    pub run: String,
    pub step: String,
    pub state: State,
    #[serde(default)]
    pub number: u32,
    #[serde(default)]
    pub of: u32,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub seconds: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub why: Option<String>,
}

impl Said {
    pub fn machine(&self) -> &str {
        self.run.rsplit('/').next().unwrap_or(&self.run)
    }
}

/// The step a line tells of. What stands around it (the name of the machine, a time, the end of the line) does not matter
pub fn hear(line: &str) -> Option<Said> {
    let from = line.find(MARK)? + MARK.len();
    serde_json::Deserializer::from_str(&line[from..])
        .into_iter()
        .next()?
        .ok()
}

/// Whose line it is: `nix build -L` writes the name of what it builds in front of each
pub fn from(line: &str) -> &str {
    line.split_once("> ").map_or("", |(name, _)| name)
}

/// The machine whose test is over, as the test driver of NixOS says it
pub fn over(line: &str) -> Option<&str> {
    let (from, rest) = line.split_once("> ")?;
    rest.contains("test script finished in").then_some(from)
}
