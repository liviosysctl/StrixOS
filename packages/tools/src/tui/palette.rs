//! The colors of the interface: those of the theme that is on (the theme engine's
//! tokens.json), so it looks like the rest of the desktop: the theme of the session, else the
//! one the machine starts with. Without a theme (a server) the terminal's own colors.

use crate::machine::setting;
use ratatui::style::Color;
use serde_json::Value;

pub struct Palette {
    pub text: Color,
    pub muted: Color,
    pub border: Color,
    pub accent: Color,
    pub on_accent: Color,
    pub error: Color,
    pub warning: Color,
}

impl Palette {
    pub fn load(id: &str) -> Palette {
        let session = setting("XDG_RUNTIME_DIR").map(|dir| format!("{dir}/{id}/theme/tokens.json"));
        let tokens = session
            .into_iter()
            .chain([format!("/run/{id}/theme/tokens.json")])
            .find_map(|path| std::fs::read_to_string(path).ok())
            .and_then(|text| serde_json::from_str::<Value>(&text).ok());
        let color = |name: &str, fallback: Color| {
            tokens
                .as_ref()
                .and_then(|tokens| hex(tokens["colors"][name].as_str()?))
                .unwrap_or(fallback)
        };
        Palette {
            text: color("text", Color::Reset),
            muted: color("text-muted", Color::DarkGray),
            border: color("border", Color::DarkGray),
            accent: color("accent", Color::Cyan),
            on_accent: color("on-accent", Color::Black),
            error: color("error", Color::Red),
            warning: color("warning", Color::Yellow),
        }
    }
}

/// `#rrggbb`
fn hex(text: &str) -> Option<Color> {
    let digits = text.strip_prefix('#').filter(|digits| digits.len() == 6)?;
    let part = |at: usize| u8::from_str_radix(digits.get(at..at + 2)?, 16).ok();
    Some(Color::Rgb(part(0)?, part(2)?, part(4)?))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_color_of_the_theme() {
        assert_eq!(hex("#c8102e"), Some(Color::Rgb(0xc8, 0x10, 0x2e)));
        assert_eq!(hex("c8102e"), None);
        assert_eq!(hex("#c81"), None);
        assert_eq!(hex("#zzzzzz"), None);
    }
}
