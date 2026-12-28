//! Files lie in the clipboard for as long as a program offers them, and the window may be closed before they are pasted.
//! So the helper starts this one for it (`hold` in extras.rs). It reads `cut` or `copy` and the addresses of the files,
//! one per line, says `held`, and stays until something else is copied. Where it cannot, it says why.

use std::{
    error::Error,
    io::{self, Read},
};
use wl_clipboard_rs::copy::{MimeSource, MimeType, Options, PreparedCopy, Source};

fn main() {
    // The helper holds back the signals that say stop, and what it starts would inherit that
    // SAFETY: the set is filled before anything reads it
    unsafe {
        let mut none = std::mem::zeroed();
        libc::sigemptyset(&raw mut none);
        libc::pthread_sigmask(libc::SIG_SETMASK, &raw const none, std::ptr::null_mut());
    }
    match take() {
        Ok(held) => {
            println!("held");
            let _ = held.serve();
        }
        Err(e) => println!("{e}"),
    }
}

fn take() -> Result<PreparedCopy, Box<dyn Error>> {
    let mut text = String::new();
    io::stdin().read_to_string(&mut text)?;
    let mut options = Options::new();
    options.foreground(true);
    let kinds = kinds(&text)
        .into_iter()
        .map(|(kind, content)| MimeSource {
            source: Source::Bytes(content.into_bytes().into()),
            mime_type: MimeType::Specific(kind.to_owned()),
        })
        .collect();
    Ok(options.prepare_copy_multi(kinds)?)
}

/// The same files for every program: the list all of them read, and whether they were cut, as those of GNOME and those
/// of KDE say it. The list comes first: it is also what a field for text gets
fn kinds(text: &str) -> [(&'static str, String); 3] {
    let (how, urls) = text.split_once('\n').unwrap_or((text, ""));
    let cut = if how == "cut" { "1" } else { "0" };
    [
        ("text/uri-list", urls.replace('\n', "\r\n")),
        ("x-special/gnome-copied-files", text.to_owned()),
        ("application/x-kde-cutselection", cut.to_owned()),
    ]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_program_hears_that_files_were_cut() {
        let said = kinds("cut\nfile:///a/%C3%BC.md\nfile:///b");
        assert_eq!(said[0].1, "file:///a/%C3%BC.md\r\nfile:///b");
        assert_eq!(said[1].1, "cut\nfile:///a/%C3%BC.md\nfile:///b");
        assert_eq!(said[2].1, "1");
        assert_eq!(kinds("copy\nfile:///b")[2].1, "0");
    }
}
