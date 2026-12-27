//! The service on a real socket, with a machine that stands in and a link that stands in: what
//! PAM starts, from the question to the exit code.

use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use data_encoding::BASE64;
use ring::rand::SystemRandom;
use ring::signature::{ECDSA_P256_SHA256_ASN1_SIGNING, EcdsaKeyPair, KeyPair as _};
use serde_json::{Value, json};
use unlock::client::{Line, ask, call};
use unlock::machine::Machine;
use unlock::state::Folder;
use unlock::verify::Verifier;

/// The clock runs fast enough for the pause between two questions.
#[derive(Clone, Default)]
struct Fake(Arc<Mutex<(u64, Vec<String>)>>, Arc<AtomicBool>);

impl Machine for Fake {
    fn up(&self) -> u64 {
        let mut world = self.0.lock().unwrap();
        world.0 += 3;
        world.0
    }
    fn boot(&self) -> String {
        "a-start".into()
    }
    fn now(&self) -> u64 {
        1_800_000_000
    }
    fn session(&self, _uid: u32) -> Option<String> {
        Some("2".into())
    }
    /// Until the phone is enrolled; from then on the caller is the user he is.
    fn is_root(&self, _uid: u32) -> bool {
        !self.1.load(Ordering::Relaxed)
    }
    fn tell(&self, line: &str) {
        self.0.lock().unwrap().1.push(line.to_owned());
    }
}

struct Desk {
    dir: tempfile::TempDir,
    machine: Fake,
    key: Arc<EcdsaKeyPair>,
}

fn desk() -> Desk {
    let dir = tempfile::tempdir().unwrap();
    let state = dir.path().join("state");
    std::fs::create_dir(&state).unwrap();
    let machine = Fake::default();
    let listener = UnixListener::bind(dir.path().join("unlock.sock")).unwrap();
    let verifier = Verifier::new(machine.clone(), Folder::new(state));
    std::thread::spawn(move || unlock::serve::serve(&listener, verifier));

    let (algorithm, random) = (&ECDSA_P256_SHA256_ASN1_SIGNING, SystemRandom::new());
    let pkcs8 = EcdsaKeyPair::generate_pkcs8(algorithm, &random).unwrap();
    let key = EcdsaKeyPair::from_pkcs8(algorithm, pkcs8.as_ref(), &random).unwrap();
    let start = "MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgA=";
    let mut spki = BASE64.decode(start.as_bytes()).unwrap();
    spki.extend(key.public_key().as_ref());
    let end = |c: &str| format!("{}a", c.repeat(51));
    let phone = json!({
        "uid": nix::unistd::getuid().as_raw(),
        "name": "Trial phone",
        "phone": end("p"),
        "pc": end("d"),
        "key": BASE64.encode(&spki),
    });
    call(&dir.path().join("unlock.sock"), "enrol", &phone).unwrap();
    machine.1.store(true, Ordering::Relaxed);
    Desk {
        dir,
        machine,
        key: Arc::new(key),
    }
}

/// What the link does with the question.
#[derive(Clone, Copy)]
enum Finger {
    Signs,
    SignsWrong,
    SaysNo,
}

impl Desk {
    fn socket(&self) -> PathBuf {
        self.dir.path().join("unlock.sock")
    }
    fn status(&self) -> Value {
        call(&self.socket(), "status", &Value::Null).unwrap()
    }
    fn told(&self) -> String {
        self.machine.0.lock().unwrap().1.join("\n")
    }

    /// A link that answers one `ask` and gives back what it heard at the end.
    fn link(&self, finger: Finger) -> (PathBuf, std::thread::JoinHandle<Value>) {
        let path = self.dir.path().join("link.sock");
        let _ = std::fs::remove_file(&path);
        let listener = UnixListener::bind(&path).unwrap();
        let key = self.key.clone();
        let done = std::thread::spawn(move || {
            let (stream, _) = listener.accept().unwrap();
            let mut writer = stream.try_clone().unwrap();
            let mut over = Value::Null;
            for line in BufReader::new(stream).lines() {
                let call: Value = serde_json::from_str(&line.unwrap()).unwrap();
                let answer = if call["method"] == "unlock.over" {
                    over = call["params"].clone();
                    json!({ "id": call["id"], "result": null })
                } else {
                    let text = call["params"]["text"].as_str().unwrap().to_owned();
                    let signed = match finger {
                        Finger::SignsWrong => text.replace("nonce", "Nonce"),
                        _ => text,
                    };
                    let signature = key.sign(&SystemRandom::new(), signed.as_bytes());
                    let signature = BASE64.encode(signature.unwrap().as_ref());
                    match finger {
                        Finger::SaysNo => json!({ "id": call["id"], "error": "The phone said no" }),
                        _ => json!({ "id": call["id"], "result": { "signature": signature } }),
                    }
                };
                // an event in between is no answer
                let event = json!({ "event": "status", "data": {} });
                writeln!(writer, "{event}\n{answer}").unwrap();
            }
            over
        });
        (path, done)
    }
}

#[test]
fn from_the_question_to_the_yes() {
    let desk = desk();
    let (link, heard) = desk.link(Finger::Signs);
    assert_eq!(ask(&desk.socket(), &link), Ok(()));
    assert_eq!(
        heard.join().unwrap(),
        json!({ "unlocked": true, "why": null })
    );
    assert_eq!(desk.status()["last"], json!(1_800_000_000));
}

#[test]
fn every_other_end_is_a_no() {
    let desk = desk();
    for (finger, why) in [
        (Finger::SignsWrong, "The phone's answer was not right"),
        (Finger::SaysNo, "The phone said no"),
    ] {
        let (link, heard) = desk.link(finger);
        assert_eq!(ask(&desk.socket(), &link), Err(why.into()));
        let over = json!({ "unlocked": false, "why": why });
        assert_eq!(heard.join().unwrap(), over);
        wait_until(|| desk.status()["last"].is_null());
    }
    // no link, no verifier
    let nothing = Path::new("/nonexistent/socket");
    assert!(ask(&desk.socket(), nothing).is_err());
    let (link, _heard) = desk.link(Finger::Signs);
    assert!(ask(nothing, &link).is_err());
    assert!(!desk.told().contains("unlocked\n"));
}

#[test]
fn a_question_ends_with_its_connection_and_counts() {
    let desk = desk();
    for round in 1..=3 {
        let mut line = Line::open(&desk.socket()).unwrap();
        let soon = Duration::from_secs(2);
        line.call("ask", &Value::Null, soon).unwrap();
        // another connection cannot answer it
        let answer = json!({ "signature": "" });
        assert!(call(&desk.socket(), "answer", &answer).is_err());
        drop(line);
        wait_until(|| desk.told().matches("no answer").count() == round);
    }
    assert_eq!(desk.status()["closed"], json!("tries"));
    let mut line = Line::open(&desk.socket()).unwrap();
    let refused = line.call("ask", &Value::Null, Duration::from_secs(2));
    assert_eq!(refused, Err("Your password, please".into()));
}

#[test]
fn one_user_cannot_take_every_seat_and_nonsense_ends_the_line() {
    let desk = desk();
    let held: Vec<UnixStream> = (0..8)
        .map(|_| UnixStream::connect(desk.socket()).unwrap())
        .collect();
    wait_until(|| call(&desk.socket(), "status", &Value::Null).is_err());
    drop(held);
    wait_until(|| call(&desk.socket(), "status", &Value::Null).is_ok());

    for nonsense in [
        "hello\n".to_owned(),
        "x".repeat(10_000) + "\n",
        "[1]\n".into(),
    ] {
        let mut stream = UnixStream::connect(desk.socket()).unwrap();
        let _ = stream.write_all(nonsense.as_bytes());
        let mut answer = String::new();
        let _ = BufReader::new(stream).read_line(&mut answer);
        assert!(
            answer.is_empty() || answer.contains("error"),
            "{nonsense:.10}"
        );
        wait_until(|| call(&desk.socket(), "status", &Value::Null).is_ok());
    }
}

#[test]
fn the_right_is_looked_at_before_the_data_and_no_data_breaks_the_service() {
    let desk = desk();
    let said = |method: &str, params: &str| {
        let mut stream = UnixStream::connect(desk.socket()).unwrap();
        writeln!(
            stream,
            r#"{{"id":1,"method":"{method}","params":{params}}}"#
        )
        .unwrap();
        let mut answer = String::new();
        BufReader::new(stream).read_line(&mut answer).unwrap();
        serde_json::from_str::<Value>(&answer).unwrap()["why"].clone()
    };
    for params in ["5", "[]", "null", "{}", r#"{"uid":"x"}"#] {
        assert_eq!(said("enrol", params), json!("root"), "{params}");
        assert_eq!(said("answer", params), json!("wrong"), "{params}");
    }
    desk.machine.1.store(false, Ordering::Relaxed);
    for params in ["5", "[]", "null", "{}", r#"{"uid":"x"}"#] {
        assert_eq!(said("enrol", params), json!("unfit"), "{params}");
        assert_eq!(said("login", params), json!("unfit"), "{params}");
    }
    assert_eq!(desk.status()["on"], json!(true));
}

fn wait_until(holds: impl Fn() -> bool) {
    for _ in 0..100 {
        if holds() {
            return;
        }
        std::thread::sleep(Duration::from_millis(20));
    }
    panic!("it never came");
}
