//! The window Files for people and for every other program. One program with two names, from which
//! it reads what it is to do and the distribution's id:
//!
//! `<id>-files` opens the window (open.rs).
//!
//! `<id>-files-portal` is two things on the session bus:
//!
//! - a backend of xdg-desktop-portal, `org.freedesktop.impl.portal.desktop.<id>`: the dialogs to
//!   open and to save of every program that asks the portal for them
//! - `org.freedesktop.FileManager1`: "show in folder" of browsers and others
//!
//! Neither draws anything. Both start the program in `FILES_COMMAND`, `<id>-files` where it is
//! not set: `--ask FILE` with a question, whose answer is waited for (window.rs), `--show PATH...`
//! to show things in their folder, or `PATH...` for folders.
//!
//! Where that window cannot start or fails, the dialog of GTK asks instead (gtk.rs), and somebody who
//! wanted to see a folder gets a message (notice.rs).

mod ask;
mod bus;
mod gtk;
mod names;
mod notice;
mod open;
mod screen;
mod service;
mod signals;
mod uri;
mod window;

use std::ffi::OsString;
use std::path::Path;
use std::process::ExitCode;

/// What the program is started as
#[derive(Debug, PartialEq)]
enum Name<'a> {
    Files(&'a str),
    Portal(&'a str),
}

/// `/run/current-system/sw/bin/strix-files` opens the window and belongs to `strix`
fn name_of(program: &str) -> Option<Name<'_>> {
    let name = Path::new(program).file_name()?.to_str()?;
    let id = |end: &str| name.strip_suffix(end).filter(|id| !id.is_empty());
    id("-files-portal")
        .map(Name::Portal)
        .or_else(|| id("-files").map(Name::Files))
}

/// What this machine is called: an address may name it
fn host() -> String {
    let name = std::fs::read_to_string("/proc/sys/kernel/hostname").unwrap_or_default();
    name.trim().to_owned()
}

fn main() -> ExitCode {
    let mut args = std::env::args_os();
    let program = args.next().unwrap_or_default();
    let program = program.to_string_lossy();
    let args: Vec<OsString> = args.collect();
    match name_of(&program) {
        Some(Name::Files(id)) => match open::run(id, &host(), &args) {
            Ok(code) => code,
            Err(message) => {
                eprintln!("{message}");
                ExitCode::from(64)
            }
        },
        Some(Name::Portal(id)) if args.is_empty() => serve(id),
        Some(Name::Portal(id)) => {
            eprintln!("Usage: {id}-files-portal");
            ExitCode::from(64)
        }
        None => {
            eprintln!("{program}: started under a name that is not <id>-files[-portal]");
            ExitCode::from(64)
        }
    }
}

fn serve(id: &str) -> ExitCode {
    let files = std::env::var_os("FILES_COMMAND")
        .filter(|command| !command.is_empty())
        .unwrap_or_else(|| OsString::from(format!("{id}-files")));
    match service::run(id, files, host()) {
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
    fn the_name_says_what_it_is_and_the_distribution() {
        assert_eq!(
            name_of("/nix/store/x-strix-files/bin/strix-files-portal"),
            Some(Name::Portal("strix"))
        );
        assert_eq!(name_of("strix-files"), Some(Name::Files("strix")));
        assert_eq!(
            name_of("my-distro-files-portal"),
            Some(Name::Portal("my-distro"))
        );
        assert_eq!(name_of("-files-portal"), None);
        assert_eq!(name_of("-files"), None);
        assert_eq!(name_of("files"), None);
    }
}
