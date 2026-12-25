//! What a job of the machine tells while it runs, an update or an app that comes or goes: one
//! JSON object per line in a file anyone may read (EVENTS_FILE, under /run). The job that runs
//! as a service writes it (job.rs); the interfaces in the terminal follow it, also when they are
//! opened in the middle, and the Strix app shows it as the log.

use crate::job::Kind;
use serde_json::{Value, json};
use std::fs::{self, File, OpenOptions};
use std::io::{BufRead, BufReader, Seek, SeekFrom, Write};
use std::os::unix::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};

/// The steps of a job, in the order they come. Which of them a job has says its kind.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Stage {
    /// Another rebuild holds the lock
    Wait,
    /// Whether nixpkgs has the app
    Look,
    Themes,
    Fetch,
    Build,
    Switch,
    Check,
    Firmware,
}

impl Stage {
    pub const ALL: [Stage; 8] = [
        Stage::Wait,
        Stage::Look,
        Stage::Themes,
        Stage::Fetch,
        Stage::Build,
        Stage::Switch,
        Stage::Check,
        Stage::Firmware,
    ];

    pub fn name(self) -> &'static str {
        match self {
            Stage::Wait => "wait",
            Stage::Look => "look",
            Stage::Themes => "themes",
            Stage::Fetch => "fetch",
            Stage::Build => "build",
            Stage::Switch => "switch",
            Stage::Check => "check",
            Stage::Firmware => "firmware",
        }
    }

    /// As the interfaces name it
    pub fn title(self) -> &'static str {
        match self {
            Stage::Wait => "Wait for another rebuild",
            Stage::Look => "Look it up in nixpkgs",
            Stage::Themes => "Fetch the themes",
            Stage::Fetch => "Fetch the new version",
            Stage::Build => "Download and build",
            Stage::Switch => "Switch to it",
            Stage::Check => "Check the desktop",
            Stage::Firmware => "Look for firmware",
        }
    }
}

/// How far the build is: what Nix builds itself, what it fetches ready-made, and what it works
/// on right now
#[derive(Debug, Clone, Default, PartialEq)]
pub struct Progress {
    pub built: u64,
    pub builds: u64,
    pub fetched: u64,
    pub fetches: u64,
    pub bytes: u64,
    pub total_bytes: u64,
    pub running: Vec<String>,
}

impl Progress {
    pub fn json(&self) -> Value {
        json!({
            "built": self.built, "builds": self.builds,
            "fetched": self.fetched, "fetches": self.fetches,
            "bytes": self.bytes, "total_bytes": self.total_bytes,
            "running": self.running,
        })
    }
}

#[derive(Debug, Clone, PartialEq)]
pub enum Event {
    /// The first of every job
    Start {
        /// Which run of its service it is (INVOCATION_ID of systemd)
        run: String,
        kind: Kind,
        /// The app that comes or goes
        subject: String,
        /// Seconds since 1970
        at: u64,
    },
    /// The commit the system is on and the one the update goes to
    Target {
        from: String,
        to: String,
    },
    Stage(Stage),
    Progress(Progress),
    Line(String),
    /// Why the new version is only whole after a restart
    Restart(Vec<String>),
    End {
        code: u8,
        message: String,
        at: u64,
    },
}

fn words(value: &Value) -> Vec<String> {
    value
        .as_array()
        .map_or(&[][..], Vec::as_slice)
        .iter()
        .filter_map(|word| word.as_str().map(str::to_string))
        .collect()
}

impl Event {
    fn json(&self) -> Value {
        match self {
            Event::Start {
                run,
                kind,
                subject,
                at,
            } => json!({
                "event": "start",
                "run": run, "kind": kind.name(), "subject": subject, "at": at,
            }),
            Event::Target { from, to } => json!({ "event": "target", "from": from, "to": to }),
            Event::Stage(stage) => json!({ "event": "stage", "stage": stage.name() }),
            Event::Progress(progress) => {
                let mut told = progress.json();
                told["event"] = json!("progress");
                told
            }
            Event::Line(text) => json!({ "event": "line", "text": text }),
            Event::Restart(why) => json!({ "event": "restart", "why": why }),
            Event::End { code, message, at } => {
                json!({ "event": "end", "code": code, "message": message, "at": at })
            }
        }
    }

    fn parse(line: &str) -> Option<Event> {
        let value: Value = serde_json::from_str(line).ok()?;
        let text = |name: &str| value[name].as_str().unwrap_or_default().to_string();
        let number = |name: &str| value[name].as_u64().unwrap_or_default();
        Some(match value["event"].as_str()? {
            "start" => Event::Start {
                run: text("run"),
                kind: Kind::named(value["kind"].as_str()?)?,
                subject: text("subject"),
                at: number("at"),
            },
            "target" => Event::Target {
                from: text("from"),
                to: text("to"),
            },
            "stage" => {
                let name = value["stage"].as_str()?;
                Event::Stage(Stage::ALL.into_iter().find(|stage| stage.name() == name)?)
            }
            "progress" => Event::Progress(Progress {
                built: number("built"),
                builds: number("builds"),
                fetched: number("fetched"),
                fetches: number("fetches"),
                bytes: number("bytes"),
                total_bytes: number("total_bytes"),
                running: words(&value["running"]),
            }),
            "restart" => Event::Restart(words(&value["why"])),
            "line" => Event::Line(text("text")),
            "end" => Event::End {
                code: u8::try_from(number("code")).unwrap_or(1),
                message: text("message"),
                at: number("at"),
            },
            _ => return None,
        })
    }
}

/// The writing end: a new file for every job
pub struct Sink {
    file: File,
}

impl Sink {
    pub fn create(path: &Path) -> std::io::Result<Sink> {
        if let Some(dir) = path.parent() {
            fs::create_dir_all(dir)?;
        }
        // Written under another name and moved over the old file: a reader never finds the
        // end of the job before with the start of this one
        let fresh = PathBuf::from(format!("{}.new", path.display()));
        let file = OpenOptions::new()
            .write(true)
            .create(true)
            .truncate(true)
            .mode(0o644)
            .open(&fresh)?;
        fs::rename(&fresh, path)?;
        Ok(Sink { file })
    }

    /// The file of a job that is over, to write its end into
    pub fn append(path: &Path) -> std::io::Result<Sink> {
        let file = OpenOptions::new().append(true).open(path)?;
        Ok(Sink { file })
    }

    /// A reader that misses an event only shows less: a full disk never stops a job
    pub fn send(&mut self, event: &Event) {
        let _ = writeln!(self.file, "{}", event.json());
    }
}

/// The reading end: the events from the start of the file, then the ones that are added
pub struct Follower {
    path: PathBuf,
    read: u64,
    /// The file that was read from: another one under the same name is a new job
    inode: u64,
}

impl Follower {
    pub fn new(path: PathBuf) -> Follower {
        Follower {
            path,
            read: 0,
            inode: 0,
        }
    }

    /// The events since the last call. `None` first when a new job began: what was shown
    /// of the one before is over.
    pub fn next(&mut self) -> Vec<Option<Event>> {
        use std::os::unix::fs::MetadataExt;
        let mut events = Vec::new();
        let Ok(mut file) = File::open(&self.path) else {
            return events;
        };
        let inode = file.metadata().map_or(0, |meta| meta.ino());
        if inode != self.inode {
            if self.inode != 0 {
                events.push(None);
            }
            self.inode = inode;
            self.read = 0;
        }
        if file.seek(SeekFrom::Start(self.read)).is_err() {
            return events;
        }
        let mut reader = BufReader::new(file);
        let mut line = String::new();
        // A line still being written has no end yet: it is read with the next call
        while matches!(reader.read_line(&mut line), Ok(n) if n > 0) && line.ends_with('\n') {
            self.read += line.len() as u64;
            events.extend(Event::parse(&line).map(Some));
            line.clear();
        }
        events
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scratch::Scratch;

    #[test]
    fn what_is_written_is_read_and_a_new_job_starts_over() {
        let dir = Scratch::new().unwrap();
        let path = dir.path().join("update.events");
        let mut follower = Follower::new(path.clone());
        assert!(follower.next().is_empty());

        let mut sink = Sink::create(&path).unwrap();
        let progress = Progress {
            built: 2,
            builds: 9,
            running: vec!["hello-2.12".into()],
            ..Progress::default()
        };
        let sent = [
            Event::Start {
                run: "one".into(),
                kind: Kind::Update,
                subject: String::new(),
                at: 1,
            },
            Event::Target {
                from: "aaa".into(),
                to: "bbb".into(),
            },
            Event::Stage(Stage::Build),
            Event::Progress(progress),
            Event::Line("building".into()),
            Event::Restart(vec!["The kernel".into()]),
        ];
        for event in &sent {
            sink.send(event);
        }
        let read: Vec<Event> = follower.next().into_iter().flatten().collect();
        assert_eq!(read, sent);
        assert!(follower.next().is_empty());

        let end = Event::End {
            code: 3,
            message: "Update failed".into(),
            at: 2,
        };
        sink.send(&end);
        assert_eq!(follower.next(), [Some(end)]);

        let mut sink = Sink::create(&path).unwrap();
        sink.send(&Event::Stage(Stage::Fetch));
        assert_eq!(follower.next(), [None, Some(Event::Stage(Stage::Fetch))]);
    }
}
