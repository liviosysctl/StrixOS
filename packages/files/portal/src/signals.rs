//! The signals this program waits for beside the bus: a window has ended, or the service is to
//! end. They come through a file descriptor, so that one wait covers everything.

use std::io;
use std::mem::{self, MaybeUninit};
use std::os::fd::{AsRawFd, FromRawFd, OwnedFd, RawFd};
use std::ptr;

pub struct Signals(OwnedFd);

impl Signals {
    /// From here on the signals only arrive in the descriptor. Programs started later inherit
    /// that and need `pass`.
    pub fn new() -> io::Result<Signals> {
        // SAFETY: the set is initialised before its use, and the descriptor is new and ours
        unsafe {
            let mut set = MaybeUninit::<libc::sigset_t>::uninit();
            libc::sigemptyset(set.as_mut_ptr());
            for signal in [libc::SIGCHLD, libc::SIGTERM, libc::SIGINT] {
                libc::sigaddset(set.as_mut_ptr(), signal);
            }
            if libc::sigprocmask(libc::SIG_BLOCK, set.as_ptr(), ptr::null_mut()) != 0 {
                return Err(io::Error::last_os_error());
            }
            let fd = libc::signalfd(-1, set.as_ptr(), libc::SFD_CLOEXEC | libc::SFD_NONBLOCK);
            if fd < 0 {
                return Err(io::Error::last_os_error());
            }
            Ok(Signals(OwnedFd::from_raw_fd(fd)))
        }
    }

    pub fn fd(&self) -> RawFd {
        self.0.as_raw_fd()
    }

    /// Takes what has arrived; true when the service is to end
    pub fn take(&self) -> bool {
        let mut end = false;
        loop {
            let mut info = MaybeUninit::<libc::signalfd_siginfo>::uninit();
            let size = mem::size_of_val(&info);
            // SAFETY: the place has the size that is given, and is only read when it was filled
            unsafe {
                let got = libc::read(self.fd(), info.as_mut_ptr().cast(), size);
                if usize::try_from(got) != Ok(size) {
                    return end;
                }
                end |= info.assume_init().ssi_signo != libc::SIGCHLD.cast_unsigned();
            }
        }
    }
}

/// Lets a new program have its signals again; for the moment between fork and exec
pub fn pass() -> io::Result<()> {
    // SAFETY: only calls that are allowed after a fork, on a set of our own
    unsafe {
        let mut set = MaybeUninit::<libc::sigset_t>::uninit();
        libc::sigemptyset(set.as_mut_ptr());
        if libc::sigprocmask(libc::SIG_SETMASK, set.as_ptr(), ptr::null_mut()) != 0 {
            return Err(io::Error::last_os_error());
        }
    }
    Ok(())
}

/// Lets a new program end when the one that started it does; for the moment between fork and exec
pub fn end_with_parent() -> io::Result<()> {
    // SAFETY: a call that is allowed after a fork
    match unsafe { libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGTERM) } {
        0 => Ok(()),
        _ => Err(io::Error::last_os_error()),
    }
}
