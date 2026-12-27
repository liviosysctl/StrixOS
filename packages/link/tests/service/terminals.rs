//! What works in a terminal, and what only stands there: whether the evening waits for it.

use std::fs::Permissions;
use std::os::unix::fs::PermissionsExt;
use std::time::{Duration, SystemTime};

use link::{EveningState, Message, Why};

use super::desk::{Desk, Phone, wait};
use super::evening::{Clock, FEATURES, stands, stays_on, unused, yes};

/// A process of the desktop's own list, in the terminal pts/1.
struct Program {
    pid: u32,
    name: &'static str,
    /// The shell of the terminal is 100.
    parent: u32,
}

const SHELL: Program = Program {
    pid: 100,
    name: "zsh",
    parent: 1,
};

/// It began four hours ago and used the processor for so many hundredths of a second since.
fn runs(desk: &Desk, program: &Program, used: u64) {
    let Program { pid, name, parent } = program;
    desk.write("proc/uptime", "20000.00 80000.00\n");
    desk.write(&format!("proc/{pid}/task/{pid}/io"), "rchar: 9\nwchar: 9\n");
    desk.write(
        &format!("proc/{pid}/stat"),
        &format!(
            "{pid} ({name}) S {parent} {pid} 100 34817 {pid} 0 0 0 0 0 {used} 0 0 0 20 0 1 0 560000 0 0\n"
        ),
    );
}

/// What was typed to start it.
fn typed(desk: &Desk, program: &Program, words: &[&str]) {
    let line = words.iter().map(|word| format!("{word}\0"));
    desk.write(
        &format!("proc/{}/cmdline", program.pid),
        &line.collect::<String>(),
    );
}

/// It belongs to root: what it reads and writes is told to nobody else.
fn of_root(desk: &Desk, program: &Program) {
    let pid = program.pid;
    desk.write(&format!("proc/{pid}/status"), "Uid:\t0\t0\t0\t0\n");
    let io = desk.path(&format!("proc/{pid}/task/{pid}/io"));
    std::fs::set_permissions(io, Permissions::from_mode(0o0)).unwrap();
}

/// The terminal pts/1 was written to so many seconds ago, by the clock of the desktop.
fn written(desk: &Desk, clock: &Clock, ago: u64) {
    desk.write("dev/pts/1", "");
    let file = std::fs::File::options()
        .write(true)
        .open(desk.path("dev/pts/1"))
        .unwrap();
    let now = SystemTime::now() + Duration::from_secs(clock.ahead);
    file.set_modified(now - Duration::from_secs(ago)).unwrap();
}

/// So many minutes go by, with a look in each.
async fn minutes(desk: &Desk, clock: &mut Clock, minutes: u64) {
    for _ in 0..minutes {
        clock.on(desk, 60);
        unused(desk, 1800);
        tokio::time::sleep(Duration::from_millis(150)).await;
    }
}

async fn begins(desk: &Desk) -> (Clock, Phone) {
    let clock = Clock::late(desk);
    runs(desk, &SHELL, 300);
    written(desk, &clock, 7200);
    (clock, desk.phone(&FEATURES).await)
}

#[tokio::test(flavor = "multi_thread")]
async fn what_only_shows_something_and_what_rests_keep_nothing_on() {
    let desk = Desk::new();
    let (mut clock, phone) = begins(&desk).await;
    let shows = Program {
        pid: 101,
        name: ".btop-wrapped",
        parent: 100,
    };
    let rests = Program {
        pid: 102,
        name: ".claude-wrapped",
        parent: 100,
    };
    runs(&desk, &shows, 900_000);
    // it did a lot, nobody knows when: that takes ten minutes to see
    runs(&desk, &rests, 360_000);
    minutes(&desk, &mut clock, 12).await;
    let question = stands(&phone, EveningState::Asks);
    assert_eq!(question.why, Why::Nothing, "{}", question.text);
    yes(&phone, question.id).await;
    stands(&phone, EveningState::Counts);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_program_is_waited_for_until_it_has_rested() {
    let desk = Desk::new();
    let (mut clock, phone) = begins(&desk).await;
    let build = Program {
        pid: 101,
        name: "make",
        parent: 100,
    };
    runs(&desk, &build, 5_000);
    minutes(&desk, &mut clock, 1).await;
    runs(&desk, &build, 9_000);
    minutes(&desk, &mut clock, 1).await;
    let question = stands(&phone, EveningState::Asks);
    assert_eq!(question.why, Why::Terminal);
    yes(&phone, question.id).await;
    stands(&phone, EveningState::Waits);
    // it goes on without the processor, and says something now and then
    for _ in 0..4 {
        written(&desk, &clock, 0);
        minutes(&desk, &mut clock, 4).await;
    }
    let plan = desk.call("evening", serde_json::Value::Null).unwrap();
    assert_eq!(plan["plan"]["state"], "waits", "{plan}");
    minutes(&desk, &mut clock, 8).await;
    stands(&phone, EveningState::Counts);
}

#[tokio::test(flavor = "multi_thread")]
async fn an_editor_has_to_be_let_go() {
    let desk = Desk::new();
    let (mut clock, phone) = begins(&desk).await;
    let editor = Program {
        pid: 101,
        name: ".nvim-wrapped",
        parent: 100,
    };
    runs(&desk, &editor, 40);
    minutes(&desk, &mut clock, 1).await;
    let question = stands(&phone, EveningState::Asks);
    let says = "An editor is open in a terminal, maybe with unsaved text.";
    assert_eq!((question.why, question.text.as_str()), (Why::Nothing, says));
    yes(&phone, question.id).await;
    let stays = stands(&phone, EveningState::Stays);
    assert_eq!((stays.text.as_str(), stays.anyway), (says, true));
    stays_on(&desk, &mut clock).await;
    let anyway = Message::EveningAnswer {
        id: question.id,
        off: true,
        anyway: true,
    };
    phone.says(anyway).await;
    wait("the end", || {
        desk.log().contains("hand poweroff").then_some(())
    });
}

#[tokio::test(flavor = "multi_thread")]
async fn the_colours_of_a_new_plate_wake_nothing() {
    let desk = Desk::new();
    let (mut clock, phone) = begins(&desk).await;
    let idle = Program {
        pid: 101,
        name: ".claude-wrapped",
        parent: 100,
    };
    runs(&desk, &idle, 40);
    minutes(&desk, &mut clock, 1).await;
    let question = stands(&phone, EveningState::Asks);
    // the theme moves on, and the program draws itself anew
    desk.write("run/strix/theme/tokens.json", "{}");
    let theme = std::fs::File::options()
        .write(true)
        .open(desk.path("run/strix/theme/tokens.json"))
        .unwrap();
    let now = SystemTime::now() + Duration::from_secs(clock.ahead);
    theme.set_modified(now - Duration::from_secs(3)).unwrap();
    written(&desk, &clock, 1);
    yes(&phone, question.id).await;
    stands(&phone, EveningState::Counts);
}

#[tokio::test(flavor = "multi_thread")]
async fn an_open_ssh_is_named_and_not_waited_for() {
    let desk = Desk::new();
    let (mut clock, phone) = begins(&desk).await;
    let ssh = Program {
        pid: 101,
        name: "ssh",
        parent: 100,
    };
    runs(&desk, &ssh, 40);
    let words = [
        "ssh",
        "-p",
        "2222",
        "-ikey",
        "ada@hv01",
        "make",
        "TOKEN=abc",
    ];
    typed(&desk, &ssh, &words);
    minutes(&desk, &mut clock, 1).await;
    let question = stands(&phone, EveningState::Asks);
    let says = "Connected to hv01 in a terminal.";
    assert_eq!((question.why, question.text.as_str()), (Why::Nothing, says));
    yes(&phone, question.id).await;
    stands(&phone, EveningState::Counts);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_program_of_root_is_asked_about() {
    let desk = Desk::new();
    let (mut clock, phone) = begins(&desk).await;
    let python = Program {
        pid: 101,
        name: "python3",
        parent: 100,
    };
    runs(&desk, &python, 40);
    of_root(&desk, &python);
    minutes(&desk, &mut clock, 1).await;
    let question = stands(&phone, EveningState::Asks);
    let says = "A program of root is open in a terminal, it cannot be read.";
    assert_eq!((question.why, question.text.as_str()), (Why::Nothing, says));
    yes(&phone, question.id).await;
    stands(&phone, EveningState::Counts);
}

#[tokio::test(flavor = "multi_thread")]
async fn an_instance_somebody_is_in_is_named_and_not_waited_for() {
    let desk = Desk::new();
    let (mut clock, phone) = begins(&desk).await;
    let incus = Program {
        pid: 101,
        name: "incus",
        parent: 100,
    };
    runs(&desk, &incus, 40);
    let words = [
        "incus",
        "exec",
        "--env",
        "TOKEN=abc",
        "lab:web",
        "--",
        "su",
        "-l",
    ];
    typed(&desk, &incus, &words);
    minutes(&desk, &mut clock, 1).await;
    let question = stands(&phone, EveningState::Asks);
    let says = "Connected to web in a terminal.";
    assert_eq!((question.why, question.text.as_str()), (Why::Nothing, says));
    yes(&phone, question.id).await;
    stands(&phone, EveningState::Counts);
}
