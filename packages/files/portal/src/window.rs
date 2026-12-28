//! The window that asks, a program of its own (`FILES_COMMAND`). It gets its question as a file
//! and leaves the answer in another one before it ends; no answer means nothing was chosen.
//!
//! Both files are in a folder that only the owner can open and that goes with the window.

use std::ffi::{CString, OsStr, OsString};
use std::fs;
use std::io;
use std::os::unix::ffi::OsStringExt;
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};

use crate::ask::Ask;
use crate::signals;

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
                if libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGTERM) != 0 {
                    return Err(io::Error::last_os_error());
                }
                Ok(())
            });
        }
        let child = command.spawn()?;
        Ok(Window { child, place })
    }

    /// True once it has ended
    pub fn ended(&mut self) -> bool {
        ended(&mut self.child)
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
        // SAFETY: the number is that of its group: the child is not waited for yet, so nobody
        // else can have it
        unsafe { libc::kill(-self.child.id().cast_signed(), signal) };
    }
}

/// Starts the program for something nobody waits for: a session of its own, so that it stays when
/// the service ends. `token` lets it come to the front.
pub fn show<A: AsRef<OsStr>>(program: &OsStr, arguments: &[A], token: &str) -> io::Result<Child> {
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
    command.spawn()
}

/// True once a program has ended. A status that cannot be read counts as ended: it would never
/// come.
pub fn ended(child: &mut Child) -> bool {
    !matches!(child.try_wait(), Ok(None))
}

/// `$XDG_RUNTIME_DIR`, else /run/user/<uid>
fn runtime_dir() -> PathBuf {
    std::env::var_os("XDG_RUNTIME_DIR")
        .filter(|dir| !dir.is_empty())
        .map(PathBuf::from)
        // SAFETY: getuid has no preconditions and cannot fail
        .unwrap_or_else(|| PathBuf::from(format!("/run/user/{}", unsafe { libc::getuid() })))
}
