//! What an update brought, for the desktop: after an update that worked, NEWS_FILE
//! (/var/lib/<id>/news.json) lists the commits between the version before and the new one in
//! the groups of the changelog (cliff.toml): added, changed, fixed. The shell shows it once at
//! the next look at the desktop (shell/qml/News.qml) and again from Search ("What changed").

use crate::tui::data::Commit;
use serde_json::json;
use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::path::Path;
use std::process::{Command, Stdio};
use std::time::{SystemTime, UNIX_EPOCH};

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

/// The commits after `from` up to `to`, newest first, from the copy of the history in `dir`
/// after fetching `branch` into it
pub fn between(dir: &Path, urls: &[String], branch: &str, from: &str, to: &str) -> Vec<Commit> {
    let _ = fs::create_dir_all(dir);
    let git = |args: &[&str]| {
        Command::new("git")
            .arg("-C")
            .arg(dir)
            .args(args)
            .stderr(Stdio::null())
            .output()
            .ok()
            .filter(|o| o.status.success())
            .map(|o| String::from_utf8_lossy(&o.stdout).into_owned())
    };
    if !dir.join("HEAD").exists() {
        git(&["init", "--bare", "--quiet"]);
    }
    let refspec = format!("+refs/heads/{branch}:refs/heads/{branch}");
    // The first of the source and its mirror that answers
    let _ = urls.iter().find_map(|url| {
        git(&[
            "fetch",
            "--quiet",
            "--no-tags",
            "--filter=blob:none",
            url,
            &refspec,
        ])
    });
    let range = format!("{from}..{to}");
    let log = git(&[
        "log",
        "--format=%H%x1f%cd%x1f%s",
        "--date=format:%b %d",
        &range,
    ])
    .unwrap_or_default();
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

/// news.json, readable by everyone
pub fn write(
    path: &Path,
    from: &str,
    to: &str,
    version: &str,
    commits: &[Commit],
) -> Result<(), String> {
    let mut groups = json!({ "added": [], "changed": [], "fixed": [] });
    for commit in commits {
        if let Some((group, sentence)) = categorize(&commit.subject)
            && let Some(list) = groups[group].as_array_mut()
        {
            list.push(json!(sentence));
        }
    }
    let at = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_secs());
    let news = json!({
        "from": from, "to": to, "at": at, "version": version,
        "added": groups["added"], "changed": groups["changed"], "fixed": groups["fixed"],
    });
    if let Some(dir) = path.parent() {
        fs::create_dir_all(dir).map_err(|e| e.to_string())?;
    }
    let new = path.with_extension("new");
    fs::write(&new, format!("{news:#}\n")).map_err(|e| e.to_string())?;
    fs::set_permissions(&new, fs::Permissions::from_mode(0o644)).map_err(|e| e.to_string())?;
    fs::rename(&new, path).map_err(|e| e.to_string())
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
    fn writes_the_groups() {
        let path = std::env::temp_dir().join(format!("tools-news-{}.json", std::process::id()));
        let commit = |s: &str| Commit {
            rev: "a".into(),
            date: "Dec 10".into(),
            subject: s.into(),
        };
        write(
            &path,
            "a",
            "b",
            "0.12.0",
            &[
                commit("feat: add sounds"),
                commit("fix: the lock"),
                commit("ci: x"),
            ],
        )
        .unwrap();
        let text = fs::read_to_string(&path).unwrap();
        let news: serde_json::Value = serde_json::from_str(&text).unwrap();
        assert_eq!(news["added"][0], "Add sounds");
        assert_eq!(news["fixed"][0], "The lock");
        assert_eq!(news["changed"].as_array().unwrap().len(), 0);
        fs::remove_file(&path).unwrap();
    }
}
