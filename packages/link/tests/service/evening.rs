//! The question in the evening from the service to a phone and back, up to the command that would
//! turn the desktop off (desk.rs has a stand-in for it).

use std::time::{Duration, SystemTime};

use super::desk::{Desk, Phone, wait};
use link::{BackupEnd, Evening, EveningState, Message, Power, Why};
use serde_json::{Value, json};

const FEATURES: [&str; 3] = ["locked", "power", link::EVENING];
const RUNNING: &str = "ActiveState=activating\n\nActiveState=inactive\n";

/// The clock of the desktop goes on from half past eleven in the evening.
struct Clock {
    ahead: u64,
}

impl Clock {
    fn late(desk: &Desk) -> Self {
        let since = SystemTime::now().duration_since(SystemTime::UNIX_EPOCH);
        let today = since.unwrap().as_secs() % 86400;
        let mut clock = Self {
            ahead: (23 * 3600 + 1800 + 86400 - today) % 86400,
        };
        clock.on(desk, 0);
        clock
    }

    fn on(&mut self, desk: &Desk, seconds: u64) {
        self.ahead += seconds;
        desk.write("ahead", &self.ahead.to_string());
    }
}

/// The shell says how long nobody was there, which makes the service look again.
fn unused(desk: &Desk, seconds: u32) {
    desk.present(true, &[seconds]);
}

fn stands(phone: &Phone, state: EveningState) -> Evening {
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

async fn yes(phone: &Phone, id: u64) {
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
    desk.write("units", "ActiveState=inactive\n\nActiveState=inactive\n");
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
    stands(&phone, EveningState::Closes);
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
