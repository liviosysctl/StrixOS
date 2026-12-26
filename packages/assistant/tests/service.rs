//! What the shell gets from the service, over its socket.

mod lab;

#[path = "../stand-in/app.rs"]
mod app;
#[path = "../stand-in/house.rs"]
mod house;
#[path = "../stand-in/http.rs"]
mod http;
#[path = "../stand-in/server.rs"]
mod server;

use lab::{Desktop, until};
use serde_json::{Value, json};

fn lab() -> String {
    server::start(0).unwrap().url
}

#[test]
fn what_the_strix_app_has() {
    let desktop = Desktop::new("app", &lab(), true);
    let mut c = desktop.connect();
    let count = |v: Value| v.as_array().unwrap().len();
    let todos = json!({ "kind": "todo", "status": "open" });
    assert_eq!(count(c.call("items", todos).unwrap()), 3);
    let days = json!({ "from": "2026-01-01T00:00:00Z", "to": "2027-01-01T00:00:00Z" });
    assert_eq!(count(c.call("calendar", days).unwrap()), 3);
    assert_eq!(count(c.call("homelab", json!({})).unwrap()), 14);
    assert_eq!(count(c.call("messages", json!({})).unwrap()), 3);
    c.call("ack", json!({ "id": 6 })).unwrap();
    assert_eq!(
        c.call("calendar", json!({})).unwrap_err(),
        "calendar needs from"
    );
    assert_eq!(
        c.call("talks", json!({})).unwrap_err(),
        "unknown method talks"
    );
}

#[test]
fn messages_of_the_homelab_are_notifications() {
    // The last one seen is the fifth: the two after it come up, the older first
    let desktop = Desktop::new("news", &lab(), true);
    until("the notifications", || desktop.notified().len() == 2);
    let told = desktop.notified();
    assert_eq!(
        told[0],
        "--app-name Homelab --urgency critical -- Homelab DEG-CI-01 does not answer."
    );
    assert!(
        told[1].starts_with("--app-name Homelab --urgency normal -- Homelab Two new documents"),
        "{}",
        told[1]
    );
}

#[test]
fn signing_in() {
    let desktop = Desktop::new("sign-in", &lab(), false);
    let mut c = desktop.connect();
    assert_eq!(c.call("status", json!({})).unwrap()["signed_in"], false);
    let refused = c.call("items", json!({})).unwrap_err();
    assert!(refused.contains("not signed in"), "{refused}");
    let code = c.call("login", json!({})).unwrap();
    assert_eq!(code["code"], "WDJB-MJHT");
    until("the sign-in", || {
        desktop.connect().call("status", json!({})).unwrap()["signed_in"] == true
    });
    assert_eq!(c.call("status", json!({})).unwrap()["user"], "Livio");
    c.call("logout", json!({})).unwrap();
    assert_eq!(c.call("status", json!({})).unwrap()["signed_in"], false);
}
