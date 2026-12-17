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
    /// distribution's branch stands at; an error when neither its source nor its mirror can be
    /// reached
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
    /// hyprctl: Hyprland reads its configuration again, which an update may have changed
    /// (machine.lua: Xwayland for Steam); it does not notice by itself
    hyprctl: Option<String>,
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
    /// The pin of the same commit on the mirror, when the source was asked (newest)
    fallback: Option<Vec<String>>,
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
            hyprctl: setting("SHELL_HYPRCTL"),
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
            fallback: None,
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

impl Desktop {
    /// Hyprland of `user` reads its configuration again; nothing when it does not run
    fn reload_compositor(&self, user: &str, uid: &str) {
        let Some(hyprctl) = &self.hyprctl else {
            return;
        };
        let runtime = format!("XDG_RUNTIME_DIR=/run/user/{uid}");
        let args = [
            "-u",
            user,
            "--",
            "env",
            &runtime,
            hyprctl,
            "--instance",
            "0",
            "reload",
        ];
        // what it answers ("ok") would land in the interface of the update
        let _ = run::read("runuser", &args);
    }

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

    /// Asked from the Git server and handed to Nix. By itself Nix asks the API of GitHub, which
    /// answers one address only 60 times an hour (a school or an office shares one), and takes
    /// its last answer for the newest when it gets none. When the source cannot be reached, its
    /// mirror is asked and the update comes from there.
    fn newest(&mut self, lock: &Path, target: Option<&str>) -> Result<Vec<String>, ()> {
        let Some(source) = Source::of(&self.machine, lock) else {
            return Ok(Vec::new());
        };
        let flakes: Vec<String> = std::iter::once(source.flake.clone())
            .chain(source.mirror.clone())
            .collect();
        let (flake, rev) = match target {
            Some(rev) => (source.flake.clone(), rev.to_string()),
            None => {
                let heads = format!("refs/heads/{}", source.branch);
                let tags = format!("refs/tags/{}", source.branch);
                let answer = flakes.iter().find_map(|flake| {
                    let url = git_address(flake);
                    let answer = run::read("git", &["ls-remote", &url, &heads, &tags]);
                    let rev = answer.split_whitespace().next()?.to_string();
                    Some((flake.clone(), rev))
                });
                answer.ok_or(())?
            }
        };
        if flake != source.flake {
            self.say(&format!(
                "{} cannot be reached, the update comes from its mirror {flake}",
                git_address(&source.flake)
            ));
        }
        let attr = self.machine.attr.clone();
        let pin = |flake: &str| {
            vec![
                "--override-input".to_string(),
                attr.clone(),
                pinned(flake, &source.branch, &rev),
            ]
        };
        // Should Nix fail to fetch from the source, the mirror has the same commit
        self.fallback = source
            .mirror
            .as_deref()
            .filter(|mirror| *mirror != flake)
            .map(pin);
        let chosen = pin(&flake);
        self.tell(Event::Target {
            from: source.rev,
            to: rev,
        });
        Ok(chosen)
    }

    fn fetch(&mut self, pin: &[String]) -> bool {
        // --refresh: Nix remembers for an hour what it fetched
        let mut command = Command::new("nix");
        command
            .args(["flake", "update", "--refresh", "--flake"])
            .arg(&self.machine.config_dir)
            .args(pin);
        if self.run(command) {
            return true;
        }
        let Some(fallback) = self.fallback.take() else {
            return false;
        };
        self.say("The source could not be fetched, trying its mirror");
        let mut command = Command::new("nix");
        command
            .args(["flake", "update", "--refresh", "--flake"])
            .arg(&self.machine.config_dir)
            .args(&fallback);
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
            desktop.reload_compositor(user, uid);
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
        let commits = news::between(&history, &source.urls(), &source.branch, &old.3, &new.3);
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
    use super::{git_address, git_url, github_url, lines, pinned, piped};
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
