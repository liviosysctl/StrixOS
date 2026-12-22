//! A picture in memory: the still of a screen as grim writes it (PPM) or a PNG, a part of it, and
//! what can be read in it.

/// A part of a picture, in its pixels
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Area {
    pub x: usize,
    pub y: usize,
    pub width: usize,
    pub height: usize,
}

impl Area {
    /// "X,Y WxH", as slurp prints it and grim and wf-recorder take it
    pub fn parse(text: &str) -> Option<Area> {
        let (place, size) = text.trim().split_once(' ')?;
        let (x, y) = place.split_once(',')?;
        let (width, height) = size.split_once('x')?;
        Some(Area {
            x: x.parse().ok()?,
            y: y.parse().ok()?,
            width: width.parse().ok()?,
            height: height.parse().ok()?,
        })
        .filter(|area| area.width > 0 && area.height > 0)
    }
}

/// Three bytes a pixel, row by row
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Picture {
    pub width: usize,
    pub height: usize,
    pixels: Vec<u8>,
}

/// The longer side of what tesseract gets: more takes long and reads no better
const LARGEST: usize = 6000;

impl Picture {
    fn new(width: usize, height: usize, pixels: Vec<u8>) -> Option<Picture> {
        (width > 0 && height > 0 && pixels.len() == width.checked_mul(height)?.checked_mul(3)?)
            .then_some(Picture {
                width,
                height,
                pixels,
            })
    }

    /// The binary PPM of grim: "P6", width, height and 255, then the pixels
    pub fn from_ppm(mut bytes: Vec<u8>) -> Option<Picture> {
        let mut at = 0;
        let mut word = || {
            while bytes.get(at)?.is_ascii_whitespace() {
                at += 1;
            }
            let from = at;
            while !bytes.get(at)?.is_ascii_whitespace() {
                at += 1;
            }
            std::str::from_utf8(&bytes[from..at])
                .ok()
                .map(str::to_string)
        };
        if word()? != "P6" {
            return None;
        }
        let width = word()?.parse().ok()?;
        let height = word()?.parse().ok()?;
        if word()? != "255" {
            return None;
        }
        // One white space, then the pixels
        let pixels = bytes.split_off(at + 1);
        Picture::new(width, height, pixels)
    }

    pub fn from_png(bytes: &[u8]) -> Option<Picture> {
        let mut decoder = png::Decoder::new(std::io::Cursor::new(bytes));
        decoder.set_transformations(png::Transformations::normalize_to_color8());
        let mut reader = decoder.read_info().ok()?;
        let mut data = vec![0; reader.output_buffer_size()?];
        let info = reader.next_frame(&mut data).ok()?;
        data.truncate(info.buffer_size());
        // What is seen through lies on white, as in most places a picture is pasted into
        let over = |value: u8, alpha: u8| {
            let (value, alpha) = (u32::from(value), u32::from(alpha));
            ((value * alpha + 255 * (255 - alpha)) / 255) as u8
        };
        let pixels = match info.color_type {
            png::ColorType::Rgb => data,
            png::ColorType::Rgba => data
                .as_chunks::<4>()
                .0
                .iter()
                .flat_map(|p| [over(p[0], p[3]), over(p[1], p[3]), over(p[2], p[3])])
                .collect(),
            png::ColorType::Grayscale => data.iter().flat_map(|v| [*v; 3]).collect(),
            png::ColorType::GrayscaleAlpha => data
                .as_chunks::<2>()
                .0
                .iter()
                .flat_map(|p| [over(p[0], p[1]); 3])
                .collect(),
            png::ColorType::Indexed => return None,
        };
        Picture::new(info.width as usize, info.height as usize, pixels)
    }

    pub fn png(&self) -> Result<Vec<u8>, String> {
        let mut out = Vec::with_capacity(self.pixels.len() / 4);
        let (width, height) = (
            u32::try_from(self.width).map_err(|e| e.to_string())?,
            u32::try_from(self.height).map_err(|e| e.to_string())?,
        );
        let mut encoder = png::Encoder::new(&mut out, width, height);
        encoder.set_color(png::ColorType::Rgb);
        encoder.set_depth(png::BitDepth::Eight);
        encoder.set_compression(png::Compression::Fast);
        encoder
            .write_header()
            .and_then(|mut writer| {
                writer.write_image_data(&self.pixels)?;
                writer.finish()
            })
            .map_err(|e| e.to_string())?;
        Ok(out)
    }

    /// The part of it inside `area`; None when nothing of it is
    pub fn crop(&self, area: Area) -> Option<Picture> {
        let width = area.width.min(self.width.checked_sub(area.x)?);
        let height = area.height.min(self.height.checked_sub(area.y)?);
        let mut pixels = Vec::with_capacity(width * height * 3);
        for row in area.y..area.y + height {
            let from = (row * self.width + area.x) * 3;
            pixels.extend_from_slice(&self.pixels[from..from + width * 3]);
        }
        Picture::new(width, height, pixels)
    }

    pub fn colour(&self, x: usize, y: usize) -> Option<[u8; 3]> {
        if x >= self.width || y >= self.height {
            return None;
        }
        let at = (y * self.width + x) * 3;
        self.pixels[at..at + 3].try_into().ok()
    }

    /// How bright each pixel is
    fn grey(&self) -> Vec<u8> {
        self.pixels
            .as_chunks::<3>()
            .0
            .iter()
            .map(|p| {
                ((u32::from(p[0]) * 299 + u32::from(p[1]) * 587 + u32::from(p[2]) * 114) / 1000)
                    as u8
            })
            .collect()
    }

    /// Made ready for tesseract, which learned from printed pages: dark letters on white, the
    /// faint ones as strong as the others, and small ones three times as large. As a PGM.
    pub fn for_reading(&self) -> Vec<u8> {
        let mut grey = self.grey();
        let mut counts = [0usize; 256];
        for value in &grey {
            counts[usize::from(*value)] += 1;
        }
        // The background is what most of it is; letters are the few
        let middle = {
            let mut seen = 0;
            counts
                .iter()
                .position(|count| {
                    seen += count;
                    seen * 2 >= grey.len()
                })
                .unwrap_or(128)
        };
        let dark = middle < 128;
        let (low, high) = (
            counts.iter().position(|count| *count > 0).unwrap_or(0),
            counts.iter().rposition(|count| *count > 0).unwrap_or(255),
        );
        let span = (high - low).max(1);
        for value in &mut grey {
            let stretched = ((usize::from(*value) - low) * 255 / span) as u8;
            *value = if dark { 255 - stretched } else { stretched };
        }
        let times = (LARGEST / self.width.max(self.height)).clamp(1, 3);
        let (width, height) = (self.width * times, self.height * times);
        let mut out = format!("P5 {width} {height} 255\n").into_bytes();
        out.reserve(width * height);
        for y in 0..height {
            let (top, bottom, down) = between(y, times, self.height);
            for x in 0..width {
                let (left, right, along) = between(x, times, self.width);
                let at = |x: usize, y: usize| f32::from(grey[y * self.width + x]);
                let above = at(left, top) * (1.0 - along) + at(right, top) * along;
                let below = at(left, bottom) * (1.0 - along) + at(right, bottom) * along;
                out.push((above * (1.0 - down) + below * down).round() as u8);
            }
        }
        out
    }

    /// What the QR codes in it say
    pub fn codes(&self) -> Vec<String> {
        let grey = self.grey();
        let read = |light: bool| -> Vec<String> {
            let mut image =
                rqrr::PreparedImage::prepare_from_greyscale(self.width, self.height, |x, y| {
                    let value = grey[y * self.width + x];
                    if light { 255 - value } else { value }
                });
            image
                .detect_grids()
                .iter()
                .filter_map(|grid| grid.decode().ok())
                .map(|(_, text)| text)
                .collect()
        };
        let dark = read(false);
        // A light code on something dark, as apps with a dark theme show it
        if dark.is_empty() { read(true) } else { dark }
    }
}

/// The two pixels a pixel of the larger picture lies between, and how far on it is
fn between(at: usize, times: usize, length: usize) -> (usize, usize, f32) {
    let place = ((at as f32 + 0.5) / times as f32 - 0.5).max(0.0);
    let first = (place as usize).min(length - 1);
    (first, (first + 1).min(length - 1), place - first as f32)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// 3 by 2: red, green, blue over black, grey, white
    fn small() -> Picture {
        let mut ppm = b"P6\n3 2\n255\n".to_vec();
        ppm.extend([
            255, 0, 0, 0, 255, 0, 0, 0, 255, 0, 0, 0, 128, 128, 128, 255, 255, 255,
        ]);
        Picture::from_ppm(ppm).unwrap()
    }

    #[test]
    fn an_area_as_slurp_writes_it() {
        let area = Area::parse("12,40 300x200\n").unwrap();
        assert_eq!(
            (area.x, area.y, area.width, area.height),
            (12, 40, 300, 200)
        );
        for wrong in ["", "12,40", "12 300x200", "1,1 0x5", "-1,0 5x5"] {
            assert_eq!(Area::parse(wrong), None, "{wrong}");
        }
    }

    #[test]
    fn a_still_is_read_and_cut() {
        let picture = small();
        assert_eq!((picture.width, picture.height), (3, 2));
        assert_eq!(picture.colour(2, 0), Some([0, 0, 255]));
        assert_eq!(picture.colour(3, 0), None);
        let part = picture.crop(Area::parse("1,0 1x2").unwrap()).unwrap();
        assert_eq!(part.colour(0, 0), Some([0, 255, 0]));
        assert_eq!(part.colour(0, 1), Some([128, 128, 128]));
        // Over the edge: what there is of it
        let edge = picture.crop(Area::parse("2,1 9x9").unwrap()).unwrap();
        assert_eq!((edge.width, edge.height), (1, 1));
        assert_eq!(picture.crop(Area::parse("5,5 2x2").unwrap()), None);
    }

    #[test]
    fn a_still_that_is_none() {
        assert_eq!(Picture::from_ppm(b"P5 1 1 255\n0".to_vec()), None);
        assert_eq!(Picture::from_ppm(b"P6 2 2 255\n0".to_vec()), None);
        assert_eq!(Picture::from_ppm(b"P6 2".to_vec()), None);
        assert_eq!(Picture::from_png(b"no picture"), None);
    }

    #[test]
    fn a_png_is_the_same_picture() {
        let picture = small();
        assert_eq!(
            Picture::from_png(&picture.png().unwrap()),
            Some(picture.clone())
        );
    }

    #[test]
    fn reading_wants_dark_on_white() {
        // One light pixel on a dark ground
        let mut pixels = vec![20; 5 * 5 * 3];
        pixels[36..39].copy_from_slice(&[90, 90, 90]);
        let page = Picture::new(5, 5, pixels).unwrap().for_reading();
        let head = b"P5 15 15 255\n";
        assert!(page.starts_with(head));
        let grey = &page[head.len()..];
        assert_eq!(grey.len(), 225);
        assert_eq!(grey[0], 255);
        assert_eq!(grey[7 * 15 + 7], 0);
    }
}
