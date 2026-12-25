//! The workplaces of the staff on DEG-HV-02: which are there, their screen and what is done in them
//! (docs/workplace.md of StrixApp). Livio only looks on, and can stop one.

use super::{
    Params, Res, Service,
    http::{Call, Server},
    talks::with,
};
use crate::config;
use serde_json::json;
use std::{fs, io::Read, path::Path, sync::Arc, time::Duration};

/// The server holds the question for up to 20 seconds while nothing on the screen changes
const LOOKING: Duration = Duration::from_secs(40);
const LARGEST: u64 = 8 * 1024 * 1024;

pub fn handle(service: &Arc<Service>, p: &Params) -> Option<Res> {
    Some(match p.method.as_str() {
        "workplace" => service.staff(&Call::new("GET", "/workplace")),
        "workplace_frame" => with(p, "id", |id| frame(service, p, id)),
        "workplace_log" => with(p, "id", |id| {
            let path = format!("/workplace/{id}/log");
            service.staff(&Call::new("GET", &path).query(p.query(&["after"])))
        }),
        "workplace_stop" => with(p, "id", |id| {
            service.staff(&Call::new("POST", &format!("/workplace/{id}/stop")))
        }),
        _ => return None,
    })
}

/// The next picture of the screen, or `{}` when nothing changed
fn frame(service: &Service, p: &Params, id: &str) -> Res {
    let path = format!("/workplace/{id}/frame");
    let mut call = Call::new("GET", &path).query(p.query(&["after", "width"]));
    call.limit = LOOKING;
    let answer = service.send(Server::Staff, &call)?;
    if answer.status() == 204 {
        return Ok(json!({}));
    }
    let number: u64 = answer
        .header("X-Frame")
        .and_then(|n| n.parse().ok())
        .ok_or("the picture has no number")?;
    let mut bytes = vec![];
    let read = answer.into_reader().take(LARGEST).read_to_end(&mut bytes);
    read.map_err(|_| "the picture was cut off")?;
    let dir = config::runtime_dir()
        .ok_or("XDG_RUNTIME_DIR is not set")?
        .join("workplace");
    let file = dir.join(format!("{id}-{number}.jpg"));
    fs::create_dir_all(&dir)
        .and_then(|()| fs::write(&file, bytes))
        .map_err(|e| format!("{}: {e}", file.display()))?;
    tidy(&dir, id, number);
    Ok(json!({ "frame": number, "path": file }))
}

/// Only the newest two of the workplace that is watched stay: the one before is still on the
/// screen while the next is read. They lie in memory, and they show what somebody works on.
fn tidy(dir: &Path, id: &str, newest: u64) {
    for file in fs::read_dir(dir).into_iter().flatten().flatten() {
        let name = file.file_name().to_string_lossy().into_owned();
        let number = name
            .strip_prefix(id)
            .and_then(|r| r.strip_prefix('-')?.strip_suffix(".jpg")?.parse().ok());
        if number.is_none_or(|n: u64| n > newest || n + 1 < newest) {
            let _ = fs::remove_file(file.path());
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn two_pictures_stay() {
        let dir = std::env::temp_dir().join(format!("assistant-frames-{}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        for name in ["a-b-1.jpg", "a-b-4.jpg", "a-b-5.jpg", "old-7.jpg"] {
            fs::write(dir.join(name), b"x").unwrap();
        }
        tidy(&dir, "a-b", 5);
        let mut left: Vec<_> = fs::read_dir(&dir)
            .unwrap()
            .flatten()
            .map(|f| f.file_name())
            .collect();
        left.sort();
        assert_eq!(left, ["a-b-4.jpg", "a-b-5.jpg"]);
        fs::remove_dir_all(&dir).unwrap();
    }
}
