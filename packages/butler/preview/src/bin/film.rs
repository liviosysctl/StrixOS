//! Films of the butler for the documentation, 25 pictures a second, as NAME_000.png and so on:
//!   film FOLDER NAME SECONDS "tell; wait 2; tell" "tell" [NAME SECONDS BEFORE AT ...]
//! What stands in BEFORE is over when the film begins, AT is told with its first picture. `beat` in AT plays a sound.

use std::{fs::File, io::BufWriter, path::Path};
use strix_butler::Butler;

const WIDTH: usize = 456;
const HEIGHT: usize = 280;
const RATE: usize = 25;
/// Time goes in smaller steps than the pictures
const STEPS: usize = 4;

fn pass(butler: &mut Butler, steps: usize) {
    for _ in 0..steps {
        butler.tell("here").expect("here");
        butler.tick(1.0 / (RATE * STEPS) as f32);
        butler.prepare();
    }
}

fn tell(butler: &mut Butler, script: &str) {
    for line in script
        .split(';')
        .map(str::trim)
        .filter(|line| !line.is_empty() && *line != "beat")
    {
        if let Some(seconds) = line.strip_prefix("wait ") {
            let seconds: f32 = seconds.parse().expect("seconds");
            pass(butler, (seconds * (RATE * STEPS) as f32) as usize);
        } else if let Err(wrong) = butler.tell(line) {
            panic!("{line}: {wrong}");
        }
    }
}

fn save(path: &Path, picture: &[u16]) {
    let bytes: Vec<u8> = picture
        .iter()
        .flat_map(|p| {
            [
                ((p >> 11) * 255 / 31) as u8,
                ((p >> 5 & 63) * 255 / 63) as u8,
                ((p & 31) * 255 / 31) as u8,
            ]
        })
        .collect();
    let mut encoder = png::Encoder::new(
        BufWriter::new(File::create(path).expect("file")),
        WIDTH as u32,
        HEIGHT as u32,
    );
    encoder.set_color(png::ColorType::Rgb);
    encoder.set_depth(png::BitDepth::Eight);
    encoder
        .write_header()
        .expect("header")
        .write_image_data(&bytes)
        .expect("data");
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let [folder, films @ ..] = args.as_slice() else {
        panic!("film FOLDER NAME SECONDS BEFORE AT ...")
    };
    for film in films.chunks_exact(4) {
        let [name, seconds, before, at] = film else {
            unreachable!()
        };
        let mut butler = Butler::new(WIDTH, HEIGHT);
        butler.arrive();
        pass(&mut butler, 34 * RATE * STEPS / 10);
        tell(&mut butler, before);
        tell(&mut butler, at);
        let mut picture = vec![0u16; WIDTH * HEIGHT];
        for i in 0..(seconds.parse::<f32>().expect("seconds") * RATE as f32) as usize {
            if at.contains("beat") {
                let t = i as f32 / RATE as f32;
                let (beat, slow) = (t % 0.52, 0.5 + 0.5 * (t * 0.9).sin());
                butler
                    .tell(&format!(
                        "loud {:.3}",
                        (0.9 * (-beat * 7.0).exp() + 0.2 * slow).min(1.0)
                    ))
                    .expect("loud");
            }
            butler.prepare();
            butler.rows(0, &mut picture);
            save(
                &Path::new(folder).join(format!("{name}_{i:03}.png")),
                &picture,
            );
            pass(&mut butler, STEPS);
        }
    }
}
