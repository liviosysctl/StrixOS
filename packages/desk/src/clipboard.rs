//! `<id>-clipboard list|pictures NAME…|text REF|copy REF [--one-line]|pin ID|unpin PIN|forget REF…|save REF|wipe`:
//! the clipboard history as its panel shows it (Super V, shell/qml/Clipboard.qml). cliphist keeps
//! the history; this reads it, says what kind of thing each entry is, and keeps what is pinned.
//!
//! A REF is the number of an entry of the history or the name of a pin (`pin-…`). `list` prints
//! JSON and waits for no picture: it names the file each one goes to, and `pictures` unpacks those
//! that are asked for, a line for each once it is there. They lie in the runtime directory of the
//! distribution, which is memory, and only the newest few stay.
//!
//! Pins lie in ~/.local/state/<id>/clipboard, for this user only: every thing in a file of its own
//! and pins.json, which says what they are. So they outlive the history, its limit and a reboot. A
//! thing that is pinned stands in the list once, as the pin; unpinned it goes back to the history.

use std::collections::HashSet;
use std::fs::{self, OpenOptions};
use std::io::Write;
use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt};
use std::path::{Path, PathBuf};
use std::process::{Command, ExitCode, Stdio};
use std::time::{SystemTime, UNIX_EPOCH};

use serde_json::{Value, json};

use crate::run::{feed, home, read, runtime_dir};
use crate::{Call, usage};

const USAGE: &str =
    "list|pictures NAME…|text REF|copy REF [--one-line]|pin ID|unpin PIN|forget REF…|save REF|wipe";
/// How much of a text the list carries: what the filter searches
const PREVIEW: usize = 300;
/// How many unpacked pictures stay in memory
const UNPACKED: usize = 40;
/// How much of a text its preview gets
const TEXT: usize = 100_000;

pub fn run(call: &Call, args: &[String]) -> Result<ExitCode, String> {
    let store = Store {
        unpacked: runtime_dir().join(&call.id).join("clipboard"),
        pins: state_home().join(&call.id).join("clipboard"),
    };
    let args: Vec<&str> = args.iter().map(String::as_str).collect();
    match args.as_slice() {
        ["list"] => println!("{}", store.list()?),
        ["pictures", names @ ..] => {
            for name in names {
                match store.unpack(name) {
                    Ok(()) => println!("{name}"),
                    Err(message) => eprintln!("{name}: {message}"),
                }
            }
        }
        ["text", reference] => println!("{}", preview(&store.content(reference)?)),
        ["copy", reference] => copy(&store.content(reference)?)?,
        ["copy", reference, "--one-line"] => {
            let content = store.content(reference)?;
            copy(one_line(&String::from_utf8_lossy(&content)).as_bytes())?;
        }
        ["pin", id] => println!("{}", store.pin(id)?),
        ["unpin", pin] => println!("{}", store.unpin(pin)?),
        ["forget", references @ ..] if !references.is_empty() => {
            for reference in references {
                store.forget(reference)?;
            }
        }
        ["save", reference] => println!("{}", store.save(reference)?.display()),
        ["wipe"] => {
            let _ = fs::remove_dir_all(&store.unpacked);
            history(&["wipe"], b"")?;
        }
        _ => return Ok(usage(call, USAGE)),
    }
    Ok(ExitCode::SUCCESS)
}

// ------------------------------------------------------------------ the history

/// Runs cliphist with `input` as what it reads
fn history(args: &[&str], input: &[u8]) -> Result<Vec<u8>, String> {
    let mut child = Command::new("cliphist")
        .args(args)
        // `store` leaves out what is marked as a password by this; a thing that goes back is none
        .env_remove("CLIPBOARD_STATE")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|e| format!("cliphist: {e}"))?;
    if let Some(mut stdin) = child.stdin.take() {
        // One that reads nothing closes it: no failure
        let _ = stdin.write_all(input);
    }
    let output = child
        .wait_with_output()
        .map_err(|e| format!("cliphist: {e}"))?;
    if output.status.success() {
        Ok(output.stdout)
    } else {
        Err(format!(
            "cliphist {} failed",
            args.first().unwrap_or(&"without a command")
        ))
    }
}

fn is_number(text: &str) -> bool {
    !text.is_empty() && text.bytes().all(|b| b.is_ascii_digit())
}

/// The lines of the history, newest first: the number and the preview of each. An empty history
/// is a failure to cliphist and none here
fn lines() -> Vec<(String, String)> {
    let width = PREVIEW.to_string();
    let text = history(&["-preview-width", &width, "list"], b"").unwrap_or_default();
    String::from_utf8_lossy(&text)
        .lines()
        .filter_map(|line| line.split_once('\t'))
        .filter(|(id, _)| is_number(id))
        .map(|(id, label)| (id.to_string(), label.to_string()))
        .collect()
}

// ------------------------------------------------------------------ what an entry is

/// A picture as cliphist names it: "[[ binary data 12 KiB png 640x480 ]]"
#[derive(Debug, PartialEq)]
struct Picture<'a> {
    size: &'a str,
    format: &'a str,
    width: u32,
    height: u32,
}

fn picture(label: &str) -> Option<Picture<'_>> {
    let inner = label.strip_prefix("[[ binary data ")?.strip_suffix(" ]]")?;
    let (rest, sides) = inner.rsplit_once(' ')?;
    let (size, format) = rest.rsplit_once(' ')?;
    let (width, height) = sides.split_once('x')?;
    if format.is_empty() || !format.bytes().all(|b| b.is_ascii_alphanumeric()) {
        return None;
    }
    Some(Picture {
        size,
        format,
        width: width.parse().ok()?,
        height: height.parse().ok()?,
    })
}

/// An address and nothing else
fn is_link(text: &str) -> bool {
    if text.is_empty() || text.contains(char::is_whitespace) {
        return false;
    }
    if text.starts_with("mailto:") && text.contains('@') {
        return true;
    }
    if let Some(host) = text.strip_prefix("www.") {
        return host.contains('.');
    }
    text.split_once("://").is_some_and(|(scheme, rest)| {
        !rest.is_empty()
            && scheme.starts_with(|c: char| c.is_ascii_alphabetic())
            && scheme
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || "+.-".contains(c))
    })
}

/// The colour a text names, as "#rrggbb": #abc, #aabbcc, both with an opacity, rgb(…), hsl(…)
fn colour(text: &str) -> Option<String> {
    let text = text.trim().to_ascii_lowercase();
    let hex = |r: u8, g: u8, b: u8| Some(format!("#{r:02x}{g:02x}{b:02x}"));
    if let Some(digits) = text.strip_prefix('#') {
        if !digits.bytes().all(|b| b.is_ascii_hexdigit()) {
            return None;
        }
        return match digits.len() {
            3 | 4 => Some(
                std::iter::once('#')
                    .chain(digits.chars().take(3).flat_map(|c| [c, c]))
                    .collect(),
            ),
            6 | 8 => Some(format!("#{}", &digits[..6])),
            _ => None,
        };
    }
    let (name, rest) = text.split_once('(')?;
    let parts: Vec<&str> = rest
        .strip_suffix(')')?
        .split([',', ' ', '/'])
        .filter(|part| !part.is_empty())
        .collect();
    if !(3..=4).contains(&parts.len()) {
        return None;
    }
    let number = |part: &str, sign: &str, most: f64| {
        part.trim_end_matches(sign)
            .parse::<f64>()
            .ok()
            .filter(|n| (0.0..=most).contains(n))
    };
    match name {
        "rgb" | "rgba" => {
            let part = |i: usize| number(parts[i], "", 255.0).map(|n| n.round() as u8);
            hex(part(0)?, part(1)?, part(2)?)
        }
        "hsl" | "hsla" => {
            let hue = number(parts[0], "deg", 360.0)?;
            let full = number(parts[1], "%", 100.0)? / 100.0;
            let light = number(parts[2], "%", 100.0)? / 100.0;
            let reach = full * light.min(1.0 - light);
            let channel = |n: f64| {
                let k = (n + hue / 30.0) % 12.0;
                let value = light - reach * (k - 3.0).min(9.0 - k).clamp(-1.0, 1.0);
                (value * 255.0).round() as u8
            };
            hex(channel(0.0), channel(8.0), channel(4.0))
        }
        _ => None,
    }
}

/// An entry as the panel reads it. `file` is where the picture lies, or will lie once it is
/// unpacked
fn entry(reference: &str, label: &str, pinned: bool, file: Option<PathBuf>) -> Value {
    if let Some(p) = picture(label) {
        let file = file.unwrap_or_default();
        return json!({
            "ref": reference, "pinned": pinned, "kind": "picture",
            "text": format!("Picture, {} \u{d7} {}", p.width, p.height),
            "size": p.size, "format": p.format, "width": p.width, "height": p.height,
            "file": file, "ready": file.exists(),
        });
    }
    let mut out = json!({ "ref": reference, "pinned": pinned, "kind": "text", "text": label });
    if let Some(colour) = colour(label) {
        out["kind"] = "colour".into();
        out["colour"] = colour.into();
    } else if is_link(label) {
        out["kind"] = "link".into();
    }
    out
}

/// A text for the preview: as much as one reads there, and how long all of it is
fn preview(content: &[u8]) -> Value {
    let text = String::from_utf8_lossy(content);
    let characters = text.chars().count();
    let shown: String = text.chars().take(TEXT).collect();
    json!({
        "text": shown,
        "lines": text.trim_end().lines().count(),
        "characters": characters,
        "cut": characters > TEXT,
    })
}

/// A text without its line breaks: a line that was broken goes on after one space
fn one_line(text: &str) -> String {
    text.lines()
        .map(str::trim)
        .filter(|line| !line.is_empty())
        .collect::<Vec<_>>()
        .join(" ")
}

/// The type of a picture by its first bytes, for wl-copy; None is a text
fn image_type(content: &[u8]) -> Option<&'static str> {
    match content {
        [0x89, b'P', b'N', b'G', ..] => Some("image/png"),
        [0xff, 0xd8, 0xff, ..] => Some("image/jpeg"),
        [b'G', b'I', b'F', b'8', ..] => Some("image/gif"),
        [b'B', b'M', ..] if content.len() > 54 && content.contains(&0) => Some("image/bmp"),
        [b'I', b'I', 42, 0, ..] | [b'M', b'M', 0, 42, ..] => Some("image/tiff"),
        _ => None,
    }
}

/// Into the clipboard, exactly as it was
fn copy(content: &[u8]) -> Result<(), String> {
    let kind = image_type(content).unwrap_or("text/plain");
    feed("wl-copy", &["--type", kind], content)
}

// ------------------------------------------------------------------ pictures and pins

struct Store {
    /// Where pictures of the history are unpacked
    unpacked: PathBuf,
    /// Where pins are kept
    pins: PathBuf,
}

/// A thing that was pinned
#[derive(Clone, Debug, PartialEq)]
struct Pin {
    name: String,
    file: String,
    /// The preview it had in the history
    label: String,
    /// Its number in the history, as far as is known
    id: String,
}

impl Store {
    fn list(&self) -> Result<Value, String> {
        let mut pins = self.read_pins();
        let lines = lines();
        self.tidy(&lines);
        // The same thing in the history: known by its number, else found by its preview and
        // compared, once
        let mut double = HashSet::new();
        let mut learnt = false;
        for pin in &mut pins {
            if lines.iter().any(|(id, l)| *id == pin.id && *l == pin.label) {
                double.insert(pin.id.clone());
                continue;
            }
            let Ok(kept) = fs::read(self.pins.join(&pin.file)) else {
                continue;
            };
            let same = lines
                .iter()
                .filter(|(_, l)| *l == pin.label)
                .find(|(id, _)| history(&["decode", id], b"").is_ok_and(|content| content == kept));
            if let Some((id, _)) = same {
                double.insert(id.clone());
                pin.id.clone_from(id);
                learnt = true;
            }
        }
        if learnt {
            self.write_pins(&pins)?;
        }
        let mut out: Vec<Value> = pins
            .iter()
            .rev()
            .map(|pin| entry(&pin.name, &pin.label, true, Some(self.pins.join(&pin.file))))
            .collect();
        out.extend(
            lines
                .iter()
                .filter(|(id, _)| !double.contains(id))
                .map(|(id, label)| {
                    let file =
                        picture(label).map(|p| self.unpacked.join(format!("{id}.{}", p.format)));
                    entry(id, label, false, file)
                }),
        );
        Ok(Value::Array(out))
    }

    /// Pictures that are not among the newest of the history leave the memory
    fn tidy(&self, lines: &[(String, String)]) {
        let newest: HashSet<&str> = lines
            .iter()
            .filter(|(_, label)| picture(label).is_some())
            .take(UNPACKED)
            .map(|(id, _)| id.as_str())
            .collect();
        for file in fs::read_dir(&self.unpacked).into_iter().flatten().flatten() {
            let name = file.file_name();
            let name = name.to_string_lossy();
            if !newest.contains(name.split('.').next().unwrap_or_default()) {
                let _ = fs::remove_file(file.path());
            }
        }
    }

    /// Unpacks a picture into the file `list` named: "1234.png"
    fn unpack(&self, name: &str) -> Result<(), String> {
        let id = name
            .split_once('.')
            .filter(|(id, format)| {
                is_number(id) && format.bytes().all(|b| b.is_ascii_alphanumeric())
            })
            .map(|(id, _)| id)
            .ok_or("no name of a picture")?;
        let file = self.unpacked.join(name);
        if file.exists() {
            return Ok(());
        }
        private_dir(&self.unpacked)?;
        write_private(&file, &history(&["decode", id], b"")?)
    }

    fn content(&self, reference: &str) -> Result<Vec<u8>, String> {
        if is_number(reference) {
            return history(&["decode", reference], b"");
        }
        let pin = self.find(reference)?;
        fs::read(self.pins.join(&pin.file)).map_err(|e| format!("{}: {e}", pin.file))
    }

    fn find(&self, name: &str) -> Result<Pin, String> {
        self.read_pins()
            .into_iter()
            .find(|pin| pin.name == name)
            .ok_or_else(|| format!("nothing is pinned as {name}"))
    }

    /// Pins an entry of the history and says under which name
    fn pin(&self, id: &str) -> Result<String, String> {
        let label = lines()
            .into_iter()
            .find(|(number, _)| number == id)
            .map(|(_, label)| label)
            .ok_or_else(|| format!("{id} is not in the history"))?;
        self.keep(id, label, &history(&["decode", id], b"")?)
    }

    fn keep(&self, id: &str, label: String, content: &[u8]) -> Result<String, String> {
        let mut pins = self.read_pins();
        if let Some(pin) = pins.iter_mut().find(|pin| {
            pin.label == label
                && fs::read(self.pins.join(&pin.file)).is_ok_and(|kept| kept == content)
        }) {
            pin.id = id.to_string();
            let name = pin.name.clone();
            self.write_pins(&pins)?;
            return Ok(name);
        }
        private_dir(&self.pins)?;
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_or(0, |time| time.as_nanos());
        let name = format!("pin-{now}");
        let format = picture(&label).map_or("txt", |p| p.format).to_string();
        let file = format!("{name}.{format}");
        write_private(&self.pins.join(&file), content)?;
        pins.push(Pin {
            name: name.clone(),
            file,
            label,
            id: id.to_string(),
        });
        self.write_pins(&pins)?;
        Ok(name)
    }

    /// Back into the history, as its newest entry where it was gone from there, and says its number
    fn unpin(&self, name: &str) -> Result<String, String> {
        let mut pin = self.find(name)?;
        if !lines()
            .iter()
            .any(|(id, l)| *id == pin.id && *l == pin.label)
        {
            let content = self.content(name)?;
            history(&["store"], &content)?;
            pin.id = lines()
                .into_iter()
                .next()
                .map(|(id, _)| id)
                .unwrap_or_default();
        }
        self.drop_pin(&pin)?;
        Ok(pin.id)
    }

    /// Gone for good, a pin from the history as well
    fn forget(&self, reference: &str) -> Result<(), String> {
        let id = if is_number(reference) {
            let _ = fs::read_dir(&self.unpacked).map(|files| {
                files
                    .flatten()
                    .filter(|f| {
                        f.file_name().to_string_lossy().split('.').next() == Some(reference)
                    })
                    .for_each(|f| drop(fs::remove_file(f.path())))
            });
            reference.to_string()
        } else {
            let pin = self.find(reference)?;
            self.drop_pin(&pin)?;
            // Only while the number still is this thing
            if !lines()
                .iter()
                .any(|(id, l)| *id == pin.id && *l == pin.label)
            {
                return Ok(());
            }
            pin.id
        };
        history(&["delete"], id.as_bytes()).map(drop)
    }

    fn drop_pin(&self, pin: &Pin) -> Result<(), String> {
        let left: Vec<Pin> = self
            .read_pins()
            .into_iter()
            .filter(|p| p.name != pin.name)
            .collect();
        self.write_pins(&left)?;
        let _ = fs::remove_file(self.pins.join(&pin.file));
        Ok(())
    }

    /// A picture as a file in ~/Pictures/Clipboard, named by the time
    fn save(&self, reference: &str) -> Result<PathBuf, String> {
        let content = self.content(reference)?;
        let kind = image_type(&content).ok_or("only a picture is saved as a file")?;
        let folder = std::env::var_os("XDG_PICTURES_DIR")
            .filter(|dir| !dir.is_empty())
            .map_or_else(|| home().join("Pictures"), PathBuf::from)
            .join("Clipboard");
        fs::create_dir_all(&folder).map_err(|e| format!("{}: {e}", folder.display()))?;
        let now = read("date", &["+%Y-%m-%d_%H-%M-%S"]).ok_or("date failed")?;
        let format = kind.trim_start_matches("image/").replace("jpeg", "jpg");
        let file = folder.join(format!("{now}.{format}"));
        fs::write(&file, content).map_err(|e| format!("{}: {e}", file.display()))?;
        Ok(file)
    }

    /// The pins, oldest first; one whose file is gone is none
    fn read_pins(&self) -> Vec<Pin> {
        let text = fs::read_to_string(self.pins.join("pins.json")).unwrap_or_default();
        let all: Value = serde_json::from_str(&text).unwrap_or_default();
        all.as_array()
            .into_iter()
            .flatten()
            .filter_map(|pin| {
                let part = |key: &str| pin.get(key)?.as_str().map(String::from);
                Some(Pin {
                    name: part("name")?,
                    // A name, never a way out of the folder
                    file: part("file").filter(|file| !file.contains('/'))?,
                    label: part("label")?,
                    id: part("id")?,
                })
            })
            .filter(|pin| self.pins.join(&pin.file).is_file())
            .collect()
    }

    fn write_pins(&self, pins: &[Pin]) -> Result<(), String> {
        private_dir(&self.pins)?;
        let all: Vec<Value> = pins
            .iter()
            .map(|p| json!({ "name": p.name, "file": p.file, "label": p.label, "id": p.id }))
            .collect();
        write_private(
            &self.pins.join("pins.json"),
            Value::Array(all).to_string().as_bytes(),
        )
    }
}

/// `$XDG_STATE_HOME`, else ~/.local/state
fn state_home() -> PathBuf {
    std::env::var_os("XDG_STATE_HOME")
        .filter(|dir| !dir.is_empty())
        .map_or_else(|| home().join(".local/state"), PathBuf::from)
}

/// A folder only this user can look into
fn private_dir(folder: &Path) -> Result<(), String> {
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(folder)
        .map_err(|e| format!("{}: {e}", folder.display()))
}

/// A file only this user can read, there as a whole or not at all
fn write_private(file: &Path, content: &[u8]) -> Result<(), String> {
    let part = file.with_extension(format!("part{}", std::process::id()));
    let written = OpenOptions::new()
        .write(true)
        .create(true)
        .truncate(true)
        .mode(0o600)
        .open(&part)
        .and_then(|mut out| out.write_all(content))
        .and_then(|()| fs::rename(&part, file));
    written.map_err(|e| {
        let _ = fs::remove_file(&part);
        format!("{}: {e}", file.display())
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::fs::PermissionsExt;

    fn store(name: &str) -> Store {
        let root = std::env::temp_dir().join(format!("clipboard-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&root);
        Store {
            unpacked: root.join("run"),
            pins: root.join("state"),
        }
    }

    #[test]
    fn a_picture_is_known_by_its_preview() {
        assert_eq!(
            picture("[[ binary data 12 KiB png 640x480 ]]"),
            Some(Picture {
                size: "12 KiB",
                format: "png",
                width: 640,
                height: 480
            })
        );
        assert_eq!(picture("[[ binary data ]]"), None);
        assert_eq!(picture("a [[ binary data 12 KiB png 640x480 ]]"), None);
    }

    #[test]
    fn links_are_an_address_and_nothing_else() {
        for link in [
            "https://nixos.org/manual",
            "ssh://git@example.org/a.git",
            "mailto:someone@example.org",
            "www.example.org/a",
        ] {
            assert!(is_link(link), "{link}");
        }
        for text in [
            "see https://nixos.org",
            "a://",
            "1a://b",
            "www.",
            "std::fs",
            "",
        ] {
            assert!(!is_link(text), "{text}");
        }
    }

    #[test]
    fn colours_come_as_six_digits() {
        for (text, wanted) in [
            ("#C8102E", "#c8102e"),
            ("#abc", "#aabbcc"),
            ("#abcd", "#aabbcc"),
            ("#c8102e80", "#c8102e"),
            ("rgb(200, 16, 46)", "#c8102e"),
            ("rgba(200 16 46 / 0.5)", "#c8102e"),
            ("hsl(0, 100%, 50%)", "#ff0000"),
            ("hsl(120deg 100% 25%)", "#008000"),
            ("hsl(210, 50%, 40%)", "#336699"),
        ] {
            assert_eq!(colour(text).as_deref(), Some(wanted), "{text}");
        }
        for text in [
            "#12",
            "#ggg",
            "rgb(300, 0, 0)",
            "rgb(1, 2)",
            "red",
            "f(1, 2, 3)",
        ] {
            assert_eq!(colour(text), None, "{text}");
        }
    }

    #[test]
    fn an_entry_says_its_kind() {
        let kind = |label: &str| entry("1", label, false, None)["kind"].clone();
        assert_eq!(kind("#c8102e"), "colour");
        assert_eq!(kind("https://nixos.org"), "link");
        assert_eq!(kind("git status"), "text");
        let p = entry(
            "7",
            "[[ binary data 1 MiB jpeg 2560x1440 ]]",
            false,
            Some("/nowhere/7.jpeg".into()),
        );
        assert_eq!(p["kind"], "picture");
        assert_eq!(p["text"], "Picture, 2560 \u{d7} 1440");
        assert_eq!(p["ready"], false);
    }

    #[test]
    fn line_breaks_become_spaces() {
        assert_eq!(
            one_line("a broken\n  line\r\n\n goes on \n"),
            "a broken line goes on"
        );
        assert_eq!(one_line("one"), "one");
    }

    #[test]
    fn a_long_text_is_cut_and_counted() {
        let p = preview("ä\nb\n".as_bytes());
        assert_eq!(
            (p["lines"].as_u64(), p["characters"].as_u64()),
            (Some(2), Some(4))
        );
        assert_eq!(p["cut"], false);
        let p = preview("x".repeat(TEXT + 5).as_bytes());
        assert_eq!(p["cut"], true);
        assert_eq!(p["text"].as_str().map(str::len), Some(TEXT));
    }

    #[test]
    fn a_picture_is_copied_as_what_it_is() {
        assert_eq!(image_type(b"\x89PNG\r\n"), Some("image/png"));
        assert_eq!(image_type(b"\xff\xd8\xff\xe0"), Some("image/jpeg"));
        assert_eq!(image_type(b"BM is a text"), None);
        assert_eq!(image_type(b""), None);
    }

    #[test]
    fn pins_are_kept_once_and_for_this_user_only() {
        let s = store("pins");
        let first = s.keep("4", "git status".into(), b"git status\n").unwrap();
        let second = s
            .keep("9", "[[ binary data 3 B png 1x1 ]]".into(), b"abc")
            .unwrap();
        // The same thing again is the same pin, under its new number
        assert_eq!(
            s.keep("12", "git status".into(), b"git status\n").unwrap(),
            first
        );
        let pins = s.read_pins();
        assert_eq!(pins.len(), 2);
        assert_eq!(pins[0].id, "12");
        assert!(pins[1].file.ends_with(".png"));
        assert_eq!(s.content(&first).unwrap(), b"git status\n");
        let mode = |p: PathBuf| fs::metadata(p).unwrap().permissions().mode() & 0o777;
        assert_eq!(mode(s.pins.clone()), 0o700);
        assert_eq!(mode(s.pins.join("pins.json")), 0o600);
        assert_eq!(mode(s.pins.join(&pins[0].file)), 0o600);

        s.drop_pin(&s.find(&second).unwrap()).unwrap();
        assert_eq!(s.read_pins().len(), 1);
        assert!(!s.pins.join(&pins[1].file).exists());
        // One whose file is gone is none
        fs::remove_file(s.pins.join(&pins[0].file)).unwrap();
        assert!(s.read_pins().is_empty());
        let _ = fs::remove_dir_all(s.pins.parent().unwrap());
    }

    #[test]
    fn only_the_newest_pictures_stay_unpacked() {
        let s = store("tidy");
        private_dir(&s.unpacked).unwrap();
        let lines: Vec<(String, String)> = (0..UNPACKED + 5)
            .rev()
            .map(|n| (n.to_string(), "[[ binary data 3 B png 1x1 ]]".to_string()))
            .collect();
        for name in ["2.png", "44.png", "900.png", "7"] {
            fs::write(s.unpacked.join(name), b"x").unwrap();
        }
        s.tidy(&lines);
        let mut left: Vec<String> = fs::read_dir(&s.unpacked)
            .unwrap()
            .flatten()
            .map(|f| f.file_name().to_string_lossy().into_owned())
            .collect();
        left.sort();
        assert_eq!(left, ["44.png", "7"]);
        // A name that leads out of the folder is none
        assert!(s.unpack("../1.png").is_err());
        assert!(s.unpack("1./x").is_err());
        let _ = fs::remove_dir_all(s.pins.parent().unwrap());
    }
}
