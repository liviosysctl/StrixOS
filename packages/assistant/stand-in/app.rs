//! What the shell asks of the Strix app: the projects (docs/projects.md), and a few to-dos,
//! appointments, machines and messages, so that Aperture and the widgets have something to show.

use crate::{
    house::{House, ago, lay},
    http::{Reply, Request},
};
use serde_json::{Value, json};

pub fn route(house: &House, r: &Request, path: &[&str]) -> Reply {
    match (r.method.as_str(), path) {
        ("GET", ["projects"]) => {
            let all = house.things().projects.iter().map(brief).collect();
            Reply::ok(Value::Array(all))
        }
        ("POST", ["projects"]) => {
            let asked = r.json();
            let name = asked["name"].as_str().unwrap_or("").to_string();
            let id: String = name
                .to_lowercase()
                .chars()
                .map(|c| if c.is_alphanumeric() { c } else { '-' })
                .collect();
            let mut one = json!({ "id": id, "name": name, "staff": [], "repositories": [], "done": false, "updated_at": ago(0),
                "readme": format!("# {name}\n"), "instructions": "", "files": [] });
            lay(&mut one, &asked);
            house.things().projects.push(one.clone());
            Reply::Json(201, one)
        }
        ("GET", ["projects", id]) => on(house, id, |p| Reply::ok(whole(p))),
        ("PATCH", ["projects", id]) => on(house, id, |p| {
            lay(p, &r.json());
            p["updated_at"] = json!(ago(0));
            Reply::ok(whole(p))
        }),
        (method, ["projects", id, "files", name]) => {
            on(house, id, |p| project_file(p, method, name, &r.body))
        }
        ("GET", ["messages"]) => {
            let after = r
                .asked("after")
                .and_then(|a| a.parse::<i64>().ok())
                .unwrap_or(0);
            let app = house.things().app["messages"].clone();
            let list = app.as_array().into_iter().flatten().rev();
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
            let app = house.things().app["machines"].clone();
            let names = app
                .as_array()
                .into_iter()
                .flatten()
                .filter_map(Value::as_str);
            Reply::ok(names.enumerate().map(machine).collect())
        }
        ("GET", ["search"]) => Reply::ok(json!({ "items": [], "docs": [] })),
        ("GET", ["board" | "docs"] | ["homelab", "git"]) => Reply::ok(json!([])),
        (
            "POST" | "PATCH" | "DELETE",
            ["messages" | "items" | "links" | "board" | "incidents", ..],
        ) => Reply::ok(json!({})),
        _ => Reply::error(404, "The stand-in does not know that route"),
    }
}

fn on(house: &House, id: &str, then: impl FnOnce(&mut Value) -> Reply) -> Reply {
    let mut t = house.things();
    match t.projects.iter_mut().find(|p| p["id"] == id) {
        Some(p) => then(p),
        None => Reply::error(404, "There is no such project"),
    }
}

fn brief(p: &Value) -> Value {
    let keep = ["id", "name", "staff", "repositories", "done", "updated_at"];
    let kept = keep.iter().map(|k| ((*k).to_string(), p[*k].clone()));
    kept.collect::<serde_json::Map<_, _>>().into()
}

fn whole(p: &Value) -> Value {
    let mut one = brief(p);
    one["readme"] = p["readme"].clone();
    one["instructions"] = p["instructions"].clone();
    let files = p["files"].as_array().into_iter().flatten();
    one["files"] = files
        .map(|f| {
            let size = f["text"].as_str().map_or(0, str::len);
            json!({ "name": f["name"], "size": size, "updated_at": ago(f["ago"].as_i64().unwrap_or(0)), "who": f["who"] })
        })
        .collect();
    one
}

fn project_file(p: &mut Value, method: &str, name: &str, body: &[u8]) -> Reply {
    let Some(files) = p["files"].as_array_mut() else {
        return Reply::error(404, "There is no such file");
    };
    let at = files.iter().position(|f| f["name"] == name);
    match (method, at) {
        ("GET", Some(i)) => Reply::Bytes {
            name: name.into(),
            kind: "text/plain".into(),
            bytes: files[i]["text"].as_str().unwrap_or("").into(),
        },
        ("PUT", _) => {
            if let Some(i) = at {
                files.remove(i);
            }
            let text = String::from_utf8_lossy(body);
            files.push(json!({ "name": name, "ago": 0, "who": "me", "text": text }));
            Reply::ok(
                json!({ "name": name, "size": body.len(), "updated_at": ago(0), "who": "me" }),
            )
        }
        ("DELETE", Some(i)) => {
            files.remove(i);
            Reply::ok(Value::Null)
        }
        _ => Reply::error(404, "There is no such file"),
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
    let app = house.things().app["items"].clone();
    let list = app.as_array().into_iter().flatten().map(dated);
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
