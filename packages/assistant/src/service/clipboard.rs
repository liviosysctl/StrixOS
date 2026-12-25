//! What the clipboard holds goes into a talk: files as they are, a picture as a file, and text
//! back to the field, which puts it where the cursor stands.

use super::{Params, Res, Service, files::local};
use crate::run::within;
use serde_json::{Value, json};
use std::{path::Path, process::Command, sync::Arc, time::Duration};

const PATIENCE: Duration = Duration::from_secs(5);
/// The pictures the staff can see, best first
const PICTURES: [(&str, &str); 4] = [
    ("image/png", "png"),
    ("image/jpeg", "jpg"),
    ("image/webp", "webp"),
    ("image/gif", "gif"),
];

/// What of the offered types is taken
#[derive(Debug, PartialEq)]
enum Holds {
    Files,
    Text,
    Picture(&'static str, &'static str),
    Nothing,
}

/// Files before all else. Text before a picture: a table copied from a sheet comes as both, and
/// a picture copied in the browser has no plain text beside it.
fn holds(types: &str) -> Holds {
    let has = |t: &str| types.lines().any(|l| l.trim() == t);
    if has("text/uri-list") {
        return Holds::Files;
    }
    if types.lines().any(|l| l.starts_with("text/plain")) || has("UTF8_STRING") {
        return Holds::Text;
    }
    PICTURES
        .iter()
        .find(|(t, _)| has(t))
        .map_or(Holds::Nothing, |(t, e)| Holds::Picture(t, e))
}

pub fn handle(service: &Arc<Service>, p: &Params) -> Option<Res> {
    (p.method == "file_paste").then(|| paste(service, p.text("talk")))
}

fn wl_paste(args: &[&str]) -> Result<Vec<u8>, String> {
    let (ok, said) = within(Command::new("wl-paste").args(args), PATIENCE)?;
    // It fails when nothing was copied yet
    Ok(if ok { said } else { vec![] })
}

fn text() -> Result<Value, String> {
    let said = wl_paste(&["--no-newline", "--type", "text"])?;
    Ok(json!({ "files": [], "text": String::from_utf8_lossy(&said) }))
}

fn paste(service: &Service, talk: Option<&str>) -> Res {
    let types = wl_paste(&["--list-types"])?;
    match holds(&String::from_utf8_lossy(&types)) {
        Holds::Files => {
            let list = wl_paste(&["--no-newline", "--type", "text/uri-list"])?;
            let list = String::from_utf8_lossy(&list).into_owned();
            let paths: Vec<&str> = list
                .lines()
                .map(str::trim)
                .filter(|l| l.starts_with("file://"))
                .collect();
            // Links copied somewhere are such a list as well
            if paths.is_empty() {
                return text();
            }
            let sent: Result<Vec<Value>, String> = paths
                .iter()
                .map(|path| service.send_file(Path::new(&local(path)), talk))
                .collect();
            Ok(json!({ "files": sent?, "text": null }))
        }
        Holds::Text => text(),
        Holds::Picture(kind, ending) => {
            let bytes = wl_paste(&["--type", kind])?;
            let file = service.send_bytes(&format!("Picture.{ending}"), kind, bytes, talk)?;
            Ok(json!({ "files": [file], "text": null }))
        }
        Holds::Nothing => Err("the clipboard is empty".into()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn what_is_taken_of_the_clipboard() {
        assert_eq!(holds("text/uri-list\ntext/plain\n"), Holds::Files);
        assert_eq!(holds("text/plain;charset=utf-8\nimage/png"), Holds::Text);
        assert_eq!(
            holds("text/html\nimage/bmp\nimage/png"),
            Holds::Picture("image/png", "png")
        );
        assert_eq!(holds(""), Holds::Nothing);
        assert_eq!(holds("application/x-secret"), Holds::Nothing);
    }
}
