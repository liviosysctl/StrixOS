//! What an update does to the machine: the theme engine, Nix, GitHub, the rebuild, the desktop
//! and the firmware. Behind a trait, so the decisions of the update are tested without any of
//! them (update_tests.rs).

use crate::events::{Event, Stage};
use crate::history;
use crate::job::write_whole;
use crate::machine::{Machine, setting};
use crate::news;
use crate::restart;
use crate::source::{Source, git_address, pinned, rev};
use crate::teller::Teller;
use crate::update::Files;
use crate::work::Worker;
use crate::{Outcome, interrupt, run};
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
    /// Why the last thing failed, before `rest`, where the log said it
    fn because(&self, rest: &str) -> String;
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
    worker: Worker,
    repos: PathBuf,
    theme_command: Option<String>,
    desktop: Option<Desktop>,
    fwupdmgr: Option<String>,
    /// Whose shell was started again
    restarted: Vec<String>,
    /// The pin of the same commit on the mirror, when the source was asked (newest)
    fallback: Option<Vec<String>>,
}

impl System {
    pub fn from_env(machine: Machine, files: &Files, teller: Option<Teller>) -> System {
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
        System {
            worker: Worker::new(machine, teller),
            repos: files.repos.clone(),
            theme_command: setting("THEME_COMMAND"),
            desktop,
            fwupdmgr: setting("FWUPDMGR"),
            restarted: Vec::new(),
            fallback: None,
        }
    }

    /// How the update ended, for whoever follows it, and whether it wants a restart
    pub fn end(&mut self, outcome: &Outcome) {
        if matches!(outcome, Ok(0)) {
            let why = restart::needed();
            if !why.is_empty() {
                self.worker.tell(&Event::Restart(why));
            }
        }
        self.worker.end(outcome);
    }

    /// A program of the job, followed like the rest of it
    pub fn run(&mut self, command: Command) -> bool {
        self.worker.run(command)
    }

    fn flake_update(&mut self, pin: &[String]) -> bool {
        let mut command = Command::new("nix");
        // --refresh: Nix remembers for an hour what it fetched
        command
            .args(["flake", "update", "--refresh", "--flake"])
            .arg(&self.worker.machine.config_dir)
            .args(pin);
        self.worker.run(command)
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
        self.worker.run(command)
    }

    /// Asked from the Git server and handed to Nix. By itself Nix asks the API of GitHub, which
    /// answers one address only 60 times an hour (a school or an office shares one), and takes
    /// its last answer for the newest when it gets none. When the source cannot be reached, its
    /// mirror is asked and the update comes from there.
    fn newest(&mut self, lock: &Path, target: Option<&str>) -> Result<Vec<String>, ()> {
        let Some(source) = Source::of(&self.worker.machine, lock) else {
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
        let attr = self.worker.machine.attr.clone();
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
        self.worker.tell(&Event::Target {
            from: source.rev,
            to: rev,
        });
        Ok(chosen)
    }

    fn fetch(&mut self, pin: &[String]) -> bool {
        if self.flake_update(pin) {
            return true;
        }
        let Some(fallback) = self.fallback.take() else {
            return false;
        };
        self.say("The source could not be fetched, trying its mirror");
        self.flake_update(&fallback)
    }

    fn rebuild(&mut self, args: &[&str]) -> bool {
        self.worker.rebuild(args)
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

    fn news(&mut self, before: &str, after: &str) {
        let Some(path) = setting("NEWS_FILE") else {
            return;
        };
        let attr = self.worker.machine.attr.clone();
        let (Some(old), Some(new)) = (rev(before, &attr), rev(after, &attr)) else {
            return;
        };
        if old == new {
            return;
        }
        let lock = self.worker.machine.config_dir.join("flake.lock");
        let Some(source) = Source::of(&self.worker.machine, &lock) else {
            return;
        };
        let copy = history::path(&attr, &source);
        let version = news::version(&fs::read_to_string("/etc/os-release").unwrap_or_default());
        let told = news::told(&copy, &source, &old, &new, &version);
        if let Err(e) = write_whole(Path::new(&path), &format!("{told:#}\n")) {
            self.say(&format!("What the update brought could not be noted: {e}"));
        }
    }

    /// New firmware for the machine and its devices (fwupd) is only announced: installing it
    /// wants a restart, which is the person's to decide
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
        self.worker.stage(stage);
    }

    fn say(&mut self, text: &str) {
        self.worker.say(text);
    }

    fn because(&self, rest: &str) -> String {
        self.worker.because(rest)
    }
}
