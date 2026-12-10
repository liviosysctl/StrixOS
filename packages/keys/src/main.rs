//! The keys of a person and of a machine, in one place (Settings › Keys).
//!
//! A person's keys live in the keyring, the Secret Service that oo7-daemon offers and that opens
//! with the login: tokens an app asks for by name, and the passphrases of SSH keys, which the
//! agent gets after the login. A machine's keys are for root only: each one encrypted with
//! systemd-creds under /var/lib/<id>/keys, and what Nix needs of them written for root.
//! Settings shows both after the password: pkexec starts the machine's side as root.
//!
//!   <id>-keys list                 the person's keys and SSH keys, as JSON
//!   <id>-keys get NAME             a key of the person, for an app that asks by name
//!   <id>-keys set NAME [NOTE]      keep a key of the person; the value comes on stdin
//!   <id>-keys delete NAME          forget a key of the person
//!   <id>-keys ssh new NAME         a new SSH key whose passphrase the keyring keeps
//!   <id>-keys ssh keep NAME        keep the passphrase of a key there is (stdin)
//!   <id>-keys ssh delete NAME      delete an SSH key and its passphrase
//!   <id>-keys ssh load             give the agent every key the keyring has a passphrase for
//!   <id>-keys machine              as root: Settings speaks JSON lines on stdin and stdout
//!   <id>-keys machine export       as root: write the tokens Nix uses
//!
//! Started by ssh-keygen or ssh-add as their askpass (KEYS_ASKPASS names the key), it prints
//! that key's passphrase.

mod keyring;
mod machine;
mod name;
mod nix;
mod session;
mod ssh;

use std::io::Read;
use std::process::ExitCode;

/// The distribution's id: the program, its folders and the attributes in the keyring carry it
pub const ID: &str = match option_env!("KEYS_ID") {
    Some(id) => id,
    None => "strix",
};

pub type Result<T> = std::result::Result<T, String>;

fn main() -> ExitCode {
    if let Ok(name) = std::env::var(ssh::ASKPASS) {
        return finish(ssh::askpass(&name));
    }
    let args: Vec<String> = std::env::args().skip(1).collect();
    let args: Vec<&str> = args.iter().map(String::as_str).collect();
    finish(run(&args))
}

fn run(args: &[&str]) -> Result<()> {
    match args {
        ["list"] => keyring::list(),
        ["get", key] => keyring::get(key),
        ["set", key] => keyring::set(key, "", &stdin()?),
        ["set", key, note] => keyring::set(key, note, &stdin()?),
        ["delete", key] => keyring::delete(key),
        ["ssh", "new", key] => ssh::new(key),
        ["ssh", "keep", key] => ssh::keep(key, &stdin()?),
        ["ssh", "delete", key] => ssh::delete(key),
        ["ssh", "load"] => ssh::load(),
        ["machine"] => session::run(),
        ["machine", "export"] => nix::export(),
        _ => Err(usage()),
    }
}

fn usage() -> String {
    format!(
        "Usage: {ID}-keys list | get NAME | set NAME [NOTE] | delete NAME
       {ID}-keys ssh new NAME | ssh keep NAME | ssh delete NAME | ssh load
       {ID}-keys machine | machine export
A value or a passphrase comes on stdin, never as an argument."
    )
}

/// A value on stdin, without the line break a terminal or `echo` adds
fn stdin() -> Result<String> {
    let mut text = String::new();
    std::io::stdin()
        .read_to_string(&mut text)
        .map_err(|e| format!("cannot read stdin: {e}"))?;
    let text = text.trim_end_matches(['\n', '\r']).to_string();
    if text.is_empty() {
        return Err("Nothing came on stdin.".into());
    }
    Ok(text)
}

fn finish(result: Result<()>) -> ExitCode {
    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(message) => {
            eprintln!("{ID}-keys: {message}");
            ExitCode::FAILURE
        }
    }
}
