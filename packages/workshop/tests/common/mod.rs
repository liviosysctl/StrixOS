//! A place for whole runs: a repository made for one test, with a home and a state of its own.

// Each file of tests uses only a part of it
#![allow(dead_code)]

use serde_json::Value;
use std::{
    fs,
    io::{BufRead, BufReader, Write},
    os::unix::fs::PermissionsExt,
    path::PathBuf,
    process::{Child, Command, Output, Stdio},
    thread,
    time::{Duration, Instant},
};

pub struct Place(pub PathBuf);

impl Drop for Place {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

pub const STEP: &str = r#"printf '%s> machine # strix-step {"run":"x/%s","step":"%s","state":"%s","number":%s,"of":2,"why":"%s"}\r\n'"#;

impl Place {
    /// A repository with this plan, committed
    pub fn new(name: &str, plan: &str) -> Self {
        let place =
            Self(std::env::temp_dir().join(format!("workshop-{name}-{}", std::process::id())));
        fs::create_dir_all(place.repo()).unwrap();
        fs::write(place.repo().join("workshop.toml"), plan).unwrap();
        for words in [
            &["init", "-q", "-b", "main"][..],
            &["add", "."],
            &["commit", "-qm", "Begin"],
        ] {
            let git = Command::new("git")
                .args(["-c", "user.name=a", "-c", "user.email=a@b"])
                .args(words)
                .current_dir(place.repo())
                .status();
            assert!(git.unwrap().success());
        }
        place
    }

    pub fn repo(&self) -> PathBuf {
        self.0.join("repo")
    }

    pub fn state(&self) -> PathBuf {
        self.0.join("state/strix-workshop")
    }

    pub fn command(&self, words: &[&str]) -> Command {
        let mut command = Command::new(env!("CARGO_BIN_EXE_workshop"));
        // Before the programs of this machine those the test has put into the folder `bin`
        let own = self.0.join("bin");
        let path = format!("{}:{}", own.display(), std::env::var("PATH").unwrap());
        // Nothing of the desktop: no game is on, and no message pops up
        command
            .args(words)
            .current_dir(self.repo())
            .env("HOME", &self.0)
            .env("PATH", path)
            .env("XDG_STATE_HOME", self.0.join("state"));
        command
            .env("XDG_CONFIG_HOME", self.0.join("config"))
            .env_remove("HYPRLAND_INSTANCE_SIGNATURE");
        command
    }

    pub fn run(&self, words: &[&str]) -> Output {
        self.command(words).output().unwrap()
    }

    pub fn start(&self, words: &[&str]) -> Child {
        self.command(words)
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .unwrap()
    }

    /// The lines of the newest run
    pub fn lines(&self) -> Vec<Value> {
        let files = fs::read_dir(self.state().join("runs"))
            .into_iter()
            .flatten()
            .flatten()
            .map(|e| e.path());
        let newest = files
            .filter(|p| p.extension().is_some_and(|e| e == "jsonl"))
            .max();
        let text = newest
            .map(|p| fs::read_to_string(p).unwrap())
            .unwrap_or_default();
        text.lines()
            .filter_map(|l| serde_json::from_str(l).ok())
            .collect()
    }

    pub fn until(&self, what: impl Fn(&[Value]) -> bool) {
        let began = Instant::now();
        while !what(&self.lines()) {
            assert!(
                began.elapsed() < Duration::from_secs(20),
                "{:?}",
                self.lines()
            );
            thread::sleep(Duration::from_millis(50));
        }
    }
}

pub fn ended(lines: &[Value], node: &str) -> Vec<(String, String)> {
    let of = lines
        .iter()
        .filter(|l| l["ev"] == "node" && l["id"] == node && l["state"] != "begins");
    of.map(|l| {
        (
            l["state"].as_str().unwrap().to_owned(),
            l["why"].as_str().unwrap_or_default().to_owned(),
        )
    })
    .collect()
}

pub fn result(lines: &[Value]) -> &str {
    lines
        .last()
        .and_then(|l| l["result"].as_str())
        .unwrap_or("it goes on")
}

pub fn plan(quick: &str, machines: &str) -> String {
    let word = |s: &str| toml::Value::String(s.to_owned()).to_string();
    format!(
        "name = \"Trial\"\n[[step]]\nid = \"quick\"\ntitle = \"Quick\"\nlock = \"heavy\"\ncommand = [\"sh\", \"-c\", {}]\n[[step]]\nid = \"machines\"\nfor = [\"rollout\"]\nmachines = [{{ id = \"one\", title = \"One\" }}, {{ id = \"two\", title = \"Two\" }}]\ncommand = [\"sh\", \"-c\", {}]\n",
        word(quick),
        word(machines)
    )
}

pub fn step(machine: &str, name: &str, state: &str, number: u32, why: &str) -> String {
    let mut words = STEP.to_owned();
    for part in [machine, machine, name, state, &number.to_string(), why] {
        words = format!("{words} '{part}'");
    }
    words + ";"
}

pub fn over(machine: &str) -> String {
    format!("echo '{machine}> [12.3s] test script finished in 12.3s';")
}

/// How long a field took by the lines, in the order of the lines: where it ended
pub fn place_of(lines: &[Value], what: impl Fn(&Value) -> bool) -> usize {
    lines.iter().position(what).unwrap()
}

/// The card that was put down, once it is there
pub fn card(place: &Place) -> String {
    let began = Instant::now();
    loop {
        let files = fs::read_dir(place.state().join("cards"));
        let mut names = files
            .into_iter()
            .flatten()
            .flatten()
            .map(|e| e.file_name().into_string().unwrap());
        if let Some(name) = names.find(|n| n.ends_with(".json")) {
            return name.trim_end_matches(".json").to_owned();
        }
        assert!(began.elapsed() < Duration::from_secs(10));
        thread::sleep(Duration::from_millis(50));
    }
}

/// Puts a card down
pub fn ask(place: &Place, card: &str) -> Child {
    let mut child = place
        .command(&["ask"])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    child
        .stdin
        .take()
        .unwrap()
        .write_all(card.as_bytes())
        .unwrap();
    child
}

/// Asks the program of the window for each of these, one after the other, and gives back what it said to each
pub fn window(place: &Place, requests: &[Value]) -> Vec<Value> {
    let mut window = place
        .command(&["window"])
        // The repository may be gone
        .current_dir(&place.0)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    let mut to = window.stdin.take().unwrap();
    let mut from = BufReader::new(window.stdout.take().unwrap()).lines();
    let said = requests
        .iter()
        .enumerate()
        .map(|(id, request)| {
            let mut request = request.clone();
            request["id"] = id.into();
            writeln!(to, "{request}").unwrap();
            loop {
                let line: Value = serde_json::from_str(&from.next().unwrap().unwrap()).unwrap();
                if line["id"] == id {
                    break line;
                }
            }
        })
        .collect();
    drop(to);
    window.wait().unwrap();
    said
}

pub fn program(place: &Place, name: &str, script: &str) {
    let path = place.0.join("bin").join(name);
    fs::create_dir_all(path.parent().unwrap()).unwrap();
    fs::write(&path, format!("#!/bin/sh\n{script}\n")).unwrap();
    fs::set_permissions(&path, fs::Permissions::from_mode(0o755)).unwrap();
}

pub const YES: &str = r#"{"kind":"yes","title":"T","changes":"C","notice":"N","checked":"K","back":"B","sealed":true}"#;
