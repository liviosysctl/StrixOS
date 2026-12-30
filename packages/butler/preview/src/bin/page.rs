//! Puts the program for the browser into the page, so that it opens from a file: page PROGRAM.wasm PAGE.html OUT.html

use std::{env, fs};

fn main() {
    let args: Vec<String> = env::args().collect();
    let [_, program, page, out] = args.as_slice() else {
        panic!("page PROGRAM PAGE OUT")
    };
    let page = fs::read_to_string(page).expect("page");
    assert!(
        page.contains("@PROGRAM@"),
        "the page has no place for the program"
    );
    fs::write(
        out,
        page.replace("@PROGRAM@", &base64(&fs::read(program).expect("program"))),
    )
    .expect("out");
}

fn base64(bytes: &[u8]) -> String {
    const SIGNS: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut text = String::with_capacity(bytes.len().div_ceil(3) * 4);
    for three in bytes.chunks(3) {
        let held =
            three.iter().fold(0u32, |sum, b| sum << 8 | *b as u32) << (8 * (3 - three.len()));
        for i in 0..4 {
            text.push(if i <= three.len() {
                SIGNS[(held >> (18 - 6 * i) & 63) as usize] as char
            } else {
                '='
            });
        }
    }
    text
}
