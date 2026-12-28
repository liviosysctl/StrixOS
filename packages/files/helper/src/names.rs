//! Names of files are bytes, JSON is text. Old archives hold names in the letters of another system, which are no text
//! here. Such a byte travels as a sign of a range nobody writes with (U+EF80 to U+EFFF), so that the thing can be
//! renamed, copied and trashed like any other.

use std::{
    ffi::OsString,
    os::unix::ffi::{OsStrExt, OsStringExt},
    path::{Path, PathBuf},
};

const FIRST: u32 = 0xef00;

fn signs(bytes: &[u8]) -> impl Iterator<Item = char> + '_ {
    bytes
        .iter()
        .filter_map(|&b| char::from_u32(FIRST + u32::from(b)))
}

fn stands_for(sign: char) -> Option<u8> {
    ('\u{ef80}'..='\u{efff}')
        .contains(&sign)
        .then(|| u8::try_from(u32::from(sign) - FIRST).ok())
        .flatten()
}

pub fn as_text(path: impl AsRef<Path>) -> String {
    let mut out = String::new();
    for part in path.as_ref().as_os_str().as_bytes().utf8_chunks() {
        for sign in part.valid().chars() {
            // One that is really in the name goes byte by byte too, to come back as itself
            if stands_for(sign).is_some() {
                out.extend(signs(sign.encode_utf8(&mut [0; 4]).as_bytes()));
            } else {
                out.push(sign);
            }
        }
        out.extend(signs(part.invalid()));
    }
    out
}

pub fn from_text(text: &str) -> PathBuf {
    let mut bytes = Vec::with_capacity(text.len());
    for sign in text.chars() {
        match stands_for(sign) {
            Some(byte) => bytes.push(byte),
            None => bytes.extend(sign.encode_utf8(&mut [0; 4]).as_bytes()),
        }
    }
    OsString::from_vec(bytes).into()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_name_comes_back() {
        for name in [
            &b"/home/me/\xc3\xbcber uns.md"[..],
            b"M\xfcller.pdf",
            b"\xff\xfe",
            "\u{ef81} and \u{f101}".as_bytes(),
        ] {
            let path = PathBuf::from(OsString::from_vec(name.to_vec()));
            assert_eq!(from_text(&as_text(&path)), path);
        }
        assert_eq!(as_text("/a/ü.md"), "/a/ü.md");
    }
}
