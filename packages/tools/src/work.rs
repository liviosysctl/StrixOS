//! The work every job of the machine has in common: run a program, build the system and switch
//! to it, and tell how that goes (job.rs) while someone follows it.

use crate::events::{Event, Stage};
use crate::machine::{Machine, setting};
use crate::nixlog;
use crate::teller::Teller;
use crate::why::Why;
use crate::{Outcome, lock};
use std::io::{BufRead, BufReader};
use std::process::{Command, Stdio};
use std::time::{Duration, Instant};

pub struct Worker {
    pub machine: Machine,
    /// The rebuild tool, for the jobs that build
    rebuild: Option<String>,
    /// Where it tells how it goes, when it runs as a service
    teller: Option<Teller>,
    /// What the log said about the last thing that failed
    why: Why,
}

impl Worker {
    pub fn new(machine: Machine, teller: Option<Teller>) -> Worker {
        Worker {
            machine,
            rebuild: setting("REBUILD"),
            teller,
            why: Why::default(),
        }
    }

    pub fn tell(&mut self, event: &Event) {
        if let Some(teller) = &mut self.teller {
            teller.tell(event);
        }
    }

    pub fn stage(&mut self, stage: Stage) {
        self.tell(&Event::Stage(stage));
    }

    /// A line of the job itself
    pub fn say(&mut self, text: &str) {
        println!("{text}");
        self.why.read(text);
        self.tell(&Event::Line(text.to_string()));
    }

    pub fn end(&mut self, outcome: &Outcome) {
        if let Some(teller) = &mut self.teller {
            teller.end(outcome);
        }
    }

    /// Why the last thing failed, as a sentence before `rest`; `rest` alone when the log does
    /// not say it, or when the log was in the terminal
    pub fn because(&self, rest: &str) -> String {
        match self.why.sentence() {
            Some(why) => format!("{why} {rest}"),
            None => rest.to_string(),
        }
    }

    /// Runs a program of the job. Followed, what it prints becomes lines of the job; else it
    /// has the terminal.
    pub fn run(&mut self, mut command: Command) -> bool {
        if self.teller.is_none() {
            return command.status().is_ok_and(|status| status.success());
        }
        self.why = Why::default();
        let Some((mut child, output)) = piped(command) else {
            return false;
        };
        for line in lines(output) {
            self.say(&line);
        }
        child.wait().is_ok_and(|status| status.success())
    }

    /// Builds the new system where the build can be followed: nixos-rebuild then finds it
    /// built and only has to switch to it
    fn build(&mut self) -> bool {
        self.why = Why::default();
        let mut command = Command::new("nix");
        command
            .args([
                "build",
                &self.machine.system(".config.system.build.toplevel"),
            ])
            .args(["--no-link", "--log-format", "internal-json", "--verbose"]);
        let Some((mut child, output)) = piped(command) else {
            return false;
        };
        let mut build = nixlog::Build::default();
        let mut told = Instant::now();
        let mut pending = false;
        for line in lines(output) {
            let read = build.read(&line);
            if let Some(line) = read.line {
                self.why.read(&line);
                self.tell(&Event::Line(line));
            }
            pending |= read.moved;
            // Nix reports many times a second
            if pending && told.elapsed() >= Duration::from_millis(150) {
                self.tell(&Event::Progress(build.progress().clone()));
                told = Instant::now();
                pending = false;
            }
        }
        self.tell(&Event::Progress(build.progress().clone()));
        child.wait().is_ok_and(|status| status.success())
    }

    /// The rebuild tool. A followed `switch` is built first, as a step of its own.
    pub fn rebuild(&mut self, args: &[&str]) -> bool {
        let Some(rebuild) = self.rebuild.clone() else {
            self.say("REBUILD is not set");
            return false;
        };
        if self.teller.is_some() && args == ["switch"] {
            self.stage(Stage::Build);
            if !self.build() {
                return false;
            }
            self.stage(Stage::Switch);
        }
        let mut command = Command::new(rebuild);
        command.args(args).env(lock::HELD, "1");
        self.run(command)
    }
}

/// Starts a program with what it prints and complains about in one pipe
fn piped(mut command: Command) -> Option<(std::process::Child, std::io::PipeReader)> {
    let (output, input) = std::io::pipe().ok()?;
    command
        .stdin(Stdio::null())
        .stdout(input.try_clone().ok()?)
        .stderr(input);
    let child = command.spawn().ok()?;
    // `command` holds the writing ends until here: the pipe ends when the program does
    drop(command);
    Some((child, output))
}

fn lines(output: std::io::PipeReader) -> impl Iterator<Item = String> {
    BufReader::new(output)
        .split(b'\n')
        .map_while(Result::ok)
        .map(|line| String::from_utf8_lossy(&line).trim_end().to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn what_a_program_prints_and_complains_about_comes_as_lines() {
        let mut command = Command::new("sh");
        command.args(["-c", "echo one; echo two >&2; printf 'three\\r\\n'; exit 3"]);
        let (mut child, output) = piped(command).unwrap();
        assert_eq!(lines(output).collect::<Vec<_>>(), ["one", "two", "three"]);
        assert_eq!(child.wait().unwrap().code(), Some(3));
    }
}
