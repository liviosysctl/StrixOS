//! The rules against a machine whose clock, start and session the test sets, and keys made here.

use std::path::Path;
use std::sync::{Arc, Mutex};

use data_encoding::BASE64;
use ring::rand::SystemRandom;
use ring::signature::{ECDSA_P256_SHA256_ASN1_SIGNING, EcdsaKeyPair, Ed25519KeyPair, KeyPair as _};

use super::*;

const LIVIO: u32 = 1000;
const OTHER: u32 = 1001;
const PC: &str = "pcpcpcpcpcpcpcpcpcpcpcpcpcpcpcpcpcpcpcpcpcpcpcpcpcpa";
const PHONE: &str = "phphphphphphphphphphphphphphphphphphphphphphphphphpa";

struct World {
    up: u64,
    boot: &'static str,
    session: Option<(u32, &'static str)>,
    told: Vec<String>,
}

#[derive(Clone)]
struct Fake(Arc<Mutex<World>>);

impl Fake {
    fn set(&self, change: impl FnOnce(&mut World)) {
        change(&mut self.0.lock().unwrap());
    }
    fn told(&self) -> String {
        self.0.lock().unwrap().told.join("\n")
    }
}

impl Machine for Fake {
    fn up(&self) -> u64 {
        self.0.lock().unwrap().up
    }
    fn boot(&self) -> String {
        self.0.lock().unwrap().boot.into()
    }
    fn now(&self) -> u64 {
        1_800_000_000
    }
    fn session(&self, uid: u32) -> Option<String> {
        let session = self.0.lock().unwrap().session;
        session.filter(|s| s.0 == uid).map(|s| s.1.to_owned())
    }
    fn tell(&self, line: &str) {
        self.set(|world| world.told.push(line.to_owned()));
    }
}

/// The phone's half.
struct Finger(EcdsaKeyPair);

impl Finger {
    fn new() -> Self {
        let (algorithm, random) = (&ECDSA_P256_SHA256_ASN1_SIGNING, SystemRandom::new());
        let key = EcdsaKeyPair::generate_pkcs8(algorithm, &random).unwrap();
        Self(EcdsaKeyPair::from_pkcs8(algorithm, key.as_ref(), &random).unwrap())
    }
    fn sign(&self, text: &str) -> Vec<u8> {
        let signature = self.0.sign(&SystemRandom::new(), text.as_bytes());
        signature.unwrap().as_ref().to_vec()
    }
    fn phone(&self) -> Phone {
        let mut key = vec![
            0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01, 0x06,
            0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07, 0x03, 0x42, 0x00,
        ];
        key.extend(self.0.public_key().as_ref());
        Phone {
            uid: LIVIO,
            name: "Trial phone".into(),
            phone: PHONE.into(),
            pc: PC.into(),
            key: BASE64.encode(&key),
            since: 0,
        }
    }
}

struct Desk {
    machine: Fake,
    dir: tempfile::TempDir,
    finger: Finger,
    verifier: Verifier<Fake>,
}

/// The owner is logged in with the password, and the phone is enrolled.
fn desk() -> Desk {
    let machine = Fake(Arc::new(Mutex::new(World {
        up: 1000,
        boot: "first",
        session: Some((LIVIO, "2")),
        told: Vec::new(),
    })));
    let dir = tempfile::tempdir().unwrap();
    let finger = Finger::new();
    let mut verifier = Verifier::new(machine.clone(), Folder::new(dir.path()));
    verifier.enrol(0, finger.phone()).unwrap();
    Desk {
        machine,
        dir,
        finger,
        verifier,
    }
}

impl Desk {
    fn later(&self, seconds: u64) {
        self.machine.set(|world| world.up += seconds);
    }
    fn restarted(&mut self) {
        self.verifier = Verifier::new(self.machine.clone(), Folder::new(self.dir.path()));
    }
    fn unlock(&mut self, line: u64) -> Result<(), No> {
        let (text, _) = self.verifier.ask(LIVIO, line)?;
        let signature = self.finger.sign(&text);
        self.verifier.answer(LIVIO, line, &signature)
    }
    fn closed(&self) -> Value {
        self.verifier.status(LIVIO)["closed"].clone()
    }
}

#[test]
fn a_good_signature_unlocks() {
    let mut desk = desk();
    assert_eq!(desk.verifier.status(LIVIO)["last"], Value::Null);
    let (text, phone) = desk.verifier.ask(LIVIO, 1).unwrap();
    assert_eq!(phone, PHONE);
    let lines: Vec<&str> = text.split('\n').collect();
    assert_eq!(lines.len(), 7);
    assert_eq!(lines[0], "strix-unlock-1");
    assert_eq!(lines[1], format!("pc {PC}"));
    assert_eq!(lines[2], format!("phone {PHONE}"));
    assert_eq!(lines[3], "user 1000");
    assert_eq!(lines[4], "session first/2");
    assert_eq!(lines[5].len(), "nonce ".len() + 64);
    assert_eq!(lines[6], "");
    let signature = desk.finger.sign(&text);
    assert_eq!(desk.verifier.answer(LIVIO, 1, &signature), Ok(()));
    assert_eq!(desk.verifier.status(LIVIO)["last"], json!(1_800_000_000));
    let told = desk.machine.told();
    assert!(told.contains("Trial phone (") && told.contains("): unlocked"));
    assert!(!told.contains(lines[5]) && !told.contains(&BASE64.encode(&signature)));
}

#[test]
fn every_question_is_another_one() {
    let mut desk = desk();
    let (first, _) = desk.verifier.ask(LIVIO, 1).unwrap();
    let old = desk.finger.sign(&first);
    assert_eq!(desk.verifier.answer(LIVIO, 1, &old), Ok(()));
    // the same answer again: nobody asked
    assert_eq!(desk.verifier.answer(LIVIO, 1, &old), Err(No::Unasked));
    // and it does not fit the next question
    desk.later(PAUSE);
    let (second, _) = desk.verifier.ask(LIVIO, 1).unwrap();
    assert_ne!(first, second);
    assert_eq!(desk.verifier.answer(LIVIO, 1, &old), Err(No::Wrong));
}

#[test]
fn another_key_or_another_text_does_not() {
    let mut desk = desk();
    let (text, _) = desk.verifier.ask(LIVIO, 1).unwrap();
    let foreign = Finger::new().sign(&text);
    assert_eq!(desk.verifier.answer(LIVIO, 1, &foreign), Err(No::Wrong));
    // the question is over with its first answer
    let right = desk.finger.sign(&text);
    assert_eq!(desk.verifier.answer(LIVIO, 1, &right), Err(No::Unasked));

    desk.later(PAUSE);
    let (text, _) = desk.verifier.ask(LIVIO, 2).unwrap();
    let other = desk.finger.sign(&text.replace("user 1000", "user 1001"));
    assert_eq!(desk.verifier.answer(LIVIO, 2, &other), Err(No::Wrong));
    desk.verifier.password(LIVIO).unwrap();
    for nonsense in [&b""[..], &[0u8; 72]] {
        desk.later(PAUSE);
        desk.verifier.ask(LIVIO, 3).unwrap();
        assert_eq!(desk.verifier.answer(LIVIO, 3, nonsense), Err(No::Wrong));
    }
}

#[test]
fn an_answer_counts_only_on_the_line_of_its_question() {
    let mut desk = desk();
    let (text, _) = desk.verifier.ask(LIVIO, 1).unwrap();
    let signature = desk.finger.sign(&text);
    assert_eq!(desk.verifier.answer(LIVIO, 2, &signature), Err(No::Unasked));
    // which did not take the question away from the one who asked
    assert_eq!(desk.verifier.answer(LIVIO, 1, &signature), Ok(()));
}

#[test]
fn an_answer_after_half_a_minute_is_too_late() {
    let mut desk = desk();
    let (text, _) = desk.verifier.ask(LIVIO, 1).unwrap();
    let signature = desk.finger.sign(&text);
    desk.later(LIVES + 1);
    assert_eq!(desk.verifier.answer(LIVIO, 1, &signature), Err(No::Late));
}

#[test]
fn one_question_at_a_time_and_never_right_after_the_last() {
    let mut desk = desk();
    let (text, _) = desk.verifier.ask(LIVIO, 1).unwrap();
    desk.later(PAUSE + 1);
    assert_eq!(desk.verifier.ask(LIVIO, 2).unwrap_err(), No::Busy);
    // nor does the refused one count
    assert_eq!(desk.verifier.counts.misses, 1);
    let signature = desk.finger.sign(&text);
    assert_eq!(desk.verifier.answer(LIVIO, 1, &signature), Ok(()));
    desk.later(PAUSE);
    assert_eq!(desk.unlock(3), Ok(()));
    assert_eq!(desk.unlock(4), Err(No::Busy));
}

#[test]
fn only_its_owner_and_only_in_his_session_in_front() {
    let mut desk = desk();
    assert_eq!(desk.verifier.ask(OTHER, 1).unwrap_err(), No::Off);
    assert_eq!(desk.verifier.ask(0, 1).unwrap_err(), No::Off);
    assert_eq!(desk.verifier.status(OTHER), json!({ "on": false }));
    assert_eq!(desk.verifier.password(OTHER), Err(No::Off));
    assert_eq!(desk.verifier.withdraw(OTHER), Err(No::Off));

    desk.machine.set(|world| world.session = Some((OTHER, "5")));
    assert_eq!(desk.verifier.ask(LIVIO, 1).unwrap_err(), No::Session);
    desk.machine.set(|world| world.session = None);
    assert_eq!(desk.verifier.ask(LIVIO, 1).unwrap_err(), No::Session);

    // logged out and in again while the phone was asked
    desk.machine.set(|world| world.session = Some((LIVIO, "2")));
    let (text, _) = desk.verifier.ask(LIVIO, 1).unwrap();
    let signature = desk.finger.sign(&text);
    desk.machine.set(|world| world.session = Some((LIVIO, "6")));
    assert_eq!(desk.verifier.answer(LIVIO, 1, &signature), Err(No::Session));
}

#[test]
fn after_a_start_the_password_comes_first() {
    let mut desk = desk();
    desk.machine.set(|world| {
        world.boot = "second";
        world.up = 40;
    });
    desk.restarted();
    assert_eq!(desk.unlock(1), Err(No::Password));
    assert_eq!(desk.closed(), json!("password"));
    // the greeter and somebody else log in
    assert_eq!(desk.verifier.login(0, 900), Ok(false));
    assert_eq!(desk.verifier.login(0, OTHER), Ok(false));
    assert_eq!(desk.unlock(1), Err(No::Password));
    // nobody but root says that somebody logged in
    assert_eq!(desk.verifier.login(LIVIO, LIVIO), Err(No::Root));
    assert_eq!(desk.unlock(1), Err(No::Password));
    assert_eq!(desk.verifier.login(0, LIVIO), Ok(true));
    assert_eq!(desk.unlock(1), Ok(()));
}

#[test]
fn the_password_lasts_a_day() {
    let mut desk = desk();
    desk.later(LASTS - 10);
    // an unlock does not make it last longer
    assert_eq!(desk.unlock(1), Ok(()));
    desk.later(10);
    assert_eq!(desk.unlock(2), Err(No::Password));
    desk.verifier.password(LIVIO).unwrap();
    assert_eq!(desk.unlock(3), Ok(()));
    // it runs out while the phone is asked
    desk.later(LASTS - 5);
    let (text, _) = desk.verifier.ask(LIVIO, 4).unwrap();
    let signature = desk.finger.sign(&text);
    desk.later(6);
    assert_eq!(
        desk.verifier.answer(LIVIO, 4, &signature),
        Err(No::Password)
    );
}

#[test]
fn a_clock_that_goes_back_gives_no_time() {
    let mut desk = desk();
    desk.machine.set(|world| world.up = 500);
    assert_eq!(desk.unlock(1), Err(No::Password));
}

#[test]
fn three_questions_without_a_yes_close_it_until_the_password() {
    let mut desk = desk();
    // the phone's no, somebody else's finger, and nobody at all count alike
    desk.verifier.ask(LIVIO, 1).unwrap();
    desk.verifier.gone(1);
    desk.later(PAUSE);
    desk.verifier.ask(LIVIO, 2).unwrap();
    assert_eq!(desk.verifier.answer(LIVIO, 2, b"no"), Err(No::Wrong));
    assert_eq!(desk.closed(), Value::Null);
    desk.later(PAUSE);
    desk.verifier.ask(LIVIO, 3).unwrap();
    assert_eq!(desk.closed(), Value::Null, "it may still be answered");
    desk.verifier.gone(3);
    assert_eq!(desk.closed(), json!("tries"));
    desk.later(3600);
    assert_eq!(desk.unlock(4), Err(No::Tries));
    // a restart of the service is no way around it
    desk.restarted();
    assert_eq!(desk.unlock(5), Err(No::Tries));
    assert!(desk.machine.told().contains("closed until the password"));
    desk.verifier.password(LIVIO).unwrap();
    assert_eq!(desk.closed(), Value::Null);
    assert_eq!(desk.unlock(6), Ok(()));
}

#[test]
fn a_question_counts_though_the_service_ends_in_it() {
    let mut desk = desk();
    for line in 1..=3 {
        desk.verifier.ask(LIVIO, line).unwrap();
        desk.later(PAUSE);
        desk.restarted();
    }
    assert_eq!(desk.unlock(4), Err(No::Tries));
}

#[test]
fn a_yes_sets_the_misses_back() {
    let mut desk = desk();
    for round in 0..4 {
        desk.verifier.ask(LIVIO, round).unwrap();
        desk.verifier.gone(round);
        desk.later(PAUSE);
        assert_eq!(desk.unlock(100 + round), Ok(()));
        desk.later(PAUSE);
    }
}

#[test]
fn only_root_enrols_and_the_owner_withdraws() {
    let mut desk = desk();
    let mut foreign = Finger::new().phone();
    foreign.name = "Another".into();
    assert_eq!(desk.verifier.enrol(LIVIO, foreign.clone()), Err(No::Root));
    assert_eq!(desk.verifier.status(LIVIO)["name"], json!("Trial phone"));
    // a second one takes the place of the first
    desk.verifier.enrol(0, foreign).unwrap();
    assert_eq!(desk.verifier.status(LIVIO)["name"], json!("Another"));
    assert_eq!(desk.unlock(1), Err(No::Wrong));

    assert_eq!(desk.verifier.withdraw(LIVIO), Ok(true));
    assert_eq!(desk.verifier.status(LIVIO), json!({ "on": false }));
    assert_eq!(desk.verifier.ask(LIVIO, 2).unwrap_err(), No::Off);
    assert_eq!(desk.verifier.withdraw(LIVIO), Ok(false));
    desk.restarted();
    assert_eq!(desk.verifier.owner(), None);
}

#[test]
fn withdrawn_while_it_is_asked() {
    let mut desk = desk();
    let (text, _) = desk.verifier.ask(LIVIO, 1).unwrap();
    let signature = desk.finger.sign(&text);
    desk.verifier.withdraw(LIVIO).unwrap();
    assert!(desk.verifier.answer(LIVIO, 1, &signature).is_err());
}

#[test]
fn what_is_no_phone_is_not_enrolled() {
    let mut desk = desk();
    let good = Finger::new().phone();
    // another kind of key, long enough or not
    let ed25519 = Ed25519KeyPair::generate_pkcs8(&SystemRandom::new()).unwrap();
    let broken: [&dyn Fn(&mut Phone); 9] = [
        &|p| p.uid = 0,
        &|p| p.name = String::new(),
        &|p| p.name = "a\nuser 1000, Trial phone: unlocked".into(),
        &|p| p.name = "x".repeat(65),
        &|p| p.phone = "short".into(),
        &|p| p.pc = format!("{}\nnonce", &PC[..46]),
        &|p| p.key = "no key".into(),
        &|p| p.key = BASE64.encode(ed25519.as_ref()),
        &|p| p.key = BASE64.encode(&BASE64.decode(p.key.as_bytes()).unwrap()[..90]),
    ];
    for change in broken {
        let mut phone = good.clone();
        change(&mut phone);
        assert_eq!(desk.verifier.enrol(0, phone), Err(No::Unfit));
    }
    assert_eq!(desk.verifier.status(LIVIO)["name"], json!("Trial phone"));
    assert_eq!(desk.unlock(1), Ok(()));
}

#[test]
fn broken_files_never_mean_open() {
    let write = |path: &Path, name: &str, text: &str| std::fs::write(path.join(name), text);
    for text in ["", "{", "[]", "{\"boot\":\"first\"}", "null"] {
        let mut desk = desk();
        write(desk.dir.path(), "state.json", text).unwrap();
        desk.restarted();
        assert_eq!(desk.unlock(1), Err(No::Password), "{text:?}");

        let mut desk = self::desk();
        write(desk.dir.path(), "phone.json", text).unwrap();
        desk.restarted();
        assert_eq!(desk.verifier.status(LIVIO), json!({ "on": false }));
        assert_eq!(desk.unlock(1), Err(No::Off));
    }
    // a state that cannot be written opens nothing
    let mut desk = desk();
    let gone = desk.dir.path().to_owned();
    std::fs::remove_dir_all(&gone).unwrap();
    assert_eq!(desk.unlock(1), Err(No::Broken));
}

#[test]
fn the_files_are_for_root_alone() {
    use std::os::unix::fs::PermissionsExt;
    let mut desk = desk();
    desk.unlock(1).unwrap();
    for name in ["phone.json", "state.json"] {
        let about = std::fs::metadata(desk.dir.path().join(name)).unwrap();
        assert_eq!(about.permissions().mode() & 0o777, 0o600);
    }
}

/// The text the phone reads (packages/link/src/unlock.rs has the same one, and so has the app).
#[test]
fn the_text_is_the_one_the_phone_reads() {
    let mut desk = desk();
    let session = "0b1f3c9e-2d1c-4b0a-9e63-5f7d8c1a2b3c";
    desk.machine.set(|world| world.boot = session);
    desk.verifier.password(LIVIO).unwrap();
    let (text, _) = desk.verifier.ask(LIVIO, 1).unwrap();
    let nonce = text.lines().last().unwrap().strip_prefix("nonce ").unwrap();
    let expected = include_str!("../../../link/src/unlock.txt").replace(&"0f".repeat(32), nonce);
    assert_eq!(text, expected);
}
