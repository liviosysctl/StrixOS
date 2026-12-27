//! `<id>-lab`, the desktop's end of the homelab: the one program here that is signed in to it.
//!
//!   <id>-lab                        who is signed in, and the open bills
//!   <id>-lab serve                  the user service
//!   <id>-lab serve --trial KEY      a trial of it: the key lies in the file KEY instead of the
//!                                   keyring, and nobody asks the machine whether it sleeps
//!   <id>-lab sign-in | sign-out
//!   <id>-lab documents [new|bills|look] [WORDS...]
//!   <id>-lab document ID
//!   <id>-lab paid ID | unpaid ID
//!   <id>-lab watch                  what the service tells the windows, a line each
//!
//! Which homelab it is stands in ~/.config/<id>/lab.toml (config.rs).

mod command;
mod config;
mod elsewhere;
mod keyring;
mod machine;
mod paths;
mod serve;
mod words;

use std::path::PathBuf;
use std::process::ExitCode;

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let args: Vec<&str> = args.iter().map(String::as_str).collect();
    let done = match args[..] {
        [] | ["status"] => command::status(),
        ["serve"] => serve::run(keyring::Keyring::new()),
        ["serve", "--trial", key] => serve::run(keyring::Keyring::trial(PathBuf::from(key))),
        ["sign-in"] => command::sign_in(),
        ["sign-out"] => command::sign_out(),
        [
            "documents",
            view @ ("new" | "bills" | "look"),
            ref words @ ..,
        ] => command::documents(view, &words.join(" ")),
        ["documents", ref words @ ..] => command::documents("new", &words.join(" ")),
        ["document", id] => number(id).and_then(command::document),
        ["paid", id] => number(id).and_then(|id| command::paid(id, true)),
        ["unpaid", id] => number(id).and_then(|id| command::paid(id, false)),
        ["watch"] => command::watch(),
        _ => {
            let program = paths::program();
            eprintln!(
                "usage: {program} [status | sign-in | sign-out | documents [new|bills|look] [WORDS...] | document ID | paid ID | unpaid ID | watch]"
            );
            return ExitCode::from(2);
        }
    };
    match done {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("{}: {e}", paths::program());
            ExitCode::FAILURE
        }
    }
}

fn number(id: &str) -> Result<i64, String> {
    id.trim_start_matches('#')
        .parse()
        .map_err(|_| format!("\"{id}\" is not the number of a document"))
}
