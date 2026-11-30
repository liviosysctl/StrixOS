//! Where the shell puts its parts in a theme: layout.toml beside theme.toml, optional. Data like
//! the colours, never code: each key names one of the arrangements the shell knows.
//!
//! ```toml
//! bar = "left"      # "top" (the default) or "left": the bar as a rail down the side
//! shape = "cut"     # "round" (the default) or "cut": cut corners, windows without rounding
//! search = "side"   # "middle" (the default) or "side": Search beside the rail
//! ```
//!
//! The arrangements are provisional, made for the guest theme of Desktop 0; the design system
//! will name them for good.

use serde_json::{Value, json};
use std::fs;
use std::path::Path;

/// Every key with the values it takes, the default first
const KEYS: [(&str, [&str; 2]); 3] = [
    ("bar", ["top", "left"]),
    ("shape", ["round", "cut"]),
    ("search", ["middle", "side"]),
];

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Layout {
    pub bar: &'static str,
    pub shape: &'static str,
    pub search: &'static str,
}

impl Default for Layout {
    fn default() -> Self {
        Layout {
            bar: KEYS[0].1[0],
            shape: KEYS[1].1[0],
            search: KEYS[2].1[0],
        }
    }
}

impl Layout {
    /// As tokens.json carries it for the shell
    pub fn json(self) -> Value {
        json!({ "bar": self.bar, "shape": self.shape, "search": self.search })
    }

    pub fn cut(self) -> bool {
        self.shape == "cut"
    }
}

/// layout.toml as text. Every unknown key and every unknown value is an error.
pub fn parse(text: &str) -> Result<Layout, Vec<String>> {
    let table = text
        .parse::<toml::Table>()
        .map_err(|e| vec![e.to_string()])?;
    let mut layout = Layout::default();
    let mut errors = Vec::new();
    for (key, value) in &table {
        let Some((_, values)) = KEYS.iter().find(|(k, _)| k == key) else {
            errors.push(format!("unknown key \"{key}\""));
            continue;
        };
        let Some(known) = value
            .as_str()
            .and_then(|v| values.iter().find(|k| **k == v))
        else {
            errors.push(format!(
                "{key} must be \"{}\" or \"{}\"",
                values[0], values[1]
            ));
            continue;
        };
        match key.as_str() {
            "bar" => layout.bar = known,
            "shape" => layout.shape = known,
            _ => layout.search = known,
        }
    }
    if errors.is_empty() {
        Ok(layout)
    } else {
        Err(errors)
    }
}

/// The layout of the theme in `dir`: the default without a layout.toml, and with one that does
/// not hold (a theme is never left without a shell over it)
pub fn load(dir: &Path) -> Layout {
    fs::read_to_string(dir.join("layout.toml"))
        .ok()
        .and_then(|text| parse(&text).ok())
        .unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_layout_names_known_arrangements_only() {
        let layout = parse("bar = \"left\"\nshape = \"cut\"\n").unwrap();
        assert_eq!(
            (layout.bar, layout.shape, layout.search),
            ("left", "cut", "middle")
        );
        assert!(layout.cut());
        assert_eq!(parse("").unwrap(), Layout::default());
        assert_eq!(
            parse("bar = \"bottom\"\ndock = \"left\"\nshape = 3\n").unwrap_err(),
            vec![
                "bar must be \"top\" or \"left\"",
                "unknown key \"dock\"",
                "shape must be \"round\" or \"cut\""
            ]
        );
        assert!(parse("bar = ").is_err());
    }

    #[test]
    fn a_theme_without_a_layout_or_with_a_broken_one_has_the_default() {
        let dir = std::env::temp_dir().join(format!("layout-{}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        assert_eq!(load(&dir), Layout::default());
        fs::write(dir.join("layout.toml"), "search = \"side\"\n").unwrap();
        assert_eq!(load(&dir).search, "side");
        fs::write(dir.join("layout.toml"), "search = \"nowhere\"\n").unwrap();
        assert_eq!(load(&dir), Layout::default());
        assert_eq!(
            Layout::default().json(),
            json!({ "bar": "top", "shape": "round", "search": "middle" })
        );
        fs::remove_dir_all(dir).unwrap();
    }
}
