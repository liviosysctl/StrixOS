//! The mark of the distro and everything drawn with it, as SVG in the colours of a theme. The mark
//! is a lens, its left half the moon, its right half the night. One stroke is the brow and the
//! beak of the owl and changes from dark to light on the middle line; the eye in the light sleeps,
//! the eye in the night is awake. Nocte vigilat.
//!
//! Of the same owl there are a flight over the moon for large pictures, the word with the moon for
//! the point of its i, mark and word together, the letter for the icon of the app, the brow alone,
//! for the lens of the desktop, and the waking eye, for staying awake.
//!
//! Drawn are only the light and the accent, what is dark is a hole. Under the mark and the moon
//! lies the night, a disc in the background of the theme: almost solid, so the mark keeps its
//! night over a bright print and still belongs to the glass it stands on. What has no night under
//! it stands on the ground of the theme and takes its text colour, `currentColor` in the drawings.

use crate::theme::Variant;

/// The colours of the design system, as they stand in the drawings
const LIGHT: &str = "#ece6da";
const ACCENT: &str = "#c8102e";
/// How solid the night is
const NIGHT: f64 = 0.85;

/// What `render` knows by name
pub const NAMES: [&str; 18] = [
    "mark",
    "mark-half",
    "mark-closed",
    "mark-awake",
    "mark-small",
    "mark-small-closed",
    "flight",
    "flight-half",
    "flight-none",
    "word",
    "side",
    "stacked",
    "letter",
    "letter-small",
    "brow",
    "eye",
    "eye-off",
    "eye-small",
];

pub struct Mark {
    drawing: &'static str,
    /// The night under it: the centre and the radius of the lens, to the middle of its rim, or of
    /// the moon
    night: Option<[u32; 3]>,
    /// What its picture shows: left, top, width, height. The drawings touch all four edges, but
    /// the letter and the large eye have the room around them an icon has, and the brow that of its
    /// lens
    view: [u32; 4],
    /// The colours of the theme for what stands on its ground, and for the accent
    ink: [&'static str; 2],
}

impl Mark {
    /// The drawing `render` knows by this name. The mark has the frames in which the waking eye
    /// blinks, both eyes open (awake), and a small form with fewer and stronger parts for 40
    /// pixels and below. The owl in flight has no moon for a busy ground, and half a moon. The eye
    /// tells whether the desktop stays awake: off it has no accent. Its small form stands among
    /// line icons while it does, so only its point speaks and the brow is as quiet as they are.
    pub fn named(name: &str) -> Option<Mark> {
        const LENS: Option<[u32; 3]> = Some([500, 500, 469]);
        const SMALL: Option<[u32; 3]> = Some([500, 500, 475]);
        const MOON: Option<[u32; 3]> = Some([500, 454, 335]);
        const SQUARE: [u32; 4] = [0, 0, 1000, 1000];
        const RIM: [u32; 4] = [25, 25, 950, 950];
        const WINGS: [u32; 4] = [10, 116, 980, 778];
        let (drawing, night, view) = match name {
            "mark" => (include_str!("mark/mark.svg"), LENS, RIM),
            "mark-half" => (include_str!("mark/mark-half.svg"), LENS, RIM),
            "mark-closed" => (include_str!("mark/mark-closed.svg"), LENS, RIM),
            "mark-awake" => (include_str!("mark/mark-awake.svg"), LENS, RIM),
            "mark-small" => (include_str!("mark/mark-small.svg"), SMALL, SQUARE),
            "mark-small-closed" => (include_str!("mark/mark-small-closed.svg"), SMALL, SQUARE),
            "flight" => (include_str!("mark/flight.svg"), MOON, WINGS),
            "flight-half" => (include_str!("mark/flight-half.svg"), MOON, WINGS),
            "flight-none" => (
                include_str!("mark/flight-none.svg"),
                None,
                [10, 206, 980, 598],
            ),
            "word" => (include_str!("mark/word.svg"), None, [54, 87, 1042, 392]),
            "side" => (include_str!("mark/side.svg"), LENS, [25, 25, 2090, 950]),
            "stacked" => (
                include_str!("mark/stacked.svg"),
                Some([700, 500, 469]),
                [225, 25, 950, 1766],
            ),
            "letter" => (include_str!("mark/letter.svg"), None, SQUARE),
            "letter-small" => (include_str!("mark/letter-small.svg"), None, SQUARE),
            "brow" => (include_str!("mark/brow.svg"), None, [26, 26, 948, 948]),
            "eye" | "eye-off" => (include_str!("mark/eye.svg"), None, SQUARE),
            "eye-small" => (include_str!("mark/eye-small.svg"), None, SQUARE),
            _ => return None,
        };
        let ink = match name {
            "eye-off" => ["text", "text"],
            "eye-small" => ["text-muted", "accent"],
            _ => ["text", "accent"],
        };
        Some(Mark {
            drawing,
            night,
            view,
            ink,
        })
    }

    /// The drawing in the colours of `variant`, an `<svg>` with these attributes beside its view box
    pub fn svg(&self, variant: &Variant, attributes: &str) -> String {
        // Over its night the mark stays light in a theme that writes dark on light, too
        let (text, background) = (variant.color("text"), variant.color("background"));
        let (light, night) = if text.luminance() < background.luminance() {
            (background, text)
        } else {
            (text, background)
        };
        let [ground, accent] = self.ink.map(|name| variant.color(name).hex());
        let forms = self
            .drawing
            .split_once('>')
            .map_or("", |(_, forms)| forms)
            .trim_end()
            .replace(ACCENT, &accent)
            .replace(LIGHT, &light.hex())
            .replace("currentColor", &ground);
        let night = self.night.map_or_else(String::new, |[cx, cy, r]| {
            let night = night.hex();
            format!(
                r#"<circle cx="{cx}" cy="{cy}" r="{r}" fill="{night}" fill-opacity="{NIGHT}"/>"#
            )
        });
        let [x, y, width, height] = self.view;
        format!(
            r#"<svg xmlns="http://www.w3.org/2000/svg"{attributes} viewBox="{x} {y} {width} {height}">{night}{forms}
"#
        )
    }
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
            assert!(
                drawing.starts_with(r#"<svg xmlns="http://www.w3.org/2000/svg" "#)
                    && drawing.trim_end().ends_with("</svg>"),
                "{name}"
            );
            // Another colour would stay as it is in every theme
            let rest = drawing.replace(LIGHT, "").replace(ACCENT, "");
            assert!(!rest.contains("=\"#"), "{name}");
            // The light of the mark needs the night under it, or a light theme swallows it
            let mark = Mark::named(name).unwrap();
            assert_eq!(drawing.contains(LIGHT), mark.night.is_some(), "{name}");
        }
        assert!(Mark::named("mark-tired").is_none());
    }

    #[test]
    fn only_what_has_a_ground_gets_the_night() {
        let variant = &good().variants["dark"];
        for name in NAMES {
            let svg = Mark::named(name).unwrap().svg(variant, "");
            let bare = ["flight-none", "word", "letter", "letter-small", "brow"].contains(&name)
                || name.starts_with("eye");
            assert_eq!(svg.contains("fill-opacity=\"0.85\""), !bare, "{name}");
        }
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

        // The eye that is on has the accent, the one that is off only the colour of the text
        let on = Mark::named("eye").unwrap().svg(&variant, "");
        assert_eq!(on.matches("#546d85").count(), 1);
        let off = Mark::named("eye-off").unwrap().svg(&variant, "");
        assert_eq!(off, on.replace("#546d85", "#e0e4ea"));

        // Among the line icons of the bar the brow is as quiet as they are
        let small = Mark::named("eye-small").unwrap().svg(&variant, "");
        assert_eq!(small.matches("#546d85").count(), 1);
        assert_eq!(small.matches(r##"fill="#808080""##).count(), 2);
        assert!(!small.contains("#e0e4ea"));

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

        // The word stands on that ground without a night and is as dark as any text there
        let word = Mark::named("word").unwrap().svg(&variant, "");
        assert!(word.contains(r##"<path fill="#141414""##) && !word.contains("#f4f1ea"));
        let side = Mark::named("side").unwrap().svg(&variant, "");
        assert_eq!(side.matches(r##"fill="#f4f1ea""##).count(), 1);
        assert_eq!(side.matches(r##"fill="#141414""##).count(), 5);
    }
}
