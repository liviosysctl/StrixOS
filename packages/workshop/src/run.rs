//! Runs the tests of a worktree, one step after the other, and writes down what happens. It is a program of its own: the
//! window only looks on, and a run goes on without it. The first fault stops it; where several machines run beside each
//! other, the others come to their end.

use crate::{
    fold::{Group, Head, Line, NodeHead, Outcome},
    game, place,
    plan::{Kind, Plan, Step},
    runs,
    said::{self, Said, State},
};
use std::{
    collections::HashMap,
    fs::{self, File, OpenOptions, TryLockError},
    io::{self, BufRead, BufReader, Read, Write},
    os::unix::{fs::OpenOptionsExt, process::CommandExt},
    path::{Path, PathBuf},
    process::{Command, Stdio},
    sync::{
        atomic::{AtomicBool, Ordering},
        mpsc::{self, RecvTimeoutError},
    },
    thread,
    time::Duration,
};

static STOP: AtomicBool = AtomicBool::new(false);

extern "C" fn stop(_: libc::c_int) {
    STOP.store(true, Ordering::SeqCst);
}

fn stopped() -> bool {
    STOP.load(Ordering::SeqCst)
}

fn git(folder: &Path, words: &[&str]) -> Result<String, String> {
    let out = Command::new("git")
        .arg("-C")
        .arg(folder)
        .args(words)
        .output();
    let out = out.map_err(|e| format!("git: {e}"))?;
    if !out.status.success() {
        return Err(String::from_utf8_lossy(&out.stderr).trim().to_owned());
    }
    Ok(String::from_utf8_lossy(&out.stdout).trim().to_owned())
}

/// The lock of a step, for as long as it is kept
struct Held(#[allow(dead_code)] Option<File>);

/// What a run has at hand
struct Runner {
    file: File,
    log: File,
    folder: PathBuf,
    locks: PathBuf,
}

/// `again` also where this commit is green already
pub fn run(folder: &Path, kind: Kind, again: bool) -> Result<Outcome, String> {
    let folder = PathBuf::from(git(folder, &["rev-parse", "--show-toplevel"])?);
    let plan = Plan::read(&folder)?;
    let steps = plan.steps(kind);
    let commit = git(&folder, &["rev-parse", "--short", "HEAD"])?;
    let open = git(&folder, &["status", "--porcelain"])?.lines().count();
    let before = runs::all();
    let same = |r: &&runs::Past| {
        r.head.name == plan.name && r.head.commit == commit && r.head.kind == Some(kind)
    };
    if !again
        && open == 0
        && before
            .iter()
            .filter(same)
            .any(|r| r.result == Some(Outcome::Green))
    {
        println!("{commit} is green already. With --again it is tested once more");
        return Ok(Outcome::Green);
    }

    let id = place::now().to_string();
    let path = runs::path(&id).map_err(|e| e.to_string())?;
    let private = |path: &Path| {
        OpenOptions::new()
            .create_new(true)
            .append(true)
            .mode(0o600)
            .open(path)
    };
    let file = private(&path).map_err(|e| e.to_string())?;
    file.lock().map_err(|e| e.to_string())?;
    let log = private(&path.with_extension("log")).map_err(|e| e.to_string())?;
    let locks = place::locks();
    fs::create_dir_all(&locks).map_err(|e| format!("{}: {e}", locks.display()))?;
    let handler: extern "C" fn(libc::c_int) = stop;
    for signal in [libc::SIGTERM, libc::SIGINT, libc::SIGHUP] {
        // SAFETY: the handler only sets an atomic
        unsafe { libc::signal(signal, handler as libc::sighandler_t) };
    }

    let mut run = Runner {
        file,
        log,
        folder,
        locks,
    };
    run.tell(&Line::Begins(Head {
        at: place::now(),
        pid: std::process::id(),
        name: plan.name.clone(),
        kind: Some(kind),
        folder: run.folder.display().to_string(),
        branch: git(&run.folder, &["branch", "--show-current"])?,
        subject: git(&run.folder, &["log", "-1", "--format=%s"])?,
        nodes: nodes(&plan.name, &steps, kind, &before),
        commit,
        id,
    }));
    let result = run.steps(&steps, kind, open);
    run.tell(&Line::Ends {
        at: place::now(),
        result,
    });
    let _ = runs::tidy();
    Ok(result)
}

fn nodes(name: &str, steps: &[&Step], kind: Kind, before: &[runs::Past]) -> Vec<NodeHead> {
    let node = |id: &str, title: &str, group, guess| NodeHead {
        id: id.to_owned(),
        title: title.to_owned(),
        group,
        takes: runs::took(before, name, id).unwrap_or(guess),
    };
    let mut all = vec![node("commit", "Commit", Group::Quick, 1)];
    for step in steps {
        if step.machines.is_empty() {
            all.push(node(&step.id, &step.title, Group::Quick, step.takes));
        }
        all.extend(
            step.machines
                .iter()
                .map(|m| node(&m.id, &m.title, Group::Machine, m.takes)),
        );
    }
    if matches!(kind, Kind::Rollout | Kind::Large) {
        all.push(node("check", "Fresh check", Group::Last, 0));
    }
    if kind != Kind::Working {
        all.push(node("yes", "Your yes", Group::Last, 0));
    }
    all
}

impl Runner {
    fn tell(&mut self, line: &Line) {
        let text = serde_json::to_string(line).expect("a line is plain JSON");
        // Where the drive is full the test itself still counts
        let _ = writeln!(self.file, "{text}");
        match line {
            Line::Node { id, state, why, .. } => {
                println!("{id}: {state:?} {}", why.as_deref().unwrap_or_default())
            }
            Line::Step { said, .. } if said.state != State::Begins => {
                println!(
                    "  {} {}: {:?} {}",
                    said.machine(),
                    said.step,
                    said.state,
                    said.why.as_deref().unwrap_or_default()
                );
            }
            Line::Waits { why: Some(why), .. } => println!("waits: {why}"),
            Line::Ends { result, .. } => println!("{result:?}"),
            _ => {}
        }
    }

    fn node(&mut self, id: &str, state: State, why: Option<String>) {
        self.tell(&Line::Node {
            id: id.to_owned(),
            state,
            at: place::now(),
            why,
        });
    }

    fn steps(&mut self, steps: &[&Step], kind: Kind, open: usize) -> Outcome {
        self.node("commit", State::Begins, None);
        // While working something is always open; everything else counts for a commit
        if kind != Kind::Working && open > 0 {
            let files = if open == 1 {
                "One file is".to_owned()
            } else {
                format!("{open} files are")
            };
            self.node(
                "commit",
                State::Failed,
                Some(format!("{files} not committed")),
            );
            return Outcome::Failed;
        }
        self.node("commit", State::Ok, None);
        for step in steps {
            let Some(_held) = self.wait(step) else {
                return Outcome::Stopped;
            };
            match self.step(step) {
                _ if stopped() => return Outcome::Stopped,
                Ok(true) => {}
                Ok(false) => return Outcome::Failed,
                Err(e) => {
                    self.node(
                        step.machines.first().map_or(&step.id, |m| &m.id),
                        State::Failed,
                        Some(e),
                    );
                    return Outcome::Failed;
                }
            }
        }
        Outcome::Green
    }

    /// Until no game is in the way of the machines and the lock is free. The lock holds as long as what comes back;
    /// nothing comes back when it was stopped
    fn wait(&mut self, step: &Step) -> Option<Held> {
        let mut said = None;
        loop {
            let mut why = (!step.machines.is_empty() && game::on()).then(|| "game".to_owned());
            if why.is_none() {
                match self.take(step.lock.as_deref()) {
                    Ok(held) => {
                        if said.is_some() {
                            self.tell(&Line::Waits {
                                at: place::now(),
                                why: None,
                            });
                        }
                        return Some(held);
                    }
                    Err(name) => why = Some(name),
                }
            }
            if why != said {
                self.tell(&Line::Waits {
                    at: place::now(),
                    why: why.clone(),
                });
                said = why;
            }
            for _ in 0..10 {
                if stopped() {
                    return None;
                }
                thread::sleep(Duration::from_millis(200));
            }
        }
    }

    /// The lock, or its name where somebody else has it
    fn take(&self, name: Option<&str>) -> Result<Held, String> {
        let Some(name) = name else {
            return Ok(Held(None));
        };
        let path = self.locks.join(format!("{name}.lock"));
        let file = OpenOptions::new().create(true).append(true).open(path);
        let file = file.map_err(|_| name.to_owned())?;
        match file.try_lock() {
            Ok(()) => Ok(Held(Some(file))),
            Err(TryLockError::WouldBlock | TryLockError::Error(_)) => Err(name.to_owned()),
        }
    }

    fn step(&mut self, step: &Step) -> Result<bool, String> {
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
                        self.machine(step, said, &mut heard);
                    }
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
    fn machine(&mut self, step: &Step, said: Said, heard: &mut Heard) {
        let id = said.machine().to_owned();
        if !step.machines.iter().any(|m| m.id == id) {
            return;
        }
        let known = heard.machines.entry(id.clone()).or_default();
        if !known.begun {
            known.begun = true;
            self.node(&id, State::Begins, None);
        }
        if said.state == State::Failed {
            known
                .failed
                .get_or_insert_with(|| said.why.clone().unwrap_or_else(|| said.step.clone()));
        }
        let last = said.state != State::Begins && said.number == said.of;
        let failed = known.failed.clone();
        known.ended |= last;
        self.tell(&Line::Step {
            at: place::now(),
            said,
        });
        if last {
            let state = if failed.is_some() {
                State::Failed
            } else {
                State::Ok
            };
            self.node(&id, state, failed);
        }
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
            // One that never began says nothing where another one is to blame
            if known.ended || (!good && blamed && !known.begun) {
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

/// What the fresh check found, or that a yes was given: written behind the run of this commit
pub fn add(folder: &Path, node: &str, state: State, why: Option<String>) -> Result<(), String> {
    let folder = git(folder, &["rev-parse", "--show-toplevel"])?;
    let commit = git(Path::new(&folder), &["rev-parse", "--short", "HEAD"])?;
    let runs = runs::all();
    let fits = |r: &&runs::Past| {
        r.head.commit == commit
            && r.head.folder == folder
            && r.fields.iter().any(|n| n.head.id == node)
    };
    let run = runs
        .iter()
        .rev()
        .find(fits)
        .ok_or_else(|| format!("no run of {commit} has a field for that"))?;
    if run.result != Some(Outcome::Green) {
        return Err(format!("the run of {commit} is not green"));
    }
    append(
        &run.head.id,
        &Line::Node {
            id: node.to_owned(),
            state,
            at: place::now(),
            why,
        },
    )
    .map_err(|e| e.to_string())
}

fn append(id: &str, line: &Line) -> io::Result<()> {
    let mut file = OpenOptions::new().append(true).open(runs::path(id)?)?;
    writeln!(file, "{}", serde_json::to_string(line)?)
}
