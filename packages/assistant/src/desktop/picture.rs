//! A picture of one window, and of nothing that lies over it: grim takes it from the window itself.

use super::{grant::Grant, hyprland::Window};
use crate::run::within;
use base64::{Engine, engine::general_purpose::STANDARD};
use serde_json::{Value, json};
use std::{process::Command, time::Duration};

const PATIENCE: Duration = Duration::from_secs(10);
/// The largest picture a model looks at as it is; a larger one is made smaller on the way, and
/// the points it names would be those of the smaller one
const LONGEST: f64 = 1568.0;
const PIXELS: f64 = 1_150_000.0;

/// The window as a PNG; `scale` 1 is one pixel for each of the layout
pub fn of(window: &Window, scale: Option<f64>) -> Result<Vec<u8>, String> {
    let mut cmd = Command::new("grim");
    if let Some(s) = scale {
        cmd.args(["-s", &format!("{s:.4}")]);
    }
    let (ok, png) = within(cmd.args(["-T", &window.stable_id, "-"]), PATIENCE)?;
    if !ok || size(&png).is_none() {
        return Err("there is no picture of that window".into());
    }
    Ok(png)
}

/// Width and height, as they stand at the head of a PNG
fn size(png: &[u8]) -> Option<(i64, i64)> {
    let number = |at: usize| Some(u32::from_be_bytes(png.get(at..at + 4)?.try_into().ok()?));
    png.starts_with(b"\x89PNG\r\n\x1a\n").then_some(())?;
    Some((number(16)?.into(), number(20)?.into()))
}

fn fitting((w, h): (i64, i64)) -> f64 {
    let (w, h) = (w.max(1) as f64, h.max(1) as f64);
    (LONGEST / w.max(h)).min((PIXELS / (w * h)).sqrt()).min(1.0)
}

/// The picture for the model, and its size kept: the points of the next strokes are in it
pub fn seen(grant: &Grant, window: &Window) -> Result<Value, String> {
    let png = of(window, Some(fitting(window.size)))?;
    let (w, h) = size(&png).ok_or("there is no picture of that window")?;
    grant.saw(&window.address, (w, h));
    Ok(json!({
        "text": format!("{} ({}), {w} by {h} pixels", window.title, window.class),
        "image": { "type": "image/png", "data": STANDARD.encode(png) },
    }))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_large_window_is_made_smaller() {
        assert_eq!(fitting((800, 600)), 1.0);
        let k = fitting((2542, 1384));
        assert!(2542.0 * k <= LONGEST && 2542.0 * 1384.0 * k * k <= PIXELS * 1.001 && k > 0.5);
    }

    #[test]
    fn the_size_of_a_picture() {
        let mut png = b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR".to_vec();
        png.extend([0, 0, 7, 128, 0, 0, 4, 56]);
        assert_eq!(size(&png), Some((1920, 1080)));
        assert_eq!(size(b"no picture"), None);
    }
}
