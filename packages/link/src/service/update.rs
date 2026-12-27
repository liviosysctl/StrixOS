//! The distribution's update, for the phone. Nothing here updates anything: it reads what the
//! tools around /etc/nixos leave behind (packages/tools) and starts the units of the machine
//! that do the work (modules/desktop/link.nix).
//!
//!   /etc/nixos/flake.lock                  the commit the desktop runs
//!   $XDG_RUNTIME_DIR/<id>/update.json      whether there is a newer one (<id>-update-check)
//!   /run/<id>/update.events                how an update goes, one JSON object per line, or the
//!                                          switch to another installed version: the phone shows
//!                                          the first as it goes and hears how both end
//!   /nix/var/nix/profiles/system           the version that is switched to
//!   <id>-generations list                  the versions still installed

use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::time::SystemTime;

use link::{Generation, UpdateEnd, UpdateRun, UpdateState};
use serde_json::Value;
use tokio::process::Command;

/// More versions than this are not sent; the newest come first.
const MAX_GENERATIONS: usize = 30;

/// Where the state of the update is read from.
pub struct Sources {
    pub lock: PathBuf,
    pub check: PathBuf,
    pub events: PathBuf,
    pub profile: PathBuf,
    /// The distro's id, the name of its input in flake.lock and the prefix of its tools.
    pub id: String,
}

impl Sources {
    pub fn of(id: &str) -> Self {
        let runtime =
            std::env::var_os("XDG_RUNTIME_DIR").map_or_else(std::env::temp_dir, PathBuf::from);
        Self {
            lock: PathBuf::from("/etc/nixos/flake.lock"),
            check: runtime.join(id).join("update.json"),
            events: PathBuf::from(format!("/run/{id}/update.events")),
            profile: PathBuf::from("/nix/var/nix/profiles/system"),
            id: id.to_owned(),
        }
    }
}

/// What a look at the sources found.
pub struct Change {
    pub state: UpdateState,
    /// A job ended since the look before.
    pub ended: Option<Ended>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Ended {
    /// The version it switched to; an update has none.
    pub version: Option<String>,
    pub end: UpdateEnd,
}

/// What the events file tells about.
#[derive(Default)]
struct Job {
    version: Option<String>,
    run: UpdateRun,
}

pub struct Watch {
    sources: Sources,
    state: UpdateState,
    lock_seen: Option<SystemTime>,
    check_seen: Option<SystemTime>,
    profile_seen: Option<PathBuf>,
    /// How much of the events file is read, and of which file: another one under the same name
    /// is a new update.
    read: u64,
    inode: u64,
    job: Option<Job>,
    looked: bool,
}

fn modified(path: &Path) -> Option<SystemTime> {
    std::fs::metadata(path).and_then(|m| m.modified()).ok()
}

fn json(path: &Path) -> Option<Value> {
    serde_json::from_str(&std::fs::read_to_string(path).ok()?).ok()
}

/// The commit of the distro's input in a flake.lock.
fn locked_rev(lock: &Value, id: &str) -> Option<String> {
    let node = lock["nodes"]["root"]["inputs"][id].as_str()?;
    lock["nodes"][node]["locked"]["rev"]
        .as_str()
        .map(str::to_owned)
}

/// What `nixos-rebuild list-generations --json` prints, newest first.
fn generations(list: &str) -> Vec<Generation> {
    let Ok(Value::Array(entries)) = serde_json::from_str::<Value>(list) else {
        return Vec::new();
    };
    let mut generations: Vec<Generation> = entries
        .iter()
        .filter_map(|entry| {
            Some(Generation {
                number: entry["generation"].as_u64()?,
                date: entry["date"].as_str().unwrap_or_default().to_owned(),
                version: entry["nixosVersion"]
                    .as_str()
                    .unwrap_or_default()
                    .to_owned(),
                current: entry["current"].as_bool().unwrap_or(false),
            })
        })
        .collect();
    generations.sort_by_key(|g| std::cmp::Reverse(g.number));
    generations.truncate(MAX_GENERATIONS);
    generations
}

/// Said while the job stands behind another one: a step the phone has no name for.
const WAITING: &str = "Waiting for another rebuild";
/// The update tool ends with this when the desktop did not come up and the system went back.
const UNDONE: u8 = 7;
/// ... and with this when it was stopped.
const STOPPED: u8 = 130;

/// Takes one line of the events file into `job`.
fn apply(job: &mut Job, line: &str) {
    let Ok(event) = serde_json::from_str::<Value>(line) else {
        return;
    };
    let text = |name: &str| event[name].as_str().unwrap_or_default().to_owned();
    let number = |name: &str| event[name].as_u64().unwrap_or_default();
    let run = &mut job.run;
    match event["event"].as_str() {
        Some("start") => job.version = (event["kind"] == "back").then(|| text("subject")),
        Some("target") => {
            run.from = text("from");
            run.to = text("to");
        }
        Some("stage") if event["stage"] == "wait" => {
            run.stage = None;
            run.line = WAITING.to_owned();
        }
        Some("stage") => {
            run.stage = Some(text("stage"));
            if run.line == WAITING {
                run.line.clear();
            }
        }
        Some("progress") => {
            run.built = number("built");
            run.builds = number("builds");
            run.fetched = number("fetched");
            run.fetches = number("fetches");
            run.bytes = number("bytes");
            run.total_bytes = number("total_bytes");
            run.running = event["running"]
                .as_array()
                .map(|names| {
                    names
                        .iter()
                        .filter_map(|n| n.as_str().map(str::to_owned))
                        .collect()
                })
                .unwrap_or_default();
        }
        Some("line") => run.line = text("text"),
        Some("end") => {
            let code = u8::try_from(number("code")).unwrap_or(1);
            let mut message = text("message");
            if code == UNDONE && message.is_empty() {
                message =
                    "The desktop did not start with the new version. The one before it runs again."
                        .to_owned();
            }
            run.end = Some(UpdateEnd { code, message });
            run.running.clear();
        }
        _ => {}
    }
}

impl Ended {
    /// The title of the notice about it.
    pub fn title(&self) -> String {
        match (&self.version, self.end.code) {
            (None, 0) => "Update finished".to_owned(),
            (None, UNDONE) => "Update undone".to_owned(),
            (None, STOPPED) => "Update stopped".to_owned(),
            (None, _) => "Update failed".to_owned(),
            (Some(version), 0) => format!("Version {version} runs"),
            (Some(version), _) => format!("The switch to version {version} failed"),
        }
    }
}

impl Watch {
    pub fn new(sources: Sources) -> Self {
        Self {
            sources,
            state: UpdateState::default(),
            lock_seen: None,
            check_seen: None,
            profile_seen: None,
            read: 0,
            inode: 0,
            job: None,
            looked: false,
        }
    }

    /// A job runs right now: worth looking again soon.
    pub fn running(&self) -> bool {
        self.job.as_ref().is_some_and(|job| job.run.end.is_none())
    }

    /// Looks at the sources; `None` when nothing changed since the look before. A job that had
    /// ended before the first look is part of the state, but not news.
    pub async fn look(&mut self) -> Option<Change> {
        let before = self.state.clone();
        let (was_running, file) = (self.running(), self.inode);
        self.read_lock();
        self.read_check();
        self.read_events();
        self.read_generations().await;
        let first = !std::mem::replace(&mut self.looked, true);
        // news when it ran at the look before, or began and ended since
        let ended = self
            .job
            .as_ref()
            .filter(|_| !first && (was_running || file != self.inode))
            .and_then(|job| {
                Some(Ended {
                    version: job.version.clone(),
                    end: job.run.end.clone()?,
                })
            });
        if !first && ended.is_none() && self.state == before {
            return None;
        }
        Some(Change {
            state: self.state.clone(),
            ended,
        })
    }

    fn read_lock(&mut self) {
        let seen = modified(&self.sources.lock);
        if seen == self.lock_seen {
            return;
        }
        self.lock_seen = seen;
        self.state.rev = json(&self.sources.lock)
            .and_then(|lock| locked_rev(&lock, &self.sources.id))
            .unwrap_or_default();
    }

    fn read_check(&mut self) {
        let seen = modified(&self.sources.check);
        if seen == self.check_seen {
            return;
        }
        self.check_seen = seen;
        let check = json(&self.sources.check).unwrap_or(Value::Null);
        let available = check["available"].as_bool().unwrap_or(false);
        self.state.newer = check["rev"]
            .as_str()
            .filter(|_| available)
            .map(str::to_owned);
        self.state.changes = check["changes"]
            .as_array()
            .filter(|_| available)
            .map(|lines| {
                lines
                    .iter()
                    .filter_map(|l| l.as_str().map(str::to_owned))
                    .collect()
            })
            .unwrap_or_default();
    }

    fn read_events(&mut self) {
        use std::io::{BufRead, BufReader, Seek, SeekFrom};
        let Ok(mut file) = std::fs::File::open(&self.sources.events) else {
            return;
        };
        let inode = file.metadata().map_or(0, |meta| meta.ino());
        if inode != self.inode {
            self.inode = inode;
            self.read = 0;
            self.job = None;
        }
        if file.seek(SeekFrom::Start(self.read)).is_err() {
            return;
        }
        let job = self.job.get_or_insert_default();
        let mut reader = BufReader::new(file);
        let mut line = String::new();
        // a line still being written has no end yet: it is read with the next look
        while matches!(reader.read_line(&mut line), Ok(n) if n > 0) && line.ends_with('\n') {
            self.read += line.len() as u64;
            apply(job, &line);
            line.clear();
        }
        // The phone's page of the update knows no other job
        self.state.run = job.version.is_none().then(|| job.run.clone());
    }

    async fn read_generations(&mut self) {
        let Ok(target) = std::fs::read_link(&self.sources.profile) else {
            return;
        };
        if self.profile_seen.as_ref() == Some(&target) {
            return;
        }
        let output = Command::new(format!("{}-generations", self.sources.id))
            .arg("list")
            .stdin(Stdio::null())
            .stderr(Stdio::null())
            .output()
            .await;
        // not kept as seen when the tool failed: the next look asks again
        if let Ok(output) = output
            && output.status.success()
        {
            self.profile_seen = Some(target);
            self.state.generations = generations(&String::from_utf8_lossy(&output.stdout));
        }
    }
}

/// Starts a unit of the machine; polkit lets the owner of the link start exactly the two units
/// of the phone (modules/desktop/link.nix). What systemctl said when it did not start.
pub async fn start(unit: &str, user: bool) -> Result<(), String> {
    let mut command = Command::new(crate::trial::hand("systemctl"));
    if user {
        command.arg("--user");
    }
    let output = command
        .args(["start", "--no-block", "--no-ask-password", unit])
        .stdin(Stdio::null())
        .output()
        .await
        .map_err(|e| format!("cannot run systemctl: {e}"))?;
    if output.status.success() {
        return Ok(());
    }
    let said = String::from_utf8_lossy(&output.stderr);
    Err(said.lines().next().unwrap_or("systemctl failed").to_owned())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;

    fn sources(dir: &Path) -> Sources {
        Sources {
            lock: dir.join("flake.lock"),
            check: dir.join("update.json"),
            events: dir.join("update.events"),
            profile: dir.join("no-profile"),
            id: "strix".into(),
        }
    }

    #[test]
    fn the_running_commit_comes_from_the_input_of_the_distro() {
        let lock: Value = serde_json::from_str(
            r#"{"nodes": {"root": {"inputs": {"strix": "strix_2"}},
                "strix_2": {"locked": {"rev": "abc123"}}}}"#,
        )
        .unwrap();
        assert_eq!(locked_rev(&lock, "strix").as_deref(), Some("abc123"));
        assert_eq!(locked_rev(&lock, "other"), None);
    }

    #[test]
    fn generations_come_newest_first() {
        let list = r#"[
            {"generation": 41, "date": "2026-12-01 10:00:00", "nixosVersion": "26.11.a", "current": false},
            {"generation": 42, "date": "2026-12-07 14:03:11", "nixosVersion": "26.11.b", "current": true}
        ]"#;
        let read = generations(list);
        assert_eq!(read.len(), 2);
        assert_eq!((read[0].number, read[0].current), (42, true));
        assert_eq!(read[1].version, "26.11.a");
        assert!(generations("not json").is_empty());
    }

    #[tokio::test]
    async fn an_update_is_followed_line_by_line_and_its_end_is_news_once() {
        let dir = tempfile::tempdir().unwrap();
        let sources = sources(dir.path());
        std::fs::write(
            &sources.lock,
            r#"{"nodes": {"root": {"inputs": {"strix": "strix"}}, "strix": {"locked": {"rev": "aaa"}}}}"#,
        )
        .unwrap();
        std::fs::write(
            &sources.check,
            r#"{"available": true, "rev": "bbb", "changes": ["feat: one", "fix: two"]}"#,
        )
        .unwrap();
        let events = sources.events.clone();
        let mut watch = Watch::new(sources);

        let first = watch.look().await.unwrap();
        assert_eq!(first.state.rev, "aaa");
        assert_eq!(first.state.newer.as_deref(), Some("bbb"));
        assert_eq!(first.state.changes.len(), 2);
        assert!(first.state.run.is_none() && first.ended.is_none());
        assert!(watch.look().await.is_none());

        let mut file = std::fs::File::create(&events).unwrap();
        writeln!(file, r#"{{"event": "target", "from": "aaa", "to": "bbb"}}"#).unwrap();
        writeln!(file, r#"{{"event": "stage", "stage": "build"}}"#).unwrap();
        writeln!(
            file,
            r#"{{"event": "progress", "built": 2, "builds": 9, "running": ["hello-2.12"]}}"#
        )
        .unwrap();
        write!(file, r#"{{"event": "line", "text": "half a li"#).unwrap();
        let change = watch.look().await.unwrap();
        let run = change.state.run.unwrap();
        assert_eq!(
            (run.to.as_str(), run.stage.as_deref()),
            ("bbb", Some("build"))
        );
        assert_eq!((run.built, run.builds), (2, 9));
        assert_eq!(run.line, "");
        assert!(change.ended.is_none() && watch.running());

        writeln!(file, r#"ne"}}"#).unwrap();
        writeln!(
            file,
            r#"{{"event": "end", "code": 3, "message": "The build failed"}}"#
        )
        .unwrap();
        let change = watch.look().await.unwrap();
        assert_eq!(change.state.run.unwrap().line, "half a line");
        let ended = change.ended.unwrap();
        assert_eq!((ended.version, ended.end.code), (None, 3));
        assert!(!watch.running());
        assert!(watch.look().await.is_none());
    }

    #[tokio::test]
    async fn a_switch_to_another_version_is_no_update_and_its_end_is_news() {
        let dir = tempfile::tempdir().unwrap();
        let sources = sources(dir.path());
        let events = sources.events.clone();
        let mut watch = Watch::new(sources);
        watch.look().await.unwrap();
        std::fs::write(
            &events,
            "{\"event\": \"start\", \"kind\": \"back\", \"subject\": \"41\"}\n{\"event\": \"stage\", \"stage\": \"switch\"}\n",
        )
        .unwrap();
        assert!(watch.look().await.is_none());
        assert!(watch.running());
        let mut file = std::fs::File::options().append(true).open(&events).unwrap();
        writeln!(
            file,
            r#"{{"event": "end", "code": 3, "message": "It failed"}}"#
        )
        .unwrap();
        let change = watch.look().await.unwrap();
        assert!(change.state.run.is_none());
        let ended = change.ended.unwrap();
        assert_eq!(ended.version.as_deref(), Some("41"));
        assert_eq!(ended.end.code, 3);
        assert!(watch.look().await.is_none());

        // The next file is an update again
        std::fs::remove_file(&events).unwrap();
        std::fs::write(
            dir.path().join("new"),
            "{\"event\": \"start\", \"kind\": \"update\"}\n",
        )
        .unwrap();
        std::fs::rename(dir.path().join("new"), &events).unwrap();
        assert!(watch.look().await.unwrap().state.run.is_some());
        assert!(watch.running());
    }

    /// The job after these lines of its events
    fn after(lines: &[&str]) -> Job {
        let mut job = Job::default();
        for line in lines {
            apply(&mut job, line);
        }
        job
    }

    #[test]
    fn waiting_for_another_rebuild_is_a_line_and_no_step() {
        let wait = r#"{"event": "stage", "stage": "wait"}"#;
        let themes = r#"{"event": "stage", "stage": "themes"}"#;
        let run = after(&[wait]).run;
        assert_eq!((run.stage, run.line.as_str()), (None, WAITING));
        // It is over with the first real step
        let run = after(&[wait, themes]).run;
        assert_eq!(
            (run.stage.as_deref(), run.line.as_str()),
            (Some("themes"), "")
        );
        // What the update itself printed stays over a step
        let line = r#"{"event": "line", "text": "unpacking"}"#;
        assert_eq!(after(&[wait, line, themes]).run.line, "unpacking");
    }

    #[test]
    fn an_update_that_was_undone_or_stopped_did_not_fail() {
        let ended = |version: Option<&str>, end: &str| {
            let job = after(&[end]);
            let version = version.map(str::to_owned);
            let end = job.run.end.unwrap();
            let ended = Ended { version, end };
            (ended.title(), ended.end.message)
        };
        let undone = r#"{"event": "end", "code": 7, "message": ""}"#;
        let (title, message) = ended(None, undone);
        assert_eq!(title, "Update undone");
        assert!(
            message.ends_with("The one before it runs again."),
            "{message}"
        );
        let stopped = r#"{"event": "end", "code": 130, "message": "It was stopped."}"#;
        let told = ended(None, stopped);
        assert_eq!(told, ("Update stopped".into(), "It was stopped.".into()));
        let failed = r#"{"event": "end", "code": 3, "message": "The build failed"}"#;
        assert_eq!(ended(None, failed).0, "Update failed");
        assert_eq!(
            ended(None, r#"{"event": "end", "code": 0}"#).0,
            "Update finished"
        );
        assert_eq!(
            ended(Some("41"), failed).0,
            "The switch to version 41 failed"
        );
    }

    #[tokio::test]
    async fn an_update_that_ended_before_the_first_look_is_no_news() {
        let dir = tempfile::tempdir().unwrap();
        let sources = sources(dir.path());
        std::fs::write(
            &sources.events,
            "{\"event\": \"end\", \"code\": 0, \"message\": \"Updated\"}\n",
        )
        .unwrap();
        let mut watch = Watch::new(sources);
        let first = watch.look().await.unwrap();
        assert!(first.state.run.unwrap().end.is_some());
        assert!(first.ended.is_none());
    }
}
