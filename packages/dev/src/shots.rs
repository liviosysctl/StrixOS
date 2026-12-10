//! `dev shots compare REFERENCES SHOTS OUT_DIR` and `dev shots accept SHOTS REFERENCES NAME...`:
//! the screenshots of a VM test against the ones taken before. The desktop test runs `compare`
//! at its end (tests/desktop-vm.nix): every shot with a picture of the same name in REFERENCES
//! must look like it, and where it does not, OUT_DIR gets <name>-diff.png with the differences in
//! red over the reference. A shot without a reference is only listed. `accept` copies the shots
//! named from a test's result into REFERENCES, which is how a new look becomes the reference.
//!
//! REFERENCES/masks.txt lists what is left out, because it changes from run to run (the clock):
//! one rectangle per line, `<shot or *> x y width height`, with what it is after a `#`.

use std::fs;
use std::fs::File;
use std::io::BufWriter;
use std::path::Path;

/// A colour channel that differs by more than this counts as a different pixel: software
/// rendering and font hinting move single values a little
const TOLERANCE: u8 = 24;
/// The share of different pixels a shot may have
const ALLOWED: f64 = 0.001;

struct Image {
    width: u32,
    height: u32,
    /// RGB, three bytes a pixel
    pixels: Vec<u8>,
}

fn decode(path: &Path) -> Result<Image, String> {
    let file = File::open(path).map_err(|e| format!("{}: {e}", path.display()))?;
    let mut decoder = png::Decoder::new(std::io::BufReader::new(file));
    decoder.set_transformations(png::Transformations::EXPAND | png::Transformations::STRIP_16);
    let mut reader = decoder
        .read_info()
        .map_err(|e| format!("{}: {e}", path.display()))?;
    let mut buffer = vec![0; reader.output_buffer_size().unwrap_or_default()];
    let info = reader
        .next_frame(&mut buffer)
        .map_err(|e| format!("{}: {e}", path.display()))?;
    let channels = info.color_type.samples();
    let pixels = buffer[..info.buffer_size()]
        .chunks(channels)
        .flat_map(|p| match channels {
            1 | 2 => [p[0], p[0], p[0]],
            _ => [p[0], p[1], p[2]],
        })
        .collect();
    Ok(Image {
        width: info.width,
        height: info.height,
        pixels,
    })
}

fn encode(path: &Path, image: &Image) -> Result<(), String> {
    let file = File::create(path).map_err(|e| format!("{}: {e}", path.display()))?;
    let mut encoder = png::Encoder::new(BufWriter::new(file), image.width, image.height);
    encoder.set_color(png::ColorType::Rgb);
    encoder.set_depth(png::BitDepth::Eight);
    let mut writer = encoder.write_header().map_err(|e| e.to_string())?;
    writer
        .write_image_data(&image.pixels)
        .map_err(|e| format!("{}: {e}", path.display()))
}

#[derive(Debug, PartialEq)]
struct Mask {
    shot: String,
    x: u32,
    y: u32,
    width: u32,
    height: u32,
}

impl Mask {
    fn covers(&self, x: u32, y: u32) -> bool {
        x >= self.x && x < self.x + self.width && y >= self.y && y < self.y + self.height
    }
}

fn masks(text: &str) -> Result<Vec<Mask>, String> {
    let mut found = Vec::new();
    for (number, line) in text.lines().enumerate() {
        let line = line.split('#').next().unwrap_or_default().trim();
        if line.is_empty() {
            continue;
        }
        let words: Vec<&str> = line.split_whitespace().collect();
        let bad = || {
            format!(
                "masks.txt, line {}: <shot or *> x y width height",
                number + 1
            )
        };
        let [shot, x, y, width, height] = words.as_slice() else {
            return Err(bad());
        };
        let number = |word: &str| word.parse::<u32>().map_err(|_| bad());
        found.push(Mask {
            shot: (*shot).to_string(),
            x: number(x)?,
            y: number(y)?,
            width: number(width)?,
            height: number(height)?,
        });
    }
    Ok(found)
}

/// How many pixels differ, of how many that count, and the picture of the differences
fn differences(reference: &Image, shot: &Image, masks: &[&Mask]) -> (u64, u64, Image) {
    let mut diff = Image {
        width: reference.width,
        height: reference.height,
        pixels: Vec::with_capacity(reference.pixels.len()),
    };
    let (mut different, mut counted) = (0, 0);
    for (index, (a, b)) in reference
        .pixels
        .chunks(3)
        .zip(shot.pixels.chunks(3))
        .enumerate()
    {
        let (x, y) = (
            index as u32 % reference.width,
            index as u32 / reference.width,
        );
        // The reference, grey and dim, so the differences stand out
        let grey = ((u32::from(a[0]) + u32::from(a[1]) + u32::from(a[2])) / 9) as u8;
        if masks.iter().any(|m| m.covers(x, y)) {
            diff.pixels.extend([grey / 2, grey / 2, grey]);
            continue;
        }
        counted += 1;
        if a.iter().zip(b).any(|(p, q)| p.abs_diff(*q) > TOLERANCE) {
            different += 1;
            diff.pixels.extend([255, 40, 40]);
        } else {
            diff.pixels.extend([grey, grey, grey]);
        }
    }
    (different, counted, diff)
}

pub fn compare(references: &Path, shots: &Path, out: &Path) -> Result<bool, String> {
    let list = fs::read_to_string(references.join("masks.txt")).unwrap_or_default();
    let masks = masks(&list)?;
    let mut names: Vec<String> = fs::read_dir(shots)
        .map_err(|e| format!("{}: {e}", shots.display()))?
        .flatten()
        .map(|e| e.file_name().to_string_lossy().into_owned())
        .filter(|name| name.ends_with(".png") && !name.ends_with("-diff.png"))
        .collect();
    names.sort();
    fs::create_dir_all(out).map_err(|e| format!("{}: {e}", out.display()))?;
    let mut alike = true;
    for name in names {
        let shot_name = name.trim_end_matches(".png");
        let reference = references.join(&name);
        if !reference.exists() {
            println!("  new   {shot_name} (no reference)");
            continue;
        }
        let (reference, shot) = (decode(&reference)?, decode(&shots.join(&name))?);
        if (reference.width, reference.height) != (shot.width, shot.height) {
            println!(
                "  size  {shot_name}: {}x{} instead of {}x{}",
                shot.width, shot.height, reference.width, reference.height
            );
            alike = false;
            continue;
        }
        let these: Vec<&Mask> = masks
            .iter()
            .filter(|m| m.shot == "*" || m.shot == shot_name)
            .collect();
        let (different, counted, diff) = differences(&reference, &shot, &these);
        let share = different as f64 / counted.max(1) as f64;
        if share > ALLOWED {
            let path = out.join(format!("{shot_name}-diff.png"));
            encode(&path, &diff)?;
            println!(
                "  diff  {shot_name}: {:.2} % of it changed, see {}",
                share * 100.0,
                path.display()
            );
            alike = false;
        } else {
            println!("  same  {shot_name}");
        }
    }
    Ok(alike)
}

pub fn accept(shots: &Path, references: &Path, names: &[&str]) -> Result<bool, String> {
    fs::create_dir_all(references).map_err(|e| format!("{}: {e}", references.display()))?;
    for name in names {
        let from = shots.join(format!("{name}.png"));
        let to = references.join(format!("{name}.png"));
        fs::copy(&from, &to).map_err(|e| format!("{}: {e}", from.display()))?;
        println!("{} is the reference now", to.display());
    }
    Ok(true)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn image(width: u32, height: u32, value: u8) -> Image {
        Image {
            width,
            height,
            pixels: vec![value; (width * height * 3) as usize],
        }
    }

    #[test]
    fn reads_masks_and_refuses_broken_lines() {
        let found = masks("# the clock\n* 0 0 1280 48  # the bar\ndesktop 10 20 30 40\n").unwrap();
        assert_eq!(found.len(), 2);
        assert_eq!(
            found[1],
            Mask {
                shot: "desktop".into(),
                x: 10,
                y: 20,
                width: 30,
                height: 40
            }
        );
        assert!(found[0].covers(1279, 47) && !found[0].covers(0, 48));
        assert!(masks("* 0 0 10").is_err());
    }

    #[test]
    fn counts_what_differs_outside_the_masks() {
        let reference = image(10, 10, 100);
        let mut shot = image(10, 10, 100);
        // A small change everywhere is within the tolerance
        shot.pixels.iter_mut().for_each(|p| *p += 10);
        // One pixel really different, at (0, 0), and one under the mask, at (9, 9)
        shot.pixels[0] = 250;
        shot.pixels[297] = 250;
        let mask = Mask {
            shot: "*".into(),
            x: 9,
            y: 9,
            width: 1,
            height: 1,
        };
        let (different, counted, diff) = differences(&reference, &shot, &[&mask]);
        assert_eq!((different, counted), (1, 99));
        assert_eq!(&diff.pixels[..3], &[255, 40, 40]);
    }

    #[test]
    fn writes_and_reads_a_picture() {
        let dir = std::env::temp_dir().join(format!("dev-shots-{}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        let path = dir.join("a.png");
        encode(&path, &image(4, 3, 77)).unwrap();
        let back = decode(&path).unwrap();
        assert_eq!((back.width, back.height, back.pixels[5]), (4, 3, 77));
        fs::remove_dir_all(&dir).unwrap();
    }
}
