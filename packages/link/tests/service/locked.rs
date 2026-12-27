//! What a phone gets and does not get while the desktop is locked.

use std::time::Duration;

use super::desk::{Desk, wait};
use link::{DeskControl, Key, Message, Modifier, Power, Topic, UpdateControl};
use serde_json::json;

/// What a phone of today names, and what the app names that was installed before.
const NEW: [&str; 6] = ["notices", "monitor", "desks", "macros", "inbox", "locked"];
const OLD: [&str; 5] = ["notices", "monitor", "desks", "macros", "inbox"];

fn why(message: &Message) -> Option<String> {
    match message {
        Message::NotDone { why } => Some(why.clone()),
        _ => None,
    }
}

fn found(message: &Message) -> Option<usize> {
    match message {
        Message::Found { files, .. } => Some(files.len()),
        _ => None,
    }
}

fn clips(message: &Message) -> Option<usize> {
    match message {
        Message::Clips { clips } => Some(clips.len()),
        _ => None,
    }
}

fn windows(message: &Message) -> Option<usize> {
    match message {
        Message::Desks { desks } => Some(desks.iter().map(|d| d.windows.len()).sum()),
        _ => None,
    }
}

/// Long enough for what must not happen to have happened.
async fn a_moment() {
    tokio::time::sleep(Duration::from_millis(400)).await;
}

#[tokio::test(flavor = "multi_thread")]
async fn a_locked_desktop_hands_nothing_out() {
    let desk = Desk::new();
    desk.locks(false);
    let phone = desk.phone(&NEW).await;
    let locked = |on: bool| move |m: &Message| (*m == Message::Locked { on }).then_some(());
    phone.hears("that it is unlocked", locked(false));

    // unlocked, all of it works
    let find = |id| Message::Find {
        id,
        query: "plan".into(),
    };
    phone.says(find(1)).await;
    assert_eq!(phone.hears("the file", found), 1);
    phone.says(Message::ClipsAsk).await;
    assert_eq!(phone.hears("the clipboard history", clips), 1);
    phone
        .says(Message::Subscribe {
            topic: Topic::Desks,
            on: true,
        })
        .await;
    assert_eq!(phone.hears("the desks", windows), 1);
    phone
        .says(Message::Open {
            url: "https://example.org/open".into(),
        })
        .await;
    wait("the browser", || {
        desk.log()
            .contains("xdg-open https://example.org/open")
            .then_some(())
    });

    phone.forgets();
    desk.locks(true);
    phone.hears("that it is locked", locked(true));
    assert_eq!(phone.hears("no more windows", windows), 0);

    let before = desk.log().lines().count();
    phone.says(find(2)).await;
    assert_eq!(phone.hears("an empty answer", found), 0);
    assert_eq!(
        phone.hears("why", why),
        "The PC is locked. Unlock it to get to its files."
    );
    phone
        .says(Message::FileSend {
            path: "Documents/plan.pdf".into(),
        })
        .await;
    phone
        .says(Message::FileOpen {
            path: "Documents/plan.pdf".into(),
        })
        .await;
    phone.says(Message::ClipsAsk).await;
    assert_eq!(phone.hears("no clipboard history", clips), 0);
    phone.says(Message::ClipTake { id: "7".into() }).await;
    phone
        .says(Message::Clipboard {
            text: "into the clipboard".into(),
        })
        .await;
    phone.says(Message::Macro { id: "0".into() }).await;
    phone
        .says(Message::DeskControl {
            control: DeskControl::Close {
                window: "0xaa".into(),
            },
        })
        .await;
    phone
        .says(Message::Key {
            key: Key::F(2),
            modifiers: vec![Modifier::Ctrl, Modifier::Alt],
        })
        .await;
    phone
        .says(Message::Open {
            url: "https://example.org/later".into(),
        })
        .await;
    let kept = |m: &Message| why(m).filter(|w| w.ends_with("The link waits in its inbox."));
    phone.hears("that the link is kept", kept);
    // what is copied at the desktop stays there
    desk.call("clipboard.changed", json!({ "text": "a password" }))
        .unwrap();
    a_moment().await;
    assert!(
        phone.files.lock().unwrap().is_empty(),
        "a file left the locked desktop"
    );
    let leaked = |m: &Message| matches!(m, Message::Clipboard { .. });
    assert!(
        !phone.heard.lock().unwrap().iter().any(leaked),
        "the clipboard left it"
    );
    assert_eq!(
        desk.log().lines().count(),
        before,
        "a tool ran: {}",
        desk.log()
    );
    assert!(desk.dispatched().is_empty(), "{:?}", desk.dispatched());
    let inbox = desk.call("inbox", json!({})).unwrap();
    assert_eq!(inbox["items"][0]["text"], "https://example.org/later");
    assert_eq!(inbox["items"][0]["kind"], "link");

    // what the lock screen offers stays
    phone
        .says(Message::Note {
            id: 9,
            text: "buy milk".into(),
        })
        .await;
    phone.hears("that the note is kept", |m| {
        (*m == Message::Kept { id: 9 }).then_some(())
    });
    phone
        .says(Message::Power {
            action: Power::Sleep,
        })
        .await;
    wait("sleep", || {
        desk.log().contains("hand suspend").then_some(())
    });

    // the shell falls over behind the lock and says nothing true any more: the compositor knows
    phone.forgets();
    desk.call("presence", json!({ "locked": false })).unwrap();
    phone.says(find(3)).await;
    assert_eq!(phone.hears("still nothing", found), 0);

    desk.locks(false);
    phone.forgets();
    phone.says(find(4)).await;
    assert_eq!(phone.hears("the file again", found), 1);
}

#[tokio::test(flavor = "multi_thread")]
async fn an_older_app_gets_a_notice_and_no_message_it_does_not_know() {
    let desk = Desk::new();
    desk.locks(true);
    let phone = desk.phone(&OLD).await;
    for id in 1..=3 {
        phone
            .says(Message::Find {
                id,
                query: "plan".into(),
            })
            .await;
    }
    phone
        .says(Message::Note {
            id: 4,
            text: "a note".into(),
        })
        .await;
    phone.hears("the note", |m| {
        (*m == Message::Kept { id: 4 }).then_some(())
    });
    let heard = phone.heard.lock().unwrap().clone();
    let notices: Vec<_> = heard
        .iter()
        .filter_map(|m| match m {
            Message::Notice(notice) => Some((notice.title.as_str(), notice.body.as_str())),
            _ => None,
        })
        .collect();
    // once, not three times
    assert_eq!(
        notices,
        [("The PC is locked", "Unlock it to get to its files.")]
    );
    assert_eq!(
        heard.iter().filter_map(found).collect::<Vec<_>>(),
        [0, 0, 0]
    );
    let new = |m: &Message| matches!(m, Message::Locked { .. } | Message::NotDone { .. });
    assert!(!heard.iter().any(new));
}

#[tokio::test(flavor = "multi_thread")]
async fn a_locked_desktop_keeps_its_version() {
    let desk = Desk::new();
    let phone = desk.phone(&NEW).await;
    let changes = [
        UpdateControl::Start,
        UpdateControl::Switch { generation: 41 },
    ];
    desk.locks(true);
    a_moment().await;
    for control in changes.clone() {
        phone.says(Message::UpdateControl { control }).await;
    }
    assert_eq!(
        phone.hears("why not", why),
        "The PC is locked. Unlock it to change its version."
    );
    a_moment().await;
    let started = || desk.log().matches("strix-link-").count();
    assert_eq!(started(), 0, "{}", desk.log());
    // looking for a newer one changes nothing, and turning off works as before
    let look = UpdateControl::Look;
    phone.says(Message::UpdateControl { control: look }).await;
    let off = Power::Shutdown;
    phone.says(Message::Power { action: off }).await;
    wait("what is allowed", || {
        let log = desk.log();
        (log.contains("strix-update-check.service") && log.contains("hand poweroff")).then_some(())
    });

    desk.locks(false);
    a_moment().await;
    for control in changes {
        phone.says(Message::UpdateControl { control }).await;
    }
    wait("both units", || (started() >= 2).then_some(()));
}
