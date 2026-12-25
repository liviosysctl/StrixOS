//! A job of the machine: an update, the way back to the version before, an app that comes or
//! goes. It runs as a service, so it goes on when the window or the terminal it was started from
//! is closed, and tells how it goes in two files beside each other under /run:
//!
//!   <name>.events  every event as a line (events.rs), the log of the job
//!   <name>.json    how it stands, written anew when that changes: the shell shows this
//!
//! Here is what a job is and how it stands; teller.rs writes the files, follow.rs shows them in
//! a terminal.

use crate::events::{Event, Follower, Progress, Stage};
use serde_json::{Value, json};
use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum Kind {
    #[default]
    Update,
    /// To the version before the last update
    Back,
    Install,
    Remove,
}

impl Kind {
    const ALL: [Kind; 4] = [Kind::Update, Kind::Back, Kind::Install, Kind::Remove];

    pub fn name(self) -> &'static str {
        match self {
            Kind::Update => "update",
            Kind::Back => "back",
            Kind::Install => "install",
            Kind::Remove => "remove",
        }
    }

    pub fn named(name: &str) -> Option<Kind> {
        Kind::ALL.into_iter().find(|kind| kind.name() == name)
    }

    /// The steps it is made of
    fn stages(self) -> &'static [Stage] {
        match self {
            Kind::Update => &[
                Stage::Themes,
                Stage::Fetch,
                Stage::Build,
                Stage::Switch,
                Stage::Check,
                Stage::Firmware,
            ],
            // It is there already, nothing is built
            Kind::Back => &[Stage::Switch, Stage::Check],
            Kind::Install => &[Stage::Look, Stage::Build, Stage::Switch],
            Kind::Remove => &[Stage::Build, Stage::Switch],
        }
    }
}

/// How a step stands
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Mark {
    Done,
    Now,
    Failed,
    /// This job had no need for it
    Skipped,
    /// Its turn has not come
    Ahead,
}

impl Mark {
    fn name(self) -> &'static str {
        match self {
            Mark::Done => "done",
            Mark::Now => "now",
            Mark::Failed => "failed",
            Mark::Skipped => "skipped",
            Mark::Ahead => "ahead",
        }
    }
}

/// A job as its events tell it
#[derive(Debug, Clone, Default, PartialEq)]
pub struct State {
    pub run: String,
    pub kind: Kind,
    pub subject: String,
    pub started: u64,
    /// The commit it comes from and the one it goes to
    pub target: Option<(String, String)>,
    pub stages: Vec<Stage>,
    pub progress: Progress,
    /// The last line of the log
    pub line: String,
    pub restart: Vec<String>,
    pub ended: u64,
    pub end: Option<(u8, String)>,
}

impl State {
    pub fn take(&mut self, event: &Event) {
        match event {
            Event::Start {
                run,
                kind,
                subject,
                at,
            } => {
                *self = State {
                    run: run.clone(),
                    kind: *kind,
                    subject: subject.clone(),
                    started: *at,
                    ..State::default()
                };
            }
            Event::Target { from, to } => self.target = Some((from.clone(), to.clone())),
            Event::Stage(stage) => self.stages.push(*stage),
            Event::Progress(progress) => self.progress = progress.clone(),
            Event::Line(line) => self.line.clone_from(line),
            Event::Restart(why) => self.restart.clone_from(why),
            Event::End { code, message, at } => {
                self.progress.running.clear();
                self.ended = *at;
                self.end = Some((*code, message.clone()));
            }
        }
    }

    /// The job an events file tells about
    pub fn read(events: &Path) -> Option<State> {
        let mut state = State::default();
        let told = Follower::new(events.to_path_buf()).next();
        for event in told.iter().flatten() {
            state.take(event);
        }
        (!told.is_empty()).then_some(state)
    }

    pub fn over(&self) -> bool {
        self.end.is_some()
    }

    /// The steps in their order and how each stands
    pub fn steps(&self) -> Vec<(Stage, Mark)> {
        let waited = self.stages.contains(&Stage::Wait).then_some(Stage::Wait);
        let stages: Vec<Stage> = waited
            .into_iter()
            .chain(self.kind.stages().iter().copied())
            .collect();
        let current = self.stages.last();
        let reached = stages.iter().position(|stage| Some(stage) == current);
        let well = matches!(self.end, Some((0, _)));
        stages
            .iter()
            .enumerate()
            .map(|(at, stage)| {
                let mark = match (self.stages.contains(stage), Some(stage) == current) {
                    (true, true) if self.end.is_none() => Mark::Now,
                    (true, true) if !well => Mark::Failed,
                    (true, _) => Mark::Done,
                    (false, _) if well || reached.is_some_and(|reached| at < reached) => {
                        Mark::Skipped
                    }
                    (false, _) => Mark::Ahead,
                };
                (*stage, mark)
            })
            .collect()
    }

    pub fn json(&self) -> Value {
        let steps: Vec<Value> = self
            .steps()
            .into_iter()
            .map(|(stage, mark)| {
                json!({ "step": stage.name(), "title": stage.title(), "state": mark.name() })
            })
            .collect();
        let (from, to) = self.target.clone().unwrap_or_default();
        json!({
            "run": self.run, "kind": self.kind.name(), "subject": self.subject,
            "started": self.started, "ended": self.ended,
            "from": from, "to": to,
            "steps": steps,
            "progress": self.progress.json(),
            "line": self.line,
            "restart": self.restart,
            "end": self.end.as_ref().map(|(code, message)| json!({ "code": code, "message": message })),
        })
    }
}

/// Seconds since 1970
pub fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |since| since.as_secs())
}

/// Writes a file everyone may read, so a reader sees the old or the new one, never half of it
pub fn write_whole(path: &Path, text: &str) -> std::io::Result<()> {
    if let Some(dir) = path.parent() {
        fs::create_dir_all(dir)?;
    }
    let new = PathBuf::from(format!("{}.new", path.display()));
    fs::write(&new, text)?;
    fs::set_permissions(&new, fs::Permissions::from_mode(0o644))?;
    fs::rename(&new, path)
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;

    pub(crate) fn start(kind: Kind) -> Event {
        Event::Start {
            run: "one".into(),
            kind,
            subject: "gimp".into(),
            at: 7,
        }
    }

    fn marks(state: &State) -> Vec<Mark> {
        state.steps().into_iter().map(|(_, mark)| mark).collect()
    }

    #[test]
    fn the_steps_follow_the_job() {
        use Mark::{Ahead, Done, Failed, Now, Skipped};
        let mut state = State::default();
        state.take(&start(Kind::Install));
        assert_eq!(marks(&state), [Ahead, Ahead, Ahead]);
        state.take(&Event::Stage(Stage::Look));
        state.take(&Event::Stage(Stage::Build));
        assert_eq!(marks(&state), [Done, Now, Ahead]);
        let mut failed = state.clone();
        failed.take(&Event::End {
            code: 3,
            message: "x".into(),
            at: 9,
        });
        assert_eq!(marks(&failed), [Done, Failed, Ahead]);

        // An update without theme repositories that finds nothing new
        state.take(&start(Kind::Update));
        assert!(state.stages.is_empty(), "a new job starts over");
        state.take(&Event::Stage(Stage::Fetch));
        assert_eq!(marks(&state)[..2], [Skipped, Now]);
        state.take(&Event::Stage(Stage::Firmware));
        state.take(&Event::End {
            code: 0,
            message: String::new(),
            at: 9,
        });
        assert_eq!(
            marks(&state),
            [Skipped, Done, Skipped, Skipped, Skipped, Done]
        );

        // Waiting is a step only where it had to wait
        state.take(&start(Kind::Remove));
        state.take(&Event::Stage(Stage::Wait));
        assert_eq!(marks(&state), [Now, Ahead, Ahead]);
    }
}
