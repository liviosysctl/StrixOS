//! The albums of the design system (`ALBUMS_FILE`, albums.json of StrixUI). An album is a set of
//! plates; a plate is a wallpaper and names the theme it is shown in. The session turns the
//! plates of its album, so only the picture changes where every plate has the same theme.

use serde_json::Value;
use std::fs;
use std::path::Path;

#[derive(Clone, Debug, PartialEq)]
pub struct Plate {
    pub id: String,
    /// The theme whose colors the plate is shown in
    pub theme: String,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Album {
    pub id: String,
    pub name: String,
    pub plates: Vec<Plate>,
}

/// The albums in the order of the picker; the first is the default
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Albums(pub Vec<Album>);

impl Albums {
    /// The albums of `file`. Without a file, or with one that cannot be read, there are none and
    /// the session turns themes as before.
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
        let text = |v: &Value, key: &str| v.get(key).and_then(Value::as_str).map(String::from);
        let albums = value
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|a| {
                let plates: Vec<Plate> = a
                    .get("plates")?
                    .as_array()?
                    .iter()
                    .filter_map(|p| {
                        Some(Plate {
                            id: text(p, "id")?,
                            theme: text(p, "theme")?,
                        })
                    })
                    .collect();
                let id = text(a, "id")?;
                (!plates.is_empty()).then(|| Album {
                    name: text(a, "name").unwrap_or_else(|| id.clone()),
                    id,
                    plates,
                })
            })
            .collect();
        Albums(albums)
    }

    pub fn album(&self, id: &str) -> Option<&Album> {
        self.0.iter().find(|a| a.id == id)
    }

    pub fn plate(&self, album: &str, plate: &str) -> Option<&Plate> {
        self.album(album)?.plates.iter().find(|p| p.id == plate)
    }

    /// The album in which the theme has a plate of its own, named like it: the album of the gods
    /// for a god
    pub fn of_theme(&self, theme: &str) -> Option<&Album> {
        self.0
            .iter()
            .find(|a| a.plates.iter().any(|p| p.id == theme && p.theme == theme))
    }
}

impl Album {
    /// The first plate that is shown in `theme`
    pub fn first_in(&self, theme: &str) -> Option<&Plate> {
        self.plates.iter().find(|p| p.theme == theme)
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
                { "id": "battersea", "theme": "saturnus" }, { "id": "trees", "theme": "saturnus" } ] },
            { "id": "gods", "plates": [
                { "id": "saturnus", "theme": "saturnus" }, { "id": "mars", "theme": "mars" } ] },
            { "id": "empty", "plates": [] },
            { "name": "no id", "plates": [{ "id": "x", "theme": "mars" }] }
        ]));
        assert_eq!(albums.0.len(), 2);
        assert_eq!(albums.0[1].name, "gods");
        assert_eq!(albums.of_theme("mars").map(|a| a.id.as_str()), Some("gods"));
        assert_eq!(albums.of_theme("battersea"), None);
        assert_eq!(
            albums.plate("nocturne", "trees").map(|p| p.theme.as_str()),
            Some("saturnus")
        );
        assert_eq!(albums.plate("nocturne", "mars"), None);
        assert_eq!(
            albums
                .album("nocturne")
                .and_then(|a| a.first_in("saturnus"))
                .map(|p| p.id.as_str()),
            Some("battersea")
        );
        assert_eq!(Albums::load(None), Albums::default());
        assert_eq!(
            Albums::load(Some(Path::new("/nonexistent/albums.json"))),
            Albums::default()
        );
    }
}
