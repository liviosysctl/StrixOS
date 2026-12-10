//! What an update does to the machine: the theme engine, Nix, GitHub, the rebuild, the desktop
//! and the firmware. Behind a trait, so the decisions of the update are tested without any of
//! them (update_tests.rs).

use crate::events::{Event, Sink, Stage};
use crate::machine::{Machine, setting};
use crate::news;
use crate::nixlog;
use crate::probe::locked;
use crate::update::Files;
use crate::{Failure, Outcome, interrupt, lock, run};
use serde_json::Value;
use std::fs;
use std::io::{BufRead, BufReader};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::thread::sleep;
use std::time::{Duration, Instant};

pub trait World {
    /// Whether this system has themes at all (a server has no theme engine)
    fn has_themes(&self) -> bool;
    /// Fetches the theme repositories, or the one named; false when not every one could be
    fn update_themes(&mut self, only: Option<&str>) -> bool;
    /// The commit to go to, as options for `nix flake update`: `target`, else the one the
    /// distribution's branch stands at; an error when GitHub cannot be reached
    fn newest(&mut self, lock: &Path, target: Option<&str>) -> Result<Vec<String>, ()>;
    /// `nix flake update` with those options
    fn fetch(&mut self, pin: &[String]) -> bool;
    fn rebuild(&mut self, args: &[&str]) -> bool;
    /// Whether the desktop comes up with the new version
    fn desktop_works(&mut self) -> bool;
    /// The shells that were started again, once more (after going back)
    fn restart_desktops(&mut self);
    /// Says whether there is new firmware
    fn firmware(&mut self);
    /// Notes what the update brought, from the flake.lock before it and after it
    fn news(&mut self, before: &str, after: &str);
    fn watch_interrupts(&mut self);
    fn interrupted(&self) -> bool;
    /// The step the update is at, for whoever follows it
    fn stage(&mut self, stage: Stage);
    /// A line of the update itself
    fn say(&mut self, text: &str);
}

/// The shell of the desktop: its unit, and how to ask it whether the screen is locked
struct Desktop {
    unit: String,
    /// The services the shell speaks to (Search): started again with it, so it finds their new
    /// version and not the one from before the update
    services: Vec<String>,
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
    /// Where the update tells how it goes, when it runs as a service
    events: Option<Sink>,
}

impl System {
    pub fn from_env(
        machine: Machine,
        files: &Files,
        events: Option<Sink>,
    ) -> Result<System, Failure> {
        // A server has no desktop module, so no shell to ask
        let desktop = setting("SHELL_UNIT").map(|unit| Desktop {
            unit,
            services: setting("SHELL_SERVICES")
                .map(|units| units.split_whitespace().map(String::from).collect())
                .unwrap_or_default(),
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
            events,
        })
    }

    /// How the update ended, for whoever follows it
    pub fn end(&mut self, outcome: &Outcome) {
        let (code, message) = match outcome {
            Ok(code) => (*code, String::new()),
            Err(failure) => (failure.code, failure.message.clone()),
        };
        self.tell(Event::End { code, message });
    }

    fn tell(&mut self, event: Event) {
        if let Some(events) = &mut self.events {
            events.send(&event);
        }
    }

    /// Runs a program of the update. Followed, what it prints becomes lines of the update;
    /// else it has the terminal.
    fn run(&mut self, mut command: Command) -> bool {
        if self.events.is_none() {
            return command.status().is_ok_and(|status| status.success());
        }
        let Some((mut child, output)) = piped(command) else {
            return false;
        };
        for line in lines(output) {
            self.say(&line);
        }
        child.wait().is_ok_and(|status| status.success())
    }

    /// Builds the new system where the build can be followed: nixos-rebuild then finds it
    /// built and only has to switch to it
    fn build(&mut self) -> bool {
        let mut command = Command::new("nix");
        command
            .args([
                "build",
                &self.machine.system(".config.system.build.toplevel"),
            ])
            .args(["--no-link", "--log-format", "internal-json", "--verbose"]);
        let Some((mut child, output)) = piped(command) else {
            return false;
        };
        let mut build = nixlog::Build::default();
        let mut told = Instant::now();
        let mut pending = false;
        for line in lines(output) {
            let read = build.read(&line);
            if let Some(line) = read.line {
                self.tell(Event::Line(line));
            }
            pending |= read.moved;
            // Nix reports many times a second
            if pending && told.elapsed() >= Duration::from_millis(150) {
                self.tell(Event::Progress(build.progress().clone()));
                told = Instant::now();
                pending = false;
            }
        }
        self.tell(Event::Progress(build.progress().clone()));
        child.wait().is_ok_and(|status| status.success())
    }

    /// Its services first, then the shell; only the shell decides whether the desktop works
    fn restart_shell(desktop: &Desktop, user: &str) -> bool {
        let machine = format!("--machine={user}@.host");
        if !desktop.services.is_empty() {
            let mut args = vec![machine.as_str(), "--user", "restart"];
            args.extend(desktop.services.iter().map(String::as_str));
            run::ok("systemctl", &args);
        }
        run::ok("systemctl", &[&machine, "--user", "restart", &desktop.unit])
    }
}

/// Starts a program with what it prints and complains about in one pipe
fn piped(mut command: Command) -> Option<(std::process::Child, std::io::PipeReader)> {
    let (output, input) = std::io::pipe().ok()?;
    command
        .stdin(Stdio::null())
        .stdout(input.try_clone().ok()?)
        .stderr(input);
    let child = command.spawn().ok()?;
    // `command` holds the writing ends until here: the pipe ends when the program does
    drop(command);
    Some((child, output))
}

fn lines(output: std::io::PipeReader) -> impl Iterator<Item = String> {
    BufReader::new(output)
        .split(b'\n')
        .map_while(Result::ok)
        .map(|line| String::from_utf8_lossy(&line).trim_end().to_string())
}

/// Where a machine gets the distribution from, and the commit it runs
pub struct Source {
    pub owner: String,
    pub repo: String,
    pub branch: String,
    pub rev: String,
}

impl Source {
    /// From flake.lock, with the branch flake.nix names: after its url changed (stable to
    /// main), flake.lock still names the old one until the next update. `None` for a machine
    /// that does not follow a branch on GitHub.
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
        let mut github = node["original"]["type"] == "github";
        let (mut owner, mut repo, mut branch) = (text("owner"), text("repo"), text("ref"));

        let flake = machine.config_dir.join("flake.nix");
        let expression = format!("(import {}).inputs.{attr}.url", flake.display());
        let declared = run::read("nix", &["eval", "--raw", "--impure", "--expr", &expression]);
        if let Some((o, r, b)) = github_url(&declared) {
            github = true;
            (owner, repo, branch) = (o.to_string(), r.to_string(), b.to_string());
        }
        (github && !branch.is_empty()).then(|| Source {
            owner,
            repo,
            branch,
            rev: node["locked"]["rev"]
                .as_str()
                .unwrap_or_default()
                .to_string(),
        })
    }

    pub fn url(&self) -> String {
        format!("https://github.com/{}/{}", self.owner, self.repo)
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
        let mut command = Command::new(theme);
        command
            .env("REPOS_FILE", &self.repos)
            .args(["repos", "update"])
            .args(only);
        self.run(command)
    }

    /// Asked from the Git server of GitHub and handed to Nix. By itself Nix asks the API of
    /// GitHub, which answers one address only 60 times an hour (a school or an office shares
    /// one), and takes its last answer for the newest when it gets none.
    fn newest(&mut self, lock: &Path, target: Option<&str>) -> Result<Vec<String>, ()> {
        let Some(source) = Source::of(&self.machine, lock) else {
            return Ok(Vec::new());
        };
        let rev = match target {
            Some(rev) => rev.to_string(),
            None => {
                let heads = format!("refs/heads/{}", source.branch);
                let tags = format!("refs/tags/{}", source.branch);
                let answer = run::read("git", &["ls-remote", &source.url(), &heads, &tags]);
                answer.split_whitespace().next().ok_or(())?.to_string()
            }
        };
        let to = format!("github:{}/{}/{rev}", source.owner, source.repo);
        self.tell(Event::Target {
            from: source.rev,
            to: rev,
        });
        Ok(vec![
            "--override-input".to_string(),
            self.machine.attr.clone(),
            to,
        ])
    }

    fn fetch(&mut self, pin: &[String]) -> bool {
        // --refresh: Nix remembers for an hour what it fetched
        let mut command = Command::new("nix");
        command
            .args(["flake", "update", "--refresh", "--flake"])
            .arg(&self.machine.config_dir)
            .args(pin);
        self.run(command)
    }

    fn rebuild(&mut self, args: &[&str]) -> bool {
        if self.events.is_some() && args == ["switch"] {
            self.stage(Stage::Build);
            if !self.build() {
                return false;
            }
            self.stage(Stage::Switch);
        }
        let mut command = Command::new(&self.rebuild);
        command.args(args).env(lock::HELD, "1");
        self.run(command)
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
            if !System::restart_shell(desktop, user) {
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
                System::restart_shell(desktop, user);
            }
        }
    }

    /// New firmware for the machine and its devices (fwupd) is only announced: installing it
    /// wants a restart, which is the person's to decide
    fn news(&mut self, before: &str, after: &str) {
        let Some(path) = setting("NEWS_FILE") else {
            return;
        };
        let attr = self.machine.attr.clone();
        let (Some(old), Some(new)) = (locked(before, &attr), locked(after, &attr)) else {
            return;
        };
        if old.3 == new.3 {
            return;
        }
        let lock = self.machine.config_dir.join("flake.lock");
        let Some(source) = Source::of(&self.machine, &lock) else {
            return;
        };
        let history = crate::tui::data::history(&attr, &source);
        let commits = news::between(&history, &source.url(), &source.branch, &old.3, &new.3);
        let version = news::version(&fs::read_to_string("/etc/os-release").unwrap_or_default());
        if let Err(e) = news::write(Path::new(&path), &old.3, &new.3, &version, &commits) {
            self.say(&format!("What the update brought could not be noted: {e}"));
        }
    }

    fn firmware(&mut self) {
        let Some(fwupdmgr) = &self.fwupdmgr else {
            return;
        };
        if run::quiet(fwupdmgr, &["refresh"]) && run::quiet(fwupdmgr, &["get-updates"]) {
            self.say("New firmware is available: fwupdmgr update installs it.");
        }
    }

    fn watch_interrupts(&mut self) {
        interrupt::watch();
    }

    fn interrupted(&self) -> bool {
        interrupt::pending()
    }

    fn stage(&mut self, stage: Stage) {
        self.tell(Event::Stage(stage));
    }

    fn say(&mut self, text: &str) {
        println!("{text}");
        self.tell(Event::Line(text.to_string()));
    }
}

#[cfg(test)]
mod tests {
    use super::{github_url, lines, piped};
    use std::process::Command;

    #[test]
    fn what_a_program_prints_and_complains_about_comes_as_lines() {
        let mut command = Command::new("sh");
        command.args(["-c", "echo one; echo two >&2; printf 'three\\r\\n'; exit 3"]);
        let (mut child, output) = piped(command).unwrap();
        assert_eq!(lines(output).collect::<Vec<_>>(), ["one", "two", "three"]);
        assert_eq!(child.wait().unwrap().code(), Some(3));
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
}
