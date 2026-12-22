//! The mark of the distro as SVG: a lens, its left half the moon, its right half the night. One
//! stroke is the brow and the beak of the owl and changes from dark to light on the middle line;
//! the eye in the light sleeps, the eye in the night is awake. Nocte vigilat.
//!
//! Where a large picture has the room there is the same owl in flight over the full moon.
//!
//! Drawn are only the light and the accent, what is dark is a hole. Under the drawing lies the
//! night, a disc in the background of the theme: almost solid, so the mark keeps its night over a
//! bright print and still belongs to the glass it stands on.

use crate::theme::Variant;

/// The colours of the design system, as they stand in the drawings
const LIGHT: &str = "#ece6da";
const ACCENT: &str = "#c8102e";
/// How solid the night is
const NIGHT: f64 = 0.85;

/// A drawing in a square of 1000 units
pub struct Mark {
    drawing: &'static str,
    /// The disc under it: its centre and its radius, to the middle of the rim of the lens
    disc: [u32; 3],
    /// What its picture shows, so that the drawing touches all four edges: left, top, width, height
    view: [u32; 4],
}

impl Mark {
    /// The drawing `render` knows by this name: the mark, the frames in which the waking eye
    /// blinks, the small form with fewer and stronger parts for 40 pixels and below, and the owl
    /// in flight
    pub fn named(name: &str) -> Option<Mark> {
        const LENS: ([u32; 3], [u32; 4]) = ([500, 500, 469], [25, 25, 950, 950]);
        const SMALL: ([u32; 3], [u32; 4]) = ([500, 500, 475], [0, 0, 1000, 1000]);
        const MOON: ([u32; 3], [u32; 4]) = ([500, 454, 335], [10, 116, 980, 778]);
        let (drawing, (disc, view)) = match name {
            "mark" => (include_str!("mark/open.svg"), LENS),
            "mark-half" => (include_str!("mark/half.svg"), LENS),
            "mark-closed" => (include_str!("mark/closed.svg"), LENS),
            "mark-small" => (include_str!("mark/small.svg"), SMALL),
            "mark-small-closed" => (include_str!("mark/small-closed.svg"), SMALL),
            "mark-flight" => (include_str!("mark/flight.svg"), MOON),
            _ => return None,
        };
        Some(Mark {
            drawing,
            disc,
            view,
        })
    }

    /// The mark in the colours of `variant`, an `<svg>` with these attributes beside its view box
    pub fn svg(&self, variant: &Variant, attributes: &str) -> String {
        // Light and night stay what they are in a theme that writes dark on light, too
        let (text, background) = (variant.color("text"), variant.color("background"));
        let (light, night) = if text.luminance() < background.luminance() {
            (background, text)
        } else {
            (text, background)
        };
        let forms = self
            .drawing
            .split_once('>')
            .map_or("", |(_, forms)| forms)
            .trim_end()
            .replace(ACCENT, &variant.color("accent").hex())
            .replace(LIGHT, &light.hex());
        let ([cx, cy, r], [x, y, width, height]) = (self.disc, self.view);
        let night = night.hex();
        format!(
            r#"<svg xmlns="http://www.w3.org/2000/svg"{attributes} viewBox="{x} {y} {width} {height}"><circle cx="{cx}" cy="{cy}" r="{r}" fill="{night}" fill-opacity="{NIGHT}"/>{forms}
"#
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::color::Color;
    use crate::theme::tests::good;

    const NAMES: [&str; 6] = [
        "mark",
        "mark-half",
        "mark-closed",
        "mark-small",
        "mark-small-closed",
        "mark-flight",
    ];

    #[test]
    fn every_drawing_is_whole_and_square() {
        for name in NAMES {
            let drawing = Mark::named(name).unwrap().drawing;
            assert!(
                drawing.starts_with(
                    r#"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1000 1000"><path"#
                ) && drawing.trim_end().ends_with("</svg>"),
                "{name}"
            );
        }
        assert!(Mark::named("mark-tired").is_none());
    }

    #[test]
    fn the_mark_takes_the_colours_of_the_theme() {
        let mut variant = good().variants["dark"].clone();
        for (name, color) in [
            ("accent", "#546d85"),
            ("background", "#05080b"),
            ("text", "#e0e4ea"),
        ] {
            variant
                .colors
                .insert(name.into(), Color::parse(color).unwrap());
        }
        let open = Mark::named("mark").unwrap().svg(&variant, "");
        assert!(!open.contains(ACCENT) && !open.contains(LIGHT));
        assert!(open.contains(r##"stroke="#546d85""##) && open.contains(r##"fill="#e0e4ea""##));
        assert!(open.contains(r##"fill="#05080b" fill-opacity="0.85""##));

        // A sleeping mark shows no accent
        let closed = Mark::named("mark-closed").unwrap().svg(&variant, "");
        assert!(!closed.contains("#546d85"));

        // Dark text on a light ground: the light of the mark is still the light one
        variant
            .colors
            .insert("background".into(), Color::parse("#f4f1ea").unwrap());
        variant
            .colors
            .insert("text".into(), Color::parse("#141414").unwrap());
        let light = Mark::named("mark").unwrap().svg(&variant, "");
        assert!(light.contains(r##"fill="#141414" fill-opacity="0.85""##));
        assert!(light.contains(r##"<path fill="#f4f1ea""##));
    }
}
