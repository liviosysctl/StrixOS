//! What `<id>-doctor` looks at: the services, the disks and the log of the system, whether an
//! update is there and could be fetched, and at a desktop its shell, Hyprland, the portal and
//! the sound.

use crate::machine::Machine;
use crate::probe::{failed_units, locked, used_percent};
use crate::run;
use std::fs;
use std::io::Write;

/// Where the checks are written, and how many failed
pub struct Checks<'a> {
    out: &'a mut dyn Write,
    failed: u32,
    pub id: &'a str,
}

impl Checks<'_> {
    pub fn title(&mut self, text: &str) {
        let _ = writeln!(self.out, "{text}");
    }

    pub fn ok(&mut self, what: &str) {
        let _ = writeln!(self.out, "  ok    {what}");
    }

    pub fn look(&mut self, what: &str, hint: &str) {
        let _ = writeln!(self.out, "  look  {what}\n        {hint}");
    }

    pub fn fail(&mut self, what: &str, hint: &str) {
        let _ = writeln!(self.out, "  fail  {what}\n        {hint}");
        self.failed += 1;
    }

    /// One of two lines, by `good`
    fn either(&mut self, good: bool, what: &str, bad: &str, hint: &str) {
        if good {
            self.ok(what);
        } else {
            self.fail(bad, hint);
        }
    }
}

fn system(checks: &mut Checks) {
    checks.title("The system");
    let units = failed_units(&[]);
    checks.either(
        units.is_empty(),
        "Every service of the system runs",
        &format!("Services of the system failed: {units}"),
        "systemctl status <name> says why",
    );

    let clean = format!(
        "sudo {}-generations clean frees the space of old versions",
        checks.id
    );
    for mount in ["/", "/nix", "/home"] {
        match used_percent(mount) {
            Some(used) if used >= 95 => checks.fail(&format!("{mount} is {used} % full"), &clean),
            Some(used) if used >= 85 => checks.look(&format!("{mount} is {used} % full"), &clean),
            Some(used) => checks.ok(&format!("{mount} has room ({used} % used)")),
            None => {}
        }
    }

    let log = ["--boot", "--priority=err", "--quiet", "--no-pager"];
    let errors = run::read("journalctl", &log).lines().count();
    if errors > 50 {
        checks.look(
            &format!("{errors} errors in the log since the start"),
            "journalctl -b -p err shows them",
        );
    } else {
        checks.ok(&format!("The log of this start is quiet ({errors} errors)"));
    }
}

fn updates(checks: &mut Checks, machine: &Machine) {
    checks.title("Updates");
    let id = checks.id;
    let path = machine.config_dir.join("flake.lock");
    let missing = "The machine's configuration is not where the tools look for it";
    match fs::read_to_string(&path) {
        Err(_) => checks.fail(&format!("{} is missing", path.display()), missing),
        Ok(lock) => match locked(&lock, &machine.attr) {
            None => checks.fail(&format!("{} does not name {id}", path.display()), missing),
            Some((owner, repo, branch, rev)) => {
                let url = format!("https://github.com/{owner}/{repo}");
                let target = if branch == "HEAD" {
                    branch.clone()
                } else {
                    format!("refs/heads/{branch}")
                };
                let answer = run::read("git", &["ls-remote", &url, &target]);
                match answer.split_whitespace().next() {
                    None => checks.look(
                        "GitHub does not answer",
                        "Without the network there are no updates",
                    ),
                    Some(newest) if newest == rev => {
                        checks.ok(&format!("The newest version of {branch} is installed"));
                    }
                    Some(_) => checks.look(
                        &format!("A newer version of {branch} is there"),
                        &format!("sudo {id}-update installs it"),
                    ),
                }
            }
        },
    }
    for cache in [
        "https://cache.nixos.org",
        &format!("https://{id}.cachix.org"),
    ] {
        let info = format!("{cache}/nix-cache-info");
        if run::quiet("curl", &["--fail", "--silent", "--max-time", "8", &info]) {
            checks.ok(&format!("{cache} answers"));
        } else {
            checks.look(
                &format!("{cache} does not answer"),
                "An update would build everything on this machine",
            );
        }
    }
}

/// Whether the report of nixos-facter, which the drivers follow, still has the graphics cards
/// that are in the machine
fn hardware(checks: &mut Checks, machine: &Machine) {
    checks.title("The hardware");
    let scan = format!("sudo {}-hardware scan", checks.id);
    match crate::hardware::report(machine) {
        None => checks.look(
            "There is no report of the hardware",
            &format!("{scan} makes one, and the drivers follow it"),
        ),
        Some(report) => {
            let found = crate::hardware::card_ids(&report);
            let there =
                crate::hardware::machine_card_ids(std::path::Path::new("/sys/bus/pci/devices"));
            if found == there {
                checks.ok("The report of the hardware has the graphics cards in the machine");
            } else {
                checks.look(
                    "The graphics cards changed since the report of the hardware",
                    &format!("{scan} looks again and sets up their drivers"),
                );
            }
        }
    }
}

fn desktop(checks: &mut Checks) {
    checks.title("The desktop");
    let shell = format!("{}-shell", checks.id);
    let active = |unit: &str| run::quiet("systemctl", &["--user", "is-active", "--quiet", unit]);
    checks.either(
        active(&format!("{shell}.service")),
        "The shell runs",
        "The shell does not run",
        &format!(
            "systemctl --user restart {shell} starts it; journalctl --user -u {shell} says why it stopped"
        ),
    );
    let units = failed_units(&["--user"]);
    checks.either(
        units.is_empty(),
        "Every service of the session runs",
        &format!("Services of the session failed: {units}"),
        "systemctl --user status <name> says why",
    );
    let mistakes = run::read("hyprctl", &["configerrors"]);
    let mistakes: Vec<&str> = mistakes.lines().filter(|l| !l.trim().is_empty()).collect();
    checks.either(
        mistakes.is_empty(),
        "Hyprland read its configuration without a mistake",
        "Hyprland found mistakes in its configuration",
        &mistakes.join("\n"),
    );
    if active("xdg-desktop-portal.service") {
        checks.ok("The portal for file choosers and screen sharing runs");
    } else {
        checks.look(
            "The portal does not run",
            "Choosing a file and sharing the screen need it: systemctl --user restart xdg-desktop-portal",
        );
    }
    checks.either(
        run::quiet("wpctl", &["status"]),
        "Sound (PipeWire) answers",
        "Sound (PipeWire) does not answer",
        "systemctl --user restart pipewire wireplumber",
    );
}

/// Every check, written to `out`; how many failed
pub fn all(out: &mut dyn Write, id: &str, machine: &Machine) -> u32 {
    let mut checks = Checks { out, failed: 0, id };
    system(&mut checks);
    updates(&mut checks, machine);
    hardware(&mut checks, machine);
    crate::checks_recent::recent(&mut checks, std::path::Path::new("/var/lib"));
    if std::env::var_os("WAYLAND_DISPLAY").is_some_and(|display| !display.is_empty()) {
        desktop(&mut checks);
    }
    checks.failed
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_failed_check_counts_and_a_look_does_not() {
        let mut out = Vec::new();
        let mut checks = Checks {
            out: &mut out,
            failed: 0,
            id: "strix",
        };
        checks.ok("a");
        checks.look("b", "see b");
        checks.fail("c", "see c");
        checks.either(false, "d", "not d", "see d");
        assert_eq!(checks.failed, 2);
        let text = String::from_utf8(out).unwrap();
        assert!(text.starts_with("  ok    a\n  look  b\n        see b\n  fail  c\n"));
    }
}
