//! Only one rebuild at a time. A caller that already holds the lock (update and apps call
//! rebuild) passes that on through DISTRO_LOCK_HELD.

use crate::Failure;
use crate::machine::{Machine, setting};
use std::fs::{self, File, OpenOptions};
use std::os::fd::AsRawFd;
use std::thread::sleep;
use std::time::Duration;

/// The variable that tells a tool started by another one that the lock is taken
pub const HELD: &str = "DISTRO_LOCK_HELD";

/// How long a tool waits for another rebuild, in seconds
const PATIENCE: u32 = 1800;

/// The lock, held until the program ends. The program it becomes (nixos-rebuild) keeps it too:
/// the file stays open across exec.
pub struct Lock {
    _file: Option<File>,
}

fn try_lock(file: &File) -> bool {
    // SAFETY: the descriptor is open for as long as `file` lives
    unsafe { libc::flock(file.as_raw_fd(), libc::LOCK_EX | libc::LOCK_NB) == 0 }
}

fn open(machine: &Machine) -> Result<File, Failure> {
    if let Some(dir) = machine.lock_file.parent() {
        fs::create_dir_all(dir)?;
    }
    let file = OpenOptions::new()
        .write(true)
        .create(true)
        .truncate(false)
        .open(&machine.lock_file)?;
    // Rust closes its files when the program becomes another one; this one must stay open
    // SAFETY: the descriptor is open, and F_SETFD only changes its own flags
    if unsafe { libc::fcntl(file.as_raw_fd(), libc::F_SETFD, 0) } != 0 {
        return Err(std::io::Error::last_os_error().into());
    }
    Ok(file)
}

/// The lock without waiting for it: `None` while another rebuild runs
pub fn free(machine: &Machine) -> Result<Option<Lock>, Failure> {
    if setting(HELD).is_some() {
        return Ok(Some(Lock { _file: None }));
    }
    let file = open(machine)?;
    Ok(try_lock(&file).then_some(Lock { _file: Some(file) }))
}

pub fn take(machine: &Machine) -> Result<Lock, Failure> {
    if setting(HELD).is_some() {
        return Ok(Lock { _file: None });
    }
    let file = open(machine)?;
    if !try_lock(&file) {
        eprintln!("Waiting for another rebuild to finish...");
        let mut waited = 0;
        while !try_lock(&file) {
            if waited >= PATIENCE {
                return Err(Failure::new(
                    4,
                    "Gave up after 30 minutes of waiting for the other rebuild.",
                ));
            }
            sleep(Duration::from_secs(1));
            waited += 1;
        }
    }
    Ok(Lock { _file: Some(file) })
}
