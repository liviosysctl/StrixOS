//! Whole runs in a repository made for it: what is written down, what stops one, and what it waits for.

use serde_json::Value;
use std::{
    fs::{self, File},
    path::{Path, PathBuf},
    process::{Child, Command, Output, Stdio},
    thread,
    time::{Duration, Instant},
};

struct Place(PathBuf);

impl Drop for Place {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

const STEP: &str = r#"printf '%s> machine # strix-step {"run":"x/%s","step":"%s","state":"%s","number":%s,"of":2,"why":"%s"}\r\n'"#;

impl Place {
    /// A repository with this plan, committed
    fn new(name: &str, plan: &str) -> Self {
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

    fn repo(&self) -> PathBuf {
        self.0.join("repo")
    }

    fn state(&self) -> PathBuf {
        self.0.join("state/strix-workshop")
    }

    fn command(&self, words: &[&str]) -> Command {
        let mut command = Command::new(env!("CARGO_BIN_EXE_workshop"));
        // Nothing of the desktop: no game is on, and no message pops up
        command
            .args(words)
            .current_dir(self.repo())
            .env("HOME", &self.0)
            .env("XDG_STATE_HOME", self.0.join("state"));
        command
            .env("XDG_CONFIG_HOME", self.0.join("config"))
            .env_remove("HYPRLAND_INSTANCE_SIGNATURE");
        command
    }

    fn run(&self, words: &[&str]) -> Output {
        self.command(words).output().unwrap()
    }

    fn start(&self, words: &[&str]) -> Child {
        self.command(words)
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .unwrap()
    }

    /// The lines of the newest run
    fn lines(&self) -> Vec<Value> {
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

    fn until(&self, what: impl Fn(&[Value]) -> bool) {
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

fn ended(lines: &[Value], node: &str) -> Vec<(String, String)> {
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

fn result(lines: &[Value]) -> &str {
    lines
        .last()
        .and_then(|l| l["result"].as_str())
        .unwrap_or("it goes on")
}

fn plan(quick: &str, machines: &str) -> String {
    let word = |s: &str| toml::Value::String(s.to_owned()).to_string();
    format!(
        "name = \"Trial\"\n[[step]]\nid = \"quick\"\ntitle = \"Quick\"\nlock = \"heavy\"\ncommand = [\"sh\", \"-c\", {}]\n[[step]]\nid = \"machines\"\nfor = [\"rollout\"]\nmachines = [{{ id = \"one\", title = \"One\" }}, {{ id = \"two\", title = \"Two\" }}]\ncommand = [\"sh\", \"-c\", {}]\n",
        word(quick),
        word(machines)
    )
}

fn step(machine: &str, name: &str, state: &str, number: u32, why: &str) -> String {
    let mut words = STEP.to_owned();
    for part in [machine, machine, name, state, &number.to_string(), why] {
        words = format!("{words} '{part}'");
    }
    words + ";"
}

fn over(machine: &str) -> String {
    format!("echo '{machine}> [12.3s] test script finished in 12.3s';")
}

/// How long a field took by the lines, in the order of the lines: where it ended
fn place_of(lines: &[Value], what: impl Fn(&Value) -> bool) -> usize {
    lines.iter().position(what).unwrap()
}

#[test]
fn a_machine_is_done_when_its_test_is_and_not_with_a_last_step() {
    let walk = |m: &str, name: &str| step(m, name, "begins", 2, "") + &step(m, name, "ok", 2, "");
    let place = Place::new(
        "walks",
        &plan(
            "true",
            &(walk("one", "a")
                + &walk("one", "b")
                + &over("one")
                + &walk("two", "c")
                + &over("two")),
        ),
    );
    assert!(place.run(&["run", "rollout"]).status.success());
    let lines = place.lines();
    let end = |id: &str| {
        place_of(&lines, |l| {
            l["ev"] == "node" && l["id"] == id && l["state"] == "ok"
        })
    };
    let last = |name: &str| {
        place_of(&lines, |l| {
            l["ev"] == "step" && l["said"]["step"] == name && l["said"]["state"] == "ok"
        })
    };
    assert!(last("a") < last("b") && last("b") < end("one"), "{lines:?}");
    assert!(end("one") < last("c") && last("c") < end("two"));
    for id in ["one", "two"] {
        assert_eq!(ended(&lines, id).len(), 1);
    }
}

#[test]
fn a_green_run_is_not_done_twice() {
    let machine = |m: &str| {
        step(m, "a", "begins", 1, "")
            + &step(m, "a", "ok", 1, "")
            + &step(m, "b", "begins", 2, "")
            + &step(m, "b", "ok", 2, "")
    };
    let place = Place::new(
        "green",
        &plan("echo fine", &(machine("one") + &machine("two"))),
    );
    assert!(place.run(&["run", "rollout"]).status.success());
    let lines = place.lines();
    assert_eq!(result(&lines), "green");
    for node in ["commit", "quick", "one", "two"] {
        assert_eq!(
            ended(&lines, node),
            [("ok".to_owned(), String::new())],
            "{node}"
        );
    }
    let count = || fs::read_dir(place.state().join("runs")).unwrap().count();
    let before = count();
    let again = place.run(&["run", "rollout"]);
    assert!(
        again.status.success() && String::from_utf8_lossy(&again.stdout).contains("green already")
    );
    assert_eq!(count(), before);
    assert!(place.run(&["run", "rollout", "--again"]).status.success());
    assert!(count() > before);
    // What the fresh check found is written behind it
    assert!(
        place
            .run(&["checked", "failed", "a word is missing"])
            .status
            .success()
    );
    assert_eq!(
        ended(&place.lines(), "check"),
        [("failed".to_owned(), "a word is missing".to_owned())]
    );
}

#[test]
fn the_first_fault_stops_it_and_the_other_machine_ends() {
    let one = step("one", "a", "begins", 1, "")
        + &step("one", "a", "failed", 1, "no answer")
        + &step("one", "b", "begins", 2, "")
        + &step("one", "b", "ok", 2, "");
    let two = step("two", "a", "begins", 1, "")
        + &step("two", "a", "ok", 1, "")
        + &step("two", "b", "begins", 2, "")
        + &step("two", "b", "ok", 2, "");
    let place = Place::new(
        "fault",
        &plan("echo fine", &(one + &two + &over("two") + "exit 1")),
    );
    assert!(!place.run(&["run", "rollout"]).status.success());
    let lines = place.lines();
    assert_eq!(result(&lines), "failed");
    assert_eq!(
        ended(&lines, "one"),
        [("failed".to_owned(), "no answer".to_owned())]
    );
    assert_eq!(ended(&lines, "two"), [("ok".to_owned(), String::new())]);

    let place = Place::new(
        "early",
        &plan(
            "echo begin; echo 'error: it is broken' >&2; echo more; exit 3",
            "echo never",
        ),
    );
    assert!(!place.run(&["run", "rollout"]).status.success());
    let lines = place.lines();
    assert_eq!(
        ended(&lines, "quick"),
        [("failed".to_owned(), "error: it is broken".to_owned())]
    );
    assert!(ended(&lines, "one").is_empty());
}

#[test]
fn what_is_not_committed_is_tested_only_while_working() {
    let place = Place::new("open", &plan("echo fine", "true"));
    fs::write(place.repo().join("new"), "").unwrap();
    assert!(!place.run(&["run", "main"]).status.success());
    assert_eq!(
        ended(&place.lines(), "commit"),
        [("failed".to_owned(), "One file is not committed".to_owned())]
    );
    assert!(place.run(&["run", "working"]).status.success());
    assert_eq!(result(&place.lines()), "green");
}

#[test]
fn it_waits_for_the_lock_and_can_be_stopped() {
    let place = Place::new("lock", &plan("sleep 60", "true"));
    fs::create_dir_all(place.state().join("locks")).unwrap();
    let lock = File::create(place.state().join("locks/heavy.lock")).unwrap();
    lock.lock().unwrap();
    let mut run = place.start(&["run", "main"]);
    place.until(|l| {
        l.last()
            .is_some_and(|l| l["ev"] == "waits" && l["why"] == "heavy")
    });
    lock.unlock().unwrap();
    place.until(|l| {
        l.last()
            .is_some_and(|l| l["id"] == "quick" && l["state"] == "begins")
    });
    let began = Instant::now();
    assert!(
        Command::new("kill")
            .arg(run.id().to_string())
            .status()
            .unwrap()
            .success()
    );
    assert!(!run.wait().unwrap().success());
    assert!(
        began.elapsed() < Duration::from_secs(10),
        "what it had started ran on"
    );
    assert_eq!(result(&place.lines()), "stopped");
}

#[test]
fn a_card_waits_for_its_answer() {
    use std::io::Write;
    let place = Place::new("card", &plan("true", "true"));
    let card = |place: &Path| {
        fs::read_dir(place.join("cards"))
            .into_iter()
            .flatten()
            .flatten()
            .map(|e| e.path())
            .find(|p| p.extension().is_some_and(|e| e == "json"))
    };
    let mut ask = place
        .command(&["ask"])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    ask.stdin
        .take()
        .unwrap()
        .write_all(
            br#"{"kind":"question","title":"Which?","options":[{"title":"A"},{"title":"B"}]}"#,
        )
        .unwrap();
    let began = Instant::now();
    let path = loop {
        if let Some(path) = card(&place.state()) {
            break path;
        }
        assert!(began.elapsed() < Duration::from_secs(10));
        thread::sleep(Duration::from_millis(50));
    };
    let id = path.file_stem().unwrap().to_str().unwrap().to_owned();
    let mut window = place
        .command(&["window"])
        .stdin(Stdio::piped())
        .stdout(Stdio::null())
        .spawn()
        .unwrap();
    let mut to = window.stdin.take().unwrap();
    writeln!(
        to,
        "{{\"id\":1,\"do\":\"answer\",\"card\":\"{id}\",\"word\":\"7\"}}"
    )
    .unwrap();
    thread::sleep(Duration::from_millis(600));
    assert!(
        ask.try_wait().unwrap().is_none(),
        "a word that is no answer was taken for one"
    );
    writeln!(
        to,
        "{{\"id\":2,\"do\":\"answer\",\"card\":\"{id}\",\"word\":\"1\"}}"
    )
    .unwrap();
    let out = ask.wait_with_output().unwrap();
    let said: Value = serde_json::from_slice(&out.stdout).unwrap();
    assert_eq!(said["word"], "1");
    drop(to);
    window.wait().unwrap();
}
