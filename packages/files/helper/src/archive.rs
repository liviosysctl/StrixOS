//! Archives, through bsdtar, which reads and writes nearly all of them. It refuses by itself to write outside of the
//! folder it is given.

use crate::{
    change::{free_name, name_of, rename_raw, split, stopped},
    names::as_text,
    plain, run_job,
};
use serde_json::{Value, json};
use std::{
    ffi::OsString,
    fs,
    io::{self, BufRead},
    path::{Path, PathBuf},
    process::{Command, Stdio},
};

type Answer = Result<Value, String>;

fn told(error: String) -> String {
    let lower = error.to_lowercase();
    if lower.contains("passphrase") || lower.contains("encrypt") {
        "It has a password".to_owned()
    } else {
        error
    }
}

/// Unpacks into a new folder beside the archive. Where there is only one thing in it, that thing itself lies there
/// afterwards, and not a folder with a folder in it
pub fn unpack(path: &Path, job: &str, password: &str) -> Answer {
    let folder = path.parent().ok_or("That has no folder")?;
    let name = name_of(path)?;
    let into = free_name(folder, split(&name, false).0);
    fs::create_dir(&into).map_err(|e| plain(&e, &into))?;
    let mut args: Vec<OsString> = ["-x", "-k", "--no-same-owner", "--no-same-permissions", "-f"]
        .map(Into::into)
        .to_vec();
    args.extend([path.into(), "-C".into(), (&into).into()]);
    if !password.is_empty() {
        args.extend(["--passphrase".into(), password.into()]);
    }
    if let Err(error) = run_job("bsdtar", &args, job) {
        // The folder was made above, so everything in it came out of the archive
        let _ = fs::remove_dir_all(&into);
        return Err(if stopped(job) {
            "Stopped".to_owned()
        } else {
            told(error)
        });
    }
    let mut held = fs::read_dir(&into).map_err(|e| plain(&e, &into))?.flatten();
    if let (Some(one), None) = (held.next(), held.next()) {
        // The folder may have the very name the thing in it has: it steps aside
        let aside = free_name(folder, &format!(".{}", name_of(&into)?));
        if rename_raw(&into, &aside).is_ok() {
            let place = free_name(folder, &as_text(one.file_name()));
            if rename_raw(&aside.join(one.file_name()), &place).is_ok() {
                // Only an empty folder can go this way
                let _ = fs::remove_dir(&aside);
                return Ok(json!(as_text(place)));
            }
            let _ = rename_raw(&aside, &into);
        }
    }
    Ok(json!(as_text(into)))
}

/// Packs things of one folder. The ending of the name says how: .zip, .tar.zst, .tar.gz, .7z
pub fn pack(from: &[PathBuf], name: &str, job: &str) -> Answer {
    let folder = from
        .first()
        .and_then(|p| p.parent())
        .ok_or("Nothing was chosen")?;
    if name.contains('/')
        || !["zip", "zst", "gz", "xz", "7z"]
            .iter()
            .any(|e| name.ends_with(&format!(".{e}")))
    {
        return Err("The name has to end in .zip, .7z or .tar.zst".to_owned());
    }
    let to = free_name(folder, name);
    // It gets its name only when it is whole
    let part = free_name(folder, &format!(".{}", name_of(&to)?));
    let mut args: Vec<OsString> = ["-a", "-c", "-f"].map(Into::into).to_vec();
    args.extend([(&part).into(), "-C".into(), folder.into()]);
    // "./" before each: a name that begins with - or @ would mean something else to bsdtar
    args.extend(
        from.iter()
            .filter(|p| p.parent() == Some(folder))
            .filter_map(|p| p.file_name())
            .map(|n| {
                let mut own = OsString::from("./");
                own.push(n);
                own
            }),
    );
    let done = run_job("bsdtar", &args, job)
        .and_then(|()| rename_raw(&part, &to).map_err(|e| plain(&e, &to)));
    if let Err(error) = done {
        let _ = fs::remove_file(&part);
        return Err(if stopped(job) {
            "Stopped".to_owned()
        } else {
            error
        });
    }
    Ok(json!(as_text(to)))
}

/// The names in an archive, for a look at it
pub fn inside(path: &Path) -> Answer {
    let mut child = Command::new("bsdtar")
        .arg("-tf")
        .arg(path)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|e| format!("bsdtar could not be started: {e}"))?;
    let mut names = Vec::new();
    if let Some(out) = child.stdout.take() {
        let lines = io::BufReader::new(out).lines().map_while(Result::ok);
        names.extend(
            lines
                .map(|l| l.trim_start_matches("./").to_owned())
                .filter(|l| !l.is_empty())
                .take(301),
        );
    }
    let _ = child.kill();
    let _ = child.wait();
    let whole = names.len() <= 300;
    names.truncate(300);
    Ok(json!({ "names": names, "whole": whole }))
}
