//! Made-up processes in a folder that looks like /proc and /dev, and a clock that is moved by hand.

use std::collections::BTreeSet;
use std::fs::Permissions;
use std::os::unix::fs::PermissionsExt;
use std::time::{Duration, SystemTime};

use super::*;

const HOUR: i64 = 3600;
/// So long the machine runs when a test begins, in seconds.
const UP: i64 = 20_000;

struct Machine {
    dir: tempfile::TempDir,
    terminals: Terminals,
    now: i64,
    start: SystemTime,
}

#[derive(Clone, Copy)]
struct P {
    pid: u32,
    name: &'static str,
    parent: u32,
    session: u32,
    /// N of pts/N.
    terminal: Option<u32>,
    /// Hundredths of a second.
    ticks: u64,
    /// Seconds before the test.
    age: i64,
}

/// The shell of pts/1.
const ZSH: P = P {
    pid: 100,
    name: "zsh",
    parent: 90,
    session: 100,
    terminal: Some(1),
    ticks: 90_000,
    age: 4 * HOUR,
};

/// Started from it, four hours ago.
const fn runs(pid: u32, name: &'static str) -> P {
    P {
        pid,
        name,
        parent: 100,
        ticks: 10,
        ..ZSH
    }
}

impl Machine {
    fn new(processes: &[P]) -> Self {
        let dir = tempfile::tempdir().unwrap();
        let plate = dir.path().join("plate");
        let this = Self {
            terminals: Terminals::new(dir.path().to_owned(), plate),
            dir,
            now: 0,
            start: SystemTime::now(),
        };
        this.file("proc/uptime", &format!("{UP}.25 80000.00\n"));
        for process in [&[ZSH], processes].concat() {
            this.is(process);
        }
        this.written(1, -2 * HOUR);
        this
    }

    fn file(&self, name: &str, text: &str) {
        let path = self.dir.path().join(name);
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        std::fs::write(path, text).unwrap();
    }

    fn is(&self, p: P) {
        let device = p.terminal.map_or(0, |n| (136 << 8) | n);
        let began = (UP - p.age) * 100 + 25;
        let text = format!(
            "{} ({}) S {} {} {} {device} -1 4194304 1 2 3 4 {} 0 0 0 20 0 1 0 {began} 0 0\n",
            p.pid, p.name, p.parent, p.pid, p.session, p.ticks
        );
        self.file(&format!("proc/{}/stat", p.pid), &text);
        let io = format!("proc/{}/task/{}/io", p.pid, p.pid);
        if !self.dir.path().join(&io).exists() {
            self.copied(p.pid, 4_000);
        }
    }

    fn copied(&self, pid: u32, bytes: u64) {
        let text = format!("rchar: {}\nwchar: {}\nsyscr: 9\n", bytes / 2, bytes / 2);
        self.file(&format!("proc/{pid}/task/{pid}/io"), &text);
    }

    /// What was typed to start it.
    fn typed(&self, pid: u32, words: &[&str]) {
        let line: String = words.iter().map(|word| format!("{word}\0")).collect();
        self.file(&format!("proc/{pid}/cmdline"), &line);
    }

    /// What it reads and writes is told to nobody else; `user` is what it may do.
    fn closed(&self, pid: u32, user: u32) {
        let ids = format!("Name:\tx\nUid:\t1000\t{user}\t{user}\t{user}\n");
        self.file(&format!("proc/{pid}/status"), &ids);
        let io = self.dir.path().join(format!("proc/{pid}/task/{pid}/io"));
        std::fs::set_permissions(io, Permissions::from_mode(0o0)).unwrap();
    }

    fn at(&self, now: i64) -> SystemTime {
        let far = Duration::from_secs(now.unsigned_abs());
        if now < 0 {
            self.start - far
        } else {
            self.start + far
        }
    }

    fn touched(&self, name: &str, now: i64) {
        self.file(name, "");
        let file = std::fs::File::options()
            .write(true)
            .open(self.dir.path().join(name));
        file.unwrap().set_modified(self.at(now)).unwrap();
    }

    fn written(&self, terminal: u32, now: i64) {
        self.touched(&format!("dev/pts/{terminal}"), now);
    }

    fn look(&mut self) -> Found {
        self.terminals.look(self.now, self.at(self.now))
    }

    /// The look so many seconds later.
    fn after(&mut self, seconds: i64) -> Seen {
        self.now += seconds;
        self.look().works
    }
}

/// With nothing but these in the terminal.
fn first(processes: &[P]) -> Found {
    Machine::new(processes).look()
}

const NOTHING: Found = Found {
    works: Seen::No,
    editor: false,
    open: Open {
        ends: BTreeSet::new(),
        closed: BTreeSet::new(),
    },
};

/// Nothing works, but these connections are open and these programs closed.
fn open(ends: &[&str], closed: &[bool]) -> Found {
    Found {
        open: Open {
            ends: ends.iter().map(|&end| end.to_owned()).collect(),
            closed: closed.iter().copied().collect(),
        },
        ..NOTHING
    }
}

#[test]
fn a_shell_and_what_only_shows_something_never_count() {
    assert_eq!(first(&[]), NOTHING);
    for name in [
        ".btop-wrapped",
        ".journalctl-wra",
        "less",
        "tmux: client",
        "watch",
    ] {
        let shows = P {
            ticks: 900_000,
            ..runs(101, name)
        };
        let mut machine = Machine::new(&[shows]);
        machine.written(1, 0);
        assert_eq!(machine.look(), NOTHING, "{name}");
    }
    // what `watch` starts again and again belongs to it
    let starts = P {
        parent: 101,
        age: 1,
        ..runs(102, "sh")
    };
    assert_eq!(first(&[runs(101, "watch"), starts]), NOTHING);
    // the login of the session on tty1, a service, and one that ended
    let machine = Machine::new(&[]);
    machine.file(
        "proc/7/stat",
        "7 (sh) S 1 7 7 1025 7 0 0 0 0 0 99999 0 0 0 20 0 1 0 5 0\n",
    );
    machine.file(
        "proc/8/stat",
        "8 (sshd) S 1 8 8 0 -1 0 0 0 0 0 99999 0 0 0 20 0 1 0 5 0\n",
    );
    machine.file(
        "proc/9/stat",
        "9 (make) Z 100 9 100 34817 -1 0 0 0 0 0 99999 0 0 0 20 0 1 0 5 0\n",
    );
    machine.file(
        "proc/10/stat",
        "10 (cc) R 0 -1 -1 0 -1 0 0 0 0 0 0 0 0 0 20 0 1 0 5 0\n",
    );
    let mut machine = machine;
    assert_eq!(machine.look(), NOTHING);
}

#[test]
fn an_editor_always_counts() {
    let editor = Found {
        editor: true,
        ..NOTHING
    };
    for name in [
        "vi",
        ".nvim-wrapped",
        "vim.basic",
        ".emacs-30.2-wra",
        "nano",
        ".hx-wrapped",
    ] {
        assert_eq!(first(&[runs(101, name)]), editor, "{name}");
    }
    // opened by another program, also one that only shows something
    for name in ["git", "less"] {
        let opened = P {
            parent: 101,
            ..runs(102, "vim")
        };
        assert_eq!(first(&[runs(101, name), opened]), editor, "{name}");
    }
    assert_eq!(bare(".half-named"), ".half-named");
}

#[test]
fn a_program_counts_while_it_uses_the_processor() {
    let build = runs(101, "make");
    let mut machine = Machine::new(&[build]);
    assert_eq!(machine.look(), NOTHING);
    // 3 % of the time, seen every minute; then only half a percent
    for minute in 1..=20 {
        machine.is(P {
            ticks: 10 + minute * 180,
            ..build
        });
        let seen = machine.after(60);
        assert!(minute < 7 || seen == Seen::Yes, "{minute}");
    }
    for minute in 1..=9 {
        machine.is(P {
            ticks: 3610 + minute * 30,
            ..build
        });
        let seen = machine.after(60);
        assert_eq!(seen, Seen::Yes, "{minute}");
    }
    assert_eq!(machine.after(540), Seen::No);
}

#[test]
fn a_quiet_copy_counts_and_what_it_started_does_not_read_for_it() {
    let copy = runs(101, "curl");
    let mut machine = Machine::new(&[copy]);
    machine.copied(101, 4_000);
    assert_eq!(machine.look(), NOTHING);
    machine.copied(101, 40_000_000);
    assert_eq!(machine.after(60), Seen::Yes);
    // a thread ended, and what it copied is gone from the sum
    machine.copied(101, 9_000_000);
    assert_eq!(machine.after(540), Seen::Yes);
    assert_eq!(machine.after(60), Seen::No);
    machine.copied(101, 16_000_000);
    assert_eq!(machine.after(60), Seen::Yes);
}

#[test]
fn a_program_counts_while_its_terminal_is_written_to() {
    let mut machine = Machine::new(&[runs(101, "ssh")]);
    machine.written(1, -120);
    assert_eq!(machine.look().works, Seen::Yes);
    assert_eq!(machine.after(479), Seen::Yes);
    assert_eq!(machine.after(1), Seen::No);
    machine.written(1, machine.now);
    assert_eq!(machine.after(5), Seen::Yes);
    // a line in another terminal is not of this program
    let other = P {
        terminal: Some(2),
        ..runs(200, "zsh")
    };
    machine.is(P {
        session: 200,
        ..other
    });
    machine.now += 600;
    machine.written(2, machine.now);
    assert_eq!(machine.after(0), Seen::No);
}

#[test]
fn the_answer_to_a_new_plate_is_no_work() {
    let mut machine = Machine::new(&[runs(101, "claude")]);
    assert_eq!(machine.look(), NOTHING);
    // every ten minutes new colours, and it draws itself anew
    for _ in 0..6 {
        machine.touched("plate", machine.now + 590);
        machine.written(1, machine.now + 592);
        assert_eq!(machine.after(600), Seen::No);
    }
    // it writes in between as well
    machine.written(1, machine.now + 50);
    assert_eq!(machine.after(60), Seen::Yes);

    // the first look right after one: what was before it is not known
    let mut machine = Machine::new(&[runs(101, "claude")]);
    machine.touched("plate", -5);
    machine.written(1, -4);
    assert_eq!(machine.look().works, Seen::Unknown);
    assert_eq!(machine.after(599), Seen::Unknown);
    assert_eq!(machine.after(1), Seen::No);
}

#[test]
fn what_was_just_started_counts_but_not_what_a_program_starts() {
    let new = P {
        age: 60,
        ..runs(101, "sleep")
    };
    let mut machine = Machine::new(&[new]);
    assert_eq!(machine.look().works, Seen::Yes);
    assert_eq!(machine.after(539), Seen::Yes);
    assert_eq!(machine.after(1), Seen::No);
    // in a window of its own, and left behind by its shell
    for (session, parent) in [(101, 90), (100, 1)] {
        let alone = P {
            session,
            parent,
            ..new
        };
        assert_eq!(first(&[alone]).works, Seen::Yes);
    }
    // an idle program with a loop that looks for something every two seconds
    let loops = P {
        session: 102,
        terminal: None,
        parent: 101,
        ..runs(102, "zsh")
    };
    let waits = P {
        parent: 102,
        age: 1,
        ..P {
            pid: 103,
            name: "sleep",
            ..loops
        }
    };
    assert_eq!(first(&[runs(101, "claude"), loops, waits]), NOTHING);
    // but one of these at work is work
    let works = P {
        ticks: 60_000,
        age: 300,
        ..waits
    };
    assert_eq!(first(&[runs(101, "claude"), loops, works]).works, Seen::Yes);
}

#[test]
fn what_did_a_lot_nobody_knows_when_is_not_known() {
    let mut machine = Machine::new(&[P {
        ticks: 360_000,
        ..runs(101, "claude")
    }]);
    assert_eq!(machine.look().works, Seen::Unknown);
    assert_eq!(machine.after(599), Seen::Unknown);
    assert_eq!(machine.after(1), Seen::No);
    // the number is given to another program
    machine.is(P {
        age: -599,
        ..runs(101, "sleep")
    });
    machine.file("proc/uptime", &format!("{}.25 0.00\n", UP + machine.now));
    assert_eq!(machine.after(0), Seen::Yes);
}

#[test]
fn what_cannot_be_read_is_no_no() {
    let ssh = runs(101, "ssh");
    let machine = Machine::new(&[]);
    machine.file("proc/900/stat", "900 (half");
    let mut machine = machine;
    assert_eq!(machine.look().works, Seen::Unknown);

    let mut machine = Machine::new(&[ssh]);
    std::fs::remove_file(machine.dir.path().join("dev/pts/1")).unwrap();
    assert_eq!(machine.look().works, Seen::Unknown);
    let mut machine = Machine::new(&[ssh]);
    std::fs::remove_file(machine.dir.path().join("proc/uptime")).unwrap();
    assert_eq!(machine.look().works, Seen::Unknown);
    let gone = std::path::PathBuf::from("/nonexistent");
    let mut nowhere = Terminals::new(gone.clone(), gone);
    assert_eq!(nowhere.look(0, SystemTime::now()).works, Seen::Unknown);

    // a folder in the place of the file cannot be read, but not because it is closed
    let mut machine = Machine::new(&[runs(101, "rsync")]);
    let io = machine.dir.path().join("proc/101/task/101/io");
    std::fs::remove_file(&io).unwrap();
    std::fs::create_dir(&io).unwrap();
    assert_eq!(machine.look().works, Seen::Unknown);
}

#[test]
fn a_program_of_root_is_named_and_counts_only_when_it_is_seen_at_work() {
    let closed = |name, user| {
        let machine = Machine::new(&[runs(101, name)]);
        machine.closed(101, user);
        machine
    };
    let of_root = open(&[], &[true]);
    let mut python = closed("python3", 0);
    assert_eq!(python.look(), of_root);
    // some of the owner's own programs, and those of a third user, are closed as well
    let other = open(&[], &[false]);
    assert_eq!(closed("agent", 1000).look(), other);
    // the door, a shell that waits, what only shows something
    for name in ["sudo", "bash", "btop"] {
        assert_eq!(closed(name, 0).look(), NOTHING, "{name}");
    }
    let editor = Found {
        editor: true,
        ..NOTHING
    };
    assert_eq!(closed("vim", 0).look(), editor);
    // the processor and the terminal are told
    python.is(P {
        ticks: 9_000,
        ..runs(101, "python3")
    });
    assert_eq!(python.after(60), Seen::Yes);
    assert_eq!(python.look().open, of_root.open);
}

#[test]
fn an_open_connection_is_named_and_counts_only_when_it_is_seen_at_work() {
    let connected = open(&["hv01"], &[]);
    let ssh = runs(101, "ssh");
    let mut machine = Machine::new(&[ssh]);
    machine.typed(101, &["ssh", "-p", "22", "ada@hv01", "make", "world"]);
    assert_eq!(machine.look(), connected);
    machine.written(1, machine.now + 60);
    assert_eq!(machine.after(60), Seen::Yes);
    assert_eq!(machine.look().open, connected.open);

    // started by another program, and one of root: the computer is known, so that is enough
    let scp = P {
        parent: 101,
        ..runs(102, "ssh")
    };
    let machine = Machine::new(&[runs(101, "scp"), scp]);
    machine.typed(102, &["ssh", "-x", "-l", "ada", "--", "hv01", "sftp"]);
    machine.closed(102, 0);
    let mut machine = machine;
    assert_eq!(machine.look(), connected);

    // the way over another computer is an ssh of its own
    let way = P {
        parent: 101,
        ..runs(102, "ssh")
    };
    let machine = Machine::new(&[ssh, way]);
    machine.typed(101, &["ssh", "-J", "gate", "hv01"]);
    machine.typed(102, &["ssh", "-W", "[hv01]:22", "gate"]);
    let mut machine = machine;
    assert_eq!(machine.look(), connected);
}

#[test]
fn an_instance_somebody_is_in_is_named_and_other_calls_are_programs() {
    let incus = runs(101, "incus");
    let mut machine = Machine::new(&[incus]);
    machine.typed(101, &["incus", "exec", "lab:web", "--", "su", "-l"]);
    assert_eq!(machine.look(), open(&["web"], &[]));
    machine.written(1, machine.now + 60);
    assert_eq!(machine.after(60), Seen::Yes);
    // of root, as `sudo podman` and `sudo machinectl` are: the name is enough
    let mut machine = Machine::new(&[runs(101, ".podman-wrapped")]);
    machine.typed(101, &["podman", "exec", "-it", "web", "sh"]);
    machine.closed(101, 0);
    assert_eq!(machine.look(), open(&["web"], &[]));
    // goes nowhere: a program like any other
    machine.typed(101, &["podman", "build", "."]);
    assert_eq!(machine.look(), open(&[], &[true]));
    let mut machine = Machine::new(&[incus]);
    machine.typed(101, &["incus", "monitor", "exec"]);
    assert_eq!(machine.look(), NOTHING);
}

#[test]
fn each_computer_is_named_once() {
    let machine = Machine::new(&[
        runs(101, "ssh"),
        runs(102, "mosh-client"),
        runs(103, "ssh"),
        runs(104, "et"),
        runs(105, "python3"),
    ]);
    machine.typed(101, &["ssh", "s1"]);
    machine.typed(102, &["mosh-client", "-# hv01 |", "192.0.2.7", "60001"]);
    machine.typed(103, &["ssh", "ada@s1"]);
    machine.typed(104, &["et", "--command", "secret", "hv02"]);
    machine.closed(105, 0);
    let mut machine = machine;
    let all = open(&["another computer", "hv01", "s1"], &[true]);
    assert_eq!(machine.look(), all);
    // what is outside of a terminal is no window that closes, and one that is gone is none
    let service = P {
        terminal: None,
        session: 201,
        parent: 1,
        ..runs(201, "ssh")
    };
    let machine = Machine::new(&[service, runs(202, "ssh")]);
    std::fs::remove_dir_all(machine.dir.path().join("proc/202/task")).unwrap();
    let mut machine = machine;
    assert_eq!(machine.look(), NOTHING);
}

#[test]
fn a_build_of_nix_counts_as_long_as_it_runs() {
    assert_eq!(first(&[runs(101, ".nix-wrapped")]).works, Seen::Yes);
}

/// The real /proc and a real terminal: what the kernel writes is what this reads.
#[test]
fn a_real_process_is_read() {
    let stat = std::fs::read_to_string("/proc/self/stat").unwrap();
    let here = Process::read(&stat).unwrap();
    assert_eq!(here.pid, std::process::id());
    assert!(!here.ended && here.began > 0);
    let terminals = Terminals::new("/".into(), "/nonexistent".into());
    assert!(terminals.up().unwrap() >= here.began);
    let before = terminals.bytes(here.pid).unwrap();
    std::fs::read("/proc/self/exe").unwrap();
    assert!(terminals.bytes(here.pid).unwrap() > before + 100_000);
}
