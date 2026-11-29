//! Deploying servers. One program under two names: `<id>-deploy` on the machine that deploys
//! (build, copy, switch, install, unlock, wake) and `<id>-activate` on the server, which switches
//! to a copied system and goes back unless the deploying machine confirms in time. The name it
//! is started by says which and what the distribution is called, so nothing here knows that name.

mod activate;
mod args;
mod deploy;
mod detached;
mod run;
mod state;
mod wake;

use std::path::Path;
use std::process::ExitCode;

/// How the program was started: the distribution's id, the command, and the path it was
/// started by (the detached part of an activation starts it again)
pub struct Call {
    pub id: String,
    pub command: String,
    pub program: String,
}

impl Call {
    /// `/run/current-system/sw/bin/strix-activate` is the command `activate` of `strix`
    fn parse(program: &str) -> Option<Call> {
        let name = Path::new(program).file_name()?.to_str()?;
        let (id, command) = name.rsplit_once('-')?;
        if id.is_empty() {
            return None;
        }
        Some(Call {
            id: id.to_string(),
            command: command.to_string(),
            program: program.to_string(),
        })
    }
}

fn main() -> ExitCode {
    let mut args = std::env::args();
    let program = args.next().unwrap_or_default();
    let args: Vec<String> = args.collect();
    let Some(call) = Call::parse(&program) else {
        eprintln!("{program}: started under a name that is not <id>-deploy or <id>-activate");
        return ExitCode::from(64);
    };
    let result = match call.command.as_str() {
        "deploy" => deploy::run(&call, &args),
        "activate" => activate::run(&call, &args),
        _ => Err(run::Failure::Usage(format!(
            "unknown command {}, the program is <id>-deploy or <id>-activate",
            call.command
        ))),
    };
    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(run::Failure::Usage(text)) => {
            eprintln!("{text}");
            ExitCode::from(64)
        }
        Err(run::Failure::Error(text)) => {
            eprintln!("{}-{}: {text}", call.id, call.command);
            ExitCode::FAILURE
        }
    }
}

#[cfg(test)]
mod tests {
    use super::Call;

    #[test]
    fn the_name_gives_the_id_and_the_command() {
        let call = Call::parse("/run/current-system/sw/bin/strix-activate").unwrap();
        assert_eq!(
            (call.id.as_str(), call.command.as_str()),
            ("strix", "activate")
        );
        let call = Call::parse("my-distro-deploy").unwrap();
        assert_eq!(
            (call.id.as_str(), call.command.as_str()),
            ("my-distro", "deploy")
        );
        assert!(Call::parse("deploy").is_none());
        assert!(Call::parse("-deploy").is_none());
    }
}
