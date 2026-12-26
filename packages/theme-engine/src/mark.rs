//! The logo of the distro and everything made like it, as SVG in the colours of a theme. The logo
//! is an owl: two eyes under slanted lids and a beak between them. On the left it is whole, on the
//! right it is made of points that get smaller, as if the light stood on the left. The line between
//! whole and points can move, so the owl shows how far something is; the lids are its mood.
//!
//! The signs of the parts of the system (update, backup, git) are made the same way. They are
//! drawings of their own beside the program (packages/logo/signs), read from their file, so that
//! the initrd, which holds this program, does not carry them.
//!
//! A drawing has two colours: the ink, `currentColor`, which is the text colour of the theme, and
//! the accent. Nothing lies under it, so it stands on the ground of the theme as text does.

use std::borrow::Cow;

use crate::theme::Variant;

/// The colours of the design system, as they stand in the drawings
const INK: &str = "currentColor";
const ACCENT: &str = "#c8102e";

/// What `render` knows by name
pub const NAMES: [&str; 7] = [
    "mark",
    "mark-half",
    "mark-closed",
    "mark-turned",
    "mark-mid",
    "mark-small",
    "word",
];

/// The owl over the whole width, and from the top of an eye to the tip of the beak: every drawing of
/// it, whatever its lids do, has the same place in its picture
const OWL: View = [0, 37, 200, 117];
/// Its whole square, and that of a sign
const SQUARE: View = [0, 0, 200, 200];

/// Left, top, width, height
type View = [u32; 4];

pub struct Mark {
    drawing: Cow<'static, str>,
    view: View,
}

impl Mark {
    /// The drawing `render` knows by this name. The owl half awake and asleep; turned, its points on
    /// the left and whole on the right, which with the logo makes every place of the line; with
    /// coarser points for 29 to 64 pixels and with a tone in their place below.
    pub fn named(name: &str) -> Option<Mark> {
        let (drawing, view) = match name {
            "mark" => (include_str!("mark/mark.svg").into(), OWL),
            "mark-half" => (include_str!("mark/mark-half.svg").into(), OWL),
            "mark-closed" => (include_str!("mark/mark-closed.svg").into(), OWL),
            "mark-turned" => (turned().into(), OWL),
            "mark-mid" => (include_str!("mark/mark-mid.svg").into(), OWL),
            "mark-small" => (include_str!("mark/mark-small.svg").into(), OWL),
            "word" => (include_str!("mark/word.svg").into(), [31, 42, 1594, 852]),
            _ => return None,
        };
        Some(Mark { drawing, view })
    }

    /// The drawing of a sign, as it stands in its file
    pub fn read(drawing: String) -> Result<Mark, String> {
        check(&drawing)?;
        Ok(Mark {
            drawing: drawing.into(),
            view: SQUARE,
        })
    }

    /// With the room around it that an icon has
    pub fn square(self) -> Mark {
        Mark {
            view: SQUARE,
            ..self
        }
    }

    /// The drawing in the colours of `variant`, an `<svg>` with these attributes beside its view box
    pub fn svg(&self, variant: &Variant, attributes: &str) -> String {
        let [ink, accent] = ["text", "accent"].map(|name| variant.color(name).hex());
        let [x, y, width, height] = self.view;
        let forms = forms(&self.drawing)
            .replace(ACCENT, &accent)
            .replace(INK, &ink);
        format!(
            r#"<svg xmlns="http://www.w3.org/2000/svg"{attributes} viewBox="{x} {y} {width} {height}">{forms}</svg>
"#
        )
    }

    /// The icon of an app: the drawing on a small plate of the theme, lit from above like the plates
    /// of the desktop
    pub fn tile(self, variant: &Variant) -> String {
        let hex = |name: &str| {
            variant
                .colors
                .get(name)
                .map_or_else(|| variant.color("surface").hex(), |color| color.rgb.hex())
        };
        let (raised, ground, ink) = (hex("surface-raised"), hex("surface"), hex("text"));
        // A quarter smaller than the plate
        let drawn = self
            .square()
            .svg(variant, r#" x="24" y="24" width="152" height="152""#);
        format!(
            r##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 200"><defs><radialGradient id="plate" cx=".35" cy="0" r="1"><stop stop-color="{raised}"/><stop offset="1" stop-color="{ground}"/></radialGradient><linearGradient id="light" x1="0" y1="0" x2="0" y2="1"><stop stop-color="{ink}" stop-opacity=".5"/><stop offset=".3" stop-color="{ink}" stop-opacity=".12"/></linearGradient></defs><rect x="8" y="8" width="184" height="184" rx="46" fill="url(#plate)"/><rect x="9.5" y="9.5" width="181" height="181" rx="44.5" fill="none" stroke="url(#light)" stroke-width="3"/>{drawn}</svg>
"##
        )
    }
}

/// What stands between `<svg …>` and `</svg>`
fn forms(drawing: &str) -> &str {
    drawing
        .split_once('>')
        .and_then(|(_, rest)| rest.rsplit_once("</svg>"))
        .map_or("", |(forms, _)| forms)
}

/// The other half of the logo: points where it is whole, whole where it is points. The points of
/// the left eye are those of the owl all in points, which start as large as those of the right one
fn turned() -> String {
    let half = |name: &str, drawing: &str, x: u32| {
        // Both drawings name their masks and cuts alike
        let forms = forms(drawing)
            .replace("id=\"", &format!("id=\"{name}"))
            .replace("url(#", &format!("url(#{name}"));
        format!(
            r#"<clipPath id="{name}"><path d="M{x} 0h100v200h-100z"/></clipPath><g clip-path="url(#{name})">{forms}</g>"#
        )
    };
    format!(
        r#"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 200">{}{}</svg>"#,
        half("points", include_str!("mark/mark-points.svg"), 0),
        half("whole", include_str!("mark/mark-whole.svg"), 100),
    )
}

/// A drawing is one whole `<svg>` in a square of 200, in the two colours above and nothing else:
/// another colour would stay as it is in every theme
fn check(drawing: &str) -> Result<(), String> {
    if !drawing.starts_with(r#"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 200">"#)
        || !drawing.trim_end().ends_with("</svg>")
    {
        return Err("not a drawing: it needs to be one <svg> with the view box 0 0 200 200".into());
    }
    for paint in ["fill=\"", "stroke=\""] {
        for rest in drawing.split(paint).skip(1) {
            let color = rest.split('"').next().unwrap_or_default();
            // Black and white are the masks, what they cut is no colour
            if ![INK, ACCENT, "none", "black", "white"].contains(&color) {
                return Err(format!(
                    "the drawing has a colour of its own, {color}: only {INK} and {ACCENT} follow a theme"
                ));
            }
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::color::Color;
    use crate::theme::tests::good;

    #[test]
    fn every_drawing_is_whole_and_in_two_colours() {
        for name in NAMES {
            let drawing = Mark::named(name).unwrap().drawing;
            if name == "word" {
                assert!(drawing.contains(INK) && drawing.contains(ACCENT));
                continue;
            }
            assert_eq!(check(&drawing), Ok(()), "{name}");
        }
        assert!(Mark::named("mark-tired").is_none());
        assert!(Mark::read("<html></html>".into()).is_err());
        let red = r##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 200"><path fill="#ff0000" d="M0 0h9v9z"/></svg>"##;
        assert!(Mark::read(red.into()).err().unwrap().contains("#ff0000"));
        assert!(Mark::read(red.replace("#ff0000", ACCENT)).is_ok());
    }

    #[test]
    fn the_signs_are_whole_and_in_two_colours() {
        // Not there where only the crate is built
        let dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../logo/signs");
        for file in std::fs::read_dir(dir).into_iter().flatten().flatten() {
            let drawing = std::fs::read_to_string(file.path()).unwrap();
            assert_eq!(check(&drawing), Ok(()), "{}", file.path().display());
        }
    }

    #[test]
    fn the_mark_takes_the_colours_of_the_theme() {
        let mut variant = good().variants["dark"].clone();
        for (name, color) in [("accent", "#546d85"), ("text", "#e0e4ea")] {
            variant
                .colors
                .insert(name.into(), Color::parse(color).unwrap());
        }
        for name in NAMES {
            let svg = Mark::named(name).unwrap().svg(&variant, "");
            assert!(!svg.contains(ACCENT) && !svg.contains(INK), "{name}");
            assert!(svg.contains("#546d85") && svg.contains("#e0e4ea"), "{name}");
        }

        // Dark text on a light ground: the owl is as dark as any text there
        variant
            .colors
            .insert("text".into(), Color::parse("#141414").unwrap());
        let owl = Mark::named("mark").unwrap();
        assert!(owl.svg(&variant, "").contains(r##"fill="#141414""##));
        // On its plate it has the room around it an icon has
        assert!(owl.tile(&variant).contains(r#"viewBox="0 0 200 200">"#));
    }

    #[test]
    fn the_halves_of_the_owl_do_not_share_a_name() {
        let turned = turned();
        for part in turned.split("id=\"").skip(1) {
            let id = part.split('"').next().unwrap();
            assert_eq!(turned.matches(&format!("id=\"{id}\"")).count(), 1, "{id}");
            assert!(turned.contains(&format!("url(#{id})")), "{id}");
        }
    }
}
