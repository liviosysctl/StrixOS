//! `<id>-deploy`, on the machine that deploys: builds the system of a server from a flake, copies
//! it over SSH and switches to it there. The server goes back by itself unless this machine
//! reaches it again within the deadline (`<id>-activate` on the server). Besides: the first
//! install with nixos-anywhere, the passphrase into the initrd, Wake-on-LAN.

use crate::Call;
use crate::args::Args;
use crate::run::{self, Failure, Outcome};
use crate::state::Mode;
use crate::wake;
use std::thread::sleep;
use std::time::{Duration, Instant};

const USAGE: &str = "\
Usage: {name} COMMAND [OPTIONS]

  build HOST                  Build the system of HOST (nixosConfigurations.HOST of the flake)
  switch HOST --target T      Build, copy to T and switch; T goes back unless reached again
  test HOST --target T        The same without a boot entry: a reboot brings back the default
  boot HOST --target T        Build, copy and make it the default at the next boot of T
  rollback --target T         T back to the generation before the current one
  revision --target T         The commit T was built from
  install HOST --target T     Install HOST on T with nixos-anywhere (disko formats the disk!);
                              T runs an installer or any Linux. After -- more options for
                              nixos-anywhere, e.g. --extra-files DIR for the host keys
  unlock --target T           Type the passphrase of the disk into the initrd of T over SSH
  wake MAC                    Wake a machine with Wake-on-LAN

Options:
  --flake DIR       The flake with the systems (default: the current folder)
  --target T        user@address of the server, root@ for everything but revision
  --confirm SECONDS How long the server waits to be reached again (60)
  --port PORT       The port of SSH in the initrd for unlock (2222)
  --broadcast ADDR  Where wake sends to (255.255.255.255)";

fn usage(call: &Call) -> Failure {
    Failure::Usage(USAGE.replace("{name}", &format!("{}-deploy", call.id)))
}

pub fn run(call: &Call, args: &[String]) -> Outcome {
    let parsed = Args::parse(args, &["flake", "target", "confirm", "port", "broadcast"])?;
    let words: Vec<&str> = parsed.words.iter().map(String::as_str).collect();
    let flake = parsed.option("flake").unwrap_or(".");
    let target = || {
        parsed
            .option("target")
            .ok_or_else(|| Failure::Usage("--target user@address is needed".to_string()))
    };
    match words.as_slice() {
        ["build", host] => {
            println!("{}", build(flake, host)?);
            Ok(())
        }
        ["switch", host] => deploy(call, flake, host, target()?, Mode::Switch, &parsed),
        ["test", host] => deploy(call, flake, host, target()?, Mode::Test, &parsed),
        ["boot", host] => deploy(call, flake, host, target()?, Mode::Boot, &parsed),
        ["rollback"] => Ok(run::status(
            "ssh",
            &[target()?, &format!("{}-activate", call.id), "rollback"],
        )?),
        ["revision"] => {
            println!(
                "{}",
                run::output(
                    "ssh",
                    &[target()?, "nixos-version", "--configuration-revision"]
                )?
            );
            Ok(())
        }
        ["install", host] => install(flake, host, target()?, &parsed.rest),
        ["unlock"] => {
            let port = parsed.option("port").unwrap_or("2222");
            Ok(run::status("ssh", &["-t", "-p", port, target()?])?)
        }
        ["wake", mac] => {
            let mac = wake::parse_mac(mac)
                .ok_or_else(|| Failure::Usage(format!("{mac} is no MAC address")))?;
            wake::send(mac, parsed.option("broadcast").unwrap_or("255.255.255.255"))?;
            println!("Sent the magic packet.");
            Ok(())
        }
        _ => Err(usage(call)),
    }
}

/// The attribute of the system in the flake; the host name is quoted, it may hold dots
pub fn attribute(flake: &str, host: &str) -> String {
    format!("{flake}#nixosConfigurations.\"{host}\".config.system.build.toplevel")
}

fn build(flake: &str, host: &str) -> Result<String, String> {
    let attribute = attribute(flake, host);
    let path = run::output(
        "nix",
        &["build", "--no-link", "--print-out-paths", &attribute],
    )?;
    if path.starts_with("/nix/store/") && !path.contains('\n') {
        Ok(path)
    } else {
        Err(format!(
            "nix build printed no single store path for {host}: {path}"
        ))
    }
}

fn deploy(call: &Call, flake: &str, host: &str, target: &str, mode: Mode, args: &Args) -> Outcome {
    let seconds = args.seconds("confirm", 60)?;
    let system = build(flake, host)?;
    println!("Copying {system} to {target}");
    // The server takes from the binary caches what it can itself, the rest comes from here. What
    // was built here has no signature of a cache; root on the server, the only user a deploy
    // signs in as, is trusted to bring it anyway.
    run::status(
        "nix",
        &[
            "copy",
            "--substitute-on-destination",
            "--no-check-sigs",
            "--to",
            &format!("ssh-ng://{target}"),
            &system,
        ],
    )?;
    // The activation of the new system, so both sides speak the same version
    let activate = format!("{system}/sw/bin/{}-activate", call.id);
    run::status(
        "ssh",
        &[
            target,
            &activate,
            &system,
            "--mode",
            mode.name(),
            "--confirm",
            &seconds.to_string(),
        ],
    )?;
    if mode == Mode::Boot {
        return Ok(());
    }
    // A new connection, as the first one may be gone with the old network or sshd
    let started = Instant::now();
    let limit = Duration::from_secs(seconds.saturating_sub(5).max(5));
    while started.elapsed() < limit {
        if run::succeeds(
            "ssh",
            &[
                "-o",
                "ConnectTimeout=5",
                "-o",
                "BatchMode=yes",
                target,
                &activate,
                "confirm",
            ],
        ) {
            println!("{host} runs the new system.");
            return Ok(());
        }
        sleep(Duration::from_secs(2));
    }
    Err(Failure::Error(format!(
        "{host} could not be reached again; it goes back to the system before by itself"
    )))
}

fn install(flake: &str, host: &str, target: &str, rest: &[String]) -> Outcome {
    let flake_ref = format!("{flake}#{host}");
    let mut args = vec!["--flake", flake_ref.as_str(), "--target-host", target];
    args.extend(rest.iter().map(String::as_str));
    Ok(run::status("nixos-anywhere", &args)?)
}

#[cfg(test)]
mod tests {
    use super::attribute;

    #[test]
    fn the_system_of_a_host() {
        assert_eq!(
            attribute(".", "DEG-MON-01"),
            ".#nixosConfigurations.\"DEG-MON-01\".config.system.build.toplevel"
        );
    }
}
