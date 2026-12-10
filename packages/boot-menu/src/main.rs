//! The other systems on the machine, for the GRUB menu (modules/boot/loader.nix). After every
//! boot loader install it looks at every ESP on the internal disks but its own, finds what can
//! be started there (Windows, another install of the distro, another Linux) and writes into DIR:
//!
//!   others.cfg   a menu entry per system that starts its EFI program; grub.cfg sources it after
//!                the entries of this system
//!   menu.cfg     the menu with a timeout, as long as there is another system
//!   name         the name of this install, for the menu of another install on the machine
//!   trial.cfg    the count of starts a new version has (trial.rs), sourced by grub.cfg
//!
//! `boot-menu good` runs once the machine is up: the version on trial came up, or GRUB went back
//! to the last one that did, which is then made the default again.
//!
//! os-prober is not used. It reads the type of a partition from the udev database, which the
//! chroot of the installer does not have, so a fresh install did not find Windows. And it never
//! finds another install of the distro: its root is encrypted and its kernels lie on its own ESP.

mod good;
mod grubenv;
mod menu;
mod scan;
mod trial;

use grubenv::Env;

use std::fs;
use std::io::ErrorKind;
use std::path::{Path, PathBuf};
use std::process::ExitCode;

const USAGE: &str = "\
Usage: boot-menu --esp DIR --dir DIR --id ID --distro NAME --name NAME --timeout SECONDS
                 [--tries N] [--profile PATH]
       boot-menu good --dir DIR --id ID --state DIR [--profile PATH] [--wait UNIT]

  --esp      where this system's ESP is mounted (/boot)
  --dir      the folder of the distro on it (/boot/grub/<id>)
  --id       the id of the distro, to know another install of it by its ESP
  --distro   the name of the distro, for another install that does not tell its own
  --name     the name of this install, for the menu of another install
  --timeout  how long the menu shows when there is another system
  --tries    how many starts a new version has to come up, 0 for no counting (2)
  --profile  the system profile (/nix/var/nix/profiles/system)
  --state    where good keeps what it noticed (/var/lib/<id>/boot)
  --wait     good: the unit that must run steadily first (the login screen)";

const PROFILE: &str = "/nix/var/nix/profiles/system";
const RUNNING: &str = "/run/current-system";

struct Options {
    esp: PathBuf,
    dir: PathBuf,
    id: String,
    distro: String,
    name: String,
    timeout: u32,
    tries: u32,
    profile: PathBuf,
}

/// `boot-menu good`
struct Good {
    dir: PathBuf,
    id: String,
    state: PathBuf,
    profile: PathBuf,
    wait: Option<String>,
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let result = if args.first().is_some_and(|a| a == "good") {
        parse_good(&args[1..]).map(|good| good::run(&good))
    } else {
        parse(&args).map(|options| run(&options))
    };
    let Some(result) = result else {
        eprintln!("{USAGE}");
        return ExitCode::from(64);
    };
    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("boot-menu: {e}");
            ExitCode::FAILURE
        }
    }
}

fn parse(args: &[String]) -> Option<Options> {
    let mut esp = None;
    let mut dir = None;
    let mut id = None;
    let mut distro = None;
    let mut name = None;
    let mut timeout = None;
    let mut tries = 2;
    let mut profile = PathBuf::from(PROFILE);
    let mut rest = args.iter();
    while let Some(flag) = rest.next() {
        let value = rest.next()?;
        match flag.as_str() {
            "--esp" => esp = Some(PathBuf::from(value)),
            "--dir" => dir = Some(PathBuf::from(value)),
            "--id" => id = Some(value.clone()),
            "--distro" => distro = Some(value.clone()),
            "--name" => name = Some(value.clone()),
            "--timeout" => timeout = Some(value.parse().ok()?),
            "--tries" => tries = value.parse().ok()?,
            "--profile" => profile = PathBuf::from(value),
            _ => return None,
        }
    }
    Some(Options {
        esp: esp?,
        dir: dir?,
        id: id?,
        distro: distro?,
        name: name?,
        timeout: timeout?,
        tries,
        profile,
    })
}

fn parse_good(args: &[String]) -> Option<Good> {
    let mut dir = None;
    let mut id = None;
    let mut state = None;
    let mut profile = PathBuf::from(PROFILE);
    let mut wait = None;
    let mut rest = args.iter();
    while let Some(flag) = rest.next() {
        let value = rest.next()?;
        match flag.as_str() {
            "--dir" => dir = Some(PathBuf::from(value)),
            "--id" => id = Some(value.clone()),
            "--state" => state = Some(PathBuf::from(value)),
            "--profile" => profile = PathBuf::from(value),
            "--wait" => wait = Some(value.clone()),
            _ => return None,
        }
    }
    Some(Good {
        dir: dir?,
        id: id?,
        state: state?,
        profile,
        wait,
    })
}

fn run(options: &Options) -> Result<(), String> {
    fs::create_dir_all(&options.dir)
        .map_err(|e| format!("cannot make {}: {e}", options.dir.display()))?;
    write_if_changed(&options.dir.join("name"), &format!("{}\n", options.name))?;
    // A broken count must not stop the install: the menu still works without it
    if let Err(e) = start_trial(options) {
        eprintln!("boot-menu: no boot counting this time: {e}");
    }
    others(options)
}

/// grub.cfg and grubenv lie in GRUB's folder, the one above the distro's
fn grub_dir(dir: &Path) -> PathBuf {
    dir.parent()
        .map_or_else(|| dir.to_path_buf(), Path::to_path_buf)
}

/// The place in the menu of the system that runs now
fn running(entries: &[trial::Entry]) -> Option<String> {
    let system = fs::canonicalize(RUNNING).ok()?;
    let system = system.to_str()?;
    trial::of_system(entries, system).map(|e| e.place.clone())
}

/// Puts the new default on trial and writes the GRUB script that counts its starts
fn start_trial(options: &Options) -> Result<(), String> {
    let grub = grub_dir(&options.dir);
    let script = options.dir.join("trial.cfg");
    if options.tries == 0 {
        remove(&script)?;
    } else {
        write_if_changed(&script, &trial::grub_script(&options.id, options.tries))?;
    }
    let cfg = fs::read_to_string(grub.join("grub.cfg"))
        .map_err(|e| format!("cannot read grub.cfg: {e}"))?;
    let entries = trial::entries(&cfg);
    let default = trial::profile_generation(&options.profile)
        .and_then(|number| trial::of_generation(&entries, number));
    let path = grub.join("grubenv");
    let mut env = Env::read(&path)?;
    // A new generation of the good system (the way back makes one) is good as well
    let good = format!("{}_good", trial::prefix(&options.id));
    let good_system = env
        .get(&good)
        .and_then(|place| entries.iter().find(|e| e.place == place))
        .map(|e| e.system.clone());
    if let Some(default) = default
        && good_system.as_deref() == Some(default.system.as_str())
    {
        env.set(&good, &default.place);
    }
    let default = default.map(|e| e.place.clone());
    trial::on_install(
        &mut env,
        &options.id,
        default.as_deref(),
        running(&entries).as_deref(),
        options.tries,
    );
    env.write(&path)?;
    if options.tries > 0
        && let Some(default) = &default
        && env.get(&format!("{}_trial", trial::prefix(&options.id))) == Some(default.as_str())
    {
        println!(
            "Boot menu: the new version has {} starts to come up, else the one before starts.",
            options.tries
        );
    }
    Ok(())
}

fn others(options: &Options) -> Result<(), String> {
    // Without its own ESP it cannot tell the others apart: the menu stays as it was, and the
    // boot loader install goes on. A disk that cannot be read leaves only its systems out.
    let (entries, warnings) = match scan::others(&options.esp, &options.id, &options.distro) {
        Ok(found) => found,
        Err(e) => {
            eprintln!("boot-menu: the other systems are left as they were: {e}");
            return Ok(());
        }
    };
    for warning in &warnings {
        eprintln!("boot-menu: {warning}");
    }
    let entries = menu::distinct_titles(entries);

    let others = options.dir.join("others.cfg");
    let shown = options.dir.join("menu.cfg");
    if entries.is_empty() {
        remove(&others)?;
        remove(&shown)?;
        println!("Boot menu: no other system on this machine, the menu stays hidden.");
    } else {
        write_if_changed(&others, &menu::others_cfg(&entries))?;
        write_if_changed(&shown, &menu::menu_cfg(options.timeout))?;
        let titles: Vec<&str> = entries.iter().map(|e| e.title.as_str()).collect();
        println!("Boot menu: {} as well.", titles.join(", "));
    }
    Ok(())
}

/// Writes only when the content differs, so a rebuild does not touch the ESP for nothing
fn write_if_changed(path: &Path, content: &str) -> Result<(), String> {
    if fs::read_to_string(path).is_ok_and(|old| old == content) {
        return Ok(());
    }
    let new = path.with_extension("new");
    fs::write(&new, content)
        .and_then(|()| fs::rename(&new, path))
        .map_err(|e| format!("cannot write {}: {e}", path.display()))
}

fn remove(path: &Path) -> Result<(), String> {
    match fs::remove_file(path) {
        Err(e) if e.kind() != ErrorKind::NotFound => {
            Err(format!("cannot remove {}: {e}", path.display()))
        }
        _ => Ok(()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn args(line: &str) -> Vec<String> {
        line.split(' ').map(String::from).collect()
    }

    #[test]
    fn takes_every_option_and_refuses_a_missing_one() {
        let o = parse(&args(
            "--esp /boot --dir /boot/grub/strix --id strix --distro Strix --name Strix --timeout 5",
        ))
        .unwrap();
        assert_eq!(o.esp, PathBuf::from("/boot"));
        assert_eq!((o.id.as_str(), o.timeout, o.tries), ("strix", 5, 2));
        assert!(parse(&args("--esp /boot --dir /boot/grub/strix")).is_none());
        assert!(parse(&args("--esp")).is_none());
        let g = parse_good(&args(
            "--dir /boot/grub/strix --id strix --state /var/lib/strix/boot --wait greetd.service",
        ))
        .unwrap();
        assert_eq!(g.wait.as_deref(), Some("greetd.service"));
        assert_eq!(g.profile, PathBuf::from(PROFILE));
        assert!(parse_good(&args("--dir /boot/grub/strix")).is_none());
    }

    #[test]
    fn leaves_the_menu_alone_without_its_own_esp() {
        let dir = std::env::temp_dir().join(format!("boot-menu-run-{}", std::process::id()));
        let options = Options {
            esp: PathBuf::from("/nonexistent-esp"),
            dir: dir.clone(),
            id: "strix".into(),
            distro: "Strix".into(),
            name: "Strix 0.9.0".into(),
            timeout: 5,
            tries: 2,
            profile: PathBuf::from("/nonexistent-profile"),
        };
        // No ESP mounted there: the name is written, the menu is left alone
        fs::create_dir_all(&dir).unwrap();
        fs::write(dir.join("menu.cfg"), "kept").unwrap();
        assert!(run(&options).is_ok());
        assert_eq!(
            fs::read_to_string(dir.join("name")).unwrap(),
            "Strix 0.9.0\n"
        );
        assert_eq!(fs::read_to_string(dir.join("menu.cfg")).unwrap(), "kept");
        fs::remove_dir_all(&dir).unwrap();
    }
}
