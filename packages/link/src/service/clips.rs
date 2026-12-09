//! The clipboard history of the desktop, which cliphist keeps (the shell shows it with Super V).
//! `cliphist list` prints a line an entry, newest first: its number, a tab, the start of a text
//! or, for a picture, "[[ binary data 12 KiB png 640x480 ]]".

use std::process::Stdio;

use link::Clip;
use tokio::io::AsyncWriteExt;
use tokio::process::Command;

/// How many entries the phone gets, and how much of each text.
const MOST: usize = 50;
const PREVIEW: usize = 200;
/// A picture larger than this is not sent.
const MAX_IMAGE: usize = 32 << 20;

/// What a picture is, from the way cliphist names one: ("png", "png 640x480, 12 KiB").
fn picture(preview: &str) -> Option<(String, String)> {
    let inner = preview
        .trim()
        .strip_prefix("[[ binary data ")?
        .strip_suffix(" ]]")?;
    let words: Vec<&str> = inner.split_whitespace().collect();
    let [amount, unit, kind, size] = words[..] else {
        return None;
    };
    Some((kind.to_owned(), format!("{kind} {size}, {amount} {unit}")))
}

fn parse(list: &str) -> Vec<Clip> {
    list.lines()
        .filter_map(|line| {
            let (id, preview) = line.split_once('\t')?;
            if id.is_empty() || !id.bytes().all(|b| b.is_ascii_digit()) {
                return None;
            }
            let (preview, image) = match picture(preview) {
                Some((_, described)) => (described, true),
                None => (preview.trim().chars().take(PREVIEW).collect(), false),
            };
            Some(Clip {
                id: id.to_owned(),
                preview,
                image,
            })
        })
        .take(MOST)
        .collect()
}

pub async fn list() -> Vec<Clip> {
    let output = Command::new("cliphist")
        .arg("list")
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output()
        .await;
    match output {
        Ok(output) => parse(&String::from_utf8_lossy(&output.stdout)),
        Err(e) => {
            eprintln!("cannot run cliphist: {e}");
            Vec::new()
        }
    }
}

/// An entry as it was copied.
pub enum Taken {
    Text(String),
    /// The bytes of a picture and the ending of its file name.
    Image(Vec<u8>, String),
}

/// Reads an entry back; `None` when it is gone, too large, or `id` is no number of cliphist.
pub async fn take(id: &str) -> Option<Taken> {
    if id.is_empty() || !id.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    let kind = list()
        .await
        .into_iter()
        .find(|clip| clip.id == id)
        .map(|clip| {
            clip.image
                .then(|| clip.preview.split(' ').next().unwrap_or("png").to_owned())
        })?;
    let mut child = Command::new("cliphist")
        .arg("decode")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .ok()?;
    // cliphist reads the line of its list and takes the number before the tab
    let mut stdin = child.stdin.take()?;
    stdin.write_all(format!("{id}\t").as_bytes()).await.ok()?;
    drop(stdin);
    let output = child.wait_with_output().await.ok()?;
    if !output.status.success() || output.stdout.len() > MAX_IMAGE {
        return None;
    }
    Some(match kind {
        Some(ending) => Taken::Image(output.stdout, ending),
        None => Taken::Text(String::from_utf8_lossy(&output.stdout).into_owned()),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn texts_and_pictures_are_told_apart() {
        let list = "12\tnix build .#iso\n11\t[[ binary data 12 KiB png 640x480 ]]\nbroken line\n10\t  spaced  \nx1\tno number\n";
        let clips = parse(list);
        assert_eq!(clips.len(), 3);
        assert_eq!((clips[0].id.as_str(), clips[0].image), ("12", false));
        assert_eq!(clips[1].preview, "png 640x480, 12 KiB");
        assert!(clips[1].image);
        assert_eq!(clips[2].preview, "spaced");
    }

    #[test]
    fn a_long_text_is_cut_and_only_the_newest_are_kept() {
        let long = "x".repeat(500);
        let list: String = (0..80).map(|n| format!("{n}\t{long}\n")).collect();
        let clips = parse(&list);
        assert_eq!(clips.len(), MOST);
        assert_eq!(clips[0].preview.len(), PREVIEW);
    }
}
