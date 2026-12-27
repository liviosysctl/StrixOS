//! What the service last said, in files, so that a window opens with content at once and shows it
//! while the homelab is out of reach. Where they lie is up to the program: a phone has its own
//! storage, the desktop keeps them in memory (`Setup::lists`).

use std::path::{Path, PathBuf};

use jiff::Timestamp;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use crate::VIEWS;

#[derive(Serialize, Deserialize)]
pub struct Page {
    /// When the service said it, RFC 3339.
    pub at: String,
    pub data: Value,
}

impl Page {
    /// As a window gets it: with when it was said, and whether it is an old one.
    pub fn answer(self, kept: bool) -> Value {
        json!({ "data": self.data, "at": self.at, "kept": kept })
    }
}

pub struct Kept {
    pages: PathBuf,
}

impl Kept {
    pub(crate) fn new(dir: &Path) -> Self {
        Self {
            pages: dir.join("kept"),
        }
    }

    fn page(&self, name: &str) -> PathBuf {
        self.pages.join(format!("{name}.json"))
    }

    pub fn put(&self, name: &str, data: &Value) -> Page {
        let page = Page {
            at: Timestamp::now().to_string(),
            data: data.clone(),
        };
        let text = serde_json::to_vec(&page).unwrap_or_default();
        let _ = std::fs::create_dir_all(&self.pages);
        if let Err(e) = link::write_private(&self.page(name), &text) {
            eprintln!("cannot keep {name}: {e}");
        }
        page
    }

    pub fn get(&self, name: &str) -> Option<Page> {
        let text = std::fs::read(self.page(name)).ok()?;
        serde_json::from_slice(&text).ok()
    }

    /// Every document that is kept, each once: what a search has while the homelab is out of reach.
    pub fn documents(&self) -> Vec<Value> {
        let mut all: Vec<Value> = Vec::new();
        for view in VIEWS {
            let Some(page) = self.get(&format!("documents-{view}")) else {
                continue;
            };
            for document in page.data["documents"].as_array().into_iter().flatten() {
                if !all.iter().any(|known| known["id"] == document["id"]) {
                    all.push(document.clone());
                }
            }
        }
        all
    }

    /// Puts the newer state of a document into every list that holds it.
    pub fn changed(&self, document: &Value) {
        self.in_lists(&document["id"], |view| {
            let answered = view == "look" && document["look"].is_null();
            (!answered).then(|| document.clone())
        });
    }

    /// Takes a document that is no longer there out of every list.
    pub fn gone(&self, id: i64) {
        self.in_lists(&json!(id), |_| None);
    }

    /// What stands in each list for the document of this number; `None` takes it out.
    fn in_lists(&self, id: &Value, newer: impl Fn(&str) -> Option<Value>) {
        for view in VIEWS {
            let name = format!("documents-{view}");
            let Some(mut page) = self.get(&name) else {
                continue;
            };
            let Some(list) = page.data["documents"].as_array_mut() else {
                continue;
            };
            let Some(at) = list.iter().position(|known| known["id"] == *id) else {
                continue;
            };
            match newer(view) {
                Some(document) => list[at] = document,
                None => drop(list.remove(at)),
            }
            self.put(&name, &page.data);
        }
    }

    /// Everything goes: nobody is signed in any more.
    pub fn clear(&self) {
        let _ = std::fs::remove_dir_all(&self.pages);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_change_reaches_every_list_and_an_answered_question_leaves_its_own() {
        let dir = tempfile::tempdir().unwrap();
        let kept = Kept::new(dir.path());
        let before = json!({ "documents": [{ "id": 1, "look": { "why": "amount" } }, { "id": 2 }], "more": false });
        kept.put("documents-new", &before);
        kept.put("documents-look", &before);
        kept.changed(&json!({ "id": 1, "title": "Bike shop", "look": null }));
        let new = kept.get("documents-new").unwrap().data;
        assert_eq!(new["documents"][0]["title"], "Bike shop");
        let look = kept.get("documents-look").unwrap().data;
        assert_eq!(look["documents"].as_array().unwrap().len(), 1);
        assert_eq!(kept.documents().len(), 2);
        kept.gone(2);
        assert_eq!(kept.documents().len(), 1);
        kept.clear();
        assert!(kept.get("documents-new").is_none());
    }
}
