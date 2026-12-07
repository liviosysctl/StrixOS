//! What Nix tells about a build in its machine-readable log (`--log-format internal-json`):
//! every line is `@nix ` and a JSON object that starts an activity, reports on it or stops it.
//! Read here into how far the build is, and into the lines worth showing.

use crate::events::Progress;
use serde_json::Value;
use std::collections::HashMap;

// The kinds of activity and of result this reads, as Nix numbers them (logging.hh)
const COPY_PATH: u64 = 100;
const COPY_PATHS: u64 = 103;
const BUILDS: u64 = 104;
const BUILD: u64 = 105;
const BUILD_LOG_LINE: u64 = 101;
const PROGRESS: u64 = 105;
const SET_EXPECTED: u64 = 106;

enum Activity {
    /// All the builds of this run: counts them
    Builds,
    /// All the paths fetched ready-made: counts them
    Copies,
    Build(String),
    Copy {
        name: String,
        bytes: u64,
    },
}

/// What one line of the log brought
#[derive(Debug, Default, PartialEq)]
pub struct Told {
    /// A line for the log of the update
    pub line: Option<String>,
    /// The progress is another one now
    pub moved: bool,
}

#[derive(Default)]
pub struct Build {
    activities: HashMap<u64, Activity>,
    progress: Progress,
    /// Bytes of the paths that are fetched completely
    fetched_bytes: u64,
}

impl Build {
    pub fn progress(&self) -> &Progress {
        &self.progress
    }

    pub fn read(&mut self, line: &str) -> Told {
        let Some(json) = line.strip_prefix("@nix ") else {
            let line = (!line.trim().is_empty()).then(|| plain(line));
            return Told { line, moved: false };
        };
        let Ok(entry) = serde_json::from_str::<Value>(json) else {
            return Told::default();
        };
        let id = entry["id"].as_u64().unwrap_or_default();
        let kind = entry["type"].as_u64().unwrap_or_default();
        let field = |at: usize| &entry["fields"][at];
        let number = |at: usize| field(at).as_u64().unwrap_or_default();
        match entry["action"].as_str().unwrap_or_default() {
            "start" => {
                let activity = match kind {
                    BUILDS => Activity::Builds,
                    COPY_PATHS => Activity::Copies,
                    BUILD => Activity::Build(short(field(0).as_str().unwrap_or_default())),
                    COPY_PATH => Activity::Copy {
                        name: short(field(0).as_str().unwrap_or_default()),
                        bytes: 0,
                    },
                    _ => return Told::default(),
                };
                let works = matches!(activity, Activity::Build(_) | Activity::Copy { .. });
                self.activities.insert(id, activity);
                self.moved(works)
            }
            "stop" => match self.activities.remove(&id) {
                Some(Activity::Copy { bytes, .. }) => {
                    self.fetched_bytes += bytes;
                    self.moved(true)
                }
                Some(Activity::Build(_)) => self.moved(true),
                _ => Told::default(),
            },
            "result" => match (kind, self.activities.get_mut(&id)) {
                (PROGRESS, Some(Activity::Builds)) => {
                    (self.progress.built, self.progress.builds) = (number(0), number(1));
                    self.moved(true)
                }
                (PROGRESS, Some(Activity::Copies)) => {
                    (self.progress.fetched, self.progress.fetches) = (number(0), number(1));
                    self.moved(true)
                }
                (PROGRESS, Some(Activity::Copy { bytes, .. })) => {
                    *bytes = number(0);
                    self.moved(true)
                }
                (SET_EXPECTED, _) if number(0) == COPY_PATH => {
                    self.progress.total_bytes = number(1);
                    self.moved(true)
                }
                (BUILD_LOG_LINE, Some(Activity::Build(name))) => Told {
                    line: Some(format!("{name}> {}", field(0).as_str().unwrap_or_default())),
                    moved: false,
                },
                _ => Told::default(),
            },
            // Errors, warnings and notices; what Nix says beyond that is chatter
            "msg" if entry["level"].as_u64().is_some_and(|level| level <= 3) => Told {
                line: Some(plain(entry["msg"].as_str().unwrap_or_default())),
                moved: false,
            },
            _ => Told::default(),
        }
    }

    fn moved(&mut self, moved: bool) -> Told {
        if moved {
            let mut running = Vec::new();
            let mut bytes = self.fetched_bytes;
            for activity in self.activities.values() {
                match activity {
                    Activity::Build(name) => running.push(name.clone()),
                    Activity::Copy { name, bytes: done } => {
                        running.push(name.clone());
                        bytes += done;
                    }
                    _ => {}
                }
            }
            running.sort();
            self.progress.running = running;
            self.progress.bytes = bytes;
        }
        Told { line: None, moved }
    }
}

/// `hello-2.12` of `/nix/store/<hash>-hello-2.12.drv`
fn short(path: &str) -> String {
    let name = path.rsplit('/').next().unwrap_or(path);
    let name = name.split_once('-').map_or(name, |(_, rest)| rest);
    name.strip_suffix(".drv").unwrap_or(name).to_string()
}

/// A line without the colors a program puts into it
pub fn plain(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let mut chars = text.chars();
    while let Some(c) = chars.next() {
        if c == '\u{1b}' {
            // an escape sequence ends with its first letter
            for c in chars.by_ref() {
                if c.is_ascii_alphabetic() {
                    break;
                }
            }
        } else {
            out.push(c);
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    const DRV: &str = "/nix/store/d3lahqzfpvkmv8sa4v79yvgbykyyh3q8-sample-1.drv";
    const PATH: &str = "/nix/store/88h1p4y89nh3p8jvs9sz7prpw4a7zjms-cowsay-3.8.4";

    #[test]
    fn a_build_is_counted_as_it_goes() {
        let mut build = Build::default();
        let mut read = |line: String| build.read(&line);
        let nix = |json: String| format!("@nix {json}");

        assert_eq!(
            read(nix(
                r#"{"action":"start","id":1,"level":0,"parent":0,"text":"","type":104}"#.into()
            )),
            Told::default()
        );
        read(nix(
            r#"{"action":"start","id":2,"level":0,"parent":0,"text":"","type":103}"#.into(),
        ));
        assert!(
            read(nix(
                r#"{"action":"result","fields":[0,3,0,0],"id":1,"type":105}"#.into()
            ))
            .moved
        );
        read(nix(
            r#"{"action":"result","fields":[0,2,0,0],"id":2,"type":105}"#.into(),
        ));
        read(nix(
            r#"{"action":"result","fields":[100,5000],"id":9,"type":106}"#.into(),
        ));
        read(nix(format!(
            r#"{{"action":"start","fields":["{PATH}","https://cache.nixos.org","local"],"id":3,"type":100}}"#
        )));
        read(nix(
            r#"{"action":"result","fields":[1200,4000,0,0],"id":3,"type":105}"#.into(),
        ));
        read(nix(format!(
            r#"{{"action":"start","fields":["{DRV}","",1,1],"id":4,"type":105}}"#
        )));
        let told = read(nix(
            r#"{"action":"result","fields":["line one"],"id":4,"type":101}"#.into(),
        ));
        assert_eq!(told.line.as_deref(), Some("sample-1> line one"));

        let now = build.progress().clone();
        assert_eq!((now.built, now.builds), (0, 3));
        assert_eq!((now.fetched, now.fetches), (0, 2));
        assert_eq!((now.bytes, now.total_bytes), (1200, 5000));
        assert_eq!(now.running, ["cowsay-3.8.4", "sample-1"]);

        // what is fetched stays counted once its activity is over
        build.read(&nix(
            r#"{"action":"result","fields":[4000,4000,0,0],"id":3,"type":105}"#.into(),
        ));
        build.read(&nix(r#"{"action":"stop","id":3}"#.into()));
        build.read(&nix(r#"{"action":"stop","id":4}"#.into()));
        assert_eq!(build.progress().bytes, 4000);
        assert!(build.progress().running.is_empty());
    }

    #[test]
    fn only_what_matters_becomes_a_line() {
        let mut build = Build::default();
        let warning =
            r#"@nix {"action":"msg","level":1,"msg":"\u001b[35;1mwarning:\u001b[0m dirty tree"}"#;
        assert_eq!(
            build.read(warning).line.as_deref(),
            Some("warning: dirty tree")
        );
        let chatter = r#"@nix {"action":"msg","level":4,"msg":"evaluating file"}"#;
        assert_eq!(build.read(chatter), Told::default());
        assert_eq!(
            build.read("error: plain text").line.as_deref(),
            Some("error: plain text")
        );
        assert_eq!(build.read("@nix not json"), Told::default());
    }
}
