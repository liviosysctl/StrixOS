//! <id>-taby: the line between the desktop and the small display on the desk (a board with an ESP32-S3 and the firmware
//! of ../firmware). The shell starts it (Butler.qml) and writes into it what every face of the butler hears, one line at
//! a time; it finds the display at whatever port it is, says that somebody is there once a second, and waits for the
//! display when it is unplugged. It answers with
//!
//!   there   the display listens now: it wants to hear how things stand
//!   gone    it was unplugged
//!   seen    a finger on it has looked at what is new
//!
//! Many boards show themselves with the same number at the port. So the first word is a question, and only what answers as
//! the butler does hears anything else. Only the words of the butler go over, so that no name and no title ever can.

use rustix::event::{PollFd, PollFlags, Timespec, poll};
use rustix::fs::{Mode, OFlags};
use rustix::termios::{self, OptionalActions, QueueSelector};
use std::collections::HashSet;
use std::io::{self, Write};
use std::os::fd::OwnedFd;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

const WORDS: [&str; 12] = [
    "mood", "bring", "band", "seen", "progress", "left", "loud", "hour", "still", "arrive",
    "leave", "accent",
];
/// He sleeps after ten seconds without a word
const BEATS: Duration = Duration::from_secs(1);
const ANSWERS: Duration = Duration::from_millis(1500);

/// A line of the butler, or nothing: words, numbers and spaces, short
fn passes(line: &str) -> Option<&str> {
    let line = line.trim();
    let word = line.split(' ').next()?;
    let plain = line.len() <= 48
        && line.bytes().all(|b| {
            b.is_ascii_lowercase() || b.is_ascii_digit() || b == b' ' || b == b'.' || b == b'-'
        });
    (plain && WORDS.contains(&word)).then_some(line)
}

/// Bytes come in as they like, lines go out
#[derive(Default)]
struct Lines(Vec<u8>);
impl Lines {
    fn take(&mut self, bytes: &[u8]) -> Vec<String> {
        self.0.extend_from_slice(bytes);
        let mut lines = Vec::new();
        while let Some(end) = self.0.iter().position(|b| *b == b'\n') {
            let line: Vec<u8> = self.0.drain(..=end).collect();
            lines.push(String::from_utf8_lossy(&line).trim().to_owned());
        }
        if self.0.len() > 4096 {
            self.0.clear();
        }
        lines
    }
}

/// The ports a board of this kind stands at
fn ports(sys: &Path) -> Vec<PathBuf> {
    let Ok(all) = sys.read_dir() else {
        return Vec::new();
    };
    let is = |tty: &Path, file: &str, value: &str| {
        std::fs::read_to_string(tty.join("device/..").join(file)).is_ok_and(|v| v.trim() == value)
    };
    let mut found: Vec<PathBuf> = all
        .flatten()
        .filter(|tty| tty.file_name().to_string_lossy().starts_with("ttyACM"))
        .filter(|tty| is(&tty.path(), "idVendor", "303a") && is(&tty.path(), "idProduct", "1001"))
        .map(|tty| Path::new("/dev").join(tty.file_name()))
        .collect();
    found.sort();
    found
}

struct Port {
    file: OwnedFd,
    lines: Lines,
}
impl Port {
    fn open(path: &Path) -> io::Result<Port> {
        let file = rustix::fs::open(
            path,
            OFlags::RDWR | OFlags::NOCTTY | OFlags::NONBLOCK | OFlags::CLOEXEC,
            Mode::empty(),
        )?;
        // Nobody else speaks meanwhile, and nothing that comes is sent back
        termios::ioctl_tiocexcl(&file)?;
        let mut how = termios::tcgetattr(&file)?;
        how.make_raw();
        termios::tcsetattr(&file, OptionalActions::Now, &how)?;
        termios::tcflush(&file, QueueSelector::IOFlush)?;
        Ok(Port {
            file,
            lines: Lines::default(),
        })
    }
    /// What does not go out at once is not said: it is old a moment later
    fn say(&self, line: &str) -> io::Result<()> {
        match rustix::io::write(&self.file, format!("{line}\n").as_bytes()) {
            Ok(_) | Err(rustix::io::Errno::AGAIN) => Ok(()),
            Err(e) => Err(e.into()),
        }
    }
    fn hear(&mut self) -> io::Result<Vec<String>> {
        let mut bytes = [0; 512];
        match rustix::io::read(&self.file, &mut bytes) {
            Ok(0) => Err(io::ErrorKind::UnexpectedEof.into()),
            Ok(n) => Ok(self.lines.take(&bytes[..n])),
            Err(rustix::io::Errno::AGAIN) => Ok(Vec::new()),
            Err(e) => Err(e.into()),
        }
    }
}

fn tell(word: &str) {
    let mut out = io::stdout().lock();
    if writeln!(out, "{word}").and_then(|()| out.flush()).is_err() {
        std::process::exit(0);
    }
}

fn main() {
    let sys = Path::new("/sys/class/tty");
    let (mut port, mut there): (Option<(PathBuf, Port)>, bool) = (None, false);
    let (mut asked, mut looked, mut said) = (None::<Instant>, None::<Instant>, Instant::now());
    let mut foreign: HashSet<PathBuf> = HashSet::new();
    let (stdin, mut heard) = (io::stdin(), Lines::default());
    loop {
        if port.is_none() && looked.is_none_or(|at| at.elapsed() >= BEATS) {
            looked = Some(Instant::now());
            let found = ports(sys);
            // What was unplugged may be something else when it comes back
            foreign.retain(|path| found.contains(path));
            for path in found
                .into_iter()
                .filter(|path| !foreign.contains(path))
                .collect::<Vec<_>>()
            {
                if let Ok(opened) = Port::open(&path)
                    && opened.say("\nwho").is_ok()
                {
                    (port, asked, there) = (Some((path, opened)), Some(Instant::now()), false);
                    break;
                }
            }
        }
        let mut lost = false;
        if let Some((path, open)) = &port {
            if there && said.elapsed() >= BEATS {
                lost = open.say("here").is_err();
                said = Instant::now();
            } else if !there && asked.is_some_and(|at| at.elapsed() >= ANSWERS) {
                foreign.insert(path.clone());
                lost = true;
            }
        }

        let wait = Timespec {
            tv_sec: 0,
            tv_nsec: 250_000_000,
        };
        let mut ready = vec![PollFd::new(&stdin, PollFlags::IN)];
        if let Some((_, open)) = &port {
            ready.push(PollFd::new(&open.file, PollFlags::IN));
        }
        if poll(&mut ready, Some(&wait)).is_err() {
            continue;
        }
        let (words, answers) = (
            !ready[0].revents().is_empty(),
            ready.get(1).is_some_and(|p| !p.revents().is_empty()),
        );
        drop(ready);

        if words {
            let mut bytes = [0; 4096];
            let Ok(n) = rustix::io::read(&stdin, &mut bytes) else {
                return;
            };
            // The shell is gone: the display falls asleep by itself
            if n == 0 {
                return;
            }
            for line in heard.take(&bytes[..n]) {
                if let (Some((_, open)), true, Some(line)) = (&port, there, passes(&line)) {
                    lost |= open.say(line).is_err();
                    said = Instant::now();
                }
            }
        }
        if answers && let Some((_, open)) = &mut port {
            match open.hear() {
                Err(_) => lost = true,
                Ok(lines) => {
                    for line in lines {
                        if !there && line.starts_with("strix-desk ") {
                            there = true;
                            tell("there");
                        } else if there && line == "seen" {
                            tell("seen");
                        } else if there && !line.is_empty() {
                            // It speaks only when something is wrong
                            eprintln!("the display: {line}");
                        }
                    }
                }
            }
        }
        if lost {
            port = None;
            if std::mem::take(&mut there) {
                tell("gone");
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_words_of_the_butler_pass() {
        for line in [
            "mood thinking",
            "band red gold cream",
            "band",
            "progress -1.000",
            "bring letter 3",
            " still yes\r",
        ] {
            assert_eq!(passes(line), Some(line.trim()));
        }
        for line in [
            "",
            "who",
            "tap 3 4",
            "mood Somebody",
            "Rent 1200",
            "mood rest; reset",
            "hello there",
            &"mood ".repeat(20),
        ] {
            assert_eq!(passes(line), None, "{line}");
        }
    }
    #[test]
    fn lines_are_put_together() {
        let mut lines = Lines::default();
        assert!(lines.take(b"strix-").is_empty());
        assert_eq!(
            lines.take(b"desk 0.1\r\nseen\nse"),
            ["strix-desk 0.1", "seen"]
        );
        assert_eq!(lines.take(b"en\n"), ["seen"]);
        lines.take(&[b'x'; 5000]);
        assert_eq!(lines.take(b"\n"), [""]);
    }
    #[test]
    fn no_board_is_no_port() {
        assert!(ports(Path::new("/nonexistent")).is_empty());
    }
}
