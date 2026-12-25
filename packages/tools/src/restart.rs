//! Whether the new version is only whole after a restart, and why: what the computer was started
//! with (/run/booted-system) beside what is switched to (/run/current-system). Programs and
//! services change with the switch; the kernel and its drivers do not.

use std::fs;
use std::path::Path;

/// The version of the kernel in a system, from the folder of its modules
fn kernel(system: &Path) -> Option<String> {
    let modules = fs::read_dir(system.join("kernel-modules/lib/modules")).ok()?;
    let name = modules.flatten().next()?.file_name();
    Some(name.to_string_lossy().into_owned())
}

pub fn why(booted: &Path, current: &Path) -> Vec<String> {
    // Without the link nothing is known: a container, or a machine that starts otherwise
    let differs = |what: &str| {
        let (old, new) = (booted.join(what), current.join(what));
        match (fs::canonicalize(&old), fs::canonicalize(&new)) {
            (Ok(old), Ok(new)) => old != new,
            _ => false,
        }
    };
    let text = |system: &Path| fs::read_to_string(system.join("kernel-params")).ok();

    let mut why = Vec::new();
    match (kernel(booted), kernel(current)) {
        (Some(old), Some(new)) if old != new => {
            why.push(format!("The kernel goes from {old} to {new}."));
        }
        _ if differs("kernel") => why.push("The kernel is a new one.".into()),
        _ if differs("kernel-modules") => why.push("The drivers of the kernel are new.".into()),
        _ => {}
    }
    if let (Some(old), Some(new)) = (text(booted), text(current))
        && old != new
    {
        why.push("The kernel starts with other settings.".into());
    }
    why
}

/// Of this machine
pub fn needed() -> Vec<String> {
    why(
        Path::new("/run/booted-system"),
        Path::new("/run/current-system"),
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scratch::Scratch;

    fn system(
        dir: &Path,
        name: &str,
        kernel: &str,
        build: &str,
        params: &str,
    ) -> std::path::PathBuf {
        let system = dir.join(name);
        let modules = dir.join(format!("{build}-modules"));
        fs::create_dir_all(modules.join("lib/modules").join(kernel)).unwrap();
        fs::write(dir.join(format!("{build}-kernel")), "").unwrap();
        fs::create_dir(&system).unwrap();
        std::os::unix::fs::symlink(&modules, system.join("kernel-modules")).unwrap();
        std::os::unix::fs::symlink(dir.join(format!("{build}-kernel")), system.join("kernel"))
            .unwrap();
        fs::write(system.join("kernel-params"), params).unwrap();
        system
    }

    #[test]
    fn only_what_a_switch_cannot_change_needs_a_restart() {
        let dir = Scratch::new().unwrap();
        let now = system(dir.path(), "a", "6.18.1", "one", "quiet");
        let same = system(dir.path(), "b", "6.18.1", "one", "quiet");
        assert!(why(&now, &same).is_empty());
        let kernel = system(dir.path(), "c", "6.18.2", "two", "quiet splash");
        assert_eq!(
            why(&now, &kernel),
            [
                "The kernel goes from 6.18.1 to 6.18.2.",
                "The kernel starts with other settings."
            ]
        );
        let drivers = system(dir.path(), "d", "6.18.1", "three", "quiet");
        fs::remove_file(drivers.join("kernel")).unwrap();
        std::os::unix::fs::symlink(dir.path().join("one-kernel"), drivers.join("kernel")).unwrap();
        assert_eq!(why(&now, &drivers), ["The drivers of the kernel are new."]);
        assert!(why(Path::new("/nonexistent"), &now).is_empty());
    }
}
