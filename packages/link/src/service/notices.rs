//! Which kinds of notice go to the phone, as the owner set them in Settings › Phone. Every kind
//! is on until it is switched off; the choice is kept in notices.json beside the paired phones.

use std::path::PathBuf;

use link::NoticeKind;
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};

/// Every kind, in the order Settings shows them.
const KINDS: [NoticeKind; 5] = [
    NoticeKind::Command,
    NoticeKind::Desktop,
    NoticeKind::Login,
    NoticeKind::Update,
    NoticeKind::Warning,
];

#[derive(Default, Serialize, Deserialize)]
struct Stored {
    off: Vec<NoticeKind>,
}

pub struct Choices {
    path: PathBuf,
    off: Vec<NoticeKind>,
}

impl Choices {
    pub fn load(path: PathBuf) -> Self {
        let stored: Stored = std::fs::read_to_string(&path)
            .ok()
            .and_then(|text| serde_json::from_str(&text).ok())
            .unwrap_or_default();
        Self {
            path,
            off: stored.off,
        }
    }

    pub fn allows(&self, kind: NoticeKind) -> bool {
        !self.off.contains(&kind)
    }

    /// Switches a kind, named as on the wire ("command", "login" ...), on or off.
    pub fn set(&mut self, name: &str, on: bool) -> Result<(), String> {
        let kind: NoticeKind = serde_json::from_value(Value::String(name.to_owned()))
            .map_err(|_| format!("no kind of notice is called {name}"))?;
        self.off.retain(|k| *k != kind);
        if !on {
            self.off.push(kind);
        }
        let text = serde_json::to_string_pretty(&Stored {
            off: self.off.clone(),
        })
        .map_err(|e| e.to_string())?;
        if let Some(dir) = self.path.parent() {
            let _ = std::fs::create_dir_all(dir);
        }
        std::fs::write(&self.path, text).map_err(|e| format!("cannot save the choice: {e}"))
    }

    /// Each kind with whether it goes to the phone: `{"command": true, ...}`.
    pub fn told(&self) -> Value {
        let mut kinds = Map::new();
        for kind in KINDS {
            if let Ok(Value::String(name)) = serde_json::to_value(kind) {
                kinds.insert(name, Value::Bool(self.allows(kind)));
            }
        }
        Value::Object(kinds)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_kind_switched_off_stays_off() {
        let dir = std::env::temp_dir().join(format!("notices-{}", std::process::id()));
        let path = dir.join("notices.json");
        let mut choices = Choices::load(path.clone());
        assert!(choices.allows(NoticeKind::Login));
        choices.set("login", false).unwrap();
        choices.set("login", false).unwrap();
        assert!(choices.set("teleport", false).is_err());
        let again = Choices::load(path);
        assert!(!again.allows(NoticeKind::Login) && again.allows(NoticeKind::Command));
        assert_eq!(again.told()["login"], false);
        assert_eq!(again.told().as_object().unwrap().len(), 5);
        let _ = std::fs::remove_dir_all(dir);
    }
}
