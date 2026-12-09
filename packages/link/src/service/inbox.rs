//! The inbox: notes, links and files the phone left for the desktop, kept until the owner
//! removes them. They lie in $XDG_DATA_HOME/<id>/link/inbox, the list in items.json and the
//! files beside it, so they are there again after a restart. The phone numbers what it sends;
//! what arrives twice, because an answer got lost, is kept once.

use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Kind {
    Text,
    Link,
    File,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Item {
    pub id: u64,
    /// When it arrived, in seconds since 1970.
    pub at: u64,
    /// The phone it came from, by name.
    pub from: String,
    pub kind: Kind,
    /// The text or the link; for a file, its name.
    pub text: String,
    /// Where the file lies.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub path: Option<PathBuf>,
    /// The phone's key and its number for this: the same one never comes in twice.
    origin: String,
    /// The owner has opened the inbox since it came.
    #[serde(default)]
    seen: bool,
}

#[derive(Default, Serialize, Deserialize)]
struct Kept {
    next: u64,
    items: Vec<Item>,
}

pub struct Inbox {
    dir: PathBuf,
    kept: Kept,
}

fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_secs())
}

/// A text that is one link and nothing else.
fn is_link(text: &str) -> bool {
    let text = text.trim();
    let lower = text.to_ascii_lowercase();
    (lower.starts_with("https://") || lower.starts_with("http://"))
        && !text.contains(char::is_whitespace)
}

impl Inbox {
    pub fn load(dir: PathBuf) -> Self {
        let kept = std::fs::read_to_string(dir.join("items.json"))
            .ok()
            .and_then(|text| serde_json::from_str(&text).ok())
            .unwrap_or_default();
        Self { dir, kept }
    }

    /// Where the files of the inbox are saved.
    pub fn files(&self) -> PathBuf {
        self.dir.join("files")
    }

    fn save(&self) {
        let written = std::fs::create_dir_all(&self.dir).and_then(|()| {
            let text = serde_json::to_string_pretty(&self.kept).unwrap_or_default();
            // under another name first: a crash never leaves half a list
            let fresh = self.dir.join("items.json.new");
            std::fs::write(&fresh, text)?;
            std::fs::rename(fresh, self.dir.join("items.json"))
        });
        if let Err(e) = written {
            eprintln!("the inbox was not saved: {e}");
        }
    }

    pub fn has(&self, origin: &str) -> bool {
        self.kept.items.iter().any(|item| item.origin == origin)
    }

    fn add(&mut self, origin: &str, from: &str, kind: Kind, text: &str, path: Option<PathBuf>) {
        self.kept.next += 1;
        self.kept.items.push(Item {
            id: self.kept.next,
            at: now(),
            from: from.to_owned(),
            kind,
            text: text.to_owned(),
            path,
            origin: origin.to_owned(),
            seen: false,
        });
        self.save();
    }

    /// Keeps a text or a link; false when it was there already.
    pub fn add_note(&mut self, origin: &str, from: &str, text: &str) -> bool {
        if self.has(origin) {
            return false;
        }
        let kind = if is_link(text) {
            Kind::Link
        } else {
            Kind::Text
        };
        self.add(origin, from, kind, text.trim(), None);
        true
    }

    /// Keeps a file that was saved under `files()`.
    pub fn add_file(&mut self, origin: &str, from: &str, path: &Path) {
        let name = path
            .file_name()
            .map(|n| n.to_string_lossy().into_owned())
            .unwrap_or_default();
        self.add(origin, from, Kind::File, &name, Some(path.to_owned()));
    }

    pub fn get(&self, id: u64) -> Option<&Item> {
        self.kept.items.iter().find(|item| item.id == id)
    }

    /// Removes an item, and its file with it; false when there is none with this id.
    pub fn remove(&mut self, id: u64) -> bool {
        let Some(place) = self.kept.items.iter().position(|item| item.id == id) else {
            return false;
        };
        let item = self.kept.items.remove(place);
        if let Some(path) = item.path {
            let _ = std::fs::remove_file(path);
        }
        self.save();
        true
    }

    pub fn clear(&mut self) {
        for item in std::mem::take(&mut self.kept.items) {
            if let Some(path) = item.path {
                let _ = std::fs::remove_file(path);
            }
        }
        self.save();
    }

    /// The owner looked: nothing counts as new any more.
    pub fn seen(&mut self) {
        if self.kept.items.iter().any(|item| !item.seen) {
            self.kept.items.iter_mut().for_each(|item| item.seen = true);
            self.save();
        }
    }

    /// For the shell: the items, newest first, and how many are new.
    pub fn told(&self) -> Value {
        let items: Vec<Value> = self
            .kept
            .items
            .iter()
            .rev()
            .map(|item| {
                json!({
                    "id": item.id, "at": item.at, "from": item.from, "kind": item.kind,
                    "text": item.text, "path": item.path, "new": !item.seen,
                })
            })
            .collect();
        let unread = self.kept.items.iter().filter(|item| !item.seen).count();
        json!({ "items": items, "unread": unread })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn what_arrives_twice_is_kept_once_and_survives_a_restart() {
        let dir = tempfile::tempdir().unwrap();
        let mut inbox = Inbox::load(dir.path().join("inbox"));
        assert!(inbox.add_note("abc:1", "Phone", " buy milk "));
        assert!(!inbox.add_note("abc:1", "Phone", "buy milk"));
        assert!(inbox.add_note("abc:2", "Phone", "https://example.org/a?b=c"));
        let told = inbox.told();
        assert_eq!(told["unread"], 2);
        assert_eq!(told["items"][0]["kind"], "link");
        assert_eq!(told["items"][1]["text"], "buy milk");

        let mut again = Inbox::load(dir.path().join("inbox"));
        assert!(again.has("abc:2") && !again.has("abc:3"));
        again.seen();
        assert_eq!(again.told()["unread"], 0);
        assert!(again.add_note("abc:3", "Phone", "a link https://example.org in a sentence"));
        assert_eq!(again.told()["items"][0]["kind"], "text");
    }

    #[test]
    fn removing_a_file_item_removes_its_file() {
        let dir = tempfile::tempdir().unwrap();
        let mut inbox = Inbox::load(dir.path().join("inbox"));
        std::fs::create_dir_all(inbox.files()).unwrap();
        let photo = inbox.files().join("photo.jpg");
        std::fs::write(&photo, b"x").unwrap();
        inbox.add_file("abc:7", "Phone", &photo);
        let id = inbox.told()["items"][0]["id"].as_u64().unwrap();
        assert_eq!(inbox.get(id).unwrap().text, "photo.jpg");
        assert!(inbox.remove(id) && !photo.exists());
        assert!(!inbox.remove(id));
    }
}
