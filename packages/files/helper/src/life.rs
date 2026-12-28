//! How long this program lives. The window ends it with a kill that cannot be caught, so there are two of it: one in front
//! that the window knows, and the one behind it that does the work and sees by the closed pipe that the window has gone.
//! What it has begun by then it brings to its end, says so on the desktop, and ends. Told to stop (the end of the session,
//! a kill by hand) it takes away what is not whole and ends at once.

use crate::{half, names::from_text};
use serde_json::{Value, json};
use std::{
    io::{self, Read, Write},
    os::fd::IntoRawFd,
    path::Path,
    process::{Command, Stdio},
    sync::{
        Condvar, Mutex,
        atomic::{AtomicBool, AtomicI32, Ordering},
    },
    thread,
    time::Duration,
};

/// The work that is under way
static OPEN: (Mutex<usize>, Condvar) = (Mutex::new(0), Condvar::new());
static ALONE: AtomicBool = AtomicBool::new(false);
static ENDING: AtomicBool = AtomicBool::new(false);
static BEHIND: AtomicI32 = AtomicI32::new(0);
/// The end of a pipe the word to stop is written into
static WORD: AtomicI32 = AtomicI32::new(-1);

/// It was told to stop
pub fn ending() -> bool {
    ENDING.load(Ordering::SeqCst)
}

/// Tells the window something, in one line. False where there is no window any more
pub fn say(value: &Value) -> bool {
    if ALONE.load(Ordering::SeqCst) {
        return false;
    }
    let mut out = io::stdout().lock();
    let heard = writeln!(out, "{value}").and_then(|()| out.flush()).is_ok();
    if !heard {
        ALONE.store(true, Ordering::SeqCst);
    }
    heard
}

/// What changes something on the drive. The rest is of no use to anyone once the window has gone
const WORK: [&str; 12] = [
    "mkdir", "touch", "rename", "copy", "move", "back", "paste", "unpack", "pack", "trash",
    "restore", "erase",
];

/// Counts as work that is under way for as long as it is held
pub struct Work;

impl Work {
    pub fn of(ask: &Value) -> Option<Self> {
        ask["do"].as_str().filter(|d| WORK.contains(d)).map(|_| {
            *OPEN.0.lock().unwrap() += 1;
            Self
        })
    }
}

impl Drop for Work {
    fn drop(&mut self) {
        *OPEN.0.lock().unwrap() -= 1;
        OPEN.1.notify_all();
    }
}

/// The window has gone: what is under way is brought to its end
pub fn finish() {
    ALONE.store(true, Ordering::SeqCst);
    let open = OPEN.1.wait_while(OPEN.0.lock().unwrap(), |n| *n > 0);
    drop(open);
}

/// The signals that say stop
fn stops() -> libc::sigset_t {
    // SAFETY: the set is filled by the first call before anything reads it
    unsafe {
        let mut set = std::mem::zeroed();
        libc::sigemptyset(&raw mut set);
        for signal in [libc::SIGTERM, libc::SIGINT, libc::SIGHUP] {
            libc::sigaddset(&raw mut set, signal);
        }
        set
    }
}

extern "C" fn pass_on(signal: libc::c_int) {
    // SAFETY: `kill` may be called where a signal is answered; the number is that of the own child
    unsafe { libc::kill(BEHIND.load(Ordering::SeqCst), signal) };
}

/// Only the one behind comes back from here. It has to be called before there is a second thread
pub fn split() {
    let set = stops();
    // SAFETY: there is only one thread yet, so the child is a whole program. In front nothing is called but the system
    unsafe {
        // Held back until somebody hears them (`guard`), or passes them on
        libc::pthread_sigmask(libc::SIG_BLOCK, &raw const set, std::ptr::null_mut());
        let child = libc::fork();
        if child == 0 {
            // Without a terminal no program it starts can ask on one and wait there for ever
            libc::setsid();
        }
        if child <= 0 {
            return;
        }
        BEHIND.store(child, Ordering::SeqCst);
        let answer = pass_on as extern "C" fn(libc::c_int) as libc::sighandler_t;
        for signal in [libc::SIGTERM, libc::SIGINT, libc::SIGHUP] {
            libc::signal(signal, answer);
        }
        libc::pthread_sigmask(libc::SIG_UNBLOCK, &raw const set, std::ptr::null_mut());
        // The pipes belong to the one behind
        libc::close(0);
        libc::close(1);
        let mut how = 0;
        while libc::waitpid(child, &raw mut how, 0) < 0 {
            if io::Error::last_os_error().raw_os_error() != Some(libc::EINTR) {
                break;
            }
        }
        libc::_exit(if libc::WIFEXITED(how) {
            libc::WEXITSTATUS(how)
        } else {
            1
        });
    }
}

extern "C" fn heard(_: libc::c_int) {
    // SAFETY: `write` may be called where a signal is answered; what it says of an error is not for the one it interrupts
    unsafe {
        let error = libc::__errno_location();
        let before = *error;
        libc::write(WORD.load(Ordering::SeqCst), [0_u8].as_ptr().cast(), 1);
        *error = before;
    }
}

/// Waits for the word to stop, then lets whoever writes clean up after itself. The signals are answered and not held back:
/// that would go over to every program that is started here, and `timeout` could end none of them any more
pub fn guard() -> io::Result<()> {
    let set = stops();
    let (mut word, end) = io::pipe()?;
    WORD.store(end.into_raw_fd(), Ordering::SeqCst);
    // SAFETY: the answer only writes into the pipe, which stays open for as long as this program lives
    unsafe {
        let answer = heard as extern "C" fn(libc::c_int) as libc::sighandler_t;
        for signal in [libc::SIGTERM, libc::SIGINT, libc::SIGHUP] {
            libc::signal(signal, answer);
        }
        libc::pthread_sigmask(libc::SIG_UNBLOCK, &raw const set, std::ptr::null_mut());
    }
    thread::spawn(move || {
        if word.read_exact(&mut [0]).is_err() {
            return;
        }
        ENDING.store(true, Ordering::SeqCst);
        let open = OPEN.0.lock().unwrap();
        let open = OPEN
            .1
            .wait_timeout_while(open, Duration::from_secs(3), |n| *n > 0);
        drop(open);
        half::sweep();
        std::process::exit(0);
    });
    Ok(())
}

fn last(path: &Value) -> String {
    let path = from_text(path.as_str().unwrap_or_default());
    let name = path.file_name().map(|n| n.to_string_lossy().into_owned());
    if path == crate::home() {
        "Home".to_owned()
    } else {
        name.unwrap_or_else(|| "This PC".to_owned())
    }
}

/// What the desktop is told of work that ended without the window, a title and a line. Of what is quick only when it failed
pub fn news(ask: &Value, got: &Result<Value, String>) -> Option<(String, String)> {
    let what = ask["do"].as_str().unwrap_or_default();
    let null = Value::Null;
    let (done, error) = match got {
        Ok(value) => (value, value["error"].as_str()),
        Err(text) => (&null, Some(text.as_str())),
    };
    let went: Vec<&Value> = match what {
        "copy" => done["made"].as_array().into_iter().flatten().collect(),
        "move" => done["done"]
            .as_array()
            .into_iter()
            .flatten()
            .map(|d| &d["to"])
            .collect(),
        "pack" | "unpack" if done.is_string() => vec![done],
        _ => Vec::new(),
    };
    if let Some(error) = error {
        let word = match what {
            "copy" => "copied",
            "move" => "moved",
            "pack" => "packed",
            "unpack" => "unpacked",
            _ => return Some(("Files could not do that".to_owned(), format!("{error}."))),
        };
        let some = if went.is_empty() {
            "Nothing"
        } else {
            "Not everything"
        };
        return Some((format!("{some} was {word}"), format!("{error}.")));
    }
    let title = match what {
        "copy" => format!("Copied to {}", last(&ask["path"])),
        "move" => format!("Moved to {}", last(&ask["path"])),
        "pack" => "Packed".to_owned(),
        "unpack" => "Unpacked".to_owned(),
        "back" => return Some(("Moved back".to_owned(), String::new())),
        _ => return None,
    };
    let things = match went[..] {
        [] => return None,
        [one] => last(one),
        _ => format!("{} things", went.len()),
    };
    let note = done["note"].as_str().map(|n| format!("{things}. {n}."));
    Some((title, note.unwrap_or(things)))
}

/// Says it on the desktop. The words go to gdbus as it reads them: in quotes, as JSON writes them too
pub fn tell(title: &str, line: &str) {
    let plain = |text: &str| {
        text.replace('&', "&amp;")
            .replace('<', "&lt;")
            .replace('>', "&gt;")
    };
    let words = [
        "call",
        "--session",
        "--timeout=5",
        "--dest=org.freedesktop.Notifications",
        "--object-path=/org/freedesktop/Notifications",
        "--method=org.freedesktop.Notifications.Notify",
        "\"Files\"",
        "uint32 0",
        "\"strix-files\"",
        &json!(title).to_string(),
        &json!(plain(line)).to_string(),
        "@as []",
        "{\"desktop-entry\": <\"strix-files\">}",
        "int32 -1",
    ];
    let _ = Command::new("gdbus")
        .args(words)
        .current_dir(Path::new("/"))
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
}
