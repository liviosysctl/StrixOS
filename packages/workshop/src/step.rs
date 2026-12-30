//! One step of a run: its program, what is heard of it, and what went wrong.

use crate::{
    fold::Line,
    place,
    plan::Step,
    run::Runner,
    said::{self, Said, State},
    wait::stopped,
};
use std::{
    collections::HashMap,
    io::{BufRead, BufReader, Read, Write},
    os::unix::process::CommandExt,
    process::{Child, Command, Stdio},
    sync::mpsc::{self, RecvTimeoutError},
    thread,
    time::{Duration, Instant},
};

/// How long what is still open is read after the program itself has ended
const REST: Duration = Duration::from_secs(2);
/// The same where something it left behind goes on writing
const CHATTER: Duration = Duration::from_secs(30);
/// How long a program that was told to stop may take
const PATIENCE: Duration = Duration::from_secs(5);
/// A longer line is taken in pieces
const LONG: u64 = 64 * 1024;

/// Everything a step has started, as long as it did not leave its group
struct Group(libc::pid_t);

impl Group {
    fn of(child: &Child) -> Result<Self, String> {
        i32::try_from(child.id())
            .map(Self)
            .map_err(|e| e.to_string())
    }

    fn tell(&self, signal: libc::c_int) {
        // SAFETY: plain call. The child leads the group and nobody has waited for it, so the number is still its own
        unsafe { libc::kill(-self.0, signal) };
    }

    /// Whether the child itself has ended. It is not waited for yet: its number stays taken
    fn ended(&self) -> bool {
        let Ok(id) = libc::id_t::try_from(self.0) else {
            return true;
        };
        // SAFETY: the struct is plain numbers, zero is a value of it, and it is only written to
        let (said, info) = unsafe {
            let mut info: libc::siginfo_t = std::mem::zeroed();
            let how = libc::WEXITED | libc::WNOHANG | libc::WNOWAIT;
            (libc::waitid(libc::P_PID, id, &raw mut info, how), info)
        };
        // SAFETY: waitid has filled it in, or left it zero while the child runs
        said != 0 || unsafe { info.si_pid() } != 0
    }
}

impl Runner {
    /// Whether it went well. `Err` where it could not even begin
    pub fn step(&mut self, step: &Step) -> Result<bool, String> {
        let mut child = Command::new(&step.command[0])
            .args(&step.command[1..])
            .current_dir(&self.folder)
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            // A group of its own, so that all of it can be stopped
            .process_group(0)
            .spawn()
            .map_err(|e| format!("{}: {e}", step.command[0]))?;
        let group = Group::of(&child)?;
        if step.machines.is_empty() {
            self.node(&step.id, State::Begins, None);
        }
        let (tx, rx) = mpsc::sync_channel(1000);
        listen(child.stdout.take(), tx.clone());
        listen(child.stderr.take(), tx);
        let mut heard = Heard::default();
        let (mut open, mut told, mut gone) = (true, None::<Instant>, None::<Instant>);
        loop {
            let mut quiet = true;
            if open {
                match rx.recv_timeout(Duration::from_millis(200)) {
                    Ok(line) => {
                        quiet = false;
                        self.line(step, &line, &mut heard);
                    }
                    Err(RecvTimeoutError::Timeout) => {}
                    Err(RecvTimeoutError::Disconnected) => open = false,
                }
            } else {
                thread::sleep(Duration::from_millis(50));
            }
            match told {
                None if stopped() => {
                    group.tell(libc::SIGTERM);
                    told = Some(Instant::now());
                }
                Some(at) if at.elapsed() > PATIENCE => break,
                _ => {}
            }
            if gone.is_none() && group.ended() {
                gone = Some(Instant::now());
            }
            // What it left behind may hold its output open for ever
            if gone.is_some_and(|at| !open || at.elapsed() > if quiet { REST } else { CHATTER }) {
                break;
            }
        }
        group.tell(libc::SIGKILL);
        let program = child.wait().map_err(|e| e.to_string())?.success();
        if stopped() {
            return Ok(false);
        }
        let blamed = heard.machines.values().any(|m| m.failed.is_some());
        self.end(step, program, blamed, &mut heard);
        Ok(program && !blamed)
    }

    fn line(&mut self, step: &Step, line: &str, heard: &mut Heard) {
        let _ = writeln!(self.log, "{line}");
        heard.why(line);
        if let Some(said) = said::hear(line) {
            self.machine(step, said, said::from(line), heard);
        }
        self.over(line, heard);
    }

    /// A machine has said something about one of its steps
    fn machine(&mut self, step: &Step, said: Said, from: &str, heard: &mut Heard) {
        let id = said.machine().to_owned();
        if !step.machines.iter().any(|m| m.id == id) {
            return;
        }
        let known = heard.machines.entry(id.clone()).or_default();
        if !known.begun {
            known.begun = true;
            from.clone_into(&mut known.from);
            self.node(&id, State::Begins, None);
        }
        if said.state == State::Failed {
            known
                .failed
                .get_or_insert_with(|| said.why.clone().unwrap_or_else(|| said.step.clone()));
        }
        self.tell(&Line::Step {
            at: place::now(),
            said,
        });
    }

    /// The test of a machine has come to its end. That its last step is done does not say so: several programs may go
    /// through steps in one machine, and each counts its own
    fn over(&mut self, line: &str, heard: &mut Heard) {
        let Some(from) = said::over(line) else { return };
        let ended = heard
            .machines
            .iter_mut()
            .find(|(_, m)| !m.ended && m.from == from);
        let Some((id, known)) = ended else { return };
        known.ended = true;
        let state = if known.failed.is_some() {
            State::Failed
        } else {
            State::Ok
        };
        let (id, why) = (id.clone(), known.failed.clone());
        self.node(&id, state, why);
    }

    /// The program has ended: what is still open now has its end too
    fn end(&mut self, step: &Step, program: bool, blamed: bool, heard: &mut Heard) {
        let state = if program { State::Ok } else { State::Failed };
        let why = (!program).then(|| heard.last.clone());
        if step.machines.is_empty() {
            self.node(&step.id, state, why);
            return;
        }
        for machine in &step.machines {
            let known = heard.machines.remove(&machine.id).unwrap_or_default();
            if known.ended {
                continue;
            }
            if known.failed.is_some() {
                self.node(&machine.id, State::Failed, known.failed);
            } else if program || !blamed {
                self.node(&machine.id, state, why.clone());
            }
            // Where another one is to blame, one without a fault of its own was only broken off
        }
    }
}

#[derive(Default)]
struct Heard {
    machines: HashMap<String, Known>,
    last: String,
    /// `last` is a line that says what went wrong, and no later one takes its place
    sure: bool,
}

#[derive(Default)]
struct Known {
    begun: bool,
    ended: bool,
    failed: Option<String>,
    /// What Nix writes in front of its lines
    from: String,
}

impl Heard {
    fn why(&mut self, line: &str) {
        let line = line.trim();
        let sure =
            line.starts_with("error") || line.contains("panicked at") || line.contains("FAILED");
        if line.is_empty() || self.sure || line.contains(said::MARK) {
            return;
        }
        self.sure = sure;
        self.last = line.chars().take(300).collect();
    }
}

fn listen(from: Option<impl Read + Send + 'static>, to: mpsc::SyncSender<String>) {
    let Some(from) = from else { return };
    thread::spawn(move || {
        let mut from = BufReader::new(from);
        let mut line = Vec::new();
        while matches!(from.by_ref().take(LONG).read_until(b'\n', &mut line), Ok(n) if n > 0) {
            let text = String::from_utf8_lossy(&line).trim_end().to_owned();
            line.clear();
            if to.send(text).is_err() {
                break;
            }
        }
    });
}
