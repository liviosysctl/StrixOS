//! The butler for a page in the browser: it writes a line into `words`, calls `tell`, and gets a picture from `step`.
#![cfg(target_family = "wasm")]

use std::cell::RefCell;
use strix_butler::Butler;

/// The display lies on its side
const WIDTH: usize = 456;
const HEIGHT: usize = 280;

struct Stage {
    width: usize,
    height: usize,
    butler: Butler,
    row: Vec<u16>,
    picture: Vec<u8>,
    words: Vec<u8>,
}
thread_local! {
    static STAGE: RefCell<Stage> = RefCell::new(Stage {
        width: WIDTH,
        height: HEIGHT,
        butler: Butler::new(WIDTH, HEIGHT),
        row: vec![0; WIDTH],
        picture: vec![255; WIDTH * HEIGHT * 4],
        words: vec![0; 64],
    });
}

/// Where a line is written to, 64 bytes at most
#[unsafe(no_mangle)]
pub extern "C" fn words() -> *mut u8 {
    STAGE.with_borrow_mut(|s| s.words.as_mut_ptr())
}
/// 0 when he understood the line
#[unsafe(no_mangle)]
pub extern "C" fn tell(length: usize) -> i32 {
    STAGE.with_borrow_mut(|s| {
        let Stage { butler, words, .. } = s;
        std::str::from_utf8(&words[..length.min(64)])
            .map_or(2, |line| butler.tell(line).map_or(1, |()| 0))
    })
}
/// The power comes on, and nobody has spoken yet. The display is so many pixels wide and high
#[unsafe(no_mangle)]
pub extern "C" fn power(width: usize, height: usize) {
    STAGE.with_borrow_mut(|s| {
        (s.width, s.height, s.butler) = (width, height, Butler::new(width, height));
        s.row = vec![0; width];
        s.picture = vec![255; width * height * 4];
    });
}
/// So many seconds later, as a picture in red, green, blue and alpha
#[unsafe(no_mangle)]
pub extern "C" fn step(seconds: f32) -> *const u8 {
    STAGE.with_borrow_mut(|s| {
        let Stage {
            width,
            height,
            butler,
            row,
            picture,
            ..
        } = s;
        butler.tick(seconds);
        butler.prepare();
        for y in 0..*height {
            butler.rows(y, row);
            for (pixel, out) in row
                .iter()
                .zip(picture[y * *width * 4..].chunks_exact_mut(4))
            {
                out[0] = ((pixel >> 11) * 255 / 31) as u8;
                out[1] = ((pixel >> 5 & 63) * 255 / 63) as u8;
                out[2] = ((pixel & 31) * 255 / 31) as u8;
            }
        }
        picture.as_ptr()
    })
}
