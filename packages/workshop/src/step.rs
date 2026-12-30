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
    process::{Command, Stdio},
    sync::mpsc::{self, RecvTimeoutError},
    thread,
    time::Duration,
};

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
        if step.machines.is_empty() {
            self.node(&step.id, State::Begins, None);
        }
        let (tx, rx) = mpsc::channel();
        listen(child.stdout.take(), tx.clone());
        listen(child.stderr.take(), tx);
        let mut heard = Heard::default();
        let mut told = false;
        loop {
            match rx.recv_timeout(Duration::from_millis(200)) {
                Ok(line) => {
                    let _ = writeln!(self.log, "{line}");
                    heard.why(&line);
                    if let Some(said) = said::hear(&line) {
                        self.machine(step, said, said::from(&line), &mut heard);
                    }
                    self.over(&line, &mut heard);
                }
                Err(RecvTimeoutError::Timeout) => {}
                Err(RecvTimeoutError::Disconnected) => break,
            }
            if stopped() && !told {
                told = true;
                let group = i32::try_from(child.id()).map_err(|e| e.to_string())?;
                // SAFETY: the group of the child, which is still there: nobody has waited for it
                unsafe { libc::kill(-group, libc::SIGTERM) };
            }
        }
        let good = child.wait().map_err(|e| e.to_string())?.success();
        if stopped() {
            return Ok(false);
        }
        self.end(step, good, &mut heard);
        Ok(good)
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
    fn end(&mut self, step: &Step, good: bool, heard: &mut Heard) {
        let state = if good { State::Ok } else { State::Failed };
        let why = (!good).then(|| heard.last.clone());
        if step.machines.is_empty() {
            self.node(&step.id, state, why);
            return;
        }
        let blamed = heard.machines.values().any(|m| m.failed.is_some());
        for machine in &step.machines {
            let known = heard.machines.remove(&machine.id).unwrap_or_default();
            // Where another one is to blame, one without a fault of its own was only broken off
            if known.ended || (!good && blamed && known.failed.is_none()) {
                continue;
            }
            self.node(&machine.id, state, known.failed.or_else(|| why.clone()));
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

fn listen(from: Option<impl Read + Send + 'static>, to: mpsc::Sender<String>) {
    let Some(from) = from else { return };
    thread::spawn(move || {
        let mut from = BufReader::new(from);
        let mut line = Vec::new();
        while matches!(from.read_until(b'\n', &mut line), Ok(n) if n > 0) {
            let text = String::from_utf8_lossy(&line).trim_end().to_owned();
            line.clear();
            if to.send(text).is_err() {
                break;
            }
        }
    });
}
