//! What the interface shows: the commits of the distribution, from a copy of its history
//! kept in the cache (commits and folders only, no file contents), and the versions still
//! installed, from the generations tool.

use crate::machine::setting;
use crate::nixlog::plain;
use crate::run;
use crate::world::Source;
use serde_json::Value;
use std::path::{Path, PathBuf};
use std::process::Command;

#[derive(Debug, Clone, PartialEq)]
pub struct Commit {
    pub rev: String,
    pub date: String,
    pub subject: String,
}

impl Commit {
    pub fn short(&self) -> &str {
        short(&self.rev)
    }
}

/// The first seven characters, as git shows a commit
pub fn short(rev: &str) -> &str {
    rev.get(..7).unwrap_or(rev)
}

/// The history around the commit the system runs
#[derive(Default)]
pub struct Commits {
    /// What came after it, newest first
    pub new: Vec<Commit>,
    /// The commit the system runs and the ones before it
    pub old: Vec<Commit>,
    /// GitHub could not be reached: this is what was known before
    pub offline: bool,
}

/// Fields are separated by the unit separator, which no commit message contains
const FORMAT: &str = "--format=%H%x1f%cd%x1f%s";
const DATE: &str = "--date=format:%b %d";

fn parse(log: &str) -> Vec<Commit> {
    log.lines()
        .filter_map(|line| {
            let mut fields = line.split('\u{1f}');
            Some(Commit {
                rev: fields.next()?.to_string(),
                date: fields.next()?.to_string(),
                subject: fields.next()?.to_string(),
            })
        })
        .collect()
}

/// The copy of the history: `<cache>/<id>/update/<owner>-<repo>.git`
pub fn history(id: &str, source: &Source) -> PathBuf {
    let cache = setting("XDG_CACHE_HOME").map_or_else(
        || PathBuf::from(setting("HOME").unwrap_or_default()).join(".cache"),
        PathBuf::from,
    );
    cache
        .join(id)
        .join("update")
        .join(format!("{}-{}.git", source.owner, source.repo))
}

fn git(dir: &Path, args: &[&str]) -> Command {
    let mut command = Command::new("git");
    command.arg("-C").arg(dir).args(args);
    command
}

fn read(mut command: Command) -> String {
    command
        .stderr(std::process::Stdio::null())
        .output()
        .map(|output| String::from_utf8_lossy(&output.stdout).into_owned())
        .unwrap_or_default()
}

/// Fetches the branch from the first of `urls` that answers into the copy at `dir` and reads
/// the history around `rev`
pub fn commits(dir: &Path, urls: &[String], branch: &str, rev: &str) -> Commits {
    let _ = std::fs::create_dir_all(dir);
    let dir_text = dir.to_string_lossy();
    if !dir.join("HEAD").exists() {
        run::quiet("git", &["init", "--bare", "--quiet", &dir_text]);
    }
    let branch = format!("refs/heads/{branch}");
    let refspec = format!("+{branch}:{branch}");
    let fetch = ["fetch", "--quiet", "--no-tags", "--filter=blob:none"];
    let fetched = urls.iter().any(|url| {
        git(dir, &fetch)
            .args([url, &refspec])
            .stdout(std::process::Stdio::null())
            .stderr(std::process::Stdio::null())
            .status()
            .is_ok_and(|status| status.success())
    });

    let range = format!("{rev}..{branch}");
    let old = parse(&read(git(
        dir,
        &["log", "--max-count=40", FORMAT, DATE, rev],
    )));
    let new = if old.is_empty() {
        // The commit the system runs is not in this history (another branch, a fork)
        parse(&read(git(
            dir,
            &["log", "--max-count=40", FORMAT, DATE, &branch],
        )))
    } else {
        parse(&read(git(dir, &["log", FORMAT, DATE, &range])))
    };
    Commits {
        new,
        old,
        offline: !fetched,
    }
}

/// The whole message of a commit and the files it changed, as lines to show
pub fn commit_details(dir: &Path, rev: &str) -> Vec<String> {
    let format = "--format=%an, %cd%n%n%B%x1e";
    let date = "--date=format:%Y-%m-%d %H:%M";
    let shown = read(git(dir, &["show", "--name-status", format, date, rev]));
    let (message, files) = shown.split_once('\u{1e}').unwrap_or((&shown, ""));
    let mut lines = paragraphs(message.trim_end());
    let files: Vec<&str> = files.lines().filter(|line| !line.is_empty()).collect();
    if !files.is_empty() {
        lines.push(String::new());
        lines.push(format!("Changed files ({}):", files.len()));
        lines.extend(files.iter().map(|line| line.replacen('\t', "  ", 1)));
    }
    lines
}

/// A message is written in lines of 72 characters: its paragraphs as one line each, for a
/// pane of any width. Lists and indented lines stay as they are.
fn paragraphs(message: &str) -> Vec<String> {
    let mut lines: Vec<String> = Vec::new();
    let mut open = false;
    for line in message.lines() {
        let own = line.is_empty() || line.starts_with([' ', '\t', '-', '*']);
        match lines.last_mut() {
            Some(last) if open && !own => {
                last.push(' ');
                last.push_str(line);
            }
            _ => lines.push(line.to_string()),
        }
        open = !line.is_empty();
    }
    lines
}

#[derive(Debug, Clone, PartialEq)]
pub struct Generation {
    pub number: u64,
    pub date: String,
    pub version: String,
    pub kernel: String,
    pub current: bool,
}

/// The versions still installed, newest first, as `nixos-rebuild list-generations --json`
/// prints them
pub fn parse_generations(json: &str) -> Vec<Generation> {
    let list: Value = serde_json::from_str(json).unwrap_or_default();
    let mut generations: Vec<Generation> = list
        .as_array()
        .map_or(&[][..], Vec::as_slice)
        .iter()
        .filter_map(|entry| {
            let text = |name: &str| entry[name].as_str().unwrap_or_default().to_string();
            Some(Generation {
                number: entry["generation"].as_u64()?,
                date: text("date"),
                version: text("nixosVersion"),
                kernel: text("kernelVersion"),
                current: entry["current"].as_bool().unwrap_or_default(),
            })
        })
        .collect();
    generations.sort_by_key(|generation| std::cmp::Reverse(generation.number));
    generations
}

pub fn generations(tool: &str) -> Vec<Generation> {
    parse_generations(&run::read(tool, &["list"]))
}

/// What a generation changed against the one before it, package by package
pub fn generation_details(tool: &str, number: u64) -> Vec<String> {
    let diff = run::read(tool, &["diff", &number.to_string()]);
    plain(&diff).lines().map(str::to_string).collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scratch::Scratch;

    #[test]
    fn the_log_of_git_becomes_commits() {
        let log = "aaaaaaaabbbb\u{1f}Dec 04\u{1f}feat(link): connect the phone\nbroken line\n";
        let commits = parse(log);
        assert_eq!(commits.len(), 1);
        assert_eq!(commits[0].short(), "aaaaaaa");
        assert_eq!(commits[0].subject, "feat(link): connect the phone");
    }

    #[test]
    fn a_message_becomes_paragraphs() {
        let message = "T, 2026-12-07 14:10\n\nfix: a thing\n\nThe first line\nand its second.\n\n- one\n- two\nlast";
        assert_eq!(
            paragraphs(message),
            [
                "T, 2026-12-07 14:10",
                "",
                "fix: a thing",
                "",
                "The first line and its second.",
                "",
                "- one",
                "- two last"
            ]
        );
    }

    #[test]
    fn the_generations_come_newest_first() {
        let json = r#"[
            {"generation": 141, "date": "2026-11-30 09:10:00", "nixosVersion": "0.9.0", "kernelVersion": "6.18.1", "current": false},
            {"generation": 142, "date": "2026-12-04 12:40:11", "nixosVersion": "0.10.0", "kernelVersion": "6.18.2", "current": true}
        ]"#;
        let generations = parse_generations(json);
        assert_eq!(generations[0].number, 142);
        assert!(generations[0].current && !generations[1].current);
        assert!(parse_generations("not json").is_empty());
    }

    /// With a real history: what is new, where the system is, and the details of a commit
    #[test]
    fn the_history_is_read_around_the_commit_that_runs() {
        let scratch = Scratch::new().unwrap();
        let origin = scratch.path().join("origin");
        let origin_text = origin.to_string_lossy().into_owned();
        let at = |args: &[&str]| {
            let mut all = vec![
                "-C",
                &origin_text,
                "-c",
                "user.name=T",
                "-c",
                "user.email=t@t",
            ];
            all.extend(args);
            assert!(run::quiet("git", &all), "git {args:?}");
        };
        std::fs::create_dir(&origin).unwrap();
        at(&["init", "--quiet", "--initial-branch=main"]);
        at(&["config", "uploadpack.allowFilter", "true"]);
        for (file, subject) in [
            ("a", "feat: first"),
            ("b", "fix: second"),
            ("c", "feat: third"),
        ] {
            std::fs::write(origin.join(file), file).unwrap();
            at(&["add", file]);
            at(&["commit", "--quiet", "-m", subject, "-m", "The body."]);
        }
        let revs = run::read("git", &["-C", &origin_text, "log", "--format=%H"]);
        let revs: Vec<&str> = revs.lines().collect();

        let dir = scratch.path().join("history.git");
        let middle = commits(&dir, &[format!("file://{origin_text}")], "main", revs[1]);
        assert!(!middle.offline);
        let subjects = |commits: &[Commit]| -> Vec<String> {
            commits
                .iter()
                .map(|commit| commit.subject.clone())
                .collect()
        };
        assert_eq!(subjects(&middle.new), ["feat: third"]);
        assert_eq!(subjects(&middle.old), ["fix: second", "feat: first"]);

        let details = commit_details(&dir, revs[0]);
        assert!(details[0].starts_with("T, "));
        assert!(details.contains(&"feat: third".to_string()));
        assert!(details.contains(&"The body.".to_string()));
        assert_eq!(details.last().map(String::as_str), Some("A  c"));
    }
}
