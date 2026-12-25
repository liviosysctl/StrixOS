//! The staff and the talks with them: each method is one route of the staff service (docs/talks.md
//! of StrixApp) and gives what that gives.

use super::{
    Params, Res, Service,
    http::{Call, piece},
};
use crate::desktop;
use serde_json::{Value, json};
use std::sync::Arc;

pub fn handle(service: &Arc<Service>, p: &Params) -> Option<Res> {
    let get = |path: &str| service.staff(&Call::new("GET", path));
    let delete = |path: &str| service.staff(&Call::new("DELETE", path));
    Some(match p.method.as_str() {
        "staff" => get("/staff"),
        "staff_one" => with(p, "id", |id| get(&format!("/staff/{id}"))),
        "staff_continue" => with(p, "id", |id| {
            service.staff(&Call::new("POST", &format!("/staff/{id}/continue")))
        }),
        "memory" => with(p, "id", |id| get(&format!("/staff/{id}/memory"))),
        "memory_add" => with(p, "id", |id| {
            send(service, "POST", &format!("/staff/{id}/memory"), p, &["id"])
        }),
        "memory_change" => with(p, "memory", |id| {
            send(service, "PATCH", &format!("/memory/{id}"), p, &["memory"])
        }),
        "memory_drop" => with(p, "memory", |id| delete(&format!("/memory/{id}"))),
        "talks" => {
            let query = p.query(&["q", "staff", "project", "archived", "limit"]);
            service.staff(&Call::new("GET", "/talks").query(query))
        }
        "talk" => with(p, "id", |id| {
            let mut talk = get(&format!("/talks/{id}"))?;
            for m in talk["messages"].as_array_mut().into_iter().flatten() {
                service.unasked(m);
            }
            Ok(talk)
        }),
        "talk_new" => send(service, "POST", "/talks", p, &[]),
        "talk_change" => with(p, "id", |id| {
            send(service, "PATCH", &format!("/talks/{id}"), p, &["id"])
        }),
        "talk_drop" => with(p, "id", |id| delete(&format!("/talks/{id}"))),
        "say" => with(p, "talk", |talk| {
            // He writes on: what the desktop is asked in this talk is this desktop's from here on
            service.desk.here(p.need("talk")?);
            let mut body = p.without(&["talk"]);
            body["desktop"] = json!(desktop::present());
            service.staff(&Call::new("POST", &format!("/talks/{talk}/messages")).json(body))
        }),
        "say_change" => said(service, p, "PATCH", ""),
        "again" => said(service, p, "POST", "/again"),
        "stop" => with(p, "talk", |talk| {
            // Here it ends at once, whether the service can be reached or not
            service.desk.end(p.need("talk")?);
            service.staff(&Call::new("POST", &format!("/talks/{talk}/stop")))
        }),
        "commands" => get("/commands"),
        "command_put" => with(p, "name", |name| {
            send(service, "PUT", &format!("/commands/{name}"), p, &["name"])
        }),
        "command_drop" => with(p, "name", |name| delete(&format!("/commands/{name}"))),
        "jobs" => get("/jobs"),
        // With an id it is changed, without one it is new
        "job_put" if p.get("id").is_null() => send(service, "POST", "/jobs", p, &[]),
        "job_put" => with(p, "id", |id| {
            send(service, "PATCH", &format!("/jobs/{id}"), p, &["id"])
        }),
        "job_drop" => with(p, "id", |id| delete(&format!("/jobs/{id}"))),
        _ => return None,
    })
}

/// A request about the one thing `name` says, a text or a number, ready to stand in a path
pub fn with(p: &Params, name: &str, then: impl FnOnce(&str) -> Res) -> Res {
    let id = match p.get(name) {
        Value::Number(n) => n.to_string(),
        _ => p.need(name)?.to_string(),
    };
    if id.is_empty() {
        return Err(format!("{} needs {name}", p.method));
    }
    then(&piece(&id))
}

fn send(service: &Service, method: &str, path: &str, p: &Params, not: &[&str]) -> Res {
    service.staff(&Call::new(method, path).json(p.without(not)))
}

/// A message of a talk that is changed or answered again
fn said(service: &Service, p: &Params, method: &str, what: &str) -> Res {
    let message = p.number("message")?;
    with(p, "talk", |talk| {
        service.desk.here(p.need("talk")?);
        let path = format!("/talks/{talk}/messages/{message}{what}");
        send(service, method, &path, p, &["talk", "message"])
    })
}
