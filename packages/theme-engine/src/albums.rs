//! The albums of the design system (`ALBUMS_FILE`, albums.json of StrixUI). An album is a set of
//! plates, pictures for the desktop, and a theme of the same id; a plate may have colors of its own
//! in that theme (`Theme::plate`). The session turns the plates of its album.

use serde_json::Value;
use std::fs;
use std::path::Path;

#[derive(Clone, Debug, PartialEq)]
pub struct Album {
    /// Also the id of its theme
    pub id: String,
    /// The ids of its plates in the order of the picker; there is at least one
    pub plates: Vec<String>,
}

/// The albums in the order of the picker; the first is the default
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Albums(pub Vec<Album>);

impl Albums {
    /// The albums of `file`. Without a file, or with one that cannot be read, there are none and
    /// the session shows its theme without a plate.
    pub fn load(file: Option<&Path>) -> Albums {
        let Some(file) = file else {
            return Albums::default();
        };
        match fs::read_to_string(file)
            .map_err(|e| e.to_string())
            .and_then(|text| serde_json::from_str::<Value>(&text).map_err(|e| e.to_string()))
        {
            Ok(value) => Albums::parse(&value),
            Err(e) => {
                eprintln!("albums {}: {e}", file.display());
                Albums::default()
            }
        }
    }

    pub fn parse(value: &Value) -> Albums {
        let id = |v: &Value| v.get("id").and_then(Value::as_str).map(String::from);
        let albums = value
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|a| {
                let plates: Vec<String> =
                    a.get("plates")?.as_array()?.iter().filter_map(id).collect();
                let id = id(a)?;
                (!plates.is_empty()).then_some(Album { id, plates })
            })
            .collect();
        Albums(albums)
    }

    pub fn album(&self, id: &str) -> Option<&Album> {
        self.0.iter().find(|a| a.id == id)
    }

    pub fn has(&self, album: &str, plate: &str) -> bool {
        self.album(album)
            .is_some_and(|a| a.plates.iter().any(|p| p == plate))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn albums_are_read_and_found() {
        let albums = Albums::parse(&json!([
            { "id": "nocturne", "name": "Nocturne", "plates": [
                { "id": "battersea", "file": "a.jpg" }, { "id": "trees" } ] },
            { "id": "tides", "plates": [{ "id": "wave" }, { "title": "no id" }] },
            { "id": "empty", "plates": [] },
            { "name": "no id", "plates": [{ "id": "x" }] }
        ]));
        assert_eq!(albums.0.len(), 2);
        assert_eq!(
            albums.album("nocturne").unwrap().plates,
            ["battersea", "trees"]
        );
        assert_eq!(albums.album("tides").unwrap().plates, ["wave"]);
        assert!(albums.has("nocturne", "trees"));
        assert!(!albums.has("nocturne", "wave"));
        assert!(!albums.has("empty", "x"));
        assert_eq!(Albums::load(None), Albums::default());
        assert_eq!(
            Albums::load(Some(Path::new("/nonexistent/albums.json"))),
            Albums::default()
        );
    }
}
