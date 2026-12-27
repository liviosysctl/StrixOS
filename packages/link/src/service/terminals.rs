//! What works in the terminals, for the question in the evening (evening.rs): their windows close
//! without a question, so what they hold ends with them.
//!
//! - What only shows something never counts, nor does what it started.
//! - An editor always counts: its text may not be saved.
//! - Everything else counts until it has rested for ten minutes, in the background too: it used the
//!   processor, read or wrote files, or its terminal was written to.
//! - What works where this cannot see it is named instead, and nothing waits for it: a program on
//!   another computer behind an open `ssh`, and one of root, whose reading and writing is told to
//!   nobody else.
//!
//! The kernel says how much a program used since it began, not when. So this remembers what it saw
//! and has to look now and then, from a while before the answer is needed. Only read, never touched;
//! what cannot be read is `Seen::Unknown`.

mod host;
#[cfg(test)]
mod tests;

use std::collections::HashMap;
use std::io::ErrorKind;
use std::path::PathBuf;
use std::time::SystemTime;

use crate::evening::{Open, Seen};

/// They show what happens elsewhere, or a text one reads.
const SHOWS: [&str; 18] = [
    "btop",
    "htop",
    "top",
    "atop",
    "nvtop",
    "radeontop",
    "iotop",
    "iftop",
    "nethogs",
    "bandwhich",
    "powertop",
    "less",
    "more",
    "man",
    "journalctl",
    "dmesg",
    "tail",
    "watch",
];
/// They show terminals of their own, in which their programs are found; those count.
const MIRRORS: [&str; 3] = ["tmux: client", "screen", "zellij"];
const EDITORS: [&str; 15] = [
    "vi",
    "vim",
    "nvim",
    "hx",
    "helix",
    "kak",
    "nano",
    "pico",
    "micro",
    "emacs",
    "emacsclient",
    "joe",
    "jed",
    "mcedit",
    "ed",
];
/// The one of the terminal waits for its owner; in a script it is a program like any other.
const SHELLS: [&str; 8] = ["zsh", "bash", "fish", "sh", "dash", "ksh", "nu", "elvish"];
/// They only pass on what the program in them does.
const DOORS: [&str; 3] = ["sudo", "su", "doas"];
/// A service does their work, and nothing of it is seen here: they count as long as they run.
const ELSEWHERE: [&str; 3] = ["nix", "nix-build", "nix-store"];

/// Without a sign of work for this long a program rests, in seconds.
pub const REST: u32 = 600;
/// What a program uses that only waits is far below: an idle Claude 0.4 % of a core, a loop that
/// looks for something every two seconds 0.8 %. In hundredths of a second, 2 % of the time.
const TICKS: u64 = REST as u64 * 2;
/// A quiet copy uses little more of the processor than that, but it reads and writes: 10 kB a second.
const BYTES: u64 = REST as u64 * 10_000;
/// Every few minutes the desktop gets the colours of another plate, and programs that asked for it
/// draw themselves anew. What is written so soon after it is no work.
const NEW_PLATE: u64 = 30;

/// What a look at the terminals found.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Found {
    /// A program works.
    pub works: Seen,
    /// An editor is open.
    pub editor: bool,
    pub open: Open,
}

pub struct Terminals {
    /// Where /proc and /dev are.
    root: PathBuf,
    /// A file that is written with every new plate.
    plate: PathBuf,
    /// By number and beginning: a number is given out again.
    programs: HashMap<(u32, u64), Use>,
    written: HashMap<u32, Written>,
}

/// A line of /proc/PID/stat, as far as it matters.
struct Process {
    pid: u32,
    name: String,
    ended: bool,
    parent: u32,
    session: u32,
    /// N of /dev/pts/N.
    terminal: Option<u32>,
    /// With what it started and waited for, in hundredths of a second.
    ticks: u64,
    /// In hundredths of a second since the machine started.
    began: u64,
}

struct Use {
    /// By the clock of `look`; before it for one that is older.
    began: i64,
    ticks: Meter,
    bytes: Meter,
}

/// A number that grows with the work of a program, and when it last grew by enough to be work.
struct Meter {
    mark: u64,
    at: i64,
    /// `None`: it did a lot, nobody knows when.
    last: Option<i64>,
}

struct Written {
    time: SystemTime,
    /// When it was looked at first.
    since: i64,
    last: Option<i64>,
}

/// What a process in a terminal is.
enum Kind {
    Nothing,
    Editor,
    Program,
    /// To another computer.
    Connection,
}

/// Whether the last sign of work is less than ten minutes old.
fn at_work(last: Option<i64>, now: i64) -> Seen {
    last.map_or(Seen::Unknown, |last| {
        (now.saturating_sub(last) < REST.into()).into()
    })
}

impl Meter {
    fn new(value: u64, enough: u64, began: i64, now: i64) -> Self {
        let rest = i64::from(REST);
        let last = if value < enough {
            Some(now - rest)
        } else {
            // all of it was in the last ten minutes
            (now - began < rest).then_some(now)
        };
        Self {
            mark: value,
            at: now,
            last,
        }
    }

    fn is(&mut self, value: u64, enough: u64, now: i64) {
        if value >= self.mark.saturating_add(enough) {
            self.last = Some(now);
        } else if now - self.at >= REST.into() {
            // little in all this time
            self.last = self.last.or(Some(self.at));
        } else {
            // what a thread copied goes with it
            self.mark = self.mark.min(value);
            return;
        }
        (self.mark, self.at) = (value, now);
    }
}

impl Process {
    /// `2695 (vim) S 2281 2695 2281 34817 ...`: the name may hold anything, also `) `.
    fn read(stat: &str) -> Option<Self> {
        let (head, rest) = stat.rsplit_once(") ")?;
        let (pid, name) = head.split_once(" (")?;
        let rest: Vec<&str> = rest.split_whitespace().collect();
        let number = |at: usize| rest.get(at)?.parse::<u64>().ok();
        let id = |at: usize| u32::try_from(number(at)?).ok();
        let device = id(4)?;
        Some(Self {
            pid: pid.parse().ok()?,
            name: bare(name).to_owned(),
            // one that ends right now has the session -1
            ended: matches!(rest.first(), Some(&("Z" | "X"))) || rest.get(3) == Some(&"-1"),
            parent: id(1)?,
            session: id(3).unwrap_or_default(),
            terminal: (136..=143)
                .contains(&((device >> 8) & 0xfff))
                .then_some((device & 0xff) | ((device >> 12) & 0xf_ff00)),
            ticks: (11..15).map(number).sum::<Option<u64>>()?,
            began: number(19)?,
        })
    }

    /// The shell of a terminal, not one that runs a script.
    fn is_shell(&self) -> bool {
        self.pid == self.session && SHELLS.contains(&self.name.as_str())
    }

    /// Started from the shell of a terminal, or the only one in it, or left behind there; not by
    /// another program.
    fn by_hand(&self, parent: Option<&Self>) -> bool {
        let from = |parent: &Self| parent.terminal.is_none() || parent.is_shell();
        self.terminal.is_some() && (self.pid == self.session || parent.is_none_or(from))
    }
}

/// NixOS starts `.btop-wrapped` for btop, of which the kernel keeps 15 letters.
fn bare(name: &str) -> &str {
    let inner = name.strip_prefix('.');
    let cut = inner.and_then(|inner| inner.rfind('-').map(|at| inner.split_at(at)));
    match cut {
        Some((bare, end)) if "-wrapped".starts_with(end) => bare,
        _ => name,
    }
}

/// Also "emacs-30.2" and "vim.basic".
fn is_editor(name: &str) -> bool {
    let word = name.split(['-', '.']).next().unwrap_or_default();
    EDITORS.contains(&word)
}

fn kind(process: &Process, all: &HashMap<u32, Process>) -> Kind {
    // from itself up to the first; a list that changes while it is read may lead in a circle
    let line = std::iter::successors(Some(process), |p| all.get(&p.parent)).take(64);
    let (mut in_terminal, mut shows, mut connections) = (false, false, 0);
    for above in line {
        in_terminal |= above.terminal.is_some();
        shows |= SHOWS.contains(&above.name.as_str());
        connections += u32::from(host::connects(&above.name));
    }
    let name = process.name.as_str();
    if !in_terminal || process.ended {
        Kind::Nothing
    } else if is_editor(name) {
        Kind::Editor
    } else if shows || process.is_shell() || MIRRORS.contains(&name) {
        Kind::Nothing
    } else if host::connects(name) && connections == 1 {
        Kind::Connection
    } else {
        // also the way of an ssh over another computer, which is an ssh as well
        Kind::Program
    }
}

impl Terminals {
    pub fn new(root: PathBuf, plate: PathBuf) -> Self {
        Self {
            root,
            plate,
            programs: HashMap::new(),
            written: HashMap::new(),
        }
    }

    /// `now` in seconds of a clock that only counts while the machine is awake: what slept with it
    /// did not rest. `clock` is the time of day.
    pub fn look(&mut self, now: i64, clock: SystemTime) -> Found {
        let (all, whole) = self.processes();
        let up = self.up();
        let mut found = Found {
            works: if whole { Seen::No } else { Seen::Unknown },
            editor: false,
            open: Open::default(),
        };
        let mut before = std::mem::take(&mut self.programs);
        let mut terminals = Vec::new();
        for process in all.values() {
            let is_connection = match kind(process, &all) {
                Kind::Nothing => continue,
                Kind::Editor => {
                    found.editor = true;
                    continue;
                }
                Kind::Program => false,
                Kind::Connection => true,
            };
            let bytes = self.bytes(process.pid);
            if bytes.as_ref().is_err_and(is_gone) {
                continue;
            }
            let name = process.name.as_str();
            if is_connection {
                found.open.hosts.extend(self.host(process));
            } else if bytes.as_ref().is_err_and(is_closed)
                && !DOORS.contains(&name)
                && !SHELLS.contains(&name)
            {
                found.open.closed.insert(self.is_of_root(process.pid));
            }
            let known = before.remove(&(process.pid, process.began));
            let by_hand = process.by_hand(all.get(&process.parent));
            let works = self.works(process, &bytes, by_hand, known, up, now);
            found.works = found.works.or(works);
            terminals.extend(process.terminal);
        }
        self.written
            .retain(|terminal, _| terminals.contains(terminal));
        terminals.sort_unstable();
        terminals.dedup();
        for terminal in terminals {
            found.works = found.works.or(self.is_written(terminal, now, clock));
        }
        found
    }

    /// The other end of a connection; `None` when it is gone meanwhile.
    fn host(&self, process: &Process) -> Option<String> {
        let line = std::fs::read(self.root.join(format!("proc/{}/cmdline", process.pid)));
        match line {
            Err(e) if is_gone(&e) => None,
            line => {
                let host = host::host(&process.name, &line.unwrap_or_default());
                Some(host.unwrap_or_else(|| "another computer".to_owned()))
            }
        }
    }

    /// Whether it may do what root may.
    fn is_of_root(&self, pid: u32) -> bool {
        let status = std::fs::read_to_string(self.root.join(format!("proc/{pid}/status")));
        let is_root = |line: &str| {
            let ids = line.strip_prefix("Uid:");
            ids.and_then(|ids| ids.split_whitespace().nth(1)) == Some("0")
        };
        status.is_ok_and(|status| status.lines().any(is_root))
    }

    /// All processes, and whether each could be read. One that is gone meanwhile is none.
    fn processes(&self) -> (HashMap<u32, Process>, bool) {
        let mut all = HashMap::new();
        let Ok(list) = std::fs::read_dir(self.root.join("proc")) else {
            return (all, false);
        };
        let mut whole = true;
        for entry in list.flatten() {
            let name = entry.file_name();
            if !name.as_encoded_bytes().iter().all(u8::is_ascii_digit) {
                continue;
            }
            let Ok(stat) = std::fs::read(entry.path().join("stat")) else {
                continue;
            };
            match Process::read(&String::from_utf8_lossy(&stat)) {
                Some(process) => {
                    all.insert(process.pid, process);
                }
                None => whole = false,
            }
        }
        (all, whole)
    }

    /// How long the machine runs, in hundredths of a second.
    fn up(&self) -> Option<u64> {
        let text = std::fs::read_to_string(self.root.join("proc/uptime")).ok()?;
        let (seconds, rest) = text.split_whitespace().next()?.split_once('.')?;
        Some(seconds.parse::<u64>().ok()? * 100 + rest.get(..2)?.parse::<u64>().ok()?)
    }

    fn works(
        &mut self,
        process: &Process,
        bytes: &std::io::Result<u64>,
        by_hand: bool,
        known: Option<Use>,
        up: Option<u64>,
        now: i64,
    ) -> Seen {
        let mut this = match (known, up) {
            (Some(known), _) => known,
            (None, Some(up)) => {
                let age = up.saturating_sub(process.began) / 100;
                let began = now - i64::try_from(age).unwrap_or(i64::MAX / 2);
                Use {
                    began,
                    ticks: Meter::new(process.ticks, TICKS, began, now),
                    bytes: Meter::new(*bytes.as_ref().unwrap_or(&0), BYTES, began, now),
                }
            }
            (None, None) => return Seen::Unknown,
        };
        this.ticks.is(process.ticks, TICKS, now);
        if let Ok(bytes) = bytes {
            this.bytes.is(*bytes, BYTES, now);
        }
        let began = this.began;
        let used = at_work(this.ticks.last, now);
        let copied = match bytes {
            Ok(_) => at_work(this.bytes.last, now),
            // named in the question instead
            Err(e) if is_closed(e) => Seen::No,
            Err(_) => Seen::Unknown,
        };
        self.programs.insert((process.pid, process.began), this);
        // just started from the shell; what a program starts by itself says nothing yet
        let fresh = by_hand && now - began < REST.into();
        let elsewhere = ELSEWHERE.contains(&process.name.as_str());
        used.or(copied).or((fresh || elsewhere).into())
    }

    /// What it read and wrote itself, without what it started: a loop that looks at the list of
    /// processes reads a lot as well.
    fn bytes(&self, pid: u32) -> std::io::Result<u64> {
        let threads = std::fs::read_dir(self.root.join(format!("proc/{pid}/task")))?;
        let mut all = 0;
        for thread in threads.flatten() {
            match std::fs::read_to_string(thread.path().join("io")) {
                Ok(io) => {
                    all += io
                        .lines()
                        .filter_map(|line| line.split_once(": "))
                        .filter(|(what, _)| ["rchar", "wchar"].contains(what))
                        .filter_map(|(_, bytes)| bytes.parse::<u64>().ok())
                        .sum::<u64>();
                }
                Err(e) if is_gone(&e) => {}
                Err(e) => return Err(e),
            }
        }
        Ok(all)
    }

    /// The kernel notes when a terminal was last written to, within eight seconds.
    fn is_written(&mut self, terminal: u32, now: i64, clock: SystemTime) -> Seen {
        let time = |file: PathBuf| {
            std::fs::metadata(file)
                .and_then(|file| file.modified())
                .ok()
        };
        let Some(written) = time(self.root.join(format!("dev/pts/{terminal}"))) else {
            return Seen::Unknown;
        };
        let new_plate = time(self.plate.clone()).is_some_and(|plate| {
            let after = written.duration_since(plate);
            after.is_ok_and(|after| after.as_secs() < NEW_PLATE)
        });
        let known = self.written.entry(terminal).or_insert_with(|| {
            let ago = clock.duration_since(written).unwrap_or_default();
            let last = now - i64::try_from(ago.as_secs()).unwrap_or(i64::MAX / 2);
            Written {
                time: written,
                since: now,
                // else when it was written to before is lost
                last: (!new_plate).then_some(last),
            }
        });
        if known.time != written && !new_plate {
            known.last = Some(now);
        } else if now - known.since >= REST.into() {
            known.last = known.last.or(Some(known.since));
        }
        known.time = written;
        at_work(known.last, now)
    }
}

/// Told to nobody but its owner.
fn is_closed(e: &std::io::Error) -> bool {
    e.kind() == ErrorKind::PermissionDenied
}

fn is_gone(e: &std::io::Error) -> bool {
    e.kind() == ErrorKind::NotFound || e.raw_os_error() == Some(libc::ESRCH)
}
