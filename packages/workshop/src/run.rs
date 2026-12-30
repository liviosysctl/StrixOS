//! Runs the tests of a worktree, one step after the other, and writes down what happens. It is a program of its own: the
//! window only looks on, and a run goes on without it. The first fault stops it; where several machines run beside each
//! other, the others come to their end.

use crate::{
    fold::{Group, Head, Line, NodeHead, Outcome},
    place,
    plan::{Kind, Plan, Step},
    runs,
    said::State,
    wait::{self, stopped},
};
use std::{
    fs::{self, File, OpenOptions},
    io::{self, Write},
    os::unix::fs::OpenOptionsExt,
    path::{Path, PathBuf},
    process::Command,
};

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

/// What a run has at hand
pub struct Runner {
    file: File,
    pub log: File,
    pub folder: PathBuf,
    pub locks: PathBuf,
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
    wait::listen();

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
    pub fn tell(&mut self, line: &Line) {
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

    pub fn node(&mut self, id: &str, state: State, why: Option<String>) {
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
