//! Lays the drawing over the pictures of the real StrixButler: compare FRAMES OUT.png
//! FRAMES holds pictures of a head of 220 pixels, 25 a second, named greeting_028.png. In OUT every row is three moments,
//! each as theirs, ours, and what differs.

use std::{collections::BTreeMap, env, fs, fs::File, io::BufWriter};
use strix_butler::{Butler, Moment, Mood};

const SIDE: usize = 299;
const SCALE: f32 = 220.0 / 200.0;

fn picture(path: &std::path::Path) -> Vec<[f32; 3]> {
    let mut reader = png::Decoder::new(std::io::BufReader::new(File::open(path).expect("frame")))
        .read_info()
        .expect("png");
    let mut bytes = vec![0; reader.output_buffer_size().expect("size")];
    reader.next_frame(&mut bytes).expect("frame");
    bytes
        .chunks_exact(4)
        .map(|p| [0, 1, 2].map(|k| p[k] as f32 * p[3] as f32 / 65025.0))
        .collect()
}
/// The loudness that the pictures were made with
fn made_up(t: f32) -> f32 {
    (0.5 + 0.5 * (t * 21.0).sin()).max(0.0)
        * (0.55 + 0.45 * (t * 5.3 + 1.0).sin())
        * if (t * 1.7).sin() > -0.7 { 1.0 } else { 0.05 }
}

fn main() {
    let args: Vec<String> = env::args().collect();
    let [_, frames, out] = args.as_slice() else {
        panic!("compare FRAMES OUT")
    };
    let mut films: BTreeMap<String, Vec<std::path::PathBuf>> = BTreeMap::new();
    for entry in fs::read_dir(frames).expect("frames") {
        let path = entry.expect("entry").path();
        let name = path.file_stem().unwrap().to_string_lossy().into_owned();
        if let Some((film, _)) = name.rsplit_once('_') {
            films.entry(film.into()).or_default().push(path);
        }
    }
    let (wide, high) = (SIDE * 9, SIDE * films.len());
    let mut sheet = vec![0u8; wide * high * 3];
    for (line, (film, mut paths)) in films.into_iter().enumerate() {
        paths.sort();
        let moment = match film.as_str() {
            "appear" => Moment::Appear,
            word => match Mood::named(word) {
                Some(mood) => Moment::Mood(mood),
                // The change into the owl is not for the desk
                None => continue,
            },
        };
        let mut all = Vec::new();
        for (i, path) in paths.iter().enumerate() {
            let t = i as f32 / 25.0;
            let theirs = picture(path);
            let mut butler = Butler::new(SIDE, SIDE);
            butler.framed(
                SCALE,
                (SIDE as f32 - 220.0) / 2.0,
                (SIDE as f32 - 220.0) / 2.0,
            );
            if film == "talking" {
                (0..=(t * 50.0).round() as usize)
                    .for_each(|k| butler.hear(k as f32 / 50.0 + 0.001, made_up(k as f32 / 50.0)));
            }
            butler.hold(moment, t);
            butler.prepare();
            let mut rows = vec![0u16; SIDE * SIDE];
            butler.rows(0, &mut rows);
            let ours: Vec<[f32; 3]> = rows
                .iter()
                .map(|p| {
                    [
                        (p >> 11) as f32 / 31.0,
                        (p >> 5 & 63) as f32 / 63.0,
                        (p & 31) as f32 / 31.0,
                    ]
                })
                .collect();
            // How much of what is lit in either of them differs
            let (mut apart, mut lit) = (0.0, 0.0);
            for (a, b) in theirs.iter().zip(&ours) {
                apart += (a[1] - b[1]).abs();
                lit += a[1].max(b[1]);
            }
            all.push((apart / lit.max(1.0), t, theirs, ours));
        }
        let mean = all.iter().map(|a| a.0).sum::<f32>() / all.len() as f32;
        let worst = all.iter().max_by(|a, b| a.0.total_cmp(&b.0)).unwrap();
        println!(
            "{film:10} {:5.1} % apart, at most {:5.1} % at {:.2} s",
            mean * 100.0,
            worst.0 * 100.0,
            worst.1
        );
        for (n, shown) in [&all[all.len() / 4], &all[all.len() / 2], worst]
            .into_iter()
            .enumerate()
        {
            for i in 0..SIDE * SIDE {
                let (a, b) = (shown.2[i], shown.3[i]);
                for (k, colour) in [a, b, [(a[1] - b[1]).max(0.0), (b[1] - a[1]).max(0.0), 0.0]]
                    .into_iter()
                    .enumerate()
                {
                    let at = ((line * SIDE + i / SIDE) * wide + (n * 3 + k) * SIDE + i % SIDE) * 3;
                    (0..3).for_each(|c| sheet[at + c] = (colour[c] * 255.0) as u8);
                }
            }
        }
    }
    let mut encoder = png::Encoder::new(
        BufWriter::new(File::create(out).expect("file")),
        wide as u32,
        high as u32,
    );
    encoder.set_color(png::ColorType::Rgb);
    encoder.set_depth(png::BitDepth::Eight);
    encoder
        .write_header()
        .expect("header")
        .write_image_data(&sheet)
        .expect("data");
}
