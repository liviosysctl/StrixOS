//! `<id>-apps add|remove|list [package]`: adds and removes apps in apps.json and rebuilds.
//! `add --service` and `remove --service` are what the services of the store run
//! (<id>-store-install@, <id>-store-remove@): the same, telling how it goes (job.rs).
//! Exit codes: 0 done, 1 no permission, 2 unknown package, 3 build failed, 4 could not get the
//! lock, 64 wrong call.

use crate::events::Stage;
use crate::job::{Kind, write_whole};
use crate::machine::{Machine, require_root};
use crate::work::Worker;
use crate::{Call, Failure, Outcome, help, interrupt, teller, wrong_call};
use serde_json::{Value, json};
use std::fs;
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
pub fn is_package_name(attr: &str) -> bool {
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
    let words: Vec<&str> = args.iter().map(String::as_str).collect();
    let (kind, attr, service) = match words.as_slice() {
        ["list", ..] => return list(),
        ["-h" | "--help", ..] => return help(call, ARGUMENTS),
        ["add", "--service", attr] => (Kind::Install, *attr, true),
        ["remove", "--service", attr] => (Kind::Remove, *attr, true),
        ["add", rest @ ..] => (Kind::Install, rest.first().copied().unwrap_or(""), false),
        ["remove", rest @ ..] => (Kind::Remove, rest.first().copied().unwrap_or(""), false),
        _ => return wrong_call(call, ARGUMENTS),
    };
    if !is_package_name(attr) {
        return Err(Failure::new(2, format!("Not a package name: '{attr}'")));
    }
    require_root()?;
    let machine = Machine::from_env()?;
    let (_lock, teller) = teller::begin(&machine, service.then_some((kind, attr)))?;
    let mut worker = Worker::new(machine, teller);
    let outcome = change(&mut worker, kind, attr);
    worker.end(&outcome);
    outcome
}

/// The apps of this machine, one on a line
fn list() -> Outcome {
    let file = Machine::from_env()?.config_dir.join("apps.json");
    // If apps.json.prev exists, a rebuild is running or was interrupted. What is installed
    // then is the state in .prev.
    let previous = with_suffix(&file, ".prev");
    let apps = load(if previous.exists() { &previous } else { &file })?;
    for package in packages(&apps) {
        if let Some(attr) = package["attr"].as_str() {
            println!("{attr}");
        }
    }
    Ok(0)
}

/// Adds or removes the app in apps.json and rebuilds; when that fails, the file is as it was
fn change(worker: &mut Worker, kind: Kind, attr: &str) -> Outcome {
    let file = worker.machine.config_dir.join("apps.json");
    let previous = with_suffix(&file, ".prev");

    // An interrupted run (power loss, Ctrl+C) left apps.json.prev behind: the state before it
    // counts.
    if previous.exists() {
        fs::rename(&previous, &file)?;
        worker.say(&format!(
            "Restored {} from an interrupted run.",
            file.display()
        ));
    }

    let apps = load(&file)?;
    let changed = if kind == Kind::Install {
        if present(&apps, attr) {
            worker.say(&format!("{attr} is already installed."));
            return Ok(0);
        }
        worker.stage(Stage::Look);
        let unfree = unfree_name(worker, attr)?;
        added(apps, attr, unfree.as_deref())
    } else {
        if !present(&apps, attr) {
            worker.say(&format!("{attr} is not installed."));
            return Ok(0);
        }
        removed(apps, attr)
    };

    fs::copy(&file, &previous)?;
    interrupt::watch();
    let text = serde_json::to_string_pretty(&changed).map_err(|e| e.to_string())?;
    write_whole(&file, &format!("{text}\n"))?;

    let built = worker.rebuild(&["switch"]);
    if interrupt::pending() {
        fs::rename(&previous, &file)?;
        return Err(Failure::new(130, "Nothing was changed."));
    }
    if !built {
        fs::rename(&previous, &file)?;
        return Err(Failure::new(3, worker.because("Nothing was changed.")));
    }
    fs::remove_file(&previous)?;
    Ok(0)
}

/// Whether Nix failed because there is no such package, and not for want of a network or over
/// a mistake in /etc/nixos
fn lacks(said: &str) -> bool {
    said.contains("does not provide attribute")
}

/// Asks Nix whether `attr` is a package of this machine. For an unfree one: the name to allow.
fn unfree_name(worker: &mut Worker, attr: &str) -> Result<Option<String>, Failure> {
    let package = worker.machine.system(&format!(".pkgs.{attr}"));
    let output = Command::new("nix")
        .args(["eval", "--json", &package, "--apply", ABOUT])
        .output()
        .map_err(|e| Failure::new(1, format!("nix: {e}")))?;
    if !output.status.success() {
        let said = String::from_utf8_lossy(&output.stderr);
        for line in said.lines() {
            worker.say(line);
        }
        return Err(if lacks(&said) {
            Failure::new(2, format!("Nixpkgs has no app named {attr}."))
        } else {
            Failure::new(3, worker.because("Nothing was changed."))
        });
    }
    let about: Value = serde_json::from_slice(&output.stdout).map_err(|e| e.to_string())?;
    let name = about["pname"].as_str().map(str::to_string);
    Ok(name.filter(|_| about["unfree"] == true))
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
    fn only_what_nix_does_not_find_is_not_there() {
        assert!(lacks(
            "error: flake 'path:/etc/nixos' does not provide attribute 'packages.x.pkgs.nosuch'"
        ));
        assert!(!lacks("error: could not find a flake.nix file"));
        assert!(!lacks("error: syntax error, unexpected '}'"));
    }

    #[test]
    fn a_file_without_packages_is_empty() {
        assert_eq!(packages(&json!({ "version": 1 })).len(), 0);
        assert!(!present(&json!({}), "a"));
    }
}
