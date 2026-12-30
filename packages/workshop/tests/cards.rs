//! Cards from the one who asks to the answer: who says yes, and where a key goes.

mod common;

use common::*;
use serde_json::{Value, json};
use std::{fs, io::Write, process::Stdio, thread, time::Duration};

#[test]
fn a_card_waits_for_its_answer() {
    let place = Place::new("card", &plan("true", "true"));
    let mut asks = ask(
        &place,
        r#"{"kind":"question","title":"Which?","options":[{"title":"A"},{"title":"B"}]}"#,
    );
    let id = card(&place);
    let press = |word: &str| json!({ "do": "answer", "card": id, "word": word });
    let said = window(&place, &[press("7"), press("../x")]);
    assert!(said.iter().all(|s| s["error"].is_string()), "{said:?}");
    assert!(asks.try_wait().unwrap().is_none());
    let said = window(&place, &[press("1"), press("0")]);
    assert!(said[0]["error"].is_null() && said[1]["error"].is_string());
    let out = asks.wait_with_output().unwrap();
    let said: Value = serde_json::from_slice(&out.stdout).unwrap();
    assert_eq!(said["word"], "1");
}

#[test]
fn a_sealed_yes_counts_only_with_the_password() {
    let place = Place::new("sealed", &plan("true", "true"));
    program(
        &place,
        "pkcheck",
        "test -e \"$HOME/typed\" && exit 0; exit 1",
    );
    let mut asks = ask(&place, YES);
    let id = card(&place);
    let cards = place.state().join("cards");
    // Neither an answer that somebody laid there nor a card that was changed takes the place of the password
    fs::write(
        cards.join(format!("{id}.answer.x")),
        "{\"word\":\"yes\",\"why\":\"\",\"at\":1}",
    )
    .unwrap();
    fs::rename(
        cards.join(format!("{id}.answer.x")),
        cards.join(format!("{id}.answer")),
    )
    .unwrap();
    thread::sleep(Duration::from_millis(500));
    assert!(asks.try_wait().unwrap().is_none());
    fs::remove_file(cards.join(format!("{id}.answer"))).unwrap();
    let card = cards.join(format!("{id}.json"));
    let open = fs::read_to_string(&card).unwrap().replace("true", "false");
    fs::write(&card, open).unwrap();
    let yes = json!({ "do": "answer", "card": id, "word": "yes" });
    let said = window(&place, std::slice::from_ref(&yes));
    assert_eq!(said[0]["error"], "Without the password it is no yes");
    assert!(asks.try_wait().unwrap().is_none());
    fs::write(place.0.join("typed"), "").unwrap();
    assert!(window(&place, &[yes])[0]["error"].is_null());
    let out = asks.wait_with_output().unwrap();
    let said: Value = serde_json::from_slice(&out.stdout).unwrap();
    assert_eq!(said["word"], "yes");
}

#[test]
fn a_key_goes_into_the_keyring_and_nowhere_else() {
    let place = Place::new("key", &plan("true", "true"));
    program(
        &place,
        "strix-keys",
        r#"[ "$1" = list ] && echo '{"keys":[{"name":"backup"}]}' && exit; read -r value; [ "$value" = wrong ] && echo "strix-keys: not $value" >&2 && exit 1; echo "$2 $value" > "$HOME/kept""#,
    );
    let asks = ask(
        &place,
        r#"{"kind":"key","title":"T","what":"W","made":"M","goes":"G","name":"backup"}"#,
    );
    let id = card(&place);
    let whole = fs::read_to_string(place.state().join(format!("cards/{id}.json"))).unwrap();
    let there: Value = serde_json::from_str(&whole).unwrap();
    assert_eq!(there["there"], true);
    let mut helper = place
        .command(&["window"])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    let mut to = helper.stdin.take().unwrap();
    for (n, value) in ["wrong", "s3cret"].iter().enumerate() {
        writeln!(
            to,
            "{}",
            json!({ "id": n, "do": "key", "card": id, "value": value })
        )
        .unwrap();
        thread::sleep(Duration::from_millis(700));
    }
    drop(to);
    let out = helper.wait_with_output().unwrap();
    let said = String::from_utf8_lossy(&out.stdout).into_owned();
    assert!(said.contains("The keyring did not take it") && !said.contains("not wrong"));
    let answer = asks.wait_with_output().unwrap().stdout;
    assert_eq!(
        fs::read_to_string(place.0.join("kept")).unwrap(),
        "backup s3cret\n"
    );
    for file in fs::read_dir(place.state().join("cards")).unwrap().flatten() {
        assert!(!fs::read_to_string(file.path()).unwrap().contains("s3cret"));
    }
    assert!(!String::from_utf8_lossy(&answer).contains("s3cret") && !said.contains("s3cret"));
}

#[test]
fn a_fault_of_the_fresh_check_and_a_yes_are_behind_the_run() {
    let place = Place::new("behind", &plan("echo fine", "true"));
    assert!(place.run(&["run", "rollout"]).status.success());
    assert!(place.run(&["checked", "failed", "a hole"]).status.success());
    let again = place.run(&["run", "rollout"]);
    assert!(!String::from_utf8_lossy(&again.stdout).contains("green already"));
    assert!(place.run(&["checked", "ok"]).status.success());
    let commit = place.lines()[0]["commit"].as_str().unwrap().to_owned();
    let asks = ask(
        &place,
        &YES.replace(
            "\"back\":\"B\"",
            &format!("\"back\":\"B\",\"sealed\":false,\"commits\":[[\"{commit}\",\"Begin\"]]"),
        ),
    );
    let yes = json!({ "do": "answer", "card": card(&place), "word": "yes" });
    assert!(window(&place, &[yes])[0]["error"].is_null());
    assert!(asks.wait_with_output().unwrap().status.success());
    assert_eq!(
        ended(&place.lines(), "yes"),
        [("ok".to_owned(), String::new())]
    );
}
