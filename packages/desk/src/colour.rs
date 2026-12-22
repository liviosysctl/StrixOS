//! A colour as the programs one pastes it into write it, and the ones that were picked last.

use std::fs;
use std::path::Path;

use serde_json::{Value, json};

/// How many are kept
const KEPT: usize = 24;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Colour(pub [u8; 3]);

impl Colour {
    /// "#8a2be2"
    pub fn parse(text: &str) -> Option<Colour> {
        let digits = text.trim().strip_prefix('#')?;
        if digits.len() != 6 || !digits.is_ascii() {
            return None;
        }
        let part = |at: usize| u8::from_str_radix(&digits[at..at + 2], 16).ok();
        Some(Colour([part(0)?, part(2)?, part(4)?]))
    }

    pub fn hex(self) -> String {
        let [r, g, b] = self.0;
        format!("#{r:02x}{g:02x}{b:02x}")
    }

    fn rgb(self) -> String {
        let [r, g, b] = self.0;
        format!("rgb({r}, {g}, {b})")
    }

    fn hsl(self) -> String {
        let [r, g, b] = self.0.map(|v| f64::from(v) / 255.0);
        let (high, low) = (r.max(g).max(b), r.min(g).min(b));
        let (light, span) = ((high + low) / 2.0, high - low);
        let (hue, strength) = if span == 0.0 {
            (0.0, 0.0)
        } else {
            let turn = if high == r {
                ((g - b) / span).rem_euclid(6.0)
            } else if high == g {
                (b - r) / span + 2.0
            } else {
                (r - g) / span + 4.0
            };
            (turn * 60.0, span / (1.0 - (2.0 * light - 1.0).abs()))
        };
        format!(
            "hsl({:.0}, {:.0}%, {:.0}%)",
            hue.round() % 360.0,
            strength * 100.0,
            light * 100.0
        )
    }

    /// As CSS writes it: lightness, chroma and hue, even steps of which look even
    fn oklch(self) -> String {
        let [r, g, b] = self.0.map(|v| {
            let v = f64::from(v) / 255.0;
            if v <= 0.04045 {
                v / 12.92
            } else {
                ((v + 0.055) / 1.055).powf(2.4)
            }
        });
        let l = (0.412_221_470_8 * r + 0.536_332_536_3 * g + 0.051_445_994_9 * b).cbrt();
        let m = (0.211_903_498_2 * r + 0.680_699_545_1 * g + 0.107_396_956_6 * b).cbrt();
        let s = (0.088_302_461_9 * r + 0.281_718_837_6 * g + 0.629_978_700_5 * b).cbrt();
        let light = 0.210_454_255_3 * l + 0.793_617_785_0 * m - 0.004_072_046_8 * s;
        let x = 1.977_998_495_1 * l - 2.428_592_205_0 * m + 0.450_593_709_9 * s;
        let y = 0.025_904_037_1 * l + 0.782_771_766_2 * m - 0.808_675_766_0 * s;
        let chroma = x.hypot(y);
        // A grey has no hue
        let hue = if chroma < 0.0005 {
            0.0
        } else {
            y.atan2(x).to_degrees().rem_euclid(360.0)
        };
        format!("oklch({:.1}% {chroma:.3} {hue:.1})", light * 100.0)
    }

    /// In one of the ways of writing: hex, rgb, hsl or oklch
    pub fn written(self, format: &str) -> String {
        match format {
            "rgb" => self.rgb(),
            "hsl" => self.hsl(),
            "oklch" => self.oklch(),
            _ => self.hex(),
        }
    }

    pub fn all(self) -> Value {
        json!({ "hex": self.hex(), "rgb": self.rgb(), "hsl": self.hsl(), "oklch": self.oklch() })
    }
}

/// The colours picked last, the newest first
pub fn picked(file: &Path) -> Vec<Colour> {
    fs::read_to_string(file)
        .ok()
        .and_then(|text| serde_json::from_str::<Vec<String>>(&text).ok())
        .unwrap_or_default()
        .iter()
        .filter_map(|text| Colour::parse(text))
        .collect()
}

/// Puts a colour in front of the others; one that was there already moves up
pub fn remember(file: &Path, colour: Colour) -> Result<(), String> {
    let mut all = picked(file);
    all.retain(|other| *other != colour);
    all.insert(0, colour);
    all.truncate(KEPT);
    write(file, &all)
}

pub fn forget(file: &Path, colour: Colour) -> Result<(), String> {
    let mut all = picked(file);
    all.retain(|other| *other != colour);
    write(file, &all)
}

fn write(file: &Path, all: &[Colour]) -> Result<(), String> {
    let list: Vec<String> = all.iter().map(|colour| colour.hex()).collect();
    let folder = file.parent().unwrap_or(file);
    // Beside it first, so nobody reads half a list
    let beside = file.with_extension("new");
    fs::create_dir_all(folder)
        .and_then(|()| fs::write(&beside, json!(list).to_string()))
        .and_then(|()| fs::rename(&beside, file))
        .map_err(|e| format!("{}: {e}", file.display()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_colour_in_four_ways() {
        let violet = Colour::parse("#8A2BE2").unwrap();
        assert_eq!(violet.written("hex"), "#8a2be2");
        assert_eq!(violet.written("rgb"), "rgb(138, 43, 226)");
        assert_eq!(violet.written("hsl"), "hsl(271, 76%, 53%)");
        assert_eq!(violet.written("oklch"), "oklch(53.4% 0.250 301.4)");
        assert_eq!(violet.written("something else"), "#8a2be2");
    }

    #[test]
    fn greys_have_no_hue() {
        let grey = Colour([128, 128, 128]);
        assert_eq!(grey.written("hsl"), "hsl(0, 0%, 50%)");
        assert_eq!(grey.written("oklch"), "oklch(60.0% 0.000 0.0)");
        assert_eq!(Colour([0, 0, 0]).written("hsl"), "hsl(0, 0%, 0%)");
        assert_eq!(Colour([255, 255, 255]).written("hsl"), "hsl(0, 0%, 100%)");
    }

    #[test]
    fn what_is_no_colour() {
        for wrong in ["", "8a2be2", "#8a2be", "#8a2bez", "#äöü"] {
            assert_eq!(Colour::parse(wrong), None, "{wrong}");
        }
    }

    #[test]
    fn the_last_ones_are_kept_once_each() {
        let folder = std::env::temp_dir().join(format!("colours-{}", std::process::id()));
        let file = folder.join("colours.json");
        assert!(picked(&file).is_empty());
        for value in 0..30 {
            remember(&file, Colour([value, 0, 0])).unwrap();
        }
        remember(&file, Colour([20, 0, 0])).unwrap();
        let all = picked(&file);
        assert_eq!(all.len(), KEPT);
        assert_eq!(all[0], Colour([20, 0, 0]));
        assert_eq!(all[1], Colour([29, 0, 0]));
        forget(&file, Colour([20, 0, 0])).unwrap();
        assert_eq!(picked(&file)[0], Colour([29, 0, 0]));
        let _ = fs::remove_dir_all(folder);
    }
}
