//! `<id>-apps add|remove|list [package]`: adds and removes apps in apps.json and rebuilds.
//! Exit codes: 0 done, 1 no permission, 2 unknown package, 3 build failed, 4 could not get the
//! lock, 64 wrong call.

use crate::machine::{Machine, require_root, setting};
use crate::{Call, Failure, Outcome, help, interrupt, lock, wrong_call};
use serde_json::{Value, json};
use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::process::Command;

const ARGUMENTS: &str = "add|remove <package> | list";

/// What Nix says about a package: whether its license is unfree, and the name the machine's
/// configuration has to allow then
const ABOUT: &str = r#"p: if (p.type or "") == "derivation"
  then { unfree = p.meta.unfree or false; pname = p.pname or (builtins.parseDrvName p.name).name; }
  else throw "not a package""#;

/// Only attribute paths like "firefox" or "kdePackages.kate". This also keeps anything other
/// than a name out of the nix eval expression.
fn is_package_name(attr: &str) -> bool {
    let part = |part: &str| {
        !part.is_empty()
            && part
                .bytes()
                .all(|byte| byte.is_ascii_alphanumeric() || b"_+-".contains(&byte))
    };
    attr.split('.').all(part)
}

fn packages(apps: &Value) -> &[Value] {
    apps["packages"].as_array().map_or(&[], Vec::as_slice)
}

fn present(apps: &Value, attr: &str) -> bool {
    packages(apps).iter().any(|package| package["attr"] == attr)
}

/// apps.json with the package added; an unfree one carries the name to allow
fn added(mut apps: Value, attr: &str, unfree: Option<&str>) -> Value {
    let mut package = json!({ "attr": attr });
    if let Some(pname) = unfree {
        package["unfree"] = json!(pname);
    }
    match apps["packages"].as_array_mut() {
        Some(list) => list.push(package),
        None => apps["packages"] = json!([package]),
    }
    apps
}

fn removed(mut apps: Value, attr: &str) -> Value {
    if let Some(list) = apps["packages"].as_array_mut() {
        list.retain(|package| package["attr"] != attr);
    }
    apps
}

fn load(file: &Path) -> Result<Value, Failure> {
    let text = fs::read_to_string(file)
        .map_err(|e| Failure::new(1, format!("{}: {e}", file.display())))?;
    serde_json::from_str(&text).map_err(|e| Failure::new(1, format!("{}: {e}", file.display())))
}

fn with_suffix(file: &Path, suffix: &str) -> PathBuf {
    PathBuf::from(format!("{}{suffix}", file.display()))
}

pub fn run(call: &Call, args: &[String]) -> Outcome {
    let command = args.first().map_or("", String::as_str);
    let attr = args.get(1).map_or("", String::as_str);
    match command {
        "list" | "add" | "remove" => {}
        "-h" | "--help" => return help(call, ARGUMENTS),
        _ => return wrong_call(call, ARGUMENTS),
    }
    let machine = Machine::from_env()?;
    let file = machine.config_dir.join("apps.json");
    let previous = with_suffix(&file, ".prev");

    if command == "list" {
        // If apps.json.prev exists, a rebuild is running or was interrupted. What is installed
        // then is the state in .prev.
        let apps = load(if previous.exists() { &previous } else { &file })?;
        for package in packages(&apps) {
            if let Some(attr) = package["attr"].as_str() {
                println!("{attr}");
            }
        }
        return Ok(0);
    }

    if !is_package_name(attr) {
        return Err(Failure::new(2, format!("Not a package name: '{attr}'")));
    }
    require_root()?;
    let _lock = lock::take(&machine)?;

    // An interrupted run (power loss, Ctrl+C) left apps.json.prev behind: the state before it
    // counts.
    if previous.exists() {
        fs::rename(&previous, &file)?;
        eprintln!("Restored {} from an interrupted run.", file.display());
    }

    let apps = load(&file)?;
    let changed = if command == "add" {
        if present(&apps, attr) {
            println!("{attr} is already installed.");
            return Ok(0);
        }
        let unfree = unfree_name(&machine, attr)?;
        added(apps, attr, unfree.as_deref())
    } else {
        if !present(&apps, attr) {
            println!("{attr} is not installed.");
            return Ok(0);
        }
        removed(apps, attr)
    };

    // Write next to the old file first, then rename: never a half-written apps.json
    fs::copy(&file, &previous)?;
    interrupt::watch();
    let new = with_suffix(&file, ".new");
    let text = serde_json::to_string_pretty(&changed).map_err(|e| e.to_string())?;
    fs::write(&new, text + "\n")?;
    fs::set_permissions(&new, fs::Permissions::from_mode(0o644))?;
    fs::rename(&new, &file)?;

    let rebuild = setting("REBUILD").ok_or_else(|| "REBUILD is not set".to_string())?;
    let built = Command::new(rebuild)
        .arg("switch")
        .env(lock::HELD, "1")
        .status()
        .is_ok_and(|status| status.success());
    if interrupt::pending() {
        fs::rename(&previous, &file)?;
        return Ok(130);
    }
    if !built {
        fs::rename(&previous, &file)?;
        let message = format!(
            "Build failed, {} is back to its previous state.",
            file.display()
        );
        return Err(Failure::new(3, message));
    }
    fs::remove_file(&previous)?;
    Ok(0)
}

/// Asks Nix whether `attr` is a package of this machine. For an unfree one: the name to allow.
fn unfree_name(machine: &Machine, attr: &str) -> Result<Option<String>, Failure> {
    let output = Command::new("nix")
        .args(["eval", "--json", &machine.system(&format!(".pkgs.{attr}"))])
        .args(["--apply", ABOUT])
        .output()
        .map_err(|e| Failure::new(1, format!("nix: {e}")))?;
    if !output.status.success() {
        let errors = String::from_utf8_lossy(&output.stderr);
        let lines: Vec<&str> = errors.lines().collect();
        let last = lines[lines.len().saturating_sub(3)..].join("\n");
        return Err(Failure::new(2, format!("Unknown package: {attr}\n{last}")));
    }
    let about: Value = serde_json::from_slice(&output.stdout).map_err(|e| e.to_string())?;
    if about["unfree"] == true {
        Ok(about["pname"].as_str().map(str::to_string))
    } else {
        Ok(None)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_attribute_paths_are_package_names() {
        assert!(is_package_name("firefox"));
        assert!(is_package_name("kdePackages.kate"));
        assert!(is_package_name("gtk+3"));
        assert!(is_package_name("python3_12.pkgs.pip-tools"));
        assert!(!is_package_name(""));
        assert!(!is_package_name("a..b"));
        assert!(!is_package_name(".a"));
        assert!(!is_package_name("a b"));
        assert!(!is_package_name("a;throw 1"));
        assert!(!is_package_name("a\"b"));
    }

    #[test]
    fn a_package_is_added_at_the_end_and_the_file_keeps_its_order() {
        let apps = json!({ "version": 1, "packages": [{ "attr": "firefox" }] });
        let apps = added(apps, "vscode", Some("vscode"));
        let apps = added(apps, "kdePackages.kate", None);
        assert!(present(&apps, "vscode") && present(&apps, "firefox"));
        assert_eq!(
            serde_json::to_string(&apps).unwrap(),
            r#"{"version":1,"packages":[{"attr":"firefox"},{"attr":"vscode","unfree":"vscode"},{"attr":"kdePackages.kate"}]}"#
        );
    }

    #[test]
    fn a_package_is_removed_and_the_rest_stays() {
        let apps =
            json!({ "version": 1, "packages": [{ "attr": "a" }, { "attr": "b", "unfree": "b" }] });
        let apps = removed(apps, "b");
        assert!(present(&apps, "a") && !present(&apps, "b"));
        assert_eq!(packages(&removed(apps, "a")).len(), 0);
    }

    #[test]
    fn a_file_without_packages_is_empty() {
        assert_eq!(packages(&json!({ "version": 1 })).len(), 0);
        assert!(!present(&json!({}), "a"));
    }
}
