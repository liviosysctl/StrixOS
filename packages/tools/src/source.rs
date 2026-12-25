//! Where a machine gets the distribution from: GitHub or a Git server of its own, with a mirror,
//! and the commit it runs.

use crate::machine::{Machine, setting};
use crate::run;
use serde_json::Value;
use std::fs;
use std::path::Path;

/// The commit of the distribution in a flake.lock
pub fn rev(lock: &str, attr: &str) -> Option<String> {
    let lock: Value = serde_json::from_str(lock).ok()?;
    let node = &lock["nodes"][lock["nodes"]["root"]["inputs"][attr].as_str()?];
    node["locked"]["rev"].as_str().map(str::to_string)
}

/// Where a machine gets the distribution from, and the commit it runs
pub struct Source {
    pub owner: String,
    pub repo: String,
    pub branch: String,
    pub rev: String,
    /// The flake it is fetched from, without branch and commit: `github:<owner>/<repo>`, or a
    /// Git server as Nix names it, `git+ssh://forgejo@host/<owner>/<repo>.git`
    pub flake: String,
    /// The copy the update falls back on when `flake` cannot be reached (the setting MIRROR,
    /// `github:<owner>/<repo>`): the same commits, so the machine ends at the same place
    pub mirror: Option<String>,
}

impl Source {
    /// From flake.lock, with the url flake.nix names: after its url changed (stable to main,
    /// GitHub to the own Git server), flake.lock still names the old one until the next update.
    /// `None` for a machine that does not follow a branch.
    pub fn of(machine: &Machine, lock: &Path) -> Option<Source> {
        let attr = &machine.attr;
        let read = fs::read_to_string(lock).ok();
        let locked = read.and_then(|text| serde_json::from_str::<Value>(&text).ok())?;
        let key = locked["nodes"]["root"]["inputs"][attr].as_str()?;
        let node = &locked["nodes"][key];
        let text = |name: &str| {
            node["original"][name]
                .as_str()
                .unwrap_or_default()
                .to_string()
        };
        let rev = node["locked"]["rev"]
            .as_str()
            .unwrap_or_default()
            .to_string();
        let mut found = match node["original"]["type"].as_str() {
            Some("github") => {
                let (owner, repo) = (text("owner"), text("repo"));
                Some((format!("github:{owner}/{repo}"), owner, repo, text("ref")))
            }
            Some("git") => git_url(&format!("git+{}?ref={}", text("url"), text("ref")))
                .map(|(f, o, r, b)| (f, o.to_string(), r.to_string(), b.to_string())),
            _ => None,
        };

        let flake = machine.config_dir.join("flake.nix");
        let expression = format!("(import {}).inputs.{attr}.url", flake.display());
        let declared = run::read("nix", &["eval", "--raw", "--impure", "--expr", &expression]);
        if let Some((o, r, b)) = github_url(&declared) {
            found = Some((format!("github:{o}/{r}"), o.into(), r.into(), b.into()));
        } else if let Some((f, o, r, b)) = git_url(&declared) {
            found = Some((f, o.into(), r.into(), b.into()));
        }
        let (flake, owner, repo, branch) = found.filter(|f| !f.3.is_empty())?;
        let mirror = setting("MIRROR").filter(|m| *m != flake && github_base(m).is_some());
        Some(Source {
            owner,
            repo,
            branch,
            rev,
            flake,
            mirror,
        })
    }

    /// Where the history can be fetched from, in the order to try: the source, then its mirror
    pub fn urls(&self) -> Vec<String> {
        std::iter::once(&self.flake)
            .chain(&self.mirror)
            .map(|flake| git_address(flake))
            .collect()
    }
}

/// The address Git fetches a flake from: `github:o/r` is `https://github.com/o/r`, and
/// `git+ssh://…` is `ssh://…`
pub fn git_address(flake: &str) -> String {
    match github_base(flake) {
        Some((owner, repo)) => format!("https://github.com/{owner}/{repo}"),
        None => flake.strip_prefix("git+").unwrap_or(flake).to_string(),
    }
}

/// The flake of `flake` at commit `rev` of `branch`, as `--override-input` takes it
pub fn pinned(flake: &str, branch: &str, rev: &str) -> String {
    if flake.starts_with("github:") {
        format!("{flake}/{rev}")
    } else {
        format!("{flake}?ref={branch}&rev={rev}")
    }
}

/// `github:<owner>/<repo>` without a branch
fn github_base(flake: &str) -> Option<(&str, &str)> {
    let (owner, repo) = flake.strip_prefix("github:")?.split_once('/')?;
    let plain = |part: &str| !part.is_empty() && !part.contains(['/', '?']);
    (plain(owner) && plain(repo)).then_some((owner, repo))
}

/// `git+ssh://…/<owner>/<repo>.git?ref=<branch>` (or `git+https://`): the flake without the
/// branch, owner, repository and branch. Nothing else may follow the branch.
pub fn git_url(url: &str) -> Option<(String, &str, &str, &str)> {
    let rest = url
        .strip_prefix("git+ssh://")
        .or_else(|| url.strip_prefix("git+https://"))?;
    let (path, query) = rest.split_once('?')?;
    let branch = query.strip_prefix("ref=")?;
    if branch.is_empty() || branch.contains(['&', '/', '=']) {
        return None;
    }
    let base = &url[..url.len() - query.len() - 1];
    let mut parts = path.rsplit('/');
    let repo = parts.next()?;
    let owner = parts.next()?;
    let repo = repo.strip_suffix(".git").unwrap_or(repo);
    parts.next()?;
    (!owner.is_empty() && !repo.is_empty()).then(|| (base.to_string(), owner, repo, branch))
}

/// `github:<owner>/<repo>/<ref>`, the form an input's url has when it names its branch
pub fn github_url(url: &str) -> Option<(&str, &str, &str)> {
    let mut parts = url.strip_prefix("github:")?.split('/');
    let (owner, repo, branch) = (parts.next()?, parts.next()?, parts.next()?);
    let plain = |part: &str| !part.is_empty() && !part.contains('?');
    (parts.next().is_none() && !owner.is_empty() && plain(repo) && plain(branch))
        .then_some((owner, repo, branch))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_commit_comes_from_the_lock_whatever_the_source_is() {
        let lock = r#"{ "nodes": { "root": { "inputs": { "strix": "strix_2" } }, "strix_2": {
            "original": { "type": "git", "url": "ssh://forgejo@host/apps/StrixOS.git", "ref": "main" },
            "locked": { "rev": "abc" } } } }"#;
        assert_eq!(rev(lock, "strix").as_deref(), Some("abc"));
        assert_eq!(rev(lock, "other"), None);
    }

    #[test]
    fn an_url_names_its_branch() {
        let url = "github:liviosysctl/strixos/main";
        assert_eq!(github_url(url), Some(("liviosysctl", "strixos", "main")));
        assert_eq!(github_url("github:a/b"), None);
        assert_eq!(github_url("github:a/b/c/d"), None);
        assert_eq!(github_url("github:a/b/c?dir=x"), None);
        assert_eq!(github_url("git+https://example.org/a/b/c"), None);
        assert_eq!(github_url(""), None);
    }

    #[test]
    fn a_git_server_names_its_branch_after_ref() {
        let url = "git+ssh://forgejo@deg-git-01.strix-lab.ch/apps/StrixOS.git?ref=main";
        let base = "git+ssh://forgejo@deg-git-01.strix-lab.ch/apps/StrixOS.git".to_string();
        assert_eq!(git_url(url), Some((base, "apps", "StrixOS", "main")));
        let https = "git+https://git.example.org/a/b?ref=next";
        assert_eq!(
            git_url(https),
            Some(("git+https://git.example.org/a/b".into(), "a", "b", "next"))
        );
        assert_eq!(git_url("git+ssh://host/a/b.git"), None);
        assert_eq!(git_url("git+ssh://host/a/b.git?ref="), None);
        assert_eq!(git_url("git+ssh://host/a/b.git?ref=main&rev=abc"), None);
        assert_eq!(git_url("git+ssh://host/b.git?ref=main"), None);
        assert_eq!(git_url("github:a/b/main"), None);
    }

    #[test]
    fn a_source_is_fetched_and_pinned_as_its_kind_wants() {
        assert_eq!(git_address("github:a/b"), "https://github.com/a/b");
        let forgejo = "git+ssh://forgejo@host/apps/StrixOS.git";
        assert_eq!(git_address(forgejo), "ssh://forgejo@host/apps/StrixOS.git");
        assert_eq!(pinned("github:a/b", "main", "abc"), "github:a/b/abc");
        assert_eq!(
            pinned(forgejo, "main", "abc"),
            "git+ssh://forgejo@host/apps/StrixOS.git?ref=main&rev=abc"
        );
    }
}
