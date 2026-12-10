//! `boot-menu good`: the machine is up. Run by <id>-boot-good.service once the login screen
//! runs steadily (modules/boot/loader.nix). The version on trial came up and becomes the one to
//! go back to; or GRUB used up its starts and started the last good one, which is then made the
//! default again, and went-back.json in the state folder tells the desktop and the doctor.

use crate::grubenv::Env;
use crate::trial::{self, Verdict};
use crate::{Good, RUNNING, grub_dir, running};
use std::fs;
use std::path::Path;
use std::process::Command;
use std::thread::sleep;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

/// Seconds the unit must run without a restart
const STEADY: u32 = 10;
/// Seconds to wait for that at most
const PATIENCE: u32 = 120;

pub fn run(good: &Good) -> Result<(), String> {
    if let Some(unit) = &good.wait
        && !steady(unit)
    {
        println!("{unit} did not run steadily: this start does not count as one that came up.");
        return Ok(());
    }
    let grub = grub_dir(&good.dir);
    let cfg = fs::read_to_string(grub.join("grub.cfg"))
        .map_err(|e| format!("cannot read grub.cfg: {e}"))?;
    let entries = trial::entries(&cfg);
    let running = running(&entries);
    let path = grub.join("grubenv");
    let mut env = Env::read(&path)?;
    let verdict = trial::on_good(&mut env, &good.id, running.as_deref());
    env.write(&path)?;
    match verdict {
        Verdict::Nothing => Ok(()),
        Verdict::Good => {
            println!("This version came up: it is the one to go back to now.");
            Ok(())
        }
        Verdict::WentBack { failed } => {
            let title = |place: &str| place.rsplit('>').next().unwrap_or(place).to_string();
            let kept = running.as_deref().map(title).unwrap_or_default();
            let failed = title(&failed);
            write_record(&good.state, &failed, &kept)?;
            println!(
                "{failed} did not come up: started {kept} instead, which is the default again."
            );
            make_default(&good.profile)
        }
    }
}

/// went-back.json, readable by everyone: the desktop shows it once, the doctor while it is new
fn write_record(state: &Path, failed: &str, kept: &str) -> Result<(), String> {
    fs::create_dir_all(state).map_err(|e| format!("cannot make {}: {e}", state.display()))?;
    let at = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_secs());
    let text = format!(
        "{{\n  \"failed\": {},\n  \"kept\": {},\n  \"at\": {at}\n}}\n",
        json_string(failed),
        json_string(kept)
    );
    let path = state.join("went-back.json");
    fs::write(&path, text).map_err(|e| format!("cannot write {}: {e}", path.display()))
}

fn json_string(text: &str) -> String {
    let mut out = String::from("\"");
    for c in text.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

/// The running system becomes a new generation of the profile and the default of the boot
/// loader, as `nixos-rebuild switch --rollback` does. The install that follows ends the trial.
fn make_default(profile: &Path) -> Result<(), String> {
    let system = fs::canonicalize(RUNNING).map_err(|e| format!("cannot read {RUNNING}: {e}"))?;
    let set = Command::new("nix-env")
        .arg("--profile")
        .arg(profile)
        .arg("--set")
        .arg(&system)
        .status()
        .map_err(|e| format!("nix-env: {e}"))?;
    if !set.success() {
        return Err("nix-env could not make the running version the default".into());
    }
    let switch = Command::new(system.join("bin/switch-to-configuration"))
        .arg("boot")
        .status()
        .map_err(|e| format!("switch-to-configuration: {e}"))?;
    if switch.success() {
        Ok(())
    } else {
        Err("the boot loader could not be installed with the running version".into())
    }
}

#[derive(Debug, PartialEq)]
struct UnitState {
    active: bool,
    restarts: u64,
}

fn parse_show(text: &str) -> UnitState {
    let value = |key: &str| {
        text.lines()
            .find_map(|line| line.strip_prefix(key)?.strip_prefix('='))
            .unwrap_or_default()
    };
    UnitState {
        active: value("ActiveState") == "active",
        restarts: value("NRestarts").parse().unwrap_or_default(),
    }
}

fn show(unit: &str) -> UnitState {
    let output = Command::new("systemctl")
        .args([
            "show",
            "--property=ActiveState",
            "--property=NRestarts",
            unit,
        ])
        .output();
    parse_show(
        &output
            .map(|o| String::from_utf8_lossy(&o.stdout).into_owned())
            .unwrap_or_default(),
    )
}

/// The unit runs for STEADY seconds without a restart, within PATIENCE seconds
fn steady(unit: &str) -> bool {
    let mut running_for = 0;
    for _ in 0..PATIENCE {
        let state = show(unit);
        if state.restarts > 0 {
            return false;
        }
        running_for = if state.active { running_for + 1 } else { 0 };
        if running_for >= STEADY {
            return true;
        }
        sleep(Duration::from_secs(1));
    }
    false
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_what_systemctl_shows() {
        let state = parse_show("NRestarts=0\nActiveState=active\n");
        assert_eq!(
            state,
            UnitState {
                active: true,
                restarts: 0
            }
        );
        let state = parse_show("ActiveState=activating\nNRestarts=3\n");
        assert_eq!(
            state,
            UnitState {
                active: false,
                restarts: 3
            }
        );
        assert_eq!(
            parse_show(""),
            UnitState {
                active: false,
                restarts: 0
            }
        );
    }

    #[test]
    fn the_record_is_json() {
        let dir = std::env::temp_dir().join(format!("boot-menu-good-{}", std::process::id()));
        write_record(
            &dir,
            "Strix - Configuration 44 (\"x\")",
            "Strix - Configuration 43",
        )
        .unwrap();
        let text = fs::read_to_string(dir.join("went-back.json")).unwrap();
        assert!(text.contains(r#""failed": "Strix - Configuration 44 (\"x\")","#));
        assert!(text.contains(r#""kept": "Strix - Configuration 43","#));
        fs::remove_dir_all(&dir).unwrap();
    }
}
