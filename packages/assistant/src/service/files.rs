//! Files of the talks: sent by their path, opened here (service/cache.rs), changed, and saved to
//! the downloads, where nothing is ever written over.

use super::{
    Params, Res, Service, cache,
    http::{Body, Call, LARGEST, Server},
    talks::with,
};
use serde_json::{Value, json};
use std::{
    env,
    fs::{self, File},
    io::{ErrorKind, Write},
    path::{Path, PathBuf},
    sync::Arc,
};

pub fn handle(service: &Arc<Service>, p: &Params) -> Option<Res> {
    Some(match p.method.as_str() {
        "file_send" => p
            .need("path")
            .and_then(|path| service.send_file(Path::new(&local(path)), p.text("talk"))),
        "file_get" => service.file(p).map(|f| f.shown()),
        "file_versions" => p
            .number("id")
            .and_then(|id| service.versions(id).map(Value::Array)),
        "file_change" => with(p, "id", |id| {
            let path = format!("/files/{id}");
            let mut call = Call::new("PUT", &path);
            call.body = Body::Bytes(
                "text/plain; charset=utf-8".into(),
                p.need("text")?.as_bytes().to_vec(),
            );
            service.staff(&call)
        }),
        "file_save" => service.file(p).and_then(|f| {
            let bytes = fs::read(&f.path).map_err(|e| format!("{}: {e}", f.path.display()))?;
            save(&f.name, &bytes)
        }),
        "talk_export" => with(p, "id", |id| {
            let path = format!("/talks/{id}/export");
            let (name, bytes) = service.fetch(Server::Staff, &Call::new("GET", &path))?;
            save(name.as_deref().unwrap_or("Talk.md"), &bytes)
        }),
        _ => return None,
    })
}

impl Service {
    pub fn send_file(&self, path: &Path, talk: Option<&str>) -> Res {
        let name = path.file_name().map(|n| n.to_string_lossy().into_owned());
        let name = name.ok_or("that is not a file")?;
        let about = fs::metadata(path).map_err(|e| match e.kind() {
            ErrorKind::NotFound => format!("{name} is not there any more"),
            ErrorKind::PermissionDenied => format!("{name} may not be read"),
            _ => format!("{name}: {e}"),
        })?;
        if !about.is_file() {
            return Err(format!("{name} is a folder, and only files can be sent"));
        }
        if about.len() > LARGEST {
            return Err(format!("{name} is larger than 20 MB"));
        }
        let bytes = fs::read(path).map_err(|e| format!("{name}: {e}"))?;
        self.send_bytes(&name, kind_of(&name), bytes, talk)
    }

    pub fn send_bytes(&self, name: &str, kind: &str, bytes: Vec<u8>, talk: Option<&str>) -> Res {
        if bytes.is_empty() {
            return Err(format!("{name} is empty"));
        }
        let mut query = vec![("name", name.to_string())];
        if let Some(t) = talk.filter(|t| !t.is_empty()) {
            query.push(("talk", t.into()));
        }
        self.staff(&Call::new("POST", "/files").query(query).bytes(kind, bytes))
    }

    pub fn versions(&self, id: i64) -> Result<Vec<Value>, String> {
        let all = self.staff(&Call::new("GET", &format!("/files/{id}/versions")))?;
        Ok(all.as_array().cloned().unwrap_or_default())
    }

    /// A file of a talk in the cache, fetched when it is not there yet; without a version the
    /// newest there is
    pub fn file(&self, p: &Params) -> Result<cache::Kept, String> {
        let id = p.number("id")?;
        let version = match p.get("version").as_i64() {
            Some(v) => v,
            None => self
                .versions(id)?
                .iter()
                .filter_map(|v| v["version"].as_i64())
                .max()
                .ok_or("the file is not there any more")?,
        };
        let folder = format!("{id}-{version}");
        if let Some(kept) = cache::find(&folder) {
            return Ok(kept);
        }
        let path = format!("/files/{id}");
        let mut call = Call::new("GET", &path).query(vec![("version", version.to_string())]);
        call.limit = super::http::FILE;
        let (name, bytes) = self.fetch(Server::Staff, &call)?;
        cache::keep(&folder, name.as_deref().unwrap_or("file"), &bytes)
    }
}

/// A path as it was written, dropped (`file://…`) or typed (`~/…`)
pub fn local(path: &str) -> String {
    if let Some(rest) = path.strip_prefix("file://") {
        // file://localhost/… is allowed as well
        return unescaped(&rest[rest.find('/').unwrap_or(0)..]);
    }
    match path.strip_prefix("~/") {
        Some(rest) => home().join(rest).to_string_lossy().into_owned(),
        None => path.into(),
    }
}

/// `%20` as what it stands for
pub fn unescaped(text: &str) -> String {
    let mut out = vec![];
    let mut rest = text.as_bytes();
    while let Some((&b, more)) = rest.split_first() {
        let hex = (b == b'%')
            .then(|| more.get(..2))
            .flatten()
            .and_then(|h| std::str::from_utf8(h).ok())
            .and_then(|h| u8::from_str_radix(h, 16).ok());
        out.push(hex.unwrap_or(b));
        rest = if hex.is_some() { &more[2..] } else { more };
    }
    String::from_utf8_lossy(&out).into_owned()
}

fn home() -> PathBuf {
    PathBuf::from(env::var_os("HOME").unwrap_or_default())
}

/// The type of a file by its ending, for the kinds the staff can read
fn kind_of(name: &str) -> &'static str {
    let ending = name.rsplit_once('.').map(|(_, e)| e.to_lowercase());
    match ending.as_deref().unwrap_or("") {
        "png" => "image/png",
        "jpg" | "jpeg" => "image/jpeg",
        "webp" => "image/webp",
        "gif" => "image/gif",
        "svg" => "image/svg+xml",
        "pdf" => "application/pdf",
        "md" => "text/markdown",
        "html" | "htm" => "text/html",
        "csv" => "text/csv",
        "json" => "application/json",
        "docx" => "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        "xlsx" => "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        "pptx" => "application/vnd.openxmlformats-officedocument.presentationml.presentation",
        "mp4" => "video/mp4",
        "webm" => "video/webm",
        "mp3" => "audio/mpeg",
        "zip" => "application/zip",
        "txt" | "log" | "nix" | "rs" | "qml" | "py" | "js" | "ts" | "sh" | "lua" | "toml"
        | "yaml" | "yml" | "c" | "h" | "cpp" | "css" | "sql" | "xml" | "ini" | "conf" => {
            "text/plain"
        }
        _ => "application/octet-stream",
    }
}

/// The folder for downloads, as the desktop has it (xdg-user-dirs)
fn downloads() -> PathBuf {
    let config =
        env::var_os("XDG_CONFIG_HOME").map_or_else(|| home().join(".config"), PathBuf::from);
    fs::read_to_string(config.join("user-dirs.dirs"))
        .ok()
        .and_then(|text| {
            let line = text
                .lines()
                .find_map(|l| l.trim().strip_prefix("XDG_DOWNLOAD_DIR="))?;
            let path = line.trim().trim_matches('"');
            Some(match path.strip_prefix("$HOME") {
                Some(rest) => home().join(rest.trim_start_matches('/')),
                None => PathBuf::from(path),
            })
        })
        .filter(|p| p.is_absolute())
        .unwrap_or_else(|| home().join("Downloads"))
}

pub fn save(name: &str, bytes: &[u8]) -> Res {
    let path = save_in(&downloads(), &cache::plain(name), bytes)?;
    Ok(json!({ "path": path }))
}

/// Beside what lies there already: "plan.md", then "plan (2).md"
fn save_in(dir: &Path, name: &str, bytes: &[u8]) -> Result<PathBuf, String> {
    fs::create_dir_all(dir).map_err(|e| format!("{}: {e}", dir.display()))?;
    let (stem, ending) = match name.rsplit_once('.') {
        Some((s, e)) if !s.is_empty() => (s, format!(".{e}")),
        _ => (name, String::new()),
    };
    for n in 1..1000 {
        let path = dir.join(if n == 1 {
            name.to_string()
        } else {
            format!("{stem} ({n}){ending}")
        });
        match File::create_new(&path) {
            Ok(mut f) => {
                return match f.write_all(bytes) {
                    Ok(()) => Ok(path),
                    Err(e) => {
                        let _ = fs::remove_file(&path);
                        Err(format!("{}: {e}", path.display()))
                    }
                };
            }
            Err(e) if e.kind() == ErrorKind::AlreadyExists => {}
            Err(e) => return Err(format!("{}: {e}", path.display())),
        }
    }
    Err(format!("there are too many files called {name} already"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn paths_as_they_come() {
        assert_eq!(
            local("file:///home/x/B%C3%BCro%20plan.md"),
            "/home/x/Büro plan.md"
        );
        assert_eq!(local("file://localhost/tmp/a%"), "/tmp/a%");
        assert_eq!(local("/tmp/100%25.md"), "/tmp/100%25.md");
        assert!(local("~/a.md").ends_with("/a.md") && !local("~/a.md").starts_with('~'));
    }

    #[test]
    fn nothing_is_written_over() {
        let dir = env::temp_dir().join(format!("assistant-save-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        for name in ["plan.md", "plan (2).md", "plan (3).md"] {
            let path = save_in(&dir, "plan.md", name.as_bytes()).unwrap();
            assert_eq!(path, dir.join(name));
        }
        assert_eq!(fs::read_to_string(dir.join("plan.md")).unwrap(), "plan.md");
        assert_eq!(save_in(&dir, "LICENSE", b"x").unwrap(), dir.join("LICENSE"));
        fs::remove_dir_all(&dir).unwrap();
    }
}
