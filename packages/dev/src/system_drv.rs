//! `dev system-drv [REF]`: the derivation of the reference machine's system at a commit, without
//! its copy of the source tree, which changes with every commit. Two commits with the same line
//! build the same system; after moving code around, the line must not change.

use crate::run;

/// The system without the source tree among what it depends on
const WITHOUT_SOURCE: &str = "
  system:
  (system.extendModules {
    modules = [ ({ lib, ... }: { system.extraDependencies = lib.mkForce [ ]; }) ];
  }).config.system.build.toplevel.drvPath";

pub fn run(reference: Option<&str>) -> Result<bool, String> {
    let root = run::repository()?;
    let mut flake = format!("git+file://{}", root.display());
    if let Some(reference) = reference {
        flake += &format!("?rev={}", run::read("git", &["rev-parse", reference])?);
    }
    let branding = root.join("branding.nix");
    let branding = branding.to_string_lossy();
    let id = run::read("nix", &["eval", "--raw", "--file", &branding, "id"])?;
    let machine = format!("{flake}#nixosConfigurations.{id}-reference");
    let drv = run::read(
        "nix",
        &["eval", "--raw", &machine, "--apply", WITHOUT_SOURCE],
    )?;
    println!("{drv}");
    Ok(true)
}
