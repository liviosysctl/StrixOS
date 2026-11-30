//! The other systems on the machine, for the GRUB menu (modules/boot/loader.nix). After every
//! boot loader install it looks at every ESP on the internal disks but its own, finds what can
//! be started there (Windows, another install of the distro, another Linux) and writes into DIR:
//!
//!   others.cfg   a menu entry per system that starts its EFI program; grub.cfg sources it after
//!                the entries of this system
//!   menu.cfg     the menu with a timeout, as long as there is another system
//!   name         the name of this install, for the menu of another install on the machine
//!
//! os-prober is not used. It reads the type of a partition from the udev database, which the
//! chroot of the installer does not have, so a fresh install did not find Windows. And it never
//! finds another install of the distro: its root is encrypted and its kernels lie on its own ESP.

mod menu;
mod scan;

use std::fs;
use std::io::ErrorKind;
use std::path::{Path, PathBuf};
use std::process::ExitCode;

const USAGE: &str = "\
Usage: boot-menu --esp DIR --dir DIR --id ID --distro NAME --name NAME --timeout SECONDS

  --esp      where this system's ESP is mounted (/boot)
  --dir      the folder of the distro on it (/boot/grub/<id>)
  --id       the id of the distro, to know another install of it by its ESP
  --distro   the name of the distro, for another install that does not tell its own
  --name     the name of this install, for the menu of another install
  --timeout  how long the menu shows when there is another system";

struct Options {
    esp: PathBuf,
    dir: PathBuf,
    id: String,
    distro: String,
    name: String,
    timeout: u32,
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let options = match parse(&args) {
        Some(options) => options,
        None => {
            eprintln!("{USAGE}");
            return ExitCode::from(64);
        }
    };
    match run(&options) {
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
    })
}

fn run(options: &Options) -> Result<(), String> {
    fs::create_dir_all(&options.dir)
        .map_err(|e| format!("cannot make {}: {e}", options.dir.display()))?;
    write_if_changed(&options.dir.join("name"), &format!("{}\n", options.name))?;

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
        assert_eq!((o.id.as_str(), o.timeout), ("strix", 5));
        assert!(parse(&args("--esp /boot --dir /boot/grub/strix")).is_none());
        assert!(parse(&args("--esp")).is_none());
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
