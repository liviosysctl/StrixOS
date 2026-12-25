//! What an update brought, for the desktop: after an update that worked, NEWS_FILE
//! (/var/lib/<id>/news.json) lists the commits between the version before and the new one in
//! the groups of the changelog (cliff.toml): added, changed, fixed. The shell shows it once at
//! the next look at the desktop (shell/qml/News.qml) and again from Search ("What changed").

use crate::history::{self, Commit};
use crate::job::now;
use crate::source::Source;
use serde_json::{Value, json};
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

/// The group of a commit's subject and the sentence for people; None for internal work
pub fn categorize(subject: &str) -> Option<(&'static str, String)> {
    let (head, text) = subject.split_once(": ")?;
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

/// The commits in words, by their groups, and how many are only work on the inside
pub fn groups(commits: &[Commit]) -> Value {
    let mut groups = json!({ "added": [], "changed": [], "fixed": [], "inside": 0 });
    let mut inside = 0;
    for commit in commits {
        match categorize(&commit.subject) {
            Some((group, sentence)) => {
                if let Some(list) = groups[group].as_array_mut() {
                    list.push(json!(sentence));
                }
            }
            None => inside += 1,
        }
    }
    groups["inside"] = json!(inside);
    groups
}

/// What the way from commit `from` to `to` brought, from the copy of the history in `dir`
pub fn told(dir: &Path, source: &Source, from: &str, to: &str, version: &str) -> Value {
    history::fetch(dir, &source.urls(), &source.branch);
    let mut news = json!({ "from": from, "to": to, "at": now(), "version": version });
    if let (Some(news), Value::Object(groups)) = (
        news.as_object_mut(),
        groups(&history::between(dir, from, to)),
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
        assert_eq!(categorize("docs: explain"), None);
        assert_eq!(categorize("no colon here"), None);
    }

    #[test]
    fn the_version_comes_from_os_release() {
        assert_eq!(version("NAME=Strix\nIMAGE_VERSION=\"0.12.0\"\n"), "0.12.0");
        assert_eq!(version("NAME=Strix\n"), "");
    }

    #[test]
    fn the_commits_come_in_words_and_the_work_inside_is_counted() {
        let commit = |s: &str| Commit {
            rev: "a".into(),
            date: "Dec 10".into(),
            subject: s.into(),
        };
        let news = groups(&[
            commit("feat: add sounds"),
            commit("fix: the lock"),
            commit("ci: x"),
            commit("Merge branch y"),
        ]);
        assert_eq!(news["added"][0], "Add sounds");
        assert_eq!(news["fixed"][0], "The lock");
        assert_eq!(news["changed"].as_array().unwrap().len(), 0);
        assert_eq!(news["inside"], 2);
    }
}
