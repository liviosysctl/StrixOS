//! What plays on the desktop, through playerctl (MPRIS) and wpctl (the volume of the speakers).
//! `playerctl --follow` prints a line whenever the player or its track changes, so nothing is
//! polled while music plays; the phone moves the position forward on its own.

use std::process::Stdio;

use data_encoding::BASE64;
use sha2::{Digest, Sha256};
use tokio::io::{AsyncBufReadExt, BufReader};
use tokio::process::{Child, ChildStdout, Command};

use link::{Media, MediaControl};

use crate::evening::Seen;

const SEP: char = '\u{1f}';
const FORMAT: &str = "{{playerName}}\u{1f}{{status}}\u{1f}{{xesam:title}}\u{1f}{{xesam:artist}}\u{1f}{{xesam:album}}\u{1f}{{mpris:length}}\u{1f}{{mpris:artUrl}}\u{1f}{{position}}";
/// Covers larger than this are not sent.
const MAX_ART: u64 = 1_500_000;

pub struct Follow {
    _child: Child,
    lines: tokio::io::Lines<BufReader<ChildStdout>>,
}

impl Follow {
    pub fn start() -> Option<Self> {
        let mut child = Command::new("playerctl")
            .args(["--follow", "metadata", "--format", FORMAT])
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .kill_on_drop(true)
            .spawn()
            .map_err(|e| eprintln!("cannot run playerctl: {e}"))
            .ok()?;
        let lines = BufReader::new(child.stdout.take()?).lines();
        Some(Self {
            _child: child,
            lines,
        })
    }

    /// The next state; `None` inside means nothing plays any more. `None` outside: playerctl ended.
    pub async fn next(&mut self) -> Option<Option<Media>> {
        let line = self.lines.next_line().await.ok()??;
        Some(parse(&line))
    }
}

/// Whether any player plays right now. `Follow` tells of one only, and nothing once it ended.
pub async fn plays() -> Seen {
    let output = Command::new("playerctl")
        .args(["--all-players", "status"])
        .stdin(Stdio::null())
        .output()
        .await;
    match output {
        Ok(output) if output.status.success() => {
            let states = String::from_utf8_lossy(&output.stdout).into_owned();
            states.lines().any(|state| state == "Playing").into()
        }
        // without a bus it says the same, after a warning
        Ok(output) if output.stderr.trim_ascii() == b"No players found" => Seen::No,
        _ => Seen::Unknown,
    }
}

fn parse(line: &str) -> Option<Media> {
    let fields: Vec<&str> = line.split(SEP).collect();
    let [player, status, title, artist, album, length, art, position] = fields[..] else {
        return None;
    };
    if status.is_empty() || status == "Stopped" {
        return None;
    }
    let micros = |s: &str| s.trim().parse::<u64>().ok().map(|us| us / 1000);
    let (art_id, art_url) = if art.starts_with("http://") || art.starts_with("https://") {
        (None, Some(art.to_owned()))
    } else if art.starts_with("file://") {
        (Some(art_id(art)), None)
    } else {
        (None, None)
    };
    Some(Media {
        player: pretty(player),
        title: title.to_owned(),
        artist: artist.to_owned(),
        album: album.to_owned(),
        playing: status == "Playing",
        position_ms: micros(position),
        length_ms: micros(length),
        can_next: true,
        can_previous: true,
        can_seek: micros(length).is_some(),
        art: art_id,
        art_url,
    })
}

fn pretty(player: &str) -> String {
    let name = player.split('.').next().unwrap_or(player);
    let mut chars = name.chars();
    chars
        .next()
        .map_or_else(String::new, |c| c.to_uppercase().chain(chars).collect())
}

fn art_id(url: &str) -> String {
    let digest = Sha256::digest(url.as_bytes());
    data_encoding::HEXLOWER.encode(&digest[..8])
}

/// The cover behind a file:// address, base64, if it is small enough.
pub async fn art(url: &str) -> Option<String> {
    let path = url.strip_prefix("file://")?;
    let path = percent_decode(path);
    let meta = tokio::fs::metadata(&path).await.ok()?;
    if meta.len() > MAX_ART {
        return None;
    }
    let bytes = tokio::fs::read(&path).await.ok()?;
    Some(BASE64.encode(&bytes))
}

/// The file:// address of the cover of what plays now.
pub async fn art_url() -> Option<String> {
    let output = Command::new("playerctl")
        .args(["metadata", "mpris:artUrl"])
        .output()
        .await
        .ok()?;
    let url = String::from_utf8(output.stdout).ok()?.trim().to_owned();
    url.starts_with("file://").then_some(url)
}

fn percent_decode(text: &str) -> String {
    let bytes = text.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%'
            && i + 2 < bytes.len()
            && let Ok(b) = u8::from_str_radix(&text[i + 1..i + 3], 16)
        {
            out.push(b);
            i += 3;
            continue;
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

/// Volume of the default speakers, 0 to 1, and whether they are muted.
pub async fn volume() -> (f32, bool) {
    let Ok(output) = Command::new("wpctl")
        .args(["get-volume", "@DEFAULT_AUDIO_SINK@"])
        .output()
        .await
    else {
        return (0.0, false);
    };
    // "Volume: 0.40" or "Volume: 0.40 [MUTED]"
    let text = String::from_utf8_lossy(&output.stdout);
    let level = text
        .split_whitespace()
        .nth(1)
        .and_then(|v| v.parse::<f32>().ok())
        .unwrap_or(0.0);
    (level, text.contains("[MUTED]"))
}

pub async fn control(control: MediaControl) {
    let mut command = Command::new(match control {
        MediaControl::Volume { .. } | MediaControl::Mute => "wpctl",
        _ => "playerctl",
    });
    match control {
        MediaControl::PlayPause => command.arg("play-pause"),
        MediaControl::Next => command.arg("next"),
        MediaControl::Previous => command.arg("previous"),
        MediaControl::Seek { position_ms } => {
            command.args(["position", &format!("{:.3}", position_ms as f64 / 1000.0)])
        }
        MediaControl::Volume { level } => command.args([
            "set-volume",
            "-l",
            "1.0",
            "@DEFAULT_AUDIO_SINK@",
            &format!("{:.2}", level.clamp(0.0, 1.0)),
        ]),
        MediaControl::Mute => command.args(["set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"]),
    };
    let _ = command
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .await;
}
