//! The projects: folders on Forgejo that the backend of the Strix app reads and writes
//! (docs/projects.md of StrixApp).

use super::{
    Params, Res, Service, cache,
    http::{Call, Server, piece},
    talks::with,
};
use std::sync::Arc;

pub fn handle(service: &Arc<Service>, p: &Params) -> Option<Res> {
    let get = |path: &str| service.app(&Call::new("GET", path));
    Some(match p.method.as_str() {
        "projects" => get("/projects"),
        "project" => with(p, "id", |id| get(&format!("/projects/{id}"))),
        // With an id it is changed, without one it is new
        "project_put" if p.get("id").is_null() => {
            service.app(&Call::new("POST", "/projects").json(p.without(&[])))
        }
        "project_put" => with(p, "id", |id| {
            let path = format!("/projects/{id}");
            service.app(&Call::new("PATCH", &path).json(p.without(&["id"])))
        }),
        "project_file" => with(p, "id", |id| {
            let name = p.need("name")?;
            let path = format!("/projects/{id}/files/{}", pieces(name));
            let (_, bytes) = service.fetch(Server::App, &Call::new("GET", &path))?;
            // It has no number of its version: what lies in the cache is always written anew
            let folder = name.rsplit_once('/').map_or("", |(dir, _)| dir);
            let folder = format!("project-{id}-{}", folder.replace('/', "-"));
            cache::keep(&folder, name, &bytes).map(|kept| kept.shown())
        }),
        "file_keep" => keep(service, p),
        _ => return None,
    })
}

/// A name may lead into folders of the project ("2026/offer.pdf")
fn pieces(name: &str) -> String {
    let parts: Vec<String> = name
        .split('/')
        .filter(|p| !p.is_empty())
        .map(piece)
        .collect();
    parts.join("/")
}

/// A header holds one line of plain letters
fn plain_line(text: &str) -> String {
    let mut out = String::new();
    for c in text.lines().next().unwrap_or("").chars() {
        match c {
            'ä' => out.push_str("ae"),
            'ö' => out.push_str("oe"),
            'ü' => out.push_str("ue"),
            'Ä' => out.push_str("Ae"),
            'Ö' => out.push_str("Oe"),
            'Ü' => out.push_str("Ue"),
            'ß' => out.push_str("ss"),
            c if c.is_ascii() && !c.is_control() => out.push(c),
            _ => {}
        }
    }
    out.trim().into()
}

/// A file of a talk goes into the folder of a project, with what changed last as the note
fn keep(service: &Service, p: &Params) -> Res {
    let kept = service.file(p)?;
    let note = service
        .versions(p.number("id")?)?
        .last()
        .and_then(|v| v["note"].as_str().map(str::to_string))
        .unwrap_or_default();
    let bytes = std::fs::read(&kept.path).map_err(|e| format!("{}: {e}", kept.path.display()))?;
    with(p, "project", |project| {
        let path = format!("/projects/{project}/files/{}", pieces(&kept.name));
        let mut call = Call::new("PUT", &path).bytes("application/octet-stream", bytes);
        let note = plain_line(&note);
        if !note.is_empty() {
            call.header = Some(("X-Strix-Note", note));
        }
        service.app(&call)
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn names_and_notes_as_the_server_takes_them() {
        assert_eq!(pieces("2026/Büro plan.pdf"), "2026/B%C3%BCro%20plan.pdf");
        assert_eq!(pieces("../x"), "%2E%2E/x");
        assert_eq!(plain_line("Größe geändert\nX-Evil: 1"), "Groesse geaendert");
    }
}
