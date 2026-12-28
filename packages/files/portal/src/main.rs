//! The window Files for every other program. Two things on the session bus:
//!
//! - a backend of xdg-desktop-portal, `org.freedesktop.impl.portal.desktop.<id>`: the dialogs to
//!   open and to save of every program that asks the portal for them
//! - `org.freedesktop.FileManager1`: "show in folder" of browsers and others
//!
//! Neither draws anything. Both start the program in `FILES_COMMAND`, `<id>-files` where it is
//! not set: `--ask FILE` with a question, whose answer is waited for (window.rs), `--show PATH...`
//! to show things in their folder, or `PATH` for a folder. The program is started as
//! `<id>-files-portal` and reads the distribution's id from that name.

mod ask;
mod bus;
mod names;
mod service;
mod signals;
mod uri;
mod window;

use std::ffi::OsString;
use std::path::Path;
use std::process::ExitCode;

/// `/run/current-system/sw/bin/strix-files-portal` belongs to `strix`
fn id_of(program: &str) -> Option<&str> {
    let name = Path::new(program).file_name()?.to_str()?;
    name.strip_suffix("-files-portal")
        .filter(|id| !id.is_empty())
}

fn main() -> ExitCode {
    let mut args = std::env::args_os();
    let program = args.next().unwrap_or_default();
    let program = program.to_string_lossy();
    let Some(id) = id_of(&program) else {
        eprintln!("{program}: started under a name that is not <id>-files-portal");
        return ExitCode::from(64);
    };
    if args.next().is_some() {
        eprintln!("Usage: {id}-files-portal");
        return ExitCode::from(64);
    }
    let files = std::env::var_os("FILES_COMMAND")
        .filter(|command| !command.is_empty())
        .unwrap_or_else(|| OsString::from(format!("{id}-files")));
    match service::run(id, files) {
        Ok(()) => ExitCode::SUCCESS,
        Err(message) => {
            eprintln!("{id}-files-portal: {message}");
            ExitCode::FAILURE
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_name_says_the_distribution() {
        assert_eq!(
            id_of("/nix/store/x-strix-files-portal/bin/strix-files-portal"),
            Some("strix")
        );
        assert_eq!(id_of("my-distro-files-portal"), Some("my-distro"));
        assert_eq!(id_of("-files-portal"), None);
        assert_eq!(id_of("files"), None);
    }
}
