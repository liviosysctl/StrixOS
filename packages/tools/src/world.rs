//! What an update does to the machine: the theme engine, Nix, GitHub, the rebuild, the desktop
//! and the firmware. Behind a trait, so the decisions of the update are tested without any of
//! them (update_tests.rs).

use crate::machine::{Machine, setting};
use crate::update::Files;
use crate::{Failure, interrupt, lock, run};
use serde_json::Value;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::thread::sleep;
use std::time::Duration;

pub trait World {
    /// Whether this system has themes at all (a server has no theme engine)
    fn has_themes(&self) -> bool;
    /// Fetches the theme repositories, or the one named; false when not every one could be
    fn update_themes(&mut self, only: Option<&str>) -> bool;
    /// The commit the distribution's branch stands at, as options for `nix flake update`;
    /// an error when GitHub cannot be reached
    fn newest(&mut self, lock: &Path) -> Result<Vec<String>, ()>;
    /// `nix flake update` with those options
    fn fetch(&mut self, pin: &[String]) -> bool;
    fn rebuild(&mut self, args: &[&str]) -> bool;
    /// Whether the desktop comes up with the new version
    fn desktop_works(&mut self) -> bool;
    /// The shells that were started again, once more (after going back)
    fn restart_desktops(&mut self);
    /// Says whether there is new firmware
    fn firmware(&mut self);
    fn watch_interrupts(&mut self);
    fn interrupted(&self) -> bool;
}

/// The shell of the desktop: its unit, and how to ask it whether the screen is locked
struct Desktop {
    unit: String,
    quickshell: String,
    config: String,
}

pub struct System {
    machine: Machine,
    repos: PathBuf,
    rebuild: String,
    theme_command: Option<String>,
    desktop: Option<Desktop>,
    fwupdmgr: Option<String>,
    /// Whose shell was started again
    restarted: Vec<String>,
}

impl System {
    pub fn from_env(machine: Machine, files: &Files) -> Result<System, Failure> {
        // A server has no desktop module, so no shell to ask
        let desktop = setting("SHELL_UNIT").map(|unit| Desktop {
            unit,
            quickshell: setting("SHELL_QS").unwrap_or_else(|| "qs".to_string()),
            config: setting("SHELL_CONFIG").unwrap_or_default(),
        });
        Ok(System {
            machine,
            repos: files.repos.clone(),
            rebuild: setting("REBUILD").ok_or_else(|| "REBUILD is not set".to_string())?,
            theme_command: setting("THEME_COMMAND"),
            desktop,
            fwupdmgr: setting("FWUPDMGR"),
            restarted: Vec::new(),
        })
    }

    fn restart_shell(unit: &str, user: &str) -> bool {
        let machine = format!("--machine={user}@.host");
        run::ok("systemctl", &[&machine, "--user", "restart", unit])
    }
}

impl Desktop {
    /// What the shell of `user` says to "is the screen locked": true, false, or nothing when it
    /// does not run or does not work
    fn says(&self, user: &str, uid: &str) -> String {
        let runtime = format!("XDG_RUNTIME_DIR=/run/user/{uid}");
        let ask = ["-c", &self.config, "ipc", "call", "lock", "locked"];
        let mut args = vec!["-u", user, "--", "env", &runtime, &self.quickshell];
        args.extend(ask);
        run::read("runuser", &args)
    }
}

/// `github:<owner>/<repo>/<ref>`, the form an input's url has when it names its branch
pub fn github_url(url: &str) -> Option<(&str, &str, &str)> {
    let mut parts = url.strip_prefix("github:")?.split('/');
    let (owner, repo, branch) = (parts.next()?, parts.next()?, parts.next()?);
    let plain = |part: &str| !part.is_empty() && !part.contains('?');
    (parts.next().is_none() && !owner.is_empty() && plain(repo) && plain(branch))
        .then_some((owner, repo, branch))
}

impl World for System {
    fn has_themes(&self) -> bool {
        self.theme_command.is_some()
    }

    fn update_themes(&mut self, only: Option<&str>) -> bool {
        let Some(theme) = &self.theme_command else {
            return false;
        };
        Command::new(theme)
            .env("REPOS_FILE", &self.repos)
            .args(["repos", "update"])
            .args(only)
            .status()
            .is_ok_and(|status| status.success())
    }

    /// Asked from the Git server of GitHub and handed to Nix. By itself Nix asks the API of
    /// GitHub, which answers one address only 60 times an hour (a school or an office shares
    /// one), and takes its last answer for the newest when it gets none.
    fn newest(&mut self, lock: &Path) -> Result<Vec<String>, ()> {
        let attr = &self.machine.attr;
        let read = fs::read_to_string(lock).ok();
        let Some(locked) = read.and_then(|text| serde_json::from_str::<Value>(&text).ok()) else {
            return Ok(Vec::new());
        };
        let Some(key) = locked["nodes"]["root"]["inputs"][attr].as_str() else {
            return Ok(Vec::new());
        };
        let original = &locked["nodes"][key]["original"];
        let text = |name: &str| original[name].as_str().unwrap_or_default().to_string();
        let mut github = original["type"] == "github";
        let (mut owner, mut repo, mut branch) = (text("owner"), text("repo"), text("ref"));

        // The branch flake.nix names counts: after its url changed (stable to main), flake.lock
        // still names the old one until the next update
        let flake = self.machine.config_dir.join("flake.nix");
        let expression = format!("(import {}).inputs.{attr}.url", flake.display());
        let declared = run::read("nix", &["eval", "--raw", "--impure", "--expr", &expression]);
        if let Some((o, r, b)) = github_url(&declared) {
            github = true;
            (owner, repo, branch) = (o.to_string(), r.to_string(), b.to_string());
        }
        if !github || branch.is_empty() {
            return Ok(Vec::new());
        }

        let url = format!("https://github.com/{owner}/{repo}");
        let heads = format!("refs/heads/{branch}");
        let tags = format!("refs/tags/{branch}");
        let answer = run::read("git", &["ls-remote", &url, &heads, &tags]);
        let rev = answer.split_whitespace().next().ok_or(())?;
        Ok(vec![
            "--override-input".to_string(),
            attr.clone(),
            format!("github:{owner}/{repo}/{rev}"),
        ])
    }

    fn fetch(&mut self, pin: &[String]) -> bool {
        // --refresh: Nix remembers for an hour what it fetched
        Command::new("nix")
            .args(["flake", "update", "--refresh", "--flake"])
            .arg(&self.machine.config_dir)
            .args(pin)
            .status()
            .is_ok_and(|status| status.success())
    }

    fn rebuild(&mut self, args: &[&str]) -> bool {
        Command::new(&self.rebuild)
            .args(args)
            .env(lock::HELD, "1")
            .status()
            .is_ok_and(|status| status.success())
    }

    /// For everyone at the desktop the shell is started again, which also shows the new version
    /// at once, and has to answer within 20 seconds. A locked screen is left alone: its lock
    /// cannot be started again under it.
    fn desktop_works(&mut self) -> bool {
        let Some(desktop) = &self.desktop else {
            return true;
        };
        let users = run::read("loginctl", &["list-users", "--no-legend"]);
        for line in users.lines() {
            let mut fields = line.split_whitespace();
            let (Some(uid), Some(user)) = (fields.next(), fields.next()) else {
                continue;
            };
            if desktop.says(user, uid) != "false" {
                continue;
            }
            self.restarted.push(user.to_string());
            if !System::restart_shell(&desktop.unit, user) {
                return false;
            }
            let answers = (0..10).any(|_| {
                sleep(Duration::from_secs(2));
                !desktop.says(user, uid).is_empty()
            });
            if !answers {
                return false;
            }
        }
        true
    }

    fn restart_desktops(&mut self) {
        if let Some(desktop) = &self.desktop {
            for user in &self.restarted {
                System::restart_shell(&desktop.unit, user);
            }
        }
    }

    /// New firmware for the machine and its devices (fwupd) is only announced: installing it
    /// wants a restart, which is the person's to decide
    fn firmware(&mut self) {
        let Some(fwupdmgr) = &self.fwupdmgr else {
            return;
        };
        if run::quiet(fwupdmgr, &["refresh"]) && run::quiet(fwupdmgr, &["get-updates"]) {
            println!("New firmware is available: fwupdmgr update installs it.");
        }
    }

    fn watch_interrupts(&mut self) {
        interrupt::watch();
    }

    fn interrupted(&self) -> bool {
        interrupt::pending()
    }
}

#[cfg(test)]
mod tests {
    use super::github_url;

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
}
