//! What an update tells while it runs: one JSON object per line in a file anyone may read
//! (EVENTS_FILE, under /run). The update that runs as a service writes it; the interface in the
//! terminal follows it, also when it is opened in the middle of an update.

use serde_json::{Value, json};
use std::fs::{self, File, OpenOptions};
use std::io::{BufRead, BufReader, Seek, SeekFrom, Write};
use std::os::unix::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};

/// The steps of an update, in the order they come
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Stage {
    Themes,
    Fetch,
    Build,
    Switch,
    Check,
    Firmware,
}

impl Stage {
    pub const ALL: [Stage; 6] = [
        Stage::Themes,
        Stage::Fetch,
        Stage::Build,
        Stage::Switch,
        Stage::Check,
        Stage::Firmware,
    ];

    fn name(self) -> &'static str {
        match self {
            Stage::Themes => "themes",
            Stage::Fetch => "fetch",
            Stage::Build => "build",
            Stage::Switch => "switch",
            Stage::Check => "check",
            Stage::Firmware => "firmware",
        }
    }

    /// As the interface names it
    pub fn title(self) -> &'static str {
        match self {
            Stage::Themes => "Theme repositories",
            Stage::Fetch => "Fetch the new version",
            Stage::Build => "Build",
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

#[derive(Debug, Clone, PartialEq)]
pub enum Event {
    /// The commit the system is on and the one the update goes to
    Target {
        from: String,
        to: String,
    },
    Stage(Stage),
    Progress(Progress),
    Line(String),
    End {
        code: u8,
        message: String,
    },
}

impl Event {
    fn json(&self) -> Value {
        match self {
            Event::Target { from, to } => json!({ "event": "target", "from": from, "to": to }),
            Event::Stage(stage) => json!({ "event": "stage", "stage": stage.name() }),
            Event::Progress(p) => json!({
                "event": "progress",
                "built": p.built, "builds": p.builds,
                "fetched": p.fetched, "fetches": p.fetches,
                "bytes": p.bytes, "total_bytes": p.total_bytes,
                "running": p.running,
            }),
            Event::Line(text) => json!({ "event": "line", "text": text }),
            Event::End { code, message } => {
                json!({ "event": "end", "code": code, "message": message })
            }
        }
    }

    fn parse(line: &str) -> Option<Event> {
        let value: Value = serde_json::from_str(line).ok()?;
        let text = |name: &str| value[name].as_str().unwrap_or_default().to_string();
        let number = |name: &str| value[name].as_u64().unwrap_or_default();
        Some(match value["event"].as_str()? {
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
                running: value["running"]
                    .as_array()
                    .map_or(&[][..], Vec::as_slice)
                    .iter()
                    .filter_map(|name| name.as_str().map(str::to_string))
                    .collect(),
            }),
            "line" => Event::Line(text("text")),
            "end" => Event::End {
                code: u8::try_from(number("code")).unwrap_or(1),
                message: text("message"),
            },
            _ => return None,
        })
    }
}

/// The writing end: a new file for every update
pub struct Sink {
    file: File,
}

impl Sink {
    pub fn create(path: &Path) -> std::io::Result<Sink> {
        if let Some(dir) = path.parent() {
            fs::create_dir_all(dir)?;
        }
        // Written under another name and moved over the old file: a reader never finds the
        // end of the update before with the start of this one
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

    /// A reader that misses an event only shows less: a full disk never stops an update
    pub fn send(&mut self, event: &Event) {
        let _ = writeln!(self.file, "{}", event.json());
    }
}

/// The reading end: the events from the start of the file, then the ones that are added
pub struct Follower {
    path: PathBuf,
    read: u64,
    /// The file that was read from: another one under the same name is a new update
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

    /// The events since the last call. `None` first when a new update began: what was shown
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
    fn what_is_written_is_read_and_a_new_update_starts_over() {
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
            Event::Target {
                from: "aaa".into(),
                to: "bbb".into(),
            },
            Event::Stage(Stage::Build),
            Event::Progress(progress),
            Event::Line("building".into()),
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
        };
        sink.send(&end);
        assert_eq!(follower.next(), [Some(end)]);

        let mut sink = Sink::create(&path).unwrap();
        sink.send(&Event::Stage(Stage::Fetch));
        assert_eq!(follower.next(), [None, Some(Event::Stage(Stage::Fetch))]);
    }
}
