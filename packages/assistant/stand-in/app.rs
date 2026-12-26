//! What the shell asks of the Strix app: a few to-dos, appointments, machines and messages, so that
//! its window and the widgets have something to show.

use crate::{
    house::{House, ago},
    http::{Reply, Request},
};
use serde_json::{Value, json};

pub fn route(house: &House, r: &Request, path: &[&str]) -> Reply {
    match (r.method.as_str(), path) {
        ("GET", ["messages"]) => {
            let after = r
                .asked("after")
                .and_then(|a| a.parse::<i64>().ok())
                .unwrap_or(0);
            let list = house.messages.as_array().into_iter().flatten().rev();
            let list = list.filter(|m| m["id"].as_i64().unwrap_or(0) > after);
            Reply::ok(list.map(dated).collect())
        }
        ("GET", ["items"]) => Reply::ok(items(house, r, |i| {
            r.asked("kind").is_none_or(|k| i["kind"] == k)
        })),
        ("GET", ["calendar"]) => Reply::ok(items(house, r, |i| {
            i["kind"] == "event" || !i["due"].is_null()
        })),
        ("GET", ["homelab", "assets"]) => {
            let all = house.machines.as_array().into_iter().flatten();
            let names = all.filter_map(Value::as_str);
            Reply::ok(names.enumerate().map(machine).collect())
        }
        ("GET", ["search"]) => Reply::ok(json!({ "items": [], "docs": [] })),
        ("GET", ["docs"] | ["homelab", "git"]) => Reply::ok(json!([])),
        ("POST" | "PATCH" | "DELETE", ["messages" | "items" | "links" | "incidents", ..]) => {
            Reply::ok(json!({}))
        }
        _ => Reply::error(404, "The stand-in does not know that route"),
    }
}

fn dated(v: &Value) -> Value {
    let mut one = v.clone();
    one["created_at"] = json!(ago(v["ago"].as_i64().unwrap_or(0)));
    let ahead = |k: &str| v[k].as_i64();
    if let Some(m) = ahead("due_in") {
        one["due"] = json!(ago(-m));
    }
    if let Some(m) = ahead("starts_in") {
        one["starts_at"] = json!(ago(-m));
        one["ends_at"] = json!(ago(-m - v["minutes"].as_i64().unwrap_or(60)));
    }
    one
}

fn items(house: &House, r: &Request, wanted: impl Fn(&Value) -> bool) -> Value {
    let list = house.items.as_array().into_iter().flatten().map(dated);
    list.filter(|i| wanted(i) && r.asked("status").is_none_or(|s| i["status"] == s))
        .collect()
}

fn machine((i, line): (usize, &str)) -> Value {
    let (name, net) = line.split_once(' ').unwrap_or((line, "core"));
    let up = if name == "CI-01" { "down" } else { "up" };
    let target = if name.starts_with("HV") {
        "bare-metal"
    } else if name.starts_with("PC") {
        "device"
    } else {
        "incus-container"
    };
    json!({ "key": format!("AST-{}", i + 1), "title": format!("DEG-{name}"), "status": "open",
        "data": { "name": format!("DEG-{name}"), "vlan": net, "address": format!("172.16.1.{}", 10 + i), "target": target },
        "monitoring": { "status": up, "cpu": i * 37 % 97, "memory": 20 + i * 13 % 60, "disk": 10 + i * 7 % 70, "uptime": 86400 * (2 + i) } })
}
