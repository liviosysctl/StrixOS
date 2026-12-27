//! The bills that were paid on another device and no window here has shown yet, also those paid
//! while this desktop was off. The service does not repeat its changes, so the numbers of the open
//! bills are kept (`seen.json`, nothing but numbers) and compared with each new first page.

use std::collections::{BTreeMap, BTreeSet};
use std::path::PathBuf;
use std::sync::{Mutex, MutexGuard, PoisonError};

use serde::{Deserialize, Serialize};
use serde_json::Value;

#[derive(Default, Serialize, Deserialize)]
struct Seen {
    /// Bills that were open when a window could see them last
    open: BTreeSet<i64>,
    /// Those of them that are paid now, until a window takes them; read again after a start
    #[serde(skip)]
    paid: BTreeMap<i64, Value>,
}

pub struct Elsewhere {
    path: PathBuf,
    seen: Mutex<Seen>,
}

impl Elsewhere {
    pub fn load(path: PathBuf) -> Self {
        let seen = std::fs::read(&path)
            .ok()
            .and_then(|text| serde_json::from_slice(&text).ok())
            .unwrap_or_default();
        Self {
            path,
            seen: Mutex::new(seen),
        }
    }

    fn seen(&self) -> MutexGuard<'_, Seen> {
        self.seen.lock().unwrap_or_else(PoisonError::into_inner)
    }

    fn keep(&self, seen: &Seen) {
        let text = serde_json::to_vec(seen).unwrap_or_default();
        if let Err(e) = link::write_private(&self.path, &text) {
            eprintln!("cannot keep which bills are open: {e}");
        }
    }

    /// Takes in a new first page; the bills whose end has to be looked up.
    pub fn compare(&self, home: &Value) -> Vec<i64> {
        // the service itself does not know at the moment: the page may be empty for that
        if !home["problem"].is_null() {
            return Vec::new();
        }
        let Some(bills) = home["bills"].as_array() else {
            return Vec::new();
        };
        let open: BTreeSet<i64> = bills.iter().filter_map(|b| b["id"].as_i64()).collect();
        let mut seen = self.seen();
        // opened again before anybody was told
        seen.paid.retain(|id, _| !open.contains(id));
        let ended = seen
            .open
            .iter()
            .filter(|id| !open.contains(id) && !seen.paid.contains_key(id))
            .copied()
            .collect();
        if !open.is_subset(&seen.open) {
            seen.open.extend(open);
            self.keep(&seen);
        }
        ended
    }

    /// Takes in how such a bill stands now; true when a window has something to tell.
    pub fn ended(&self, id: i64, document: &Value) -> bool {
        let bill = &document["bill"];
        let mut seen = self.seen();
        if bill["paid"] == true && bill["paid_from"] != "pc" {
            seen.paid.insert(id, document.clone());
            return true;
        }
        // paid right here, gone, or no bill after all: nothing to tell
        if bill["paid"] != false && seen.open.remove(&id) {
            self.keep(&seen);
        }
        false
    }

    /// Hands them out, each once.
    pub fn take(&self) -> Vec<Value> {
        let mut seen = self.seen();
        let paid = std::mem::take(&mut seen.paid);
        if !paid.is_empty() {
            seen.open.retain(|id| !paid.contains_key(id));
            self.keep(&seen);
        }
        paid.into_values().collect()
    }

    /// Nobody is signed in any more.
    pub fn clear(&self) {
        *self.seen() = Seen::default();
        let _ = std::fs::remove_file(&self.path);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn home(open: &[i64]) -> Value {
        let bills: Vec<Value> = open.iter().map(|id| json!({ "id": id })).collect();
        json!({ "bills": bills, "problem": null })
    }

    fn paid(id: i64, from: Option<&str>) -> Value {
        json!({ "id": id, "bill": { "paid": true, "paid_from": from } })
    }

    #[test]
    fn a_bill_paid_while_this_was_off_is_told_once() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("seen.json");
        assert!(
            Elsewhere::load(path.clone())
                .compare(&home(&[1, 2]))
                .is_empty()
        );
        let after = Elsewhere::load(path.clone());
        assert_eq!(after.compare(&home(&[2])), [1]);
        assert!(after.ended(1, &paid(1, Some("phone"))));
        assert!(after.compare(&home(&[2])).is_empty(), "it is known already");
        // nobody looked before the next start: it is not lost
        let later = Elsewhere::load(path.clone());
        assert_eq!(later.compare(&home(&[2])), [1]);
        assert!(later.ended(1, &paid(1, Some("phone"))));
        assert_eq!(later.take(), [paid(1, Some("phone"))]);
        assert!(later.take().is_empty());
        assert!(Elsewhere::load(path).compare(&home(&[2])).is_empty());
    }

    #[test]
    fn what_ends_otherwise_is_not_told() {
        let dir = tempfile::tempdir().unwrap();
        let seen = Elsewhere::load(dir.path().join("seen.json"));
        seen.compare(&home(&[1, 2, 3, 4]));
        // Paperless is away: an empty page means nothing
        let away = json!({ "bills": [], "problem": "Paperless does not answer." });
        assert!(seen.compare(&away).is_empty());
        assert_eq!(seen.compare(&home(&[4])), [1, 2, 3]);
        assert!(!seen.ended(1, &paid(1, Some("pc"))));
        assert!(!seen.ended(2, &Value::Null));
        // the answer did not come: asked again with the next page
        assert_eq!(seen.compare(&home(&[4])), [3]);
        assert!(seen.ended(3, &paid(3, None)));
        // the tick was taken off again
        assert!(seen.compare(&home(&[3, 4])).is_empty());
        assert!(seen.take().is_empty());
    }
}
