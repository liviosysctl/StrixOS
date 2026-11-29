//! The part of an activation that runs on in systemd, whatever happens to the connection it was
//! started from: switch, then wait for the confirmation, else go back.

use crate::run;
use crate::state::{Mode, PROFILE, Paths, now, write_state};
use std::fs;
use std::path::Path;
use std::thread::sleep;
use std::time::Duration;

/// The part that runs on in systemd, whatever happens to the connection
pub fn detached(paths: &Paths, system: &Path, mode: Mode, seconds: u64) {
    let previous = fs::read_to_string(paths.previous()).unwrap_or_default();
    let system_text = system.to_string_lossy().to_string();
    if mode != Mode::Test
        && let Err(error) = run::status("nix-env", &["-p", PROFILE, "--set", &system_text])
    {
        write_state(paths, &format!("failed: {error}"));
        return;
    }
    let switch = system.join("bin/switch-to-configuration");
    // 4: the system is active, but units failed to start. The machine is still reachable, so it
    // waits for the confirmation like after a clean switch and names them; anything else is a
    // switch that did not happen
    let failed_units = match run::code(&switch.to_string_lossy(), &[mode.name()]) {
        Ok(0) => String::new(),
        Ok(4) => failed_units(),
        Ok(code) => {
            go_back(mode, &previous);
            write_state(
                paths,
                &format!("rolled-back: the switch failed with exit code {code}"),
            );
            return;
        }
        Err(error) => {
            go_back(mode, &previous);
            write_state(paths, &format!("rolled-back: {error}"));
            return;
        }
    };
    if mode == Mode::Boot {
        write_state(paths, "done");
        return;
    }
    let deadline = now() + seconds;
    if failed_units.is_empty() {
        write_state(paths, &format!("waiting until {deadline}"));
    } else {
        write_state(
            paths,
            &format!("waiting until {deadline}, failed units: {failed_units}"),
        );
    }
    while now() < deadline {
        if paths.confirmed().exists() {
            write_state(paths, "confirmed");
            return;
        }
        sleep(Duration::from_secs(1));
    }
    go_back(mode, &previous);
    write_state(
        paths,
        &format!("rolled-back: no confirmation within {seconds} s"),
    );
}

/// Back to the system before: the profile one generation back for switch, the running system
/// of before for test
fn go_back(mode: Mode, previous: &str) {
    if mode != Mode::Test {
        let _ = run::status("nix-env", &["-p", PROFILE, "--rollback"]);
    }
    if !previous.is_empty() {
        let switch = Path::new(previous).join("bin/switch-to-configuration");
        let back = if mode == Mode::Test { "test" } else { "switch" };
        let _ = run::status(&switch.to_string_lossy(), &[back]);
    }
}

/// The units that failed, separated by spaces
fn failed_units() -> String {
    run::output(
        "systemctl",
        &[
            "list-units",
            "--failed",
            "--plain",
            "--no-legend",
            "--output=json",
        ],
    )
    .ok()
    .and_then(|json| units_from_json(&json))
    .unwrap_or_else(|| "(unknown)".to_string())
}

/// The names in `systemctl list-units --output=json`, read without a JSON library: every
/// "unit":"<name>" pair
pub fn units_from_json(json: &str) -> Option<String> {
    let names: Vec<&str> = json
        .split("\"unit\":\"")
        .skip(1)
        .filter_map(|rest| rest.split('"').next())
        .collect();
    (!names.is_empty()).then(|| names.join(" "))
}

#[cfg(test)]
mod tests {
    use super::units_from_json;

    #[test]
    fn the_names_of_failed_units() {
        let json =
            r#"[{"unit":"smartd.service","load":"loaded"},{"unit":"a.mount","load":"loaded"}]"#;
        assert_eq!(
            units_from_json(json).as_deref(),
            Some("smartd.service a.mount")
        );
        assert_eq!(units_from_json("[]"), None);
    }
}
