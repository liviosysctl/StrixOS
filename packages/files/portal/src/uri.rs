//! `file://` addresses and the paths they stand for. A path is bytes, not text: a name that is
//! not UTF-8 goes through both ways unchanged.

use std::ffi::OsString;
use std::os::unix::ffi::{OsStrExt, OsStringExt};
use std::path::{Path, PathBuf};

const SCHEME: &str = "file://";
/// What stands for itself beside letters and digits. The same set as GLib's, because programs
/// compare addresses as text.
const PLAIN: &[u8] = b"/-._~!$&'()*+,:=@";

/// The address of an absolute path
pub fn of(path: &Path) -> String {
    let mut uri = String::from(SCHEME);
    for &byte in path.as_os_str().as_bytes() {
        if byte.is_ascii_alphanumeric() || PLAIN.contains(&byte) {
            uri.push(char::from(byte));
        } else {
            uri.push_str(&format!("%{byte:02X}"));
        }
    }
    uri
}

/// The path of an address on this machine, which is called `host`. None for any other kind of
/// address and for one that is broken. A bare `?` or `#` belongs to the name: programs that glue
/// `file://` before a path mean it that way, and there is nothing a file could do with a query.
pub fn path(uri: &str, host: &str) -> Option<PathBuf> {
    let (scheme, rest) = uri.split_at_checked(SCHEME.len())?;
    if !scheme.eq_ignore_ascii_case(SCHEME) {
        return None;
    }
    let (machine, path) = rest.split_at(rest.find('/')?);
    let here = machine.is_empty()
        || machine.eq_ignore_ascii_case("localhost")
        || machine.eq_ignore_ascii_case(host);
    here.then(|| decoded(path)).flatten()
}

/// Every `%XX` as its byte. None for a `%` without two digits, and for bytes no name can have: an
/// escaped zero or slash.
fn decoded(text: &str) -> Option<PathBuf> {
    let mut out = Vec::with_capacity(text.len());
    let mut bytes = text.bytes();
    while let Some(byte) = bytes.next() {
        if byte == b'%' {
            let high = char::from(bytes.next()?).to_digit(16)?;
            let low = char::from(bytes.next()?).to_digit(16)?;
            let byte = u8::try_from(high * 16 + low).ok()?;
            if byte == 0 || byte == b'/' {
                return None;
            }
            out.push(byte);
        } else if byte == 0 {
            return None;
        } else {
            out.push(byte);
        }
    }
    Some(PathBuf::from(OsString::from_vec(out)))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn at(uri: &str) -> Option<String> {
        path(uri, "desk").map(|p| p.to_str().unwrap().to_owned())
    }

    #[test]
    fn what_is_not_plain_is_escaped() {
        assert_eq!(of(Path::new("/home/me/a.txt")), "file:///home/me/a.txt");
        assert_eq!(
            of(Path::new("/50% off/Größe #1?.pdf")),
            "file:///50%25%20off/Gr%C3%B6%C3%9Fe%20%231%3F.pdf"
        );
    }

    #[test]
    fn every_byte_a_name_can_have_comes_back() {
        let name: Vec<u8> = (1..=255).filter(|b| *b != b'/').collect();
        let there = Path::new("/").join(OsString::from_vec(name));
        let uri = of(&there);
        assert!(uri.is_ascii());
        assert_eq!(path(&uri, "desk"), Some(there));
    }

    #[test]
    fn only_files_of_this_machine_have_a_path() {
        assert_eq!(at("file:///a%20b").as_deref(), Some("/a b"));
        assert_eq!(at("FILE://localhost/a").as_deref(), Some("/a"));
        assert_eq!(at("file://Desk/a").as_deref(), Some("/a"));
        assert_eq!(at("file://other/a"), None);
        assert_eq!(at("https://example.org/a"), None);
        assert_eq!(at("/a"), None);
        assert_eq!(at("file:/a"), None);
        assert_eq!(at("file://"), None);
        assert_eq!(at(""), None);
        // Cut inside a letter of more than one byte
        assert_eq!(at("file:/ö/a"), None);
    }

    #[test]
    fn a_broken_address_has_none() {
        for uri in ["%", "%2", "%zz", "%+1", "%00", "a%2Fb", "%ö"] {
            assert_eq!(at(&format!("file:///{uri}")), None, "{uri}");
        }
    }

    #[test]
    fn a_question_mark_or_a_hash_belongs_to_the_name() {
        assert_eq!(at("file:///a#1?.txt").as_deref(), Some("/a#1?.txt"));
    }
}
