//! Names for several files that go into one folder: a name that is taken gets a number, the way
//! the window does it when it copies. And names out of the window's answer, which is text.

use std::ffi::{OsStr, OsString};
use std::os::unix::ffi::{OsStrExt, OsStringExt};
use std::path::{Component, Path, PathBuf};

/// True for the name of one thing in a folder: no way to another folder, nothing empty
pub fn is_one(name: &OsStr) -> bool {
    let mut parts = Path::new(name).components();
    matches!(parts.next(), Some(Component::Normal(only)) if only == name)
}

/// The path an answer of the window means. JSON is text and a name is bytes: a byte that is no text
/// travels as a sign from U+EF80 to U+EFFF (`as_text` in helper/src/names.rs).
pub fn from_text(text: &str) -> PathBuf {
    let mut bytes = Vec::with_capacity(text.len());
    for sign in text.chars() {
        match u32::from(sign) {
            code @ 0xef80..=0xefff => bytes.push((code & 0xff) as u8),
            _ => bytes.extend_from_slice(sign.encode_utf8(&mut [0; 4]).as_bytes()),
        }
    }
    OsString::from_vec(bytes).into()
}

/// A place in the folder for each name, in the same order: never one that exists, and never the
/// same one twice
pub fn free(folder: &Path, names: &[OsString]) -> Vec<PathBuf> {
    let mut places: Vec<PathBuf> = Vec::with_capacity(names.len());
    for name in names {
        // A link counts even where it leads nowhere: who writes there writes through it
        let taken = |place: &PathBuf| places.contains(place) || place.symlink_metadata().is_ok();
        let mut place = folder.join(name);
        let mut number = 2;
        while taken(&place) {
            place = folder.join(numbered(name, number));
            number += 1;
        }
        places.push(place);
    }
    places
}

/// notes.md and 2: notes (2).md. The ending of backup.tar.zst has two parts.
fn numbered(name: &OsStr, number: u32) -> OsString {
    let name = name.as_bytes();
    let dot = name.iter().rposition(|b| *b == b'.').filter(|at| *at > 0);
    let (stem, _) = name.split_at(dot.unwrap_or(name.len()));
    let stem = match stem.strip_suffix(b".tar") {
        Some(short) if dot.is_some() && !short.is_empty() => short,
        _ => stem,
    };
    let end = &name[stem.len()..];
    let mut out = stem.to_vec();
    out.extend_from_slice(format!(" ({number})").as_bytes());
    out.extend_from_slice(end);
    OsString::from_vec(out)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;
    use std::os::unix::fs::symlink;

    #[test]
    fn a_number_goes_before_the_ending() {
        let after = |name: &str| numbered(OsStr::new(name), 2).into_string().unwrap();
        assert_eq!(after("notes.md"), "notes (2).md");
        assert_eq!(after("a.tar.gz"), "a (2).tar.gz");
        assert_eq!(after("a.tar"), "a (2).tar");
        assert_eq!(after(".tar.gz"), ".tar (2).gz");
        assert_eq!(after("README"), "README (2)");
        assert_eq!(after(".profile"), ".profile (2)");
    }

    #[test]
    fn a_byte_that_is_no_text_comes_back() {
        for (text, path) in [
            ("/a/ü.md", "/a/ü.md".as_bytes()),
            ("/a/M\u{effc}ller.pdf", b"/a/M\xfcller.pdf"),
            // A sign of that range that is really in the name comes byte by byte
            ("/\u{efee}\u{efbe}\u{ef81}", "/\u{ef81}".as_bytes()),
        ] {
            assert_eq!(from_text(text).as_os_str().as_bytes(), path, "{text}");
        }
    }

    #[test]
    fn only_a_plain_name_is_one() {
        for good in ["a", "a b.txt", "..a", ".a"] {
            assert!(is_one(OsStr::new(good)), "{good}");
        }
        for bad in ["", ".", "..", "/", "a/b", "/a", "a/", "./a", "../a"] {
            assert!(!is_one(OsStr::new(bad)), "{bad}");
        }
    }

    #[test]
    fn nothing_that_exists_is_chosen_and_nothing_twice() {
        let folder =
            std::env::temp_dir().join(format!("files-portal-names-{}", std::process::id()));
        fs::create_dir_all(&folder).unwrap();
        fs::write(folder.join("a.txt"), "").unwrap();
        fs::write(folder.join("a (2).txt"), "").unwrap();
        symlink("/nowhere/at/all", folder.join("b")).unwrap();
        let odd = OsString::from_vec(vec![b'x', 0xff]);
        fs::write(folder.join(&odd), "").unwrap();
        let names = ["a.txt", "b", "c", "c"].map(OsString::from);
        let mut names = names.to_vec();
        names.push(odd);

        let places = free(&folder, &names);
        fs::remove_dir_all(&folder).unwrap();
        let found: Vec<&[u8]> = places
            .iter()
            .map(|p| p.file_name().unwrap().as_bytes())
            .collect();
        let expected: [&[u8]; 5] = [b"a (3).txt", b"b (2)", b"c", b"c (2)", b"x\xff (2)"];
        assert_eq!(found, expected);
    }
}
