//! A machine with a fresh root on every boot (Clean Root). Its commands:
//!
//!   wipe-root --device DEV --keep-days N [--link PATH]...
//!                                          in the initrd: a new @root, the old one kept aside
//!   keep-password --user NAME [--dir DIR]  the hash of /etc/shadow kept for the next boot
//!   keep-link --path PATH [--into DIR]     a symbolic link in /etc kept for the next boot
//!   keep-all [--list FILE] [--into DIR]    everything kept, copied into /persist as it is now
//!   lost                                   what the next boot would take

mod all;
mod keep;
mod link;
mod lost;
mod stamp;
mod wipe;

use std::path::Path;
use std::process::ExitCode;

/// What Clean Root keeps, written by the module (PERSIST_LIST is set while building)
const LIST: &str = match option_env!("PERSIST_LIST") {
    Some(list) => list,
    None => "/etc/persist.list",
};

const USAGE: &str = "\
Usage: persist COMMAND [OPTIONS]

  wipe-root --device DEV --keep-days N [--link PATH]...
                                         Make a new root subvolume, keep the last one aside
                                         for N days, put back the kept links (in the initrd)
  keep-password --user NAME [--dir DIR]  Keep the password of NAME from /etc/shadow for the
                                         next boot (dir: /persist/secrets)
  keep-link --path PATH [--into DIR]     Keep a symbolic link of /etc for the next boot
                                         (into: /persist)
  keep-all [--list FILE] [--into DIR]    Copy everything that is kept into /persist as it is
                                         now: before the first boot with Clean Root
  lost                                   List the files the next boot would take";

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let result = match args.first().map(String::as_str) {
        Some("wipe-root") => wipe_root(&args[1..]),
        Some("keep-password") => keep_password(&args[1..]),
        Some("keep-link") => keep_link(&args[1..]),
        Some("keep-all") => keep_all(&args[1..]),
        Some("lost") if args.len() == 1 => lost::run(),
        _ => {
            eprintln!("{USAGE}");
            return ExitCode::from(64);
        }
    };
    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("{e}");
            ExitCode::FAILURE
        }
    }
}

fn wipe_root(args: &[String]) -> Result<(), String> {
    let device = option(args, "--device").ok_or("--device is needed")?;
    let keep_days = option(args, "--keep-days")
        .ok_or("--keep-days is needed")?
        .parse::<u64>()
        .map_err(|e| format!("--keep-days: {e}"))?;
    wipe::run(device, keep_days, &every(args, "--link"))
}

fn keep_password(args: &[String]) -> Result<(), String> {
    let user = option(args, "--user").ok_or("--user is needed")?;
    let dir = option(args, "--dir").unwrap_or("/persist/secrets");
    keep::run(user, dir, "/etc/shadow")
}

fn keep_link(args: &[String]) -> Result<(), String> {
    let path = option(args, "--path").ok_or("--path is needed")?;
    link::run(path, option(args, "--into").unwrap_or("/persist"))
}

fn keep_all(args: &[String]) -> Result<(), String> {
    all::run(
        Path::new(option(args, "--list").unwrap_or(LIST)),
        Path::new("/"),
        Path::new(option(args, "--into").unwrap_or("/persist")),
    )
}

/// The values after every `name`, as in `--link /etc/localtime --link /etc/adjtime`
fn every<'a>(args: &'a [String], name: &str) -> Vec<&'a str> {
    args.windows(2)
        .filter(|pair| pair[0] == name)
        .map(|pair| pair[1].as_str())
        .collect()
}

/// The value after `name`, as in `--device /dev/sda2`
fn option<'a>(args: &'a [String], name: &str) -> Option<&'a str> {
    let at = args.iter().position(|a| a == name)?;
    args.get(at + 1).map(String::as_str)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_an_option() {
        let args: Vec<String> = ["--device", "/dev/vda2", "--keep-days", "30"]
            .map(String::from)
            .to_vec();
        assert_eq!(option(&args, "--device"), Some("/dev/vda2"));
        assert_eq!(option(&args, "--keep-days"), Some("30"));
        assert_eq!(option(&args, "--user"), None);
        assert_eq!(option(&args[..1], "--device"), None);
    }

    #[test]
    fn reads_a_repeated_option() {
        let args: Vec<String> = ["--link", "/etc/a", "--keep-days", "3", "--link", "/etc/b"]
            .map(String::from)
            .to_vec();
        assert_eq!(every(&args, "--link"), ["/etc/a", "/etc/b"]);
        assert!(every(&args, "--device").is_empty());
    }
}
