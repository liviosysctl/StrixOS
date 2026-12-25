//! The tools around /etc/nixos. One program under eight names: `<id>-rebuild`, `<id>-update`,
//! `<id>-apps`, `<id>-store`, `<id>-generations`, `<id>-doctor`, `<id>-backup` and
//! `<id>-hardware`. The name it is started by says which tool it is and what the distribution
//! is called, so nothing here knows that name.
//!
//! Exit codes, the same for every tool: 0 done, 1 no permission or something broke, 2 unknown
//! package or generation, 3 the build failed, 4 could not get the lock, 5 no network, 6 a theme
//! repository failed, 7 the desktop did not come up and the system went back, 64 wrong call,
//! 130 interrupted.

mod apps;
mod backup;
mod backup_setup;
mod check;
mod checks;
mod checks_recent;
mod doctor;
mod dry;
mod events;
mod follow;
mod generations;
mod hardware;
mod history;
mod interrupt;
mod job;
mod lock;
mod machine;
mod news;
mod nixlog;
mod probe;
mod rebuild;
mod report;
mod restart;
mod run;
mod scratch;
mod source;
#[cfg(test)]
mod stand;
mod store;
mod teller;
mod tui;
mod update;
mod why;
mod work;
mod world;

use std::path::Path;
use std::process::ExitCode;

/// How the program was started: the distribution's id, the tool, and the name for the usage
pub struct Call {
    pub id: String,
    pub tool: String,
    pub name: String,
}

impl Call {
    /// `/run/current-system/sw/bin/strix-update` is the tool `update` of `strix`
    fn parse(program: &str) -> Option<Call> {
        let name = Path::new(program).file_name()?.to_str()?;
        let (id, tool) = name.rsplit_once('-')?;
        if id.is_empty() {
            return None;
        }
        Some(Call {
            id: id.to_string(),
            tool: tool.to_string(),
            name: name.to_string(),
        })
    }
}

/// A tool that stops early: the exit code, and what to say (nothing when it was said already)
pub struct Failure {
    pub code: u8,
    pub message: String,
}

impl Failure {
    pub fn new(code: u8, message: impl Into<String>) -> Failure {
        Failure {
            code,
            message: message.into(),
        }
    }

    /// Stops with `code` and says nothing more
    pub fn quiet(code: u8) -> Failure {
        Failure::new(code, "")
    }
}

impl From<String> for Failure {
    fn from(message: String) -> Failure {
        Failure::new(1, message)
    }
}

impl From<std::io::Error> for Failure {
    fn from(error: std::io::Error) -> Failure {
        Failure::new(1, error.to_string())
    }
}

/// The exit code of a tool that ran to its end, or why it stopped
pub type Outcome = Result<u8, Failure>;

/// Wrong arguments: the usage on stderr, and the exit code for it
pub fn wrong_call(call: &Call, arguments: &str) -> Outcome {
    eprintln!("Usage: {} {arguments}", call.name);
    Ok(64)
}

/// `--help`: the usage on stdout
pub fn help(call: &Call, arguments: &str) -> Outcome {
    println!("Usage: {} {arguments}", call.name);
    Ok(0)
}

fn main() -> ExitCode {
    let mut args = std::env::args();
    let program = args.next().unwrap_or_default();
    let args: Vec<String> = args.collect();
    let Some(call) = Call::parse(&program) else {
        eprintln!(
            "{program}: started under a name that is not <id>-rebuild, <id>-update, <id>-apps, <id>-store, <id>-generations, <id>-doctor, <id>-backup or <id>-hardware"
        );
        return ExitCode::from(64);
    };
    let outcome = match call.tool.as_str() {
        // Every tool that runs as a service is asked this when its job is over
        _ if args == ["--ended"] => teller::ended(),
        "rebuild" => rebuild::run(&call, &args),
        "update" => update::run(&call, &args),
        "apps" => apps::run(&call, &args),
        "store" => store::run(&call, &args),
        "generations" => generations::run(&call, &args),
        "doctor" => doctor::run(&call, &args),
        "backup" => backup::run(&call, &args),
        "hardware" => hardware::run(&call, &args),
        _ => {
            eprintln!("{program}: no such tool");
            return ExitCode::from(64);
        }
    };
    match outcome {
        Ok(code) => ExitCode::from(code),
        Err(failure) => {
            if !failure.message.is_empty() {
                eprintln!("{}", failure.message);
            }
            ExitCode::from(failure.code)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_name_says_the_distribution_and_the_tool() {
        let call = Call::parse("/nix/store/x-strix-update/bin/strix-update").unwrap();
        assert_eq!((call.id.as_str(), call.tool.as_str()), ("strix", "update"));
        assert_eq!(call.name, "strix-update");
        let call = Call::parse("my-distro-apps").unwrap();
        assert_eq!(
            (call.id.as_str(), call.tool.as_str()),
            ("my-distro", "apps")
        );
        assert!(Call::parse("tools").is_none());
        assert!(Call::parse("-update").is_none());
    }
}
