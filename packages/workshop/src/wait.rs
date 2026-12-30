//! What a run waits for: a game that has the machine, and the locks other work on this machine takes as well. And whether
//! it was told to stop.

use crate::{fold::Line, game, place, plan::Step, run::Runner};
use std::{
    fs::{File, OpenOptions, TryLockError},
    sync::atomic::{AtomicBool, Ordering},
    thread,
    time::Duration,
};

static STOP: AtomicBool = AtomicBool::new(false);

extern "C" fn stop(_: libc::c_int) {
    STOP.store(true, Ordering::SeqCst);
}

pub fn stopped() -> bool {
    STOP.load(Ordering::SeqCst)
}

/// From here on a run ends in good order when it is told to
pub fn listen() {
    let handler: extern "C" fn(libc::c_int) = stop;
    for signal in [libc::SIGTERM, libc::SIGINT, libc::SIGHUP] {
        // SAFETY: the handler only sets an atomic
        unsafe { libc::signal(signal, handler as libc::sighandler_t) };
    }
}

/// The lock of a step, for as long as it is kept
pub struct Held(#[allow(dead_code)] Option<File>);

impl Runner {
    /// Until no game is in the way of the machines and the lock is free. The lock holds as long as what comes back;
    /// nothing comes back when it was stopped
    pub fn wait(&mut self, step: &Step) -> Result<Option<Held>, String> {
        let mut said = None;
        loop {
            let mut why = (!step.machines.is_empty() && game::on()).then(|| "game".to_owned());
            if why.is_none() {
                match self.take(step.lock.as_deref())? {
                    Some(held) => {
                        if said.is_some() {
                            self.tell(&Line::Waits {
                                at: place::now(),
                                why: None,
                            });
                        }
                        return Ok(Some(held));
                    }
                    None => why.clone_from(&step.lock),
                }
            }
            if why != said {
                self.tell(&Line::Waits {
                    at: place::now(),
                    why: why.clone(),
                });
                said = why;
            }
            for _ in 0..10 {
                if stopped() {
                    return Ok(None);
                }
                thread::sleep(Duration::from_millis(200));
            }
        }
    }

    /// The lock, or nothing where somebody else has it. `Err` where nobody could ever have it
    fn take(&self, name: Option<&str>) -> Result<Option<Held>, String> {
        let Some(name) = name else {
            return Ok(Some(Held(None)));
        };
        let path = self.locks.join(format!("{name}.lock"));
        let wrong = |e: std::io::Error| format!("the lock {}: {e}", path.display());
        let file = OpenOptions::new().create(true).append(true).open(&path);
        let file = file.map_err(wrong)?;
        match file.try_lock() {
            Ok(()) => Ok(Some(Held(Some(file)))),
            Err(TryLockError::WouldBlock) => Ok(None),
            Err(TryLockError::Error(e)) => Err(wrong(e)),
        }
    }
}
