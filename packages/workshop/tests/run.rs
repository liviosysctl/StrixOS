//! Whole runs in a repository made for it: what is written down, what stops one, and what it waits for.

mod common;

use common::*;
use std::{
    fs::{self, File},
    process::Command,
    thread,
    time::{Duration, Instant},
};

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
fn green_is_only_what_was_tested() {
    // Another commit lies there before the step is done
    let git = "git -c user.name=a -c user.email=a@b commit -q --allow-empty -m Next";
    let place = Place::new("moved", &plan(git, "true"));
    assert!(!place.run(&["run", "main"]).status.success());
    let lines = place.lines();
    assert_eq!(
        ended(&lines, "quick").last().unwrap().1,
        "Another commit lies there since it began"
    );
    // What was green with open files says nothing of the commit
    let place = Place::new("dirty", &plan("test -e new", "true"));
    fs::write(place.repo().join("new"), "").unwrap();
    assert!(place.run(&["run", "working"]).status.success());
    fs::remove_file(place.repo().join("new")).unwrap();
    assert!(!place.run(&["run", "working"]).status.success());
    // And a kind nobody made a step for is no run
    let none = place.run(&["run", "large"]);
    assert!(
        !none.status.success() && String::from_utf8_lossy(&none.stderr).contains("has no step")
    );
}

#[test]
fn what_a_step_leaves_behind_holds_nothing_up() {
    let place = Place::new("left", &plan("sleep 60 & echo done", "true"));
    let began = Instant::now();
    assert!(place.run(&["run", "main"]).status.success());
    assert!(began.elapsed() < Duration::from_secs(10));
    // One that does not want to stop is ended all the same
    let place = Place::new(
        "deaf",
        &plan("trap '' TERM; while :; do sleep 1; done", "true"),
    );
    let mut run = place.start(&["run", "main"]);
    place.until(|l| l.last().is_some_and(|l| l["id"] == "quick"));
    thread::sleep(Duration::from_millis(300));
    let kill = Command::new("kill").arg(run.id().to_string()).status();
    assert!(kill.unwrap().success());
    let began = Instant::now();
    assert!(!run.wait().unwrap().success());
    assert!(began.elapsed() < Duration::from_secs(10));
    assert_eq!(result(&place.lines()), "stopped");
}
