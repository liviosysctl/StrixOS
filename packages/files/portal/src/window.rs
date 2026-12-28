//! The window that asks, a program of its own (`FILES_COMMAND`). It gets its question as a file
//! and leaves the answer in another one before it ends. Without an answer the way it ended says
//! what that means: with 0 nothing was chosen, with anything else the window has failed.
//!
//! Both files are in a folder that only the owner can open and that goes with the window.

use std::ffi::{CString, OsStr, OsString};
use std::fs;
use std::io;
use std::os::unix::ffi::OsStringExt;
use std::os::unix::process::{CommandExt, ExitStatusExt};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, ExitStatus, Stdio};
use std::time::{Duration, Instant};

use crate::ask::Ask;
use crate::{notice, signals};

/// How long a window may take to be on the screen. One that ends with an error before that was never
/// there for anybody.
pub const START: Duration = Duration::from_secs(10);

/// How a window has ended: `Err` says what went wrong
pub type End = Result<(), String>;

/// A window with a question
pub struct Window {
    child: Child,
    place: Place,
}

/// The folder of one question
struct Place(PathBuf);

impl Drop for Place {
    fn drop(&mut self) {
        if let Err(e) = fs::remove_dir_all(&self.0) {
            eprintln!("{}: {e}", self.0.display());
        }
    }
}

impl Place {
    /// A new folder with the mode 0700 in the runtime directory
    fn new(program: &OsStr) -> io::Result<Place> {
        let mut template = Path::new(program).file_name().unwrap_or(program).to_owned();
        template.push(".XXXXXX");
        let template = CString::new(runtime_dir().join(template).into_os_string().into_vec())?;
        let path = template.into_raw();
        // SAFETY: the template is a string of our own that mkdtemp writes in without changing its
        // length, and it is taken back right after
        let (made, path) = unsafe { (libc::mkdtemp(path), CString::from_raw(path)) };
        if made.is_null() {
            return Err(io::Error::last_os_error());
        }
        Ok(Place(PathBuf::from(OsString::from_vec(path.into_bytes()))))
    }

    fn answer(&self) -> PathBuf {
        self.0.join("answer.json")
    }
}

impl Window {
    /// Starts the program with the question
    pub fn open(program: &OsStr, ask: &Ask) -> io::Result<Window> {
        let place = Place::new(program)?;
        let answer = place.answer();
        let answer = answer
            .to_str()
            .ok_or_else(|| io::Error::other("the runtime directory is not UTF-8"))?;
        let request = place.0.join("request.json");
        fs::write(&request, ask.request(answer).to_string())?;

        let mut command = Command::new(program);
        command.arg("--ask").arg(&request).stdin(Stdio::null());
        // A group of its own: when it is closed, everything it started ends with it
        command.process_group(0);
        // SAFETY: both only make calls that are allowed after a fork
        unsafe {
            command.pre_exec(|| {
                signals::pass()?;
                // Nobody would read the answer: the window goes when the service does
                signals::end_with_parent()
            });
        }
        let child = command.spawn()?;
        Ok(Window { child, place })
    }

    /// How it has ended; None as long as it is there
    pub fn ended(&mut self) -> Option<End> {
        ended(&mut self.child)
    }

    /// The number of its group, which is that of the program
    pub fn group(&self) -> libc::pid_t {
        self.child.id().cast_signed()
    }

    /// What it has written; None when there is nothing
    pub fn answer(&self) -> io::Result<Option<Vec<u8>>> {
        match fs::read(self.place.answer()) {
            Ok(answer) => Ok(Some(answer)),
            Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(None),
            Err(e) => Err(e),
        }
    }

    /// Asks it to end, or makes it end
    pub fn close(&self, force: bool) {
        let signal = if force { libc::SIGKILL } else { libc::SIGTERM };
        // SAFETY: the child is not waited for yet, so nobody else can have the number of its group
        unsafe { libc::kill(-self.group(), signal) };
    }
}

/// A window nobody waits for
pub struct Shown {
    child: Child,
    began: Instant,
}

impl Shown {
    /// How it has ended; None as long as it is there. `Err` only when it could not start and the
    /// person does not know.
    pub fn ended(&mut self) -> Option<End> {
        let end = ended(&mut self.child)?;
        let known =
            matches!(self.child.try_wait(), Ok(Some(s)) if s.code() == Some(notice::TOLD.into()));
        Some(if known {
            Ok(())
        } else {
            started(end, self.began)
        })
    }
}

/// The same end, where an error only counts for a window that could not start
pub fn started(end: End, began: Instant) -> End {
    end.or_else(|why| {
        if began.elapsed() < START {
            Err(why)
        } else {
            Ok(())
        }
    })
}

/// Starts the program for something nobody waits for: a session of its own, so that it stays when
/// the service ends. `token` lets it come to the front.
pub fn show<A: AsRef<OsStr>>(program: &OsStr, arguments: &[A], token: &str) -> io::Result<Shown> {
    let mut command = Command::new(program);
    command.args(arguments).stdin(Stdio::null());
    if !token.is_empty() {
        command.env("XDG_ACTIVATION_TOKEN", token);
        command.env("DESKTOP_STARTUP_ID", token);
    }
    // SAFETY: both only make calls that are allowed after a fork
    unsafe {
        command.pre_exec(|| {
            signals::pass()?;
            if libc::setsid() < 0 {
                return Err(io::Error::last_os_error());
            }
            Ok(())
        });
    }
    Ok(Shown {
        child: command.spawn()?,
        began: Instant::now(),
    })
}

/// How a program has ended; None as long as it runs. A status that cannot be read counts as an end:
/// it would never come.
fn ended(child: &mut Child) -> Option<End> {
    match child.try_wait() {
        Ok(status) => status.map(end),
        Err(e) => Some(Err(e.to_string())),
    }
}

/// What a status means. Somebody who tells a window to end has closed it, as with its own button.
pub fn end(status: ExitStatus) -> End {
    let told = [libc::SIGTERM, libc::SIGINT, libc::SIGHUP];
    if status.success() || status.signal().is_some_and(|s| told.contains(&s)) {
        return Ok(());
    }
    Err(format!("the window ended with {status}"))
}

/// `$XDG_RUNTIME_DIR`, else /run/user/<uid>
pub fn runtime_dir() -> PathBuf {
    std::env::var_os("XDG_RUNTIME_DIR")
        .filter(|dir| !dir.is_empty())
        .map(PathBuf::from)
        // SAFETY: getuid has no preconditions and cannot fail
        .unwrap_or_else(|| PathBuf::from(format!("/run/user/{}", unsafe { libc::getuid() })))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_error_later_on_is_no_failed_start() {
        let fault = || Err("fault".to_owned());
        let before = Instant::now().checked_sub(START).unwrap();
        assert_eq!(started(fault(), Instant::now()), fault());
        assert_eq!(started(fault(), before), Ok(()));
        assert_eq!(started(Ok(()), Instant::now()), Ok(()));
    }

    #[test]
    fn only_an_error_is_one() {
        // As wait gives it: the code in the second byte, the signal in the first
        let after = |code: i32, signal: i32| end(ExitStatus::from_raw(code << 8 | signal));
        assert_eq!(after(0, 0), Ok(()));
        for told in [libc::SIGTERM, libc::SIGINT, libc::SIGHUP] {
            assert_eq!(after(0, told), Ok(()), "{told}");
        }
        assert_eq!(
            after(255, 0).unwrap_err(),
            "the window ended with exit status: 255"
        );
        for fault in [libc::SIGSEGV, libc::SIGABRT, libc::SIGKILL] {
            assert!(after(0, fault).is_err(), "{fault}");
        }
    }
}
