//! `<id>-hardware [scan]`: what nixos-facter found in the machine, and a new look at it.
//!
//!   (nothing)  the graphics cards of the report (/etc/nixos/facter.json), which decide the
//!              drivers, and the day it was made
//!   scan       nixos-facter looks again (after a new graphics card, say), the report is written
//!              and the system rebuilt for the next start (`<id>-rebuild boot`). A hardware.nix
//!              of nixos-generate-config, from before the report, is replaced by the one that
//!              reads it.
//!
//! Exit codes: 0 done, 1 no permission or the scan failed, 3 the build failed (the files are
//! back as they were), 4 could not get the lock, 64 wrong call, 130 interrupted.

use crate::machine::{Machine, require_root, setting};
use crate::{Call, Failure, Outcome, help, interrupt, lock, run, wrong_call};
use serde_json::Value;
use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::process::Command;

const ARGUMENTS: &str = "[scan]";

/// NVIDIA's, AMD's and Intel's ids, for cards the report names without a model
const VENDORS: [(u64, &str); 3] = [(0x10de, "NVIDIA"), (0x1002, "AMD"), (0x8086, "Intel")];

pub fn run(call: &Call, args: &[String]) -> Outcome {
    match args.first().map_or("", String::as_str) {
        "" => show(call),
        "scan" => scan(),
        "-h" | "--help" => help(call, ARGUMENTS),
        _ => wrong_call(call, ARGUMENTS),
    }
}

/// A report of nixos-facter: the system it is for and what it found
fn is_report(report: &Value) -> bool {
    report["system"].is_string() && report["hardware"].is_object()
}

fn graphics_cards(report: &Value) -> &[Value] {
    report["hardware"]["graphics_card"]
        .as_array()
        .map_or(&[], Vec::as_slice)
}

/// The vendor and device ids of the graphics cards in the report
pub fn card_ids(report: &Value) -> Vec<(u64, u64)> {
    let mut ids: Vec<(u64, u64)> = graphics_cards(report)
        .iter()
        .filter_map(|card| {
            Some((
                card["vendor"]["value"].as_u64()?,
                card["device"]["value"].as_u64()?,
            ))
        })
        .collect();
    ids.sort_unstable();
    ids
}

/// The vendor and device ids of the graphics cards in the machine, from sysfs
/// (/sys/bus/pci/devices): every PCI device of the class "display controller"
pub fn machine_card_ids(devices: &Path) -> Vec<(u64, u64)> {
    let hex = |dir: &Path, name: &str| {
        let text = fs::read_to_string(dir.join(name)).ok()?;
        u64::from_str_radix(text.trim().trim_start_matches("0x"), 16).ok()
    };
    let mut ids: Vec<(u64, u64)> = fs::read_dir(devices)
        .into_iter()
        .flatten()
        .flatten()
        .map(|entry| entry.path())
        .filter(|dir| hex(dir, "class").is_some_and(|class| class >> 16 == 0x03))
        .filter_map(|dir| Some((hex(&dir, "vendor")?, hex(&dir, "device")?)))
        .collect();
    ids.sort_unstable();
    ids
}

/// The report in /etc/nixos, if there is one
pub fn report(machine: &Machine) -> Option<Value> {
    load(&machine.config_dir.join("facter.json"))
}

/// One line per graphics card: what it is and where it sits
fn card_lines(report: &Value) -> Vec<String> {
    graphics_cards(report)
        .iter()
        .map(|card| {
            let vendor = card["vendor"]["value"].as_u64().unwrap_or(0);
            let name = card["model"].as_str().map_or_else(
                || {
                    let maker = VENDORS
                        .iter()
                        .find(|(id, _)| *id == vendor)
                        .map_or("A", |(_, name)| name);
                    format!("{maker} graphics card")
                },
                str::to_string,
            );
            let place = card["sysfs_bus_id"].as_str().unwrap_or("");
            format!("{name:<44} {place}").trim_end().to_string()
        })
        .collect()
}

fn print_cards(report: &Value) {
    println!("Graphics cards");
    let lines = card_lines(report);
    if lines.is_empty() {
        println!("  none found");
    }
    for line in lines {
        println!("  {line}");
    }
}

/// A hardware.nix that already reads the report
fn reads_report(hardware: &str) -> bool {
    hardware.contains("hardware.facter")
}

/// The hardware.nix nixos-generate-config wrote, which says so at its top
fn generated(hardware: &str) -> bool {
    hardware.contains("nixos-generate-config")
}

fn load(file: &Path) -> Option<Value> {
    let text = fs::read_to_string(file).ok()?;
    serde_json::from_str(&text).ok().filter(is_report)
}

fn with_suffix(file: &Path, suffix: &str) -> PathBuf {
    PathBuf::from(format!("{}{suffix}", file.display()))
}

fn show(call: &Call) -> Outcome {
    let machine = Machine::from_env()?;
    let file = machine.config_dir.join("facter.json");
    let Some(report) = load(&file) else {
        println!(
            "There is no report of the hardware yet: sudo {} scan makes one.",
            call.name
        );
        return Ok(0);
    };
    print_cards(&report);
    let day = run::read("date", &["-r", &file.to_string_lossy(), "+%F"]);
    println!("\nScanned {day}. sudo {} scan looks again.", call.name);
    Ok(0)
}

fn scan() -> Outcome {
    require_root()?;
    let machine = Machine::from_env()?;
    let _lock = lock::take(&machine)?;
    let file = machine.config_dir.join("facter.json");
    let hardware = machine.config_dir.join("hardware.nix");

    let current = fs::read_to_string(&hardware).unwrap_or_default();
    let replace = !reads_report(&current);
    if replace && !current.is_empty() && !generated(&current) {
        return Err(Failure::new(
            1,
            format!(
                "{} is your own: add  hardware.facter.reportPath = ./facter.json;  to it, then scan again.",
                hardware.display()
            ),
        ));
    }

    let new = with_suffix(&file, ".new");
    let new_s = new.to_string_lossy().into_owned();
    println!("Looking at the machine...");
    let scanned = run::quiet("timeout", &["300", "nixos-facter", "-o", &new_s]);
    let Some(report) = load(&new).filter(|_| scanned) else {
        let _ = fs::remove_file(&new);
        return Err(Failure::new(
            1,
            "nixos-facter could not look at the machine, nothing changed.",
        ));
    };
    fs::set_permissions(&new, fs::Permissions::from_mode(0o644))?;

    print_cards(&report);
    // Two scans are never quite the same (the processor's counters), so the rebuild decides
    // whether anything changes
    if load(&file).is_some_and(|before| card_ids(&before) != card_ids(&report)) {
        println!("The graphics cards changed since the last scan.");
    }

    // The files as they were, back if the build fails or is stopped
    let kept = [(&file, ".prev"), (&hardware, ".prev")];
    for (path, suffix) in kept {
        if path.exists() {
            fs::copy(path, with_suffix(path, suffix))?;
        }
    }
    let restore = || {
        for (path, suffix) in kept {
            let previous = with_suffix(path, suffix);
            if previous.exists() {
                let _ = fs::rename(&previous, path);
            } else {
                let _ = fs::remove_file(path);
            }
        }
    };
    interrupt::watch();
    fs::rename(&new, &file)?;
    if replace {
        let template = setting("HARDWARE_TEMPLATE")
            .ok_or_else(|| "HARDWARE_TEMPLATE is not set".to_string())?;
        fs::copy(template, &hardware)?;
        fs::set_permissions(&hardware, fs::Permissions::from_mode(0o644))?;
        println!(
            "{} now reads the report instead of what nixos-generate-config found.",
            hardware.display()
        );
    }

    let rebuild = setting("REBUILD").ok_or_else(|| "REBUILD is not set".to_string())?;
    let built = Command::new(rebuild)
        .arg("boot")
        .env(lock::HELD, "1")
        .status()
        .is_ok_and(|status| status.success());
    if interrupt::pending() {
        restore();
        return Ok(130);
    }
    if !built {
        restore();
        return Err(Failure::new(
            3,
            "Build failed, the report and hardware.nix are back as they were.",
        ));
    }
    for (path, suffix) in kept {
        let _ = fs::remove_file(with_suffix(path, suffix));
    }
    println!("Done. The system for this hardware starts with the next restart.");
    Ok(0)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn report(cards: Value) -> Value {
        json!({ "system": "x86_64-linux", "hardware": { "graphics_card": cards } })
    }

    #[test]
    fn only_a_report_of_nixos_facter_counts() {
        assert!(is_report(&report(json!([]))));
        assert!(!is_report(&json!({ "system": "x86_64-linux" })));
        assert!(!is_report(&json!(null)));
    }

    #[test]
    fn the_cards_are_named_and_their_ids_sorted() {
        let report = report(json!([
            { "vendor": { "value": 4318 }, "device": { "value": 12036 },
              "model": "NVIDIA GeForce RTX 5070", "sysfs_bus_id": "0000:01:00.0" },
            { "vendor": { "value": 32902 }, "device": { "value": 42880 },
              "sysfs_bus_id": "0000:00:02.0" },
        ]));
        assert_eq!(card_ids(&report), vec![(4318, 12036), (32902, 42880)]);
        let lines = card_lines(&report);
        assert!(
            lines[0].starts_with("NVIDIA GeForce RTX 5070 ") && lines[0].ends_with("0000:01:00.0")
        );
        assert!(lines[1].starts_with("Intel graphics card "));
        assert!(card_lines(&json!({})).is_empty());
    }

    #[test]
    fn the_graphics_cards_of_the_machine_come_from_sysfs() {
        let root = std::env::temp_dir().join(format!("tools-pci-{}", std::process::id()));
        let device = |name: &str, class: &str, vendor: &str, id: &str| {
            let dir = root.join(name);
            fs::create_dir_all(&dir).unwrap();
            fs::write(dir.join("class"), format!("{class}\n")).unwrap();
            fs::write(dir.join("vendor"), format!("{vendor}\n")).unwrap();
            fs::write(dir.join("device"), format!("{id}\n")).unwrap();
        };
        device("0000:01:00.0", "0x030000", "0x10de", "0x2f04");
        device("0000:00:02.0", "0x030000", "0x8086", "0xa780");
        device("0000:01:00.1", "0x040300", "0x10de", "0x22e8");
        device("0000:00:14.0", "0x0c0330", "0x8086", "0x7ae0");
        assert_eq!(
            machine_card_ids(&root),
            vec![(0x10de, 0x2f04), (0x8086, 0xa780)]
        );
        assert!(machine_card_ids(&root.join("missing")).is_empty());
        fs::remove_dir_all(&root).unwrap();
    }

    #[test]
    fn only_the_hardware_nix_of_nixos_generate_config_is_replaced() {
        let generated_one =
            "# Do not modify this file!  It was generated by ‘nixos-generate-config’\n{ }";
        assert!(generated(generated_one) && !reads_report(generated_one));
        assert!(reads_report(
            "{ hardware.facter.reportPath = ./facter.json; }"
        ));
        assert!(!generated("{ boot.kernelModules = [ \"kvm-amd\" ]; }"));
    }
}
