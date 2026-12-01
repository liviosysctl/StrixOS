//! Ctrl+C and a stop from systemd: noted, not obeyed at once. The program that runs in front
//! (nix, the rebuild) gets the same signal and ends; the tool then puts back what it changed
//! and ends with 130.

use std::sync::atomic::{AtomicBool, Ordering};

static PENDING: AtomicBool = AtomicBool::new(false);

extern "C" fn note(_signal: libc::c_int) {
    PENDING.store(true, Ordering::Relaxed);
}

/// From here on SIGINT and SIGTERM no longer end the tool by themselves
pub fn watch() {
    let handler = note as extern "C" fn(libc::c_int) as libc::sighandler_t;
    // SAFETY: the handler only stores into an atomic, which is safe inside a signal handler
    unsafe {
        libc::signal(libc::SIGINT, handler);
        libc::signal(libc::SIGTERM, handler);
    }
}

pub fn pending() -> bool {
    PENDING.load(Ordering::Relaxed)
}
