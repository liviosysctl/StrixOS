//! What the page of one app says beyond the list: read from the nixpkgs of the machine, which is
//! what would be installed. The list of the channel can be some days ahead of it.

use crate::apps::is_package_name;
use crate::dry;
use crate::machine::setting;
use serde_json::{Value, json};
use std::path::Path;
use std::process::{Command, Stdio};

/// The package itself, unfree ones too: the apps tool allows them by their name
fn package(nixpkgs: &str, attr: &str) -> String {
    let path: Vec<String> = attr.split('.').map(|part| format!("\"{part}\"")).collect();
    format!(
        "(let pkgs = import {nixpkgs} {{ config.allowUnfree = true; }}; \
         in pkgs.lib.attrByPath [ {} ] null pkgs)",
        path.join(" ")
    )
}

const FACTS: &str = r#"p: let
    list = value: if builtins.isList value then value else [ value ];
    names = map (l: l.fullName or l.spdxId or (toString l)) (list (p.meta.license or [ ]));
    out = builtins.tryEval p.outPath;
    pages = list (p.meta.homepage or [ ]);
  in if p == null then null else {
    version = p.version or "";
    text = p.meta.longDescription or "";
    homepage = if pages == [ ] then "" else builtins.head pages;
    changelog = let c = list (p.meta.changelog or [ ]); in if c == [ ] then "" else builtins.head c;
    licences = names;
    unfree = p.meta.unfree or false;
    works = (p.meta.available or true) && out.success;
    out = if out.success then builtins.unsafeDiscardStringContext out.value else "";
  }"#;

fn nix(args: &[&str]) -> Result<Value, String> {
    let output = Command::new("nix")
        .args(["--extra-experimental-features", "nix-command"])
        .args(args)
        .stdin(Stdio::null())
        .output()
        .map_err(|e| format!("nix: {e}"))?;
    if !output.status.success() {
        let said = String::from_utf8_lossy(&output.stderr);
        return Err(said.trim().to_string());
    }
    serde_json::from_slice(&output.stdout).map_err(|e| e.to_string())
}

/// `{"app": …}` with the facts, `null` when the nixpkgs of the machine lacks it, or
/// `{"problem": …}`
pub fn facts(attr: &str) -> Value {
    let Some(nixpkgs) = setting("NIXPKGS").filter(|_| is_package_name(attr)) else {
        return json!({ "app": null });
    };
    let package = package(&nixpkgs, attr);
    match nix(&[
        "eval", "--json", "--impure", "--expr", &package, "--apply", FACTS,
    ]) {
        Ok(app) => json!({ "app": app }),
        Err(problem) => json!({ "problem": problem }),
    }
}

/// What it takes on the disk with everything it needs: of an installed one, and of one that is
/// not there what would be fetched and built for it
pub fn size(attr: &str, out: &str) -> Value {
    if out.starts_with("/nix/store/") && Path::new(out).exists() {
        let info = nix(&["path-info", "--json", "--closure-size", out]).unwrap_or_default();
        // By its path, or as a list in older versions of Nix
        let entry = [&info[out], &info[0]]
            .into_iter()
            .find_map(|entry| entry["closureSize"].as_u64());
        return json!({ "there": entry.unwrap_or_default() });
    }
    let Some(nixpkgs) = setting("NIXPKGS").filter(|_| is_package_name(attr)) else {
        return json!({});
    };
    let args = ["--impure".into(), "--expr".into(), package(&nixpkgs, attr)];
    dry::size(&args).map_or_else(|_| json!({}), |size| size.json())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_package_in_a_set_is_looked_up_by_its_path() {
        let text = package("/nix/store/x-source", "kdePackages.kate");
        assert!(text.contains(r#"attrByPath [ "kdePackages" "kate" ] null pkgs"#));
        assert!(text.contains("import /nix/store/x-source {"));
    }

    #[test]
    fn nothing_but_a_name_reaches_nix() {
        assert_eq!(facts("a\"; throw"), json!({ "app": null }));
        assert_eq!(size("a b", ""), json!({}));
    }
}
