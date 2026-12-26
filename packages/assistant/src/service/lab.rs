//! What the shell shows of the Strix app: the to-dos, the calendar, the messages of the homelab,
//! the docs and the machines. Each method is one route of its backend.

use super::{
    Params, Res, Service,
    http::{Call, piece},
};
use serde_json::{Value, json};
use std::sync::Arc;

pub fn handle(service: &Arc<Service>, p: &Params) -> Option<Res> {
    let get = |path: &str, query: Vec<(&'static str, String)>| {
        service.app(&Call::new("GET", path).query(query))
    };
    Some(match p.method.as_str() {
        "items" => get("/items", p.query(&["kind", "status", "list", "q", "limit"])),
        "item" => with(p, "key", |key| get(&format!("/items/{key}"), vec![])),
        "item_create" => service.app(&Call::new("POST", "/items").json(p.without(&[]))),
        "item_update" => with(p, "key", |key| {
            let path = format!("/items/{key}");
            service.app(&Call::new("PATCH", &path).json(p.without(&["key"])))
        }),
        "item_delete" => with(p, "key", |key| {
            service.app(&Call::new("DELETE", &format!("/items/{key}")))
        }),
        "calendar" => needed(p, &["from", "to"]).and_then(|q| get("/calendar", q)),
        "messages" => {
            let mut query = p.query(&["limit", "after"]);
            if p.get("limit").is_null() {
                query.push(("limit", "50".into()));
            }
            get("/messages", query)
        }
        "ack" => with(p, "id", |id| {
            service.app(&Call::new("POST", &format!("/messages/{id}/ack")))
        }),
        // Every machine of the inventory with what the monitoring says about it
        "homelab" => get("/homelab/assets", vec![]),
        "search" => needed(p, &["q"]).and_then(|mut q| {
            q.push(("limit", "8".into()));
            get("/search", q)
        }),
        // The docs (Markdown in repositories on Forgejo) and the repositories themselves
        "docs" => get("/docs", vec![]),
        "doc" => needed(p, &["repo", "path"]).and_then(|q| get("/docs/page", q)),
        "git" => get("/homelab/git", vec![]),
        "repo" => p.need("repo").and_then(|repo| {
            let (owner, name) = repo
                .split_once('/')
                .filter(|(_, n)| !n.contains('/'))
                .ok_or(format!("no repository {repo}"))?;
            get(
                &format!("/homelab/git/{}/{}", piece(owner), piece(name)),
                vec![],
            )
        }),
        // One thing points to another
        "link" | "unlink" => link(service, p),
        "incident_resolve" => with(p, "key", |key| {
            let path = format!("/incidents/{key}/resolve");
            service.app(&Call::new("POST", &path).json(p.without(&["key"])))
        }),
        _ => return None,
    })
}

/// A request about the one thing `name` says, a text or a number, ready to stand in a path
fn with(p: &Params, name: &str, then: impl FnOnce(&str) -> Res) -> Res {
    let id = match p.get(name) {
        Value::Number(n) => n.to_string(),
        _ => p.need(name)?.to_string(),
    };
    if id.is_empty() {
        return Err(format!("{} needs {name}", p.method));
    }
    then(&piece(&id))
}

/// These have to be given
fn needed(p: &Params, names: &[&'static str]) -> Result<Vec<(&'static str, String)>, String> {
    let given = p.query(names);
    match names.iter().find(|n| !given.iter().any(|(k, _)| k == *n)) {
        Some(n) => Err(format!("{} needs {n}", p.method)),
        None => Ok(given),
    }
}

fn link(service: &Service, p: &Params) -> Res {
    let method = if p.method == "link" { "POST" } else { "DELETE" };
    let ends: Value = json!({ "src": p.need("src")?, "dst": p.need("dst")? });
    service.app(&Call::new(method, "/links").json(ends))
}
