//! The question in the evening from the service to a phone and back, up to the command that would
//! turn the desktop off (desk.rs has a stand-in for it).

use std::time::{Duration, SystemTime};

use super::desk::{Desk, IDLE, Phone, wait};
use link::{BackupEnd, Evening, EveningState, Message, Power, Why};
use serde_json::{Value, json};

pub const FEATURES: [&str; 3] = ["locked", "power", link::EVENING];
const RUNNING: &str = "ActiveState=activating\n\nActiveState=inactive\n";

/// The clock of the desktop goes on from half past eleven in the evening.
pub struct Clock {
    pub ahead: u64,
}

impl Clock {
    pub fn late(desk: &Desk) -> Self {
        let since = SystemTime::now().duration_since(SystemTime::UNIX_EPOCH);
        let today = since.unwrap().as_secs() % 86400;
        let mut clock = Self {
            ahead: (23 * 3600 + 1800 + 86400 - today) % 86400,
        };
        clock.on(desk, 0);
        clock
    }

    pub fn on(&mut self, desk: &Desk, seconds: u64) {
        self.ahead += seconds;
        desk.write("ahead", &self.ahead.to_string());
    }
}

/// The shell says how long nobody was there, which makes the service look again.
pub fn unused(desk: &Desk, seconds: u32) {
    desk.present(true, &[seconds]);
}

pub fn stands(phone: &Phone, state: EveningState) -> Evening {
    phone.hears(&format!("{state:?}"), |m| match m {
        Message::Evening {
            evening: Some(evening),
        } if evening.state == state => Some(evening.clone()),
        _ => None,
    })
}

fn nothing(phone: &Phone) {
    phone.hears("that there is nothing", |m| {
        (*m == Message::Evening { evening: None }).then_some(())
    });
}

/// The countdown is over, and the windows were asked to close.
fn windows_asked(desk: &Desk, phone: &Phone) {
    stands(phone, EveningState::Closes);
    wait("the windows are asked", || {
        (!desk.dispatched().is_empty()).then_some(())
    });
}

pub async fn yes(phone: &Phone, id: u64) {
    let answer = Message::EveningAnswer {
        id,
        off: true,
        anyway: false,
    };
    phone.says(answer).await;
}

#[tokio::test(flavor = "multi_thread")]
async fn a_yes_turns_it_off_once_the_backup_is_done() {
    let desk = Desk::new();
    desk.compositor_locked
        .store(true, std::sync::atomic::Ordering::SeqCst);
    desk.write("units", RUNNING);
    desk.write("var/lib/strix/backup/status.json", r#"{"state":"running"}"#);
    let mut clock = Clock::late(&desk);
    let phone = desk.phone(&FEATURES).await;
    let old = desk.phone(&["locked", "power"]).await;
    nothing(&phone);
    // somebody was there a moment ago
    unused(&desk, 300);
    phone.forgets();
    unused(&desk, 1800);
    let question = stands(&phone, EveningState::Asks);
    assert_eq!(question.why, Why::Backup);
    assert_eq!(question.text, "Its backup is running.");

    // a phone that comes later sees it too
    let second = desk.phone(&FEATURES).await;
    assert_eq!(stands(&second, EveningState::Asks), question);

    yes(&phone, question.id).await;
    stands(&second, EveningState::Waits);
    desk.write("units", IDLE);
    desk.write("var/lib/strix/backup/status.json", r#"{"state":"ok"}"#);
    unused(&desk, 1800);
    let counts = stands(&phone, EveningState::Counts);
    let shell = desk.call("evening", Value::Null).unwrap();
    assert_eq!(shell["from"], 23);
    assert_eq!(shell["plan"]["until"], json!(counts.until.unwrap()));
    assert!((55..=60).contains(&shell["left"].as_u64().unwrap()));

    clock.on(&desk, 60);
    unused(&desk, 1800);
    let off = stands(&second, EveningState::Off);
    assert_eq!(off.backup, Some(BackupEnd::Done));
    wait("the end", || {
        desk.log().contains("hand poweroff").then_some(())
    });
    // the list of open apps was held before the windows were asked, and stays so
    let log = desk.log();
    assert!(
        log.contains("hand --user stop strix-session.service"),
        "{log}"
    );
    assert!(!log.contains("hand --user start"), "{log}");
    assert_eq!(
        desk.dispatched(),
        ["dispatch hl.dsp.window.close({ window = \"address:0xaa\" })"]
    );
    let evening = |m: &Message| matches!(m, Message::Evening { .. });
    assert!(!old.heard.lock().unwrap().iter().any(evening));
}

#[tokio::test(flavor = "multi_thread")]
async fn a_key_in_the_last_minute_keeps_it_on() {
    let desk = Desk::new();
    let mut clock = Clock::late(&desk);
    let phone = desk.phone(&FEATURES).await;
    unused(&desk, 1800);
    let question = stands(&phone, EveningState::Asks);
    assert_eq!(question.why, Why::Nothing);
    yes(&phone, question.id).await;
    stands(&phone, EveningState::Counts);
    // both of the shell's watches end with the same key
    desk.present(true, &[300, 0]);
    let stays = stands(&phone, EveningState::Stays);
    assert_eq!(stays.text, "Somebody is using it.");
    unused(&desk, 1800);
    clock.on(&desk, 120);
    unused(&desk, 1800);
    tokio::time::sleep(Duration::from_millis(500)).await;
    assert!(!desk.log().contains("hand"), "{}", desk.log());
    assert!(desk.dispatched().is_empty());
}

#[tokio::test(flavor = "multi_thread")]
async fn the_desktop_cancels_and_off_means_off() {
    let desk = Desk::new();
    let mut clock = Clock::late(&desk);
    let phone = desk.phone(&FEATURES).await;
    unused(&desk, 1800);
    let question = stands(&phone, EveningState::Asks);
    yes(&phone, question.id).await;
    stands(&phone, EveningState::Counts);
    phone.forgets();
    let shell = desk.call("evening.cancel", Value::Null).unwrap();
    assert_eq!(shell, json!({ "from": 23, "plan": null, "left": null }));
    nothing(&phone);

    assert!(desk.call("evening.set", json!({})).is_err());
    assert!(desk.call("evening.set", json!({ "hour": 24 })).is_err());
    let shell = desk.call("evening.set", json!({ "off": true })).unwrap();
    assert_eq!(shell, json!({ "from": null, "plan": null, "left": null }));
    phone.forgets();
    // the next evening
    clock.on(&desk, 86400);
    unused(&desk, 1800);
    tokio::time::sleep(Duration::from_millis(500)).await;
    assert!(phone.heard.lock().unwrap().is_empty());
    assert!(!desk.log().contains("hand"), "{}", desk.log());
}

#[tokio::test(flavor = "multi_thread")]
async fn an_unsaved_text_and_a_refusal_are_told() {
    let desk = Desk::new();
    desk.unsaved
        .store(true, std::sync::atomic::Ordering::SeqCst);
    let mut clock = Clock::late(&desk);
    let phone = desk.phone(&FEATURES).await;
    unused(&desk, 1800);
    let question = stands(&phone, EveningState::Asks);
    yes(&phone, question.id).await;
    stands(&phone, EveningState::Counts);
    clock.on(&desk, 60);
    unused(&desk, 1800);
    windows_asked(&desk, &phone);
    clock.on(&desk, 20);
    let stays = stands(&phone, EveningState::Stays);
    assert_eq!(stays.text, "Notes wants to know something first.");
    assert!(stays.anyway);
    wait("the list of open apps goes on", || {
        let on = "hand --user start strix-session.service";
        desk.log().contains(on).then_some(())
    });
    assert!(!desk.log().contains("hand poweroff"));

    // "Turn off anyway", and the system says no
    desk.write(
        "inhibitors",
        "[{\"who\":\"Disk check\",\"why\":\"A disk is being repaired\",\"what\":\"shutdown\",\"mode\":\"block\"}]\n",
    );
    desk.hand("echo 'Call to PowerOff failed' >&2; exit 1");
    phone.forgets();
    let anyway = Message::EveningAnswer {
        id: question.id,
        off: true,
        anyway: true,
    };
    phone.says(anyway).await;
    let stays = stands(&phone, EveningState::Stays);
    assert_eq!(
        stays.text,
        "Disk check keeps it on: A disk is being repaired."
    );
    assert!(!stays.anyway);

    // the button of the phone hears it as well
    phone
        .says(Message::Power {
            action: Power::Shutdown,
        })
        .await;
    let why = phone.hears("why it did not", |m| match m {
        Message::NotDone { why } => Some(why.clone()),
        _ => None,
    });
    assert_eq!(
        why,
        "The PC did not turn off. Disk check keeps it on: A disk is being repaired."
    );
}

/// Asked, answered with yes, and it counts.
async fn counts(desk: &Desk, phone: &Phone) -> u64 {
    unused(desk, 1800);
    let question = stands(phone, EveningState::Asks);
    yes(phone, question.id).await;
    stands(phone, EveningState::Counts);
    question.id
}

/// Several looks later it is still on, and nothing else was done to it.
pub async fn stays_on(desk: &Desk, clock: &mut Clock) {
    for _ in 0..4 {
        clock.on(desk, 30);
        unused(desk, 1800);
        tokio::time::sleep(Duration::from_millis(400)).await;
    }
    assert!(!desk.log().contains("hand poweroff"), "{}", desk.log());
}

#[tokio::test(flavor = "multi_thread")]
async fn a_title_that_is_no_utf8_hides_no_window() {
    let desk = Desk::new();
    let title =
        b"[{\"address\":\"0xaa\",\"class\":\"notes\",\"title\":\"caf\xe9\",\"mapped\":true}]";
    *desk.windows.lock().unwrap() = Some(title.to_vec());
    let mut clock = Clock::late(&desk);
    let phone = desk.phone(&FEATURES).await;
    counts(&desk, &phone).await;
    clock.on(&desk, 60);
    unused(&desk, 1800);
    windows_asked(&desk, &phone);
    clock.on(&desk, 20);
    let stays = stands(&phone, EveningState::Stays);
    assert_eq!(stays.text, "Notes wants to know something first.");
    stays_on(&desk, &mut clock).await;
}

#[tokio::test(flavor = "multi_thread")]
async fn a_list_of_windows_that_cannot_be_read_keeps_it_on() {
    let desk = Desk::new();
    let mut clock = Clock::late(&desk);
    let phone = desk.phone(&FEATURES).await;
    counts(&desk, &phone).await;
    clock.on(&desk, 60);
    *desk.windows.lock().unwrap() = Some(b"[{\"address\":".to_vec());
    unused(&desk, 1800);
    stays_on(&desk, &mut clock).await;
    let waits = desk.call("evening", Value::Null).unwrap();
    assert_eq!(
        waits["plan"]["text"],
        "It cannot see which windows are open."
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn a_backup_that_cannot_be_looked_at_keeps_it_on() {
    let desk = Desk::new();
    desk.write("units", RUNNING);
    desk.write("var/lib/strix/backup/status.json", r#"{"state":"running"}"#);
    let mut clock = Clock::late(&desk);
    let phone = desk.phone(&FEATURES).await;
    unused(&desk, 1800);
    let question = stands(&phone, EveningState::Asks);
    yes(&phone, question.id).await;
    stands(&phone, EveningState::Waits);
    desk.write("broken", "");
    stays_on(&desk, &mut clock).await;
    assert!(desk.dispatched().is_empty());
    // it can look again, and the backup still runs
    std::fs::remove_file(desk.path("broken")).unwrap();
    phone.forgets();
    unused(&desk, 1800);
    let waits = stands(&phone, EveningState::Waits);
    assert_eq!(waits.text, "Its backup is running.");
}

#[tokio::test(flavor = "multi_thread")]
async fn anyway_does_not_cut_off_whoever_is_logged_in_from_outside() {
    let desk = Desk::new();
    desk.unsaved
        .store(true, std::sync::atomic::Ordering::SeqCst);
    let mut clock = Clock::late(&desk);
    let phone = desk.phone(&FEATURES).await;
    let id = counts(&desk, &phone).await;
    clock.on(&desk, 60);
    unused(&desk, 1800);
    windows_asked(&desk, &phone);
    clock.on(&desk, 20);
    stands(&phone, EveningState::Stays);
    desk.write("sessions", "3 1000 ada - 900 user pts/0 no -\n");
    desk.write("logins", "Remote=yes\nState=active\n");
    phone.forgets();
    let anyway = Message::EveningAnswer {
        id,
        off: true,
        anyway: true,
    };
    phone.says(anyway).await;
    let stays = stands(&phone, EveningState::Stays);
    assert_eq!(stays.text, "Somebody is logged in from outside.");
    stays_on(&desk, &mut clock).await;
}

#[tokio::test(flavor = "multi_thread")]
async fn after_a_cancel_no_window_closes() {
    let desk = Desk::new();
    // the service that keeps the list of open apps takes its time to stop
    desk.hand("[ \"$2\" = stop ] && sleep 2; echo \"done $*\" >> \"$LOG\"");
    std::os::unix::fs::symlink(which("sleep"), desk.path("bin/sleep")).unwrap();
    let mut clock = Clock::late(&desk);
    let phone = desk.phone(&FEATURES).await;
    counts(&desk, &phone).await;
    clock.on(&desk, 60);
    unused(&desk, 1800);
    wait("that it begins", || {
        desk.log().contains("hand --user stop").then_some(())
    });
    desk.call("evening.cancel", Value::Null).unwrap();
    tokio::time::sleep(Duration::from_secs(3)).await;
    assert!(desk.dispatched().is_empty(), "{:?}", desk.dispatched());
    assert!(!desk.log().contains("poweroff"), "{}", desk.log());
    // and the list goes on, whatever came first
    let log = desk.log();
    let last = log.lines().rfind(|line| line.starts_with("done"));
    assert_eq!(last, Some("done --user start strix-session.service"));
}

fn which(program: &str) -> std::path::PathBuf {
    let path = std::env::var("PATH").unwrap();
    let mut found = std::env::split_paths(&path).map(|dir| dir.join(program));
    found.find(|file| file.exists()).unwrap()
}

#[tokio::test(flavor = "multi_thread")]
async fn a_shell_that_hangs_does_not_say_that_nobody_is_there() {
    let desk = Desk::new();
    let mut clock = Clock::late(&desk);
    let phone = desk.phone(&FEATURES).await;
    counts(&desk, &phone).await;
    desk.shell_hangs();
    let waits = stands(&phone, EveningState::Waits);
    assert_eq!(waits.text, "It cannot see whether somebody is using it.");
    clock.on(&desk, 60);
    tokio::time::sleep(Duration::from_secs(6)).await;
    assert!(!desk.log().contains("hand"), "{}", desk.log());
}

#[tokio::test(flavor = "multi_thread")]
async fn a_film_in_any_player_or_window_keeps_it_on() {
    let desk = Desk::new();
    desk.write("players", "Paused\nPlaying\n");
    let mut clock = Clock::late(&desk);
    let phone = desk.phone(&FEATURES).await;
    unused(&desk, 1800);
    tokio::time::sleep(Duration::from_secs(1)).await;
    let asked = |m: &Message| matches!(m, Message::Evening { evening: Some(_) });
    assert!(!phone.heard.lock().unwrap().iter().any(asked));
    desk.write("players", "");
    counts(&desk, &phone).await;
    // a browser that shows a film full screen names no player, only that the screen has to stay on
    let film =
        json!([{ "address": "0xaa", "class": "browser", "mapped": true, "inhibitingIdle": true }]);
    *desk.windows.lock().unwrap() = Some(film.to_string().into_bytes());
    clock.on(&desk, 10);
    unused(&desk, 1800);
    let stays = stands(&phone, EveningState::Stays);
    assert_eq!(stays.text, "Something is playing on it.");
}

#[tokio::test(flavor = "multi_thread")]
async fn a_yes_from_before_a_sleep_counts_for_nothing() {
    let desk = Desk::new();
    let mut clock = Clock::late(&desk);
    let phone = desk.phone(&FEATURES).await;
    unused(&desk, 1800);
    let question = stands(&phone, EveningState::Asks);
    phone.forgets();
    // it slept until the morning, and the phone answers before it looked around
    clock.on(&desk, 9 * 3600);
    yes(&phone, question.id).await;
    nothing(&phone);
    clock.on(&desk, 60);
    stays_on(&desk, &mut clock).await;
    let evening = |m: &Message| matches!(m, Message::Evening { evening: Some(_) });
    assert!(!phone.heard.lock().unwrap().iter().any(evening));
}
