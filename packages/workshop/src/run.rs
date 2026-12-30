//! Runs the tests of a worktree, one step after the other, and writes down what happens. It is a program of its own: the
//! window only looks on, and a run goes on without it. The first fault stops it; where several machines run beside each
//! other, the others come to their end. What is green is a commit: when another one lies there meanwhile, it is not.

use crate::{
    fold::{CHECK, COMMIT, Group, Head, Line, NodeHead, Outcome, YES},
    place,
    plan::{Kind, Plan, Step},
    runs,
    said::State,
    wait::{self, stopped},
};
use std::{
    fs::{self, File},
    io::{self, Write},
    path::{Path, PathBuf},
    process::Command,
};

pub fn git(folder: &Path, words: &[&str]) -> Result<String, String> {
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

/// What lies in a worktree: its commit, and how many files are not in it
#[derive(PartialEq)]
struct Lies {
    commit: String,
    open: usize,
}

impl Lies {
    fn look(folder: &Path) -> Result<Self, String> {
        Ok(Self {
            commit: git(folder, &["rev-parse", "HEAD"])?,
            open: git(folder, &["status", "--porcelain"])?.lines().count(),
        })
    }
}

/// Says something to whoever started it, who may be gone already
fn say(line: &str) {
    let _ = writeln!(io::stdout(), "{line}");
}

/// What a run has at hand
pub struct Runner {
    file: File,
    pub log: File,
    pub folder: PathBuf,
    pub locks: PathBuf,
    lies: Lies,
}

/// `again` also where this commit is green already
pub fn run(folder: &Path, kind: Kind, again: bool) -> Result<Outcome, String> {
    let folder = PathBuf::from(git(folder, &["rev-parse", "--show-toplevel"])?);
    let plan = Plan::read(&folder)?;
    if !plan.kinds().contains(&kind) {
        return Err(format!("{} has no step for this kind of run", plan.name));
    }
    let steps = plan.steps(kind);
    let lies = Lies::look(&folder)?;
    let commit = git(&folder, &["rev-parse", "--short", "HEAD"])?;
    let before = runs::all();
    let same = |r: &runs::Past| {
        r.head.name == plan.name && r.head.commit == commit && r.head.kind == Some(kind)
    };
    // The newest one counts: a fresh check may have found something in it
    let last = before.iter().rev().find(|r| same(r) && r.tested);
    if !again && lies.open == 0 && last.is_some_and(|r| r.result == Some(Outcome::Green)) {
        say(&format!(
            "{commit} is green already. With --again it is tested once more"
        ));
        return Ok(Outcome::Green);
    }

    let (id, file) = place::new("runs", runs::ENDING).map_err(|e| e.to_string())?;
    let path = runs::path(&id).map_err(|e| e.to_string())?;
    let log = place::private(&path.with_extension("log")).map_err(|e| e.to_string())?;
    let locks = place::locks();
    fs::create_dir_all(&locks).map_err(|e| format!("{}: {e}", locks.display()))?;
    wait::listen();

    let mut run = Runner {
        file,
        log,
        folder,
        locks,
        lies,
    };
    run.tell(&Line::Begins(Head {
        at: place::now(),
        pid: std::process::id(),
        name: plan.name.clone(),
        kind: Some(kind),
        folder: run.folder.display().to_string(),
        branch: git(&run.folder, &["branch", "--show-current"])?,
        subject: git(&run.folder, &["log", "-1", "--format=%s"])?,
        open: run.lies.open,
        kinds: plan.kinds(),
        nodes: nodes(&plan.name, &steps, kind, &before),
        commit,
        id,
    }));
    let result = run.steps(&steps, kind);
    let clean = run.lies.open == 0 && Lies::look(&run.folder).is_ok_and(|now| now == run.lies);
    run.tell(&Line::Ends {
        at: place::now(),
        result,
        clean,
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
    let mut all = vec![node(COMMIT, "Commit", Group::Quick, 1)];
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
        all.push(node(CHECK, "Fresh check", Group::Last, 0));
    }
    if kind != Kind::Working {
        all.push(node(YES, "Your yes", Group::Last, 0));
    }
    all
}

impl Runner {
    pub fn tell(&mut self, line: &Line) {
        let text = serde_json::to_string(line).expect("a line is plain JSON");
        // Where the drive is full the test itself still counts
        let _ = writeln!(self.file, "{text}");
        match line {
            Line::Node { id, state, why, .. } => {
                say(&format!(
                    "{id}: {state:?} {}",
                    why.as_deref().unwrap_or_default()
                ));
            }
            Line::Step { said, .. } if said.state != State::Begins => {
                let why = said.why.as_deref().unwrap_or_default();
                say(&format!(
                    "  {} {}: {:?} {why}",
                    said.machine(),
                    said.step,
                    said.state
                ));
            }
            Line::Waits { why: Some(why), .. } => say(&format!("waits: {why}")),
            Line::Ends { result, .. } => say(&format!("{result:?}")),
            _ => {}
        }
    }

    pub fn node(&mut self, id: &str, state: State, why: Option<String>) {
        self.tell(&Line::Node {
            id: id.to_owned(),
            state,
            at: place::now(),
            why,
        });
    }

    fn steps(&mut self, steps: &[&Step], kind: Kind) -> Outcome {
        self.node(COMMIT, State::Begins, None);
        // While working something is always open; everything else counts for a commit
        if kind != Kind::Working && self.lies.open > 0 {
            let files = if self.lies.open == 1 {
                "One file is".to_owned()
            } else {
                format!("{} files are", self.lies.open)
            };
            self.node(
                COMMIT,
                State::Failed,
                Some(format!("{files} not committed")),
            );
            return Outcome::Failed;
        }
        self.node(COMMIT, State::Ok, None);
        for step in steps {
            let good = match self.wait(step) {
                Ok(None) => return Outcome::Stopped,
                // Waiting may take long, and so may a step: each time it is looked whether it is still the same
                Ok(Some(_held)) => self.same(kind).and_then(|()| {
                    let good = self.step(step)?;
                    self.same(kind).map(|()| good)
                }),
                Err(e) => Err(e),
            };
            match good {
                _ if stopped() => return Outcome::Stopped,
                Ok(true) => {}
                Ok(false) => return Outcome::Failed,
                Err(e) => {
                    let shown = step.machines.first().map_or(&step.id, |m| &m.id);
                    self.node(shown, State::Failed, Some(e));
                    return Outcome::Failed;
                }
            }
        }
        Outcome::Green
    }

    /// `Err` when it is no longer the commit the run began with
    fn same(&self, kind: Kind) -> Result<(), String> {
        let now = Lies::look(&self.folder)?;
        if kind == Kind::Working || now == self.lies {
            Ok(())
        } else if now.commit != self.lies.commit {
            Err("Another commit lies there since it began".to_owned())
        } else {
            Err("Files were changed while they were tested".to_owned())
        }
    }
}
