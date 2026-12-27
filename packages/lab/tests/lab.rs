//! The library against a homelab that stands in, with the sad ways.

mod standin;

use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};

use lab::{Change, Lab, Setup, Shut, Vault};
use serde_json::{Value, json};
use standin::Homelab;
use tempfile::TempDir;

/// A keyring that can be closed, and whose key can change.
#[derive(Clone, Default)]
struct Keyring {
    closed: Arc<AtomicBool>,
    key: u8,
}

impl Vault for Keyring {
    fn seal(&self, plain: &[u8]) -> Option<Vec<u8>> {
        (!self.closed.load(Ordering::Relaxed)).then(|| [&[self.key], plain].concat())
    }
    fn open(&self, sealed: &[u8]) -> Result<Vec<u8>, Shut> {
        match sealed {
            _ if self.closed.load(Ordering::Relaxed) => Err(Shut::NotNow),
            [key, plain @ ..] if *key == self.key => Ok(plain.to_vec()),
            _ => Err(Shut::Foreign),
        }
    }
}

struct Place {
    homelab: Homelab,
    address: String,
    dir: TempDir,
}

impl Place {
    async fn new() -> Self {
        let homelab = Homelab::new();
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let address = format!("http://{}", listener.local_addr().unwrap());
        tokio::spawn(homelab.clone().serve(listener));
        Self {
            homelab,
            address,
            dir: tempfile::tempdir().unwrap(),
        }
    }

    fn device(&self, keyring: &Keyring) -> Arc<Lab> {
        let setup = Setup {
            dir: self.dir.path().to_owned(),
            lists: self.dir.path().join("lists"),
            auth: self.address.clone(),
            app: self.address.clone(),
            client: "strix-devices".into(),
            device: "pc",
            vault: Box::new(keyring.clone()),
            authorities: Vec::new(),
            outside: "shell",
        };
        Lab::start(setup, Default::default())
    }

    async fn signed_in(&self) -> Arc<Lab> {
        let lab = self.device(&Keyring::default());
        self.sign_in(&lab).await;
        lab
    }

    async fn sign_in(&self, lab: &Lab) {
        call(lab, "account.sign_in", Value::Null).await;
        until("the code", async || account(lab).await["code"].is_string()).await;
        self.homelab.approve();
        until("the sign-in", async || {
            account(lab).await["signed_in"] == true
        })
        .await;
    }
}

async fn call(lab: &Lab, method: &str, params: Value) -> Value {
    lab.call(method, &params).await.expect("a call").unwrap()
}

async fn account(lab: &Lab) -> Value {
    call(lab, "account", Value::Null).await
}

async fn until(what: &str, mut done: impl AsyncFnMut() -> bool) {
    let start = Instant::now();
    while !done().await {
        let waited = start.elapsed();
        assert!(waited < Duration::from_secs(20), "no {what}");
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn signs_in_with_a_code_and_out_everywhere() {
    let place = Place::new().await;
    place.homelab.break_("hurry");
    let lab = place.signed_in().await;
    assert_eq!(account(&lab).await["user"], "tester");
    let home = call(&lab, "home", Value::Null).await;
    assert_eq!(home["data"]["bills"].as_array().unwrap().len(), 2);
    call(&lab, "account.sign_out", Value::Null).await;
    assert_eq!(account(&lab).await["signed_in"], false);
    assert_eq!((place.homelab.revoked(), place.homelab.sign_ins()), (1, 0));
    assert!(lab.status()["home"].is_null(), "nothing is left");
    let home = call(&lab, "home", Value::Null).await;
    assert_eq!(home["error"]["kind"], "signed_out");
}

#[tokio::test(flavor = "multi_thread")]
async fn what_arrives_after_a_sign_out_is_neither_shown_nor_kept() {
    let place = Place::new().await;
    let lab = place.signed_in().await;
    place.homelab.break_("late");
    let asking = {
        let lab = lab.clone();
        tokio::spawn(async move { call(&lab, "documents", json!({ "view": "new" })).await })
    };
    tokio::time::sleep(Duration::from_millis(200)).await;
    call(&lab, "account.sign_out", Value::Null).await;
    let answer = asking.await.unwrap();
    assert_eq!(answer["error"]["kind"], "signed_out", "{answer}");
    assert!(answer["data"].is_null(), "{answer}");
    // neither is it there for whoever signs in next
    place.homelab.mend("late");
    place.sign_in(&lab).await;
    let kept = call(&lab, "documents.kept", json!({ "view": "new" })).await;
    assert!(kept.is_null(), "{kept}");
}

#[tokio::test(flavor = "multi_thread")]
async fn a_sign_in_that_is_refused_or_given_up_leaves_nobody_signed_in() {
    let place = Place::new().await;
    let lab = place.device(&Keyring::default());
    place.homelab.break_("refused");
    call(&lab, "account.sign_in", Value::Null).await;
    until("the refusal", async || {
        account(&lab).await["error"].is_string()
    })
    .await;
    assert_eq!(account(&lab).await["waiting"], false);
    place.homelab.mend("refused");
    call(&lab, "account.sign_in", Value::Null).await;
    until("the code", async || account(&lab).await["code"].is_string()).await;
    call(&lab, "account.stop", Value::Null).await;
    place.homelab.approve();
    tokio::time::sleep(Duration::from_millis(1500)).await;
    assert_eq!(account(&lab).await["signed_in"], false);
}

#[tokio::test(flavor = "multi_thread")]
async fn many_calls_with_a_token_that_ran_out_renew_it_once() {
    let place = Place::new().await;
    let lab = place.signed_in().await;
    place.homelab.break_("slow");
    place.homelab.forget_access();
    let calls: Vec<_> = (0..8)
        .map(|_| {
            let lab = lab.clone();
            tokio::spawn(async move { call(&lab, "home", Value::Null).await })
        })
        .collect();
    for home in calls {
        assert_eq!(home.await.unwrap()["kept"], false);
    }
    assert_eq!((place.homelab.renewals(), place.homelab.thefts()), (1, 0));
}

#[tokio::test(flavor = "multi_thread")]
async fn a_renewal_nobody_waits_for_any_more_still_counts() {
    let place = Place::new().await;
    let lab = place.signed_in().await;
    place.homelab.break_("slow");
    place.homelab.forget_access();
    // the window goes away while the new token is on its way
    lab.front(true);
    until("the renewal", async || place.homelab.renewals() == 1).await;
    lab.front(false);
    lab.rest().await;
    let home = call(&lab, "home", Value::Null).await;
    assert_eq!((&home["kept"], place.homelab.thefts()), (&json!(false), 0));
    assert_eq!(account(&lab).await["signed_in"], true);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_sign_out_during_a_renewal_stays_one() {
    let place = Place::new().await;
    let lab = place.signed_in().await;
    place.homelab.break_("slow");
    place.homelab.forget_access();
    let asked = tokio::spawn({
        let lab = lab.clone();
        async move { call(&lab, "home", Value::Null).await }
    });
    until("the renewal", async || place.homelab.renewals() == 1).await;
    call(&lab, "account.sign_out", Value::Null).await;
    assert_eq!(asked.await.unwrap()["error"]["kind"], "signed_out");
    assert_eq!(account(&lab).await["signed_in"], false);
    assert_eq!(place.homelab.sign_ins(), 0, "the new token is revoked too");
    assert!(!place.dir.path().join("session.bin").exists());
}

#[tokio::test(flavor = "multi_thread")]
async fn a_sign_in_that_is_over_says_so_and_does_not_try_for_ever() {
    let place = Place::new().await;
    let lab = place.signed_in().await;
    // somebody else used the refresh token
    place.homelab.forget_access();
    let other = place.device(&Keyring::default());
    call(&other, "home", Value::Null).await;
    call(&lab, "home", Value::Null).await;
    assert_eq!(place.homelab.thefts(), 1);
    let account = account(&lab).await;
    assert_eq!(
        (&account["signed_in"], &account["reason"]),
        (&json!(false), &json!("expired"))
    );
    lab.front(true);
    tokio::time::sleep(Duration::from_millis(500)).await;
    assert_eq!((place.homelab.lines(), place.homelab.thefts()), (0, 1));
}

#[tokio::test(flavor = "multi_thread")]
async fn a_keyring_still_closed_at_the_start_costs_nobody_the_sign_in() {
    let place = Place::new().await;
    drop(place.signed_in().await);
    let keyring = Keyring::default();
    keyring.closed.store(true, Ordering::Relaxed);
    let lab = place.device(&keyring);
    let home = call(&lab, "home", Value::Null).await;
    assert_eq!(home["error"]["kind"], "down");
    assert_eq!(account(&lab).await["signed_in"], true);
    keyring.closed.store(false, Ordering::Relaxed);
    until("the keyring", async || {
        account(&lab).await["user"] == "tester"
    })
    .await;
    assert_eq!(call(&lab, "home", Value::Null).await["kept"], false);
}

#[tokio::test(flavor = "multi_thread")]
async fn another_key_means_sign_in_again() {
    let place = Place::new().await;
    drop(place.signed_in().await);
    let lab = place.device(&Keyring {
        key: 7,
        ..Keyring::default()
    });
    let account = account(&lab).await;
    assert_eq!(
        (&account["signed_in"], &account["reason"]),
        (&json!(false), &json!("again"))
    );
}

/// The next change that is not the account's; the answer of the service for a first page.
async fn heard(changes: &mut tokio::sync::broadcast::Receiver<Change>) -> Change {
    loop {
        let change = tokio::time::timeout(Duration::from_secs(20), changes.recv());
        match change.await.expect("a change").unwrap() {
            Change::Account => {}
            change => return change,
        }
    }
}

fn open_bills(home: &Value) -> Vec<i64> {
    let bills = home["bills"].as_array().unwrap();
    bills.iter().map(|b| b["id"].as_i64().unwrap()).collect()
}

#[tokio::test(flavor = "multi_thread")]
async fn a_change_elsewhere_arrives_whole_though_the_line_breaks_it() {
    let place = Place::new().await;
    place.homelab.break_("pieces");
    let lab = place.signed_in().await;
    let mut changes = lab.changes();
    lab.front(true);
    until("the line", async || place.homelab.lines() == 1).await;
    let Change::Home(home) = heard(&mut changes).await else {
        panic!("the first page comes first");
    };
    assert_eq!(open_bills(&home), [1, 2]);
    // several at once are one new first page
    place.homelab.pay(1, true, Some("phone"));
    place.homelab.remove(3);
    assert!(matches!(heard(&mut changes).await, Change::Document(1)));
    assert!(matches!(heard(&mut changes).await, Change::Document(3)));
    let Change::Home(home) = heard(&mut changes).await else {
        panic!("and a new first page");
    };
    assert_eq!(open_bills(&home), [2]);
    let gone = call(&lab, "document", json!({ "id": 3 })).await;
    assert_eq!((&gone["gone"], &gone["data"]), (&json!(true), &Value::Null));
}

#[tokio::test(flavor = "multi_thread")]
async fn the_calendar_and_the_to_dos_renew_the_first_page() {
    let place = Place::new().await;
    let lab = place.signed_in().await;
    let mut changes = lab.changes();
    lab.front(true);
    until("the line", async || place.homelab.lines() == 1).await;
    heard(&mut changes).await;
    for what in ["calendar", "todos"] {
        // no first page is still on its way
        tokio::time::sleep(Duration::from_millis(600)).await;
        while changes.try_recv().is_ok() {}
        place.homelab.say(what);
        let change = heard(&mut changes).await;
        assert!(matches!(change, Change::Home(_)), "{what}: {change:?}");
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn what_changed_while_the_line_was_down_is_there_after_it_is_back() {
    let place = Place::new().await;
    let lab = place.signed_in().await;
    let mut changes = lab.changes();
    lab.front(true);
    until("the line", async || place.homelab.lines() == 1).await;
    heard(&mut changes).await;
    place.homelab.break_("down");
    place.homelab.cut();
    place.homelab.pay(2, true, Some("phone"));
    let kept = call(&lab, "home", Value::Null).await;
    assert_eq!(
        (&kept["kept"], &kept["error"]["kind"]),
        (&json!(true), &json!("down"))
    );
    assert_eq!(
        open_bills(&kept["data"]),
        [1, 2],
        "with its time: {}",
        kept["at"]
    );
    place.homelab.mend("down");
    lab.network();
    // the line may have told of the bill itself before it was cut
    loop {
        if let Change::Home(home) = heard(&mut changes).await
            && open_bills(&home) == [1]
        {
            break;
        }
    }
    assert_eq!(account(&lab).await["signed_in"], true);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_bill_is_paid_from_here_and_taken_back() {
    let place = Place::new().await;
    let lab = place.signed_in().await;
    call(&lab, "documents", json!({ "view": "bills" })).await;
    let paid = lab.change(1, &json!({ "paid": true })).await.unwrap();
    assert_eq!(paid["bill"]["paid_from"], "pc");
    let kept = call(&lab, "documents.kept", json!({ "view": "bills" })).await;
    assert_eq!(kept["data"]["documents"][0]["bill"]["paid"], true);
    let open = lab.change(1, &json!({ "paid": false })).await.unwrap();
    assert_eq!(
        (&open["bill"]["paid"], &open["bill"]["paid_from"]),
        (&json!(false), &Value::Null)
    );
    let gone = lab.change(9, &json!({ "paid": true })).await;
    assert_eq!(gone.unwrap_err().text(), "This document is gone.");
}
