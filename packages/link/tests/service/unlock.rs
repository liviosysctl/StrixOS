//! The question of the lock screen on its way to the phone and back: what the link lets through,
//! with a verifier that stands in for the service of root (packages/unlock has the real one).

use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::UnixListener;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use super::desk::{Desk, Phone, wait};
use link::unlock::Challenge;
use link::{Fingerprint, Message};
use serde_json::{Value, json};

const NEW: [&str; 3] = ["touch", "locked", "unlock"];

/// Says how it stands, and takes the right away; what it was called with is written down.
struct Verifier {
    status: Arc<Mutex<Value>>,
    called: Arc<Mutex<Vec<String>>>,
}

impl Verifier {
    fn beside(desk: &Desk) -> Self {
        let status = Arc::new(Mutex::new(json!({ "on": false })));
        let called = Arc::new(Mutex::new(Vec::new()));
        let path = desk.path("run/strix/unlock.sock");
        let _ = std::fs::remove_file(&path);
        let listener = UnixListener::bind(&path).unwrap();
        let (now, calls) = (status.clone(), called.clone());
        std::thread::spawn(move || {
            while let Ok((mut stream, _)) = listener.accept() {
                let mut line = String::new();
                let mut reader = BufReader::new(stream.try_clone().unwrap());
                reader.read_line(&mut line).unwrap();
                let call: Value = serde_json::from_str(&line).unwrap_or_default();
                let method = call["method"].as_str().unwrap_or_default().to_owned();
                let mut now = now.lock().unwrap();
                let result = match method.as_str() {
                    "withdraw" => {
                        *now = json!({ "on": false });
                        json!(true)
                    }
                    _ => now.clone(),
                };
                calls.lock().unwrap().push(method);
                let _ = writeln!(stream, "{}", json!({ "id": call["id"], "result": result }));
            }
        });
        Self { status, called }
    }

    fn has(&self, phone: &str) {
        *self.status.lock().unwrap() = json!({ "on": true, "name": "Test phone", "phone": phone, "since": 1, "last": null, "closed": null });
    }

    fn withdrew(&self) -> bool {
        self.called.lock().unwrap().iter().any(|m| m == "withdraw")
    }
}

fn device(desk: &Desk) -> Value {
    desk.call("status", Value::Null).unwrap()["devices"][0].clone()
}

/// A text as the verifier writes it, for this phone.
fn text(desk: &Desk, phone: &str) -> String {
    let own = desk.fingerprint();
    let challenge = Challenge {
        pc: own,
        phone: Fingerprint::decode(phone).unwrap(),
        uid: 1000,
        session: "a-start/2".into(),
        nonce: "0f".repeat(32),
    };
    challenge.text()
}

/// Asks beside the test, as the PAM service does.
fn ask(desk: &Desk, phone: &str, text: &str) -> std::thread::JoinHandle<Result<Value, String>> {
    let (socket, params) = (desk.socket(), json!({ "text": text, "phone": phone }));
    std::thread::spawn(move || {
        link::control::ask(&socket, "unlock.ask", params, Duration::from_secs(40))
    })
}

fn asked(message: &Message) -> Option<(u64, String)> {
    match message {
        Message::UnlockAsk { id, text, .. } => Some((*id, text.clone())),
        _ => None,
    }
}

fn done(message: &Message) -> Option<bool> {
    match message {
        Message::UnlockDone { unlocked, .. } => Some(*unlocked),
        _ => None,
    }
}

fn forgets(message: &Message) -> Option<()> {
    (*message == Message::UnlockForget).then_some(())
}

async fn answers(phone: &Phone, id: u64, signature: Option<&str>, why: Option<&str>) {
    phone
        .says(Message::UnlockAnswer {
            id,
            signature: signature.map(str::to_owned),
            why: why.map(str::to_owned),
        })
        .await;
}

#[tokio::test(flavor = "multi_thread")]
async fn the_question_goes_to_the_phone_and_the_answer_back() {
    let desk = Desk::new();
    let verifier = Verifier::beside(&desk);
    let phone = desk.phone(&NEW).await;
    // it may still have a key from before: nobody here knows it
    phone.hears("that its key is not used", forgets);
    let name = device(&desk)["fingerprint"].as_str().unwrap().to_owned();
    verifier.has(&name);
    desk.locks(true);
    let status = desk.call("unlock", Value::Null).unwrap();
    assert_eq!(status["ready"], json!(true), "{status}");

    let text = text(&desk, &name);
    let answer = ask(&desk, &name, &text);
    let (id, said) = phone.hears("the question", asked);
    assert_eq!(said, text);
    // another question's number is no answer
    answers(&phone, id + 1, Some("d3Jvbmc="), None).await;
    answers(&phone, id, Some("c2lnbmVk"), None).await;
    let signature = answer.join().unwrap().unwrap();
    assert_eq!(signature, json!({ "signature": "c2lnbmVk" }));
    // the verifier is asked by the PAM service now; until then the phone's question stays
    assert_eq!(phone.heard.lock().unwrap().iter().find_map(done), None);
    desk.call("unlock.over", json!({ "unlocked": true, "why": null }))
        .unwrap();
    assert!(phone.hears("that it is open", done));
    wait("the notification", || {
        let log = desk.log();
        log.contains("Unlocked with the phone Test phone opened the lock screen.")
            .then_some(())
    });
}

#[tokio::test(flavor = "multi_thread")]
async fn a_no_and_a_password_that_was_faster() {
    let desk = Desk::new();
    let verifier = Verifier::beside(&desk);
    let phone = desk.phone(&NEW).await;
    let name = device(&desk)["fingerprint"].as_str().unwrap().to_owned();
    verifier.has(&name);
    desk.locks(true);
    let text = text(&desk, &name);
    for (why, words) in [
        ("no", "The phone said no"),
        ("finger", "Your password, please"),
        ("busy", "The phone did not answer"),
    ] {
        phone.forgets();
        let answer = ask(&desk, &name, &text);
        let (id, _) = phone.hears("the question", asked);
        answers(&phone, id, None, Some(why)).await;
        assert_eq!(answer.join().unwrap(), Err(words.into()));
        assert!(!phone.hears("that it is over", done));
    }
    // the lock screen took the password meanwhile
    phone.forgets();
    let answer = ask(&desk, &name, &text);
    let (id, _) = phone.hears("the question", asked);
    desk.call("unlock.over", json!({ "unlocked": false }))
        .unwrap();
    assert!(!phone.hears("that it is over", done));
    assert!(answer.join().unwrap().is_err());
    // the late answer finds nobody, and does not count for the next question
    phone.forgets();
    let answer = ask(&desk, &name, &text);
    answers(&phone, id, Some("bGF0ZQ=="), None).await;
    let (id, _) = phone.hears("the next question", asked);
    answers(&phone, id, Some("bmV3"), None).await;
    assert_eq!(answer.join().unwrap(), Ok(json!({ "signature": "bmV3" })));
}

#[tokio::test(flavor = "multi_thread")]
async fn what_the_link_does_not_let_through() {
    let desk = Desk::new();
    let verifier = Verifier::beside(&desk);
    let phone = desk.phone(&NEW).await;
    let name = device(&desk)["fingerprint"].as_str().unwrap().to_owned();
    verifier.has(&name);
    let good = text(&desk, &name);
    let refused = |phone: &str, text: &str| ask(&desk, phone, text).join().unwrap().unwrap_err();

    desk.locks(false);
    assert_eq!(refused(&name, &good), "The PC is not locked");
    desk.locks(true);
    assert_eq!(
        refused(&name, "strix-unlock-1\nand more\n"),
        "That is not a question for a phone"
    );
    // a text for another phone, or of another PC
    let other = desk.fingerprint().encode();
    assert_eq!(
        refused(&other, &good),
        "That is a question for another phone"
    );
    assert_eq!(
        refused(&other, &good.replace(&name, &other)),
        "The phone is not connected"
    );
    // the phone presses Enter itself
    phone
        .says(Message::Key {
            key: link::Key::Enter,
            modifiers: Vec::new(),
        })
        .await;
    tokio::time::sleep(Duration::from_millis(300)).await;
    assert_eq!(
        refused(&name, &good),
        "Press Enter at the PC, not on the phone"
    );
    tokio::time::sleep(Duration::from_secs(3)).await;
    assert_eq!(phone.heard.lock().unwrap().iter().find_map(asked), None);
    let answer = ask(&desk, &name, &good);
    let (id, _) = phone.hears("the question", asked);
    // the phone goes: nobody waits the whole time for it
    answers(&phone, id, None, Some("no")).await;
    assert!(answer.join().unwrap().is_err());
}

#[tokio::test(flavor = "multi_thread")]
async fn over_tailscale_nobody_is_at_home() {
    let desk = Desk::new();
    let verifier = Verifier::beside(&desk);
    let _phone = desk.phone(&NEW).await;
    let name = device(&desk)["fingerprint"].as_str().unwrap().to_owned();
    desk.write("from", "100.101.102.103");
    let why = "The phone comes in over Tailscale, so the PC cannot tell that it is at home. \
               Both have to be in the same network.";
    let there = device(&desk);
    assert_eq!(
        (&there["unlock"], &there["unlock_why"]),
        (&json!(false), &json!(why))
    );
    verifier.has(&name);
    desk.locks(true);
    let status = desk.call("unlock", Value::Null).unwrap();
    assert_eq!(
        (&status["ready"], &status["why"]),
        (&json!(false), &json!(why))
    );
    let refused = ask(&desk, &name, &text(&desk, &name)).join().unwrap();
    assert_eq!(refused.unwrap_err(), "Not at home, use your password");
    // and at home again
    std::fs::remove_file(desk.path("from")).unwrap();
    let status = desk.call("unlock", Value::Null).unwrap();
    assert_eq!(
        (&status["ready"], &status["why"]),
        (&json!(true), &Value::Null)
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn an_older_app_is_not_asked() {
    let desk = Desk::new();
    let verifier = Verifier::beside(&desk);
    let phone = desk.phone(&["touch", "locked"]).await;
    let about = device(&desk);
    assert_eq!(about["unlock"], json!(false));
    assert_eq!(
        about["unlock_why"],
        "The app on this phone cannot do it yet."
    );
    let name = about["fingerprint"].as_str().unwrap().to_owned();
    let enrol = desk.call("unlock.enrol", json!({ "fingerprint": name }));
    assert_eq!(enrol, Err("The app on this phone cannot do it yet.".into()));
    verifier.has(&name);
    desk.locks(true);
    let text = text(&desk, &name);
    let answer = ask(&desk, &name, &text).join().unwrap();
    assert_eq!(answer, Err("The phone did not answer".into()));
    let heard = phone.heard.lock().unwrap();
    assert!(heard.iter().all(|m| forgets(m).is_none()));
}

#[tokio::test(flavor = "multi_thread")]
async fn setting_up_and_taking_away() {
    let desk = Desk::new();
    let verifier = Verifier::beside(&desk);
    let phone = desk.phone(&NEW).await;
    phone.hears("that its key is not used", forgets);
    let name = device(&desk)["fingerprint"].as_str().unwrap().to_owned();
    let enrol = || {
        let (socket, params) = (desk.socket(), json!({ "fingerprint": name }));
        std::thread::spawn(move || {
            link::control::ask(&socket, "unlock.enrol", params, Duration::from_secs(20))
        })
    };
    let question = |m: &Message| match m {
        Message::UnlockEnrol { id } => Some(*id),
        _ => None,
    };
    desk.locks(true);
    assert_eq!(enrol().join().unwrap(), Err("The PC is locked.".into()));
    desk.locks(false);

    // the phone says why it has no key
    let answer = enrol();
    let id = phone.hears("the question for a key", question);
    let why = "This phone has no strong fingerprint.";
    phone
        .says(Message::UnlockKey {
            id,
            key: None,
            why: Some(why.into()),
        })
        .await;
    assert_eq!(answer.join().unwrap(), Err(why.into()));

    // a key, and then a no at the desktop: the phone deletes it
    phone.forgets();
    let answer = enrol();
    let id = phone.hears("the question for a key", question);
    phone
        .says(Message::UnlockKey {
            id,
            key: Some("YSBrZXk=".into()),
            why: None,
        })
        .await;
    let made = answer.join().unwrap().unwrap();
    assert_eq!(made["code"], json!(link::unlock::code(b"a key")));
    assert_eq!(made["phone"]["phone"], json!(name));
    assert_eq!(made["phone"]["pc"], json!(desk.fingerprint().encode()));
    assert_eq!(made["phone"]["key"], json!("YSBrZXk="));
    desk.call("unlock.cancel", Value::Null).unwrap();
    phone.hears("that its key goes", forgets);

    // withdrawn at the desktop
    verifier.has(&name);
    phone.forgets();
    assert_eq!(desk.call("unlock.withdraw", Value::Null), Ok(json!(true)));
    phone.hears("that its key goes", forgets);
    assert!(verifier.withdrew());

    // and on the phone
    verifier.called.lock().unwrap().clear();
    verifier.has(&name);
    phone.says(Message::UnlockForget).await;
    wait("the verifier to forget", || {
        verifier.withdrew().then_some(())
    });

    // a phone that is not paired any more unlocks nothing either
    verifier.called.lock().unwrap().clear();
    verifier.has(&name);
    desk.call("forget", json!({ "fingerprint": name })).unwrap();
    assert!(verifier.withdrew());
}
