//! A program that may take long and gets a file somebody sent: it can be stopped, it cannot ask anybody anything, and it
//! takes neither the whole memory nor the whole drive, however much there is in a small file.

use crate::{change::stopped, places::room};
use std::{
    ffi::OsString,
    fs::File,
    io::{Read, Write},
    os::unix::process::CommandExt,
    path::Path,
    process::{Child, Command, Stdio},
    sync::{Arc, Mutex},
    thread,
    time::{Duration, Instant},
};

/// What it reads
pub enum Input<'a> {
    File(File),
    /// The answer to its first question. Empty: there is none
    Password(&'a str),
}

pub enum Trouble {
    Stopped,
    /// The drive would have become full
    Full,
    /// It asked for a password and had none, or once more after it had got one
    Asked,
    /// It ended by itself: with this number, and these words
    Failed {
        code: Option<i32>,
        words: String,
        /// The password it got was taken at least once
        given: bool,
    },
}

/// The words bsdtar asks with. It would ask ten thousand times
const QUESTION: &str = "Enter passphrase:";

/// More than any archive needs that is meant well
const MEMORY: libc::rlim_t = 4 << 30;

pub fn command(program: &str, args: &[OsString]) -> Command {
    let mut command = Command::new(program);
    command.args(args).env("LC_ALL", "C.UTF-8");
    // SAFETY: between the two processes only two calls of the system are made, both allowed there
    unsafe {
        command.pre_exec(|| {
            // Without a terminal it asks where it reads, and nobody has to sit in front of it
            libc::setsid();
            let most = libc::rlimit {
                rlim_cur: MEMORY,
                rlim_max: MEMORY,
            };
            libc::setrlimit(libc::RLIMIT_AS, &raw const most);
            Ok(())
        });
    }
    command
}

/// The words of a program as they come; the first ones count, a flood of more is let go
fn listen(child: &mut Child) -> (Arc<Mutex<Vec<u8>>>, thread::JoinHandle<()>) {
    let held = Arc::new(Mutex::new(Vec::new()));
    let (errors, own) = (child.stderr.take(), held.clone());
    let reader = thread::spawn(move || {
        let Some(mut errors) = errors else { return };
        let mut piece = [0; 4096];
        while let Ok(many) = errors.read(&mut piece) {
            if many == 0 {
                break;
            }
            let mut held = own.lock().unwrap();
            if held.len() < 40_000 {
                held.extend_from_slice(&piece[..many]);
            }
        }
    });
    (held, reader)
}

/// Runs it to its end. It writes to `out`, or into `folder` by itself; that is where the drive must not become full
pub fn run(
    mut command: Command,
    input: Input,
    out: Option<File>,
    folder: &Path,
    job: &str,
) -> Result<(), Trouble> {
    let password = match input {
        Input::File(file) => {
            command.stdin(file);
            ""
        }
        Input::Password("") => {
            command.stdin(Stdio::null());
            ""
        }
        Input::Password(word) => {
            command.stdin(Stdio::piped());
            word
        }
    };
    command
        .stdout(out.map_or_else(Stdio::null, Stdio::from))
        .stderr(Stdio::piped());
    let mut child = command.spawn().map_err(|e| Trouble::Failed {
        code: None,
        words: format!(
            "{} could not be started: {e}",
            command.get_program().to_string_lossy()
        ),
        given: false,
    })?;
    if let Some(mut to) = child.stdin.take() {
        // One that asks nothing does not read it either. After this its input is at the end
        let _ = to.write_all(format!("{password}\n").as_bytes());
    }
    let (held, reader) = listen(&mut child);
    let asked = || {
        let held = held.lock().unwrap();
        let times = String::from_utf8_lossy(&held).matches(QUESTION).count();
        times > usize::from(!password.is_empty())
    };
    let free = || room(folder).filter(|r| r.1 > 0).map(|r| r.0);
    // Something is left for everything else that writes there
    let least = free().map_or(0, |now| (now / 10).min(2 << 30));
    let full = || free().is_some_and(|now| now < least);
    let mut looked = Instant::now();
    let trouble = loop {
        match child.try_wait() {
            Ok(Some(status)) => {
                let _ = reader.join();
                if status.success() {
                    return Ok(());
                }
                // It may have been faster than the looks at it
                if asked() {
                    return Err(Trouble::Asked);
                }
                if full() {
                    return Err(Trouble::Full);
                }
                let words = String::from_utf8_lossy(&held.lock().unwrap()).into_owned();
                return Err(Trouble::Failed {
                    code: status.code(),
                    given: !password.is_empty() && words.contains(QUESTION),
                    words: words.replace(QUESTION, ""),
                });
            }
            Ok(None) => {}
            Err(e) => {
                break Trouble::Failed {
                    code: None,
                    words: e.to_string(),
                    given: false,
                };
            }
        }
        if stopped(job) {
            break Trouble::Stopped;
        }
        if asked() {
            break Trouble::Asked;
        }
        if looked.elapsed() > Duration::from_millis(100) {
            looked = Instant::now();
            if full() {
                break Trouble::Full;
            }
        }
        thread::sleep(Duration::from_millis(15));
    };
    let _ = child.kill();
    let _ = child.wait();
    Err(trouble)
}
