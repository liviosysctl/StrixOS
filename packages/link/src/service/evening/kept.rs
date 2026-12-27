//! What is kept of the evening in evening.json: the hour it asks from, as Settings › Phone set
//! it, and the evening it asked last, so a restart asks nothing twice.

use std::path::PathBuf;

use serde::{Deserialize, Serialize};

/// It asks from eleven until somebody sets another hour.
const FROM: u32 = 23;

#[derive(Clone, PartialEq, Eq, Serialize, Deserialize)]
struct Stored {
    /// `null` is off.
    from: Option<u32>,
    #[serde(default)]
    asked: Option<i64>,
}

pub struct Kept {
    path: PathBuf,
    stored: Stored,
}

impl Kept {
    pub fn load(path: PathBuf) -> Self {
        let first = Stored {
            from: Some(FROM),
            asked: None,
        };
        let stored = match std::fs::read_to_string(&path) {
            Ok(text) => serde_json::from_str(&text).unwrap_or_else(|e| {
                // whoever switched it off must not be asked because the file broke
                eprintln!("{}: {e}; it does not ask in the evening", path.display());
                Stored {
                    from: None,
                    ..first
                }
            }),
            Err(_) => first,
        };
        Self { path, stored }
    }

    pub fn from(&self) -> Option<u32> {
        self.stored.from
    }

    pub fn asked(&self) -> Option<i64> {
        self.stored.asked
    }

    /// Written only when something changed.
    pub fn save(&mut self, from: Option<u32>, asked: Option<i64>) -> Result<(), String> {
        let new = Stored { from, asked };
        if new == self.stored {
            return Ok(());
        }
        let text = serde_json::to_string(&new).map_err(|e| e.to_string())?;
        if let Some(dir) = self.path.parent() {
            let _ = std::fs::create_dir_all(dir);
        }
        let next = self.path.with_extension("json.new");
        std::fs::write(&next, text)
            .and_then(|()| std::fs::rename(&next, &self.path))
            .map_err(|e| format!("cannot save the hour: {e}"))?;
        self.stored = new;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn off_stays_off() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("evening.json");
        let mut kept = Kept::load(path.clone());
        assert_eq!((kept.from(), kept.asked()), (Some(23), None));
        kept.save(None, Some(20814)).unwrap();
        let kept = Kept::load(path.clone());
        assert_eq!((kept.from(), kept.asked()), (None, Some(20814)));
        std::fs::write(&path, "{\"from\":").unwrap();
        assert_eq!(Kept::load(path).from(), None);
    }
}
