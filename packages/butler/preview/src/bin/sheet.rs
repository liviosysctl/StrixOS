//! Moments of the butler in one picture, for looking at them:
//!   sheet OUT.png COLUMNS SECONDS,SECONDS,... "tell; tell; ..." ["tell; ..." ...]
//! Every script is a row (or more); `wait 1.5` in it lets time pass before the moments begin, and `alone 12` does the
//! same without a word from the PC. A script that begins with `power` begins with the power, before the first line.

use std::{env, fs::File, io::BufWriter, time::Instant};
use strix_butler::Butler;

const STEP: f32 = 1.0 / 60.0;

fn pass(butler: &mut Butler, seconds: f32, alone: bool) {
    for _ in 0..(seconds / STEP).round() as usize {
        if !alone {
            butler.tell("here").expect("here");
        }
        butler.tick(STEP);
        butler.prepare();
    }
}

fn main() {
    // As it stands on the desk; UPRIGHT=1 for the other way
    let (width, height) = if env::var_os("UPRIGHT").is_some() {
        (280, 456)
    } else {
        (456, 280)
    };
    let args: Vec<String> = env::args().collect();
    let [_, out, columns, moments, scripts @ ..] = args.as_slice() else {
        panic!("sheet OUT COLUMNS MOMENTS SCRIPT...")
    };
    let columns: usize = columns.parse().expect("columns");
    let moments: Vec<f32> = moments
        .split(',')
        .map(|m| m.parse().expect("moment"))
        .collect();
    let mut pictures = Vec::new();
    let (mut spent, mut frames) = (0.0, 0);
    for script in scripts {
        let mut butler = Butler::new(width, height);
        let (mut alone, script) = script
            .strip_prefix("power;")
            .map_or((false, script.as_str()), |rest| (true, rest));
        if !alone {
            butler.arrive();
            pass(&mut butler, 3.3, false);
        }
        for line in script.split(';').map(str::trim) {
            if let Some(seconds) = line.strip_prefix("wait ") {
                pass(&mut butler, seconds.parse().expect("seconds"), false);
                alone = false;
            } else if let Some(seconds) = line.strip_prefix("alone ") {
                pass(&mut butler, seconds.parse().expect("seconds"), true);
                alone = true;
            } else if let Err(wrong) = butler.tell(line) {
                panic!("{line}: {wrong}");
            }
        }
        let mut at = 0.0;
        for moment in &moments {
            pass(&mut butler, moment - at, alone);
            at = *moment;
            let mut picture = vec![0u16; width * height];
            let begun = Instant::now();
            butler.prepare();
            butler.rows(0, &mut picture);
            spent += begun.elapsed().as_secs_f32();
            frames += 1;
            pictures.push(picture);
        }
        println!("{script}: {:?}", butler.weight());
    }
    println!("{:.2} ms a frame here", spent / frames as f32 * 1000.0);
    let rows = pictures.len().div_ceil(columns);
    let (wide, high) = (columns * (width + 4), rows * (height + 4));
    let mut bytes = vec![40u8; wide * high * 3];
    for (n, picture) in pictures.iter().enumerate() {
        let (left, top) = (n % columns * (width + 4), n / columns * (height + 4));
        for (i, p) in picture.iter().enumerate() {
            let at = ((top + i / width) * wide + left + i % width) * 3;
            bytes[at] = ((p >> 11) * 255 / 31) as u8;
            bytes[at + 1] = ((p >> 5 & 63) * 255 / 63) as u8;
            bytes[at + 2] = ((p & 31) * 255 / 31) as u8;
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
        .write_image_data(&bytes)
        .expect("data");
}
