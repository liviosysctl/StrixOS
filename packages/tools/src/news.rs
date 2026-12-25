//! What an update brought, for the desktop: after an update that worked, NEWS_FILE
//! (/var/lib/<id>/news.json) lists the commits between the version before and the new one in
//! the groups of the changelog (cliff.toml): added, changed, fixed, and by the parts of the
//! desktop. The shell shows it once at the next look at the desktop (shell/qml/News.qml), again
//! from Search ("What changed"), and on the page Update of the Strix app.

use crate::history::{self, Commit};
use crate::job::now;
use crate::source::Source;
use serde_json::{Value, json};
use std::collections::HashSet;
use std::path::Path;

/// The words that make a feat a change of something there was, as cliff.toml has them
const CHANGING: [&str; 14] = [
    "change",
    "update",
    "improve",
    "rename",
    "remove",
    "replace",
    "increase",
    "decrease",
    "make",
    "switch",
    "move",
    "drop",
    "deprecate",
    "simplify",
];

/// The parts of the desktop as people know them, in the order they are shown, and the scopes of
/// the commits about each. What has another scope or none comes last, under OTHER.
const PARTS: [(&str, &[&str]); 19] = [
    ("Desktop", &["shell", "desktop", "desk", "overview"]),
    ("Search", &["search"]),
    ("Chat", &["chat", "assistant"]),
    ("Strix app", &["app"]),
    (
        "Apps and updates",
        &["apps", "store", "termphin", "tools", "update"],
    ),
    ("Settings", &["settings"]),
    ("Look", &["look", "theme", "theme-engine", "picker", "logo"]),
    (
        "Start and lock screen",
        &["boot", "grub", "splash", "login", "lock", "welcome"],
    ),
    ("Notifications", &["notifications"]),
    ("Clipboard and capture", &["clipboard", "capture"]),
    ("Keys", &["keys", "hotkeys", "cheatsheet"]),
    ("Sound", &["sounds", "say"]),
    ("Phone", &["link"]),
    ("Browser", &["browser"]),
    (
        "Terminal and editor",
        &["terminal", "neovim", "editor", "fastfetch"],
    ),
    ("Files and backup", &["files", "storage", "backup"]),
    (
        "Hardware",
        &["hardware", "display", "power", "network", "printing"],
    ),
    ("Aperture", &["aperture"]),
    ("Server", &["server", "ssh"]),
];
const OTHER: &str = "Everything else";

/// Scopes of what a computer that is installed does not show: work on the inside
const INSIDE: [&str; 4] = ["deploy", "installer", "iso", "release"];

/// The scope of a commit's subject, "" without one: "shell" of "feat(shell): …"
pub fn scope(subject: &str) -> &str {
    let head = subject.split(": ").next().unwrap_or_default();
    let scope = head.split_once('(').and_then(|(_, rest)| {
        let (scope, _) = rest.split_once(')')?;
        Some(scope)
    });
    scope.unwrap_or_default()
}

fn part(scope: &str) -> &'static str {
    let known = PARTS.iter().find(|(_, scopes)| scopes.contains(&scope));
    known.map_or(OTHER, |(part, _)| part)
}

/// The group of a commit's subject and the sentence for people; None for internal work
pub fn categorize(subject: &str) -> Option<(&'static str, String)> {
    let (head, text) = subject.split_once(": ")?;
    if INSIDE.contains(&scope(subject)) {
        return None;
    }
    let kind = head.split(['(', '!']).next().unwrap_or_default();
    let first = text.split_whitespace().next().unwrap_or_default();
    let group = match kind {
        "feat" if CHANGING.contains(&first) => "changed",
        "feat" => "added",
        "perf" | "revert" => "changed",
        "fix" => "fixed",
        _ => return None,
    };
    let mut sentence = text.trim().to_string();
    if let Some(letter) = sentence.get(..1) {
        sentence = letter.to_uppercase() + &sentence[1..];
    }
    Some((group, sentence))
}

/// The commits in words, by their groups and by the parts of the desktop (there the new things
/// come before the fixed ones), and how many are only work on the inside. `known` are the scopes
/// there were before: what is fixed in a part that is itself new was never broken for anybody.
pub fn groups(commits: &[Commit], known: &HashSet<String>) -> Value {
    let told: Vec<_> = commits
        .iter()
        .filter_map(|commit| {
            let (group, sentence) = categorize(&commit.subject)?;
            let scope = scope(&commit.subject);
            let seen = group != "fixed" || scope.is_empty() || known.contains(scope);
            seen.then(|| (group, part(scope), sentence))
        })
        .collect();
    let of = |group: &'static str| told.iter().filter(move |line| line.0 == group);
    let sentences = |group| of(group).map(|line| &line.2).collect::<Vec<_>>();
    let parts: Vec<Value> = PARTS
        .iter()
        .map(|(part, _)| *part)
        .chain([OTHER])
        .filter_map(|part| {
            let lines: Vec<_> = ["added", "changed", "fixed"]
                .into_iter()
                .flat_map(of)
                .filter(|line| line.1 == part)
                .map(|line| &line.2)
                .collect();
            (!lines.is_empty()).then(|| json!({ "part": part, "lines": lines }))
        })
        .collect();
    json!({
        "added": sentences("added"),
        "changed": sentences("changed"),
        "fixed": sentences("fixed"),
        "parts": parts,
        "inside": commits.len() - told.len(),
    })
}

/// What the way from commit `from` to `to` brought, from the copy of the history in `dir`
pub fn told(dir: &Path, source: &Source, from: &str, to: &str, version: &str) -> Value {
    history::fetch(dir, &source.urls(), &source.branch);
    let mut news = json!({ "from": from, "to": to, "at": now(), "version": version });
    if let (Some(news), Value::Object(groups)) = (
        news.as_object_mut(),
        groups(
            &history::between(dir, from, to),
            &history::scopes(dir, from),
        ),
    ) {
        news.extend(groups);
    }
    news
}

/// IMAGE_VERSION of an os-release file
pub fn version(os_release: &str) -> String {
    os_release
        .lines()
        .find_map(|line| line.strip_prefix("IMAGE_VERSION="))
        .map(|v| v.trim_matches('"').to_string())
        .unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_groups_are_those_of_the_changelog() {
        assert_eq!(
            categorize("feat(shell): show the frame times"),
            Some(("added", "Show the frame times".into()))
        );
        assert_eq!(
            categorize("feat(ui): improve the switch"),
            Some(("changed", "Improve the switch".into()))
        );
        assert_eq!(
            categorize("feat!: rename the option"),
            Some(("changed", "Rename the option".into()))
        );
        assert_eq!(
            categorize("fix: keep the key"),
            Some(("fixed", "Keep the key".into()))
        );
        assert_eq!(
            categorize("perf(desk): read less"),
            Some(("changed", "Read less".into()))
        );
        assert_eq!(categorize("chore(release): v0.12.0"), None);
        assert_eq!(categorize("feat(installer): name the disks"), None);
        assert_eq!(categorize("docs: explain"), None);
        assert_eq!(categorize("no colon here"), None);
    }

    #[test]
    fn the_version_comes_from_os_release() {
        assert_eq!(version("NAME=Strix\nIMAGE_VERSION=\"0.12.0\"\n"), "0.12.0");
        assert_eq!(version("NAME=Strix\n"), "");
    }

    fn commits(subjects: &[&str]) -> Vec<Commit> {
        let commit = |s: &&str| Commit {
            rev: "a".into(),
            date: "Dec 10".into(),
            subject: s.to_string(),
        };
        subjects.iter().map(commit).collect()
    }

    #[test]
    fn the_commits_come_in_words_and_the_work_inside_is_counted() {
        let subjects = ["feat: add sounds", "fix: the lock", "ci: x", "Merge y"];
        let news = groups(&commits(&subjects), &HashSet::new());
        assert_eq!(news["added"], json!(["Add sounds"]));
        assert_eq!(news["fixed"], json!(["The lock"]));
        assert_eq!(news["changed"], json!([]));
        assert_eq!(news["inside"], 2);
    }

    #[test]
    fn a_part_of_the_desktop_has_its_new_things_before_the_fixed_ones() {
        let subjects = [
            "fix(chat): keep the view",
            "fix(shell): the shadow",
            "feat(chat): add projects",
            "perf(desk): read less",
            "feat(shell)!: add the dock",
            "feat(garden): plant a tree",
            "feat(iso): a smaller image",
        ];
        let known = HashSet::from(["shell".to_string()]);
        let news = groups(&commits(&subjects), &known);
        let parts = json!([
            { "part": "Desktop", "lines": ["Add the dock", "Read less", "The shadow"] },
            // Nobody had the chat before, so nobody knows it with that fault
            { "part": "Chat", "lines": ["Add projects"] },
            { "part": "Everything else", "lines": ["Plant a tree"] },
        ]);
        assert_eq!(news["parts"], parts);
        assert_eq!(news["fixed"], json!(["The shadow"]));
        assert_eq!(news["inside"], 2);
    }

    #[test]
    fn a_scope_has_one_part() {
        let mut seen = HashSet::from(INSIDE);
        for scope in PARTS.iter().flat_map(|(_, scopes)| *scopes) {
            assert!(seen.insert(*scope), "{scope} is there twice");
        }
    }
}
