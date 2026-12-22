//! `<id>-capture region|annotate|text|colour|record`: the tools of the cheat sheet for what is on
//! the screen (Print, Ctrl Shift Print, Super Shift Print, Super Print, Alt Print). Each takes a
//! still of every screen first, so a menu that is open stays in the picture, and hands over to the
//! shell (Capture.qml), where a window, a region or a whole screen is chosen on the still. The
//! shell comes back with `take`. window, screen and record-screen (Shift Print, Ctrl Print, Ctrl
//! Alt Print) need no choosing.
//!
//! Screenshots go to ~/Pictures/Screenshots and to the clipboard, recordings to
//! ~/Videos/Recordings; a message says so and names the file to the shell (the hint x-strix-file),
//! which shows it and offers what comes next: `draw` in Satty, `read` for the words in it, `trash`.
//!
//! Either recording key a second time, or the red mark the bar shows while it runs, stops the
//! recording (stop). While it runs, the file `recording` in the runtime directory of the
//! distribution says so to the shell: the number of the recorder, since when, and the region. So each
//! session sees and stops only its own.
//!
//! In the state folder of the distribution: capture.json, written by the shell, with how colours are
//! written and which sound a recording has; colours.json with the colours picked last.

use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, ExitCode, Stdio};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use serde_json::{Value, json};

use crate::colour::{self, Colour};
use crate::picture::{Area, Picture};
use crate::run::{feed, home, ok, quiet, read, runtime_dir, state_home};
use crate::{Call, usage};

const USAGE: &str = "region|window|screen|annotate|text|colour|record|record-screen|stop
       draw|read|copy|trash FILE|last
       pictures|recordings list
       colours [forget COLOUR]
       take region|annotate|text|colour|record SCREEN \"X,Y WxH\"|thaw";
const APP: &str = "Capture";
/// How many of the latest files the panels of the dock list
const SHOWN: usize = 8;

pub fn run(call: &Call, args: &[String]) -> Result<ExitCode, String> {
    let words: Vec<&str> = args.iter().map(String::as_str).collect();
    match words[..] {
        [mode @ ("region" | "annotate" | "text" | "colour")] => choose(call, mode)?,
        ["window"] => {
            let area = read("hyprctl", &["-j", "activewindow"]).and_then(|json| window(&json));
            let Some(area) = area else {
                say("Screenshot", "No window has the focus", &[]);
                return Ok(ExitCode::FAILURE);
            };
            save(&grab(&["-g", &area])?)?;
        }
        ["screen"] => save(&grab(&["-o", &here()?])?)?,
        ["record" | "record-screen" | "stop"] => {
            let mark = mark(call);
            if let Some(recorder) = recorder(&mark) {
                // What waits for the recorder says where the recording is once it is whole
                // SAFETY: kill only sends a signal
                unsafe { libc::kill(recorder, libc::SIGINT) };
            } else if words[0] == "record" {
                choose(call, "record")?;
            } else if words[0] == "record-screen" {
                return record(call, &["-o", &here()?]);
            }
        }
        ["take", mode, screen, area] => {
            let area = Area::parse(area).ok_or("an area is \"X,Y WxH\"")?;
            return take(call, mode, screen, area);
        }
        ["thaw"] => thaw(call),
        [does @ ("draw" | "read" | "copy" | "trash"), "last"] => {
            let latest = latest(&screenshots(), 1);
            let Some((file, ..)) = latest.first() else {
                say("Screenshot", "There is none yet", &[]);
                return Ok(ExitCode::FAILURE);
            };
            let file = file.to_string_lossy().into_owned();
            return run(call, &[does.to_string(), file]);
        }
        ["draw", file] => draw(call, Path::new(file))?,
        ["read", file] => {
            let bytes = fs::read(file).map_err(|e| format!("{file}: {e}"))?;
            match Picture::from_png(&bytes) {
                Some(picture) => words_of(&picture)?,
                // Another kind of picture: tesseract knows most of them
                None => found(&tesseract(&[file], None).unwrap_or_default())?,
            }
        }
        ["copy", file] => copy(Path::new(file))?,
        ["trash", file] => trash(Path::new(file))?,
        [kind @ ("pictures" | "recordings"), "list"] => {
            let folder = if kind == "pictures" {
                screenshots()
            } else {
                recordings()
            };
            let all: Vec<Value> = latest(&folder, SHOWN)
                .iter()
                .map(|(path, at, size)| json!({ "path": path, "at": at, "size": size }))
                .collect();
            println!("{}", Value::from(all));
        }
        ["colours"] => {
            let all: Vec<Value> = colour::picked(&colours(call))
                .into_iter()
                .map(Colour::all)
                .collect();
            println!("{}", Value::from(all));
        }
        ["colours", "forget", text] => {
            let colour = Colour::parse(text).ok_or("a colour is #rrggbb")?;
            colour::forget(&colours(call), colour)?;
        }
        _ => return Ok(usage(call, USAGE)),
    }
    Ok(ExitCode::SUCCESS)
}

// ------------------------------------------------------------------ choosing

/// Where the stills of the screens lie while one chooses, in memory
fn stills(call: &Call) -> PathBuf {
    runtime_dir().join(&call.id).join("capture")
}

fn thaw(call: &Call) {
    let _ = fs::remove_dir_all(stills(call));
}

/// Takes a still of every screen and lets the shell ask what of it is wanted. Without the shell
/// slurp asks, on the live screen.
fn choose(call: &Call, mode: &str) -> Result<(), String> {
    let monitors = read("hyprctl", &["-j", "monitors"]).unwrap_or_default();
    let folder = stills(call);
    thaw(call);
    fs::create_dir_all(&folder).map_err(|e| format!("{}: {e}", folder.display()))?;
    // Side by side, so they show the same moment
    let mut running: Vec<Child> = Vec::new();
    for screen in names(&monitors) {
        let file = folder.join(format!("{screen}.ppm"));
        let grim = Command::new("grim")
            .args(["-t", "ppm", "-o", &screen, &file.to_string_lossy()])
            .spawn()
            .map_err(|e| format!("grim: {e}"))?;
        running.push(grim);
    }
    let mut taken = !running.is_empty();
    // Every one is waited for, also after one that failed
    for grim in &mut running {
        taken &= grim.wait().is_ok_and(|status| status.success());
    }
    if !taken {
        thaw(call);
        return Err("grim failed".into());
    }
    let clients = read("hyprctl", &["-j", "clients"]).unwrap_or_default();
    let windows = windows(&monitors, &clients).to_string();
    let asked = read(
        "qs",
        &[
            "-c", &call.id, "ipc", "call", "capture", "choose", mode, &windows,
        ],
    );
    if asked.is_some() {
        return Ok(());
    }
    thaw(call);
    let point = if mode == "colour" { "-p" } else { "-d" };
    let Some(area) = read("slurp", &[point]) else {
        return Ok(());
    };
    if mode == "record" {
        return record(call, &["-g", &area]).map(|_| ());
    }
    hand_over(call, mode, &grab(&["-g", &area])?)
}

/// What the shell chose: a part of the still of a screen, in the pixels of the still, or for a
/// recording a part of the screen itself, in the measure of the desktop
fn take(call: &Call, mode: &str, screen: &str, area: Area) -> Result<ExitCode, String> {
    if mode == "record" {
        thaw(call);
        let monitors = read("hyprctl", &["-j", "monitors"]).unwrap_or_default();
        let (x, y) = corner(&monitors, screen).ok_or("no such screen")?;
        // The picture formats of a video want even sides
        let (width, height) = (area.width & !1, area.height & !1);
        if width == 0 || height == 0 {
            return Err("too small to record".into());
        }
        let place = format!(
            "{},{} {width}x{height}",
            x + area.x as i64,
            y + area.y as i64
        );
        return record(call, &["-g", &place]);
    }
    let file = stills(call).join(format!("{screen}.ppm"));
    let still = fs::read(&file).map_err(|e| format!("{}: {e}", file.display()));
    thaw(call);
    let picture = Picture::from_ppm(still?)
        .and_then(|still| still.crop(area))
        .ok_or("the still cannot be read")?;
    hand_over(call, mode, &picture)?;
    Ok(ExitCode::SUCCESS)
}

fn hand_over(call: &Call, mode: &str, picture: &Picture) -> Result<(), String> {
    match mode {
        "region" => save(picture),
        "text" => words_of(picture),
        "annotate" => {
            let file = std::env::temp_dir().join(format!("capture-{}.png", std::process::id()));
            fs::write(&file, picture.png()?).map_err(|e| format!("{}: {e}", file.display()))?;
            let drawn = draw(call, &file);
            let _ = fs::remove_file(file);
            drawn
        }
        "colour" => {
            let [r, g, b] = picture.colour(0, 0).ok_or("no colour there")?;
            let colour = Colour([r, g, b]);
            colour::remember(&colours(call), colour)?;
            let written = colour.written(&setting(call, "format").unwrap_or_default());
            feed("wl-copy", &[], written.as_bytes())?;
            say(
                &format!("Colour {written}"),
                "In the clipboard",
                &[("x-strix-colour", &colour.hex())],
            );
            Ok(())
        }
        _ => Err(format!("nothing is called {mode}")),
    }
}

/// The windows that are to be seen, by the screen they are on, in the measure of the desktop and
/// from the corner of the screen: the floating ones first, as they lie on top, then by when they
/// had the focus
fn windows(monitors: &str, clients: &str) -> Value {
    let monitors: Value = serde_json::from_str(monitors).unwrap_or_default();
    let clients: Value = serde_json::from_str(clients).unwrap_or_default();
    let mut out = serde_json::Map::new();
    for monitor in monitors.as_array().into_iter().flatten() {
        let Some(name) = monitor["name"].as_str() else {
            continue;
        };
        let (x, y) = (
            monitor["x"].as_i64().unwrap_or(0),
            monitor["y"].as_i64().unwrap_or(0),
        );
        let special = monitor["specialWorkspace"]["id"].as_i64().unwrap_or(0);
        let shown = monitor["activeWorkspace"]["id"].as_i64();
        let mut here: Vec<(bool, bool, i64, Value)> = clients
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|client| {
                let workspace = client["workspace"]["id"].as_i64()?;
                let over = special != 0 && workspace == special;
                let seen = client["mapped"].as_bool() != Some(false)
                    && client["hidden"].as_bool() != Some(true)
                    && client["monitor"].as_i64() == monitor["id"].as_i64()
                    && (over || Some(workspace) == shown || client["pinned"] == true);
                let (at, size) = (client["at"].as_array()?, client["size"].as_array()?);
                seen.then_some(())?;
                Some((
                    !over,
                    client["floating"].as_bool() != Some(true),
                    client["focusHistoryID"].as_i64().unwrap_or(i64::MAX),
                    json!({
                        "x": at.first()?.as_i64()? - x,
                        "y": at.get(1)?.as_i64()? - y,
                        "w": size.first()?.as_i64()?,
                        "h": size.get(1)?.as_i64()?,
                        "title": client["title"].as_str().unwrap_or(""),
                    }),
                ))
            })
            .collect();
        here.sort_by_key(|(over, tiled, focus, _)| (*over, *tiled, *focus));
        let list: Vec<Value> = here.into_iter().map(|(_, _, _, window)| window).collect();
        out.insert(name.to_string(), Value::from(list));
    }
    Value::from(out)
}

fn names(monitors: &str) -> Vec<String> {
    let monitors: Value = serde_json::from_str(monitors).unwrap_or_default();
    monitors
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|monitor| monitor["name"].as_str().map(String::from))
        .collect()
}

/// Where a screen begins on the desktop
fn corner(monitors: &str, screen: &str) -> Option<(i64, i64)> {
    let monitors: Value = serde_json::from_str(monitors).ok()?;
    let monitor = monitors.as_array()?.iter().find(|m| m["name"] == screen)?;
    Some((monitor["x"].as_i64()?, monitor["y"].as_i64()?))
}

// ------------------------------------------------------------------ pictures

/// A picture of the screen as it is now
fn grab(place: &[&str]) -> Result<Picture, String> {
    let output = Command::new("grim")
        .args(["-t", "ppm"])
        .args(place)
        .arg("-")
        .output()
        .map_err(|e| format!("grim: {e}"))?;
    Picture::from_ppm(output.stdout).ok_or_else(|| "grim failed".into())
}

/// A screenshot into the clipboard and the folder, with a message that says where
fn save(picture: &Picture) -> Result<(), String> {
    let png = picture.png()?;
    // The clipboard first: it is what one goes on with at once
    let copied = feed("wl-copy", &["--type", "image/png"], &png);
    let file = new_file(&screenshots(), "png")?;
    fs::write(&file, png).map_err(|e| format!("{}: {e}", file.display()))?;
    copied?;
    let size = format!("{} × {}", picture.width, picture.height);
    saved("Screenshot", &format!("{size}, copied and saved"), &file);
    Ok(())
}

/// Opens a picture in Satty to draw and write on. Enter there copies and saves what came of it, as
/// a new file; the picture itself stays as it was.
fn draw(call: &Call, picture: &Path) -> Result<(), String> {
    let file = new_file(&screenshots(), "png")?;
    let mut args = Vec::new();
    // How Satty looks and what Enter does there (modules/desktop/shell.nix)
    let config = format!("/etc/xdg/{}/satty.toml", call.id);
    if Path::new(&config).exists() {
        args.extend(["--config", &config]);
    }
    let (from, to) = (picture.to_string_lossy(), file.to_string_lossy());
    args.extend(["--filename", &from, "--output-filename", &to]);
    if !ok("satty", &args) {
        return Err("satty failed".into());
    }
    if file.exists() {
        saved("Screenshot", "Drawn on, copied and saved", &file);
    }
    Ok(())
}

/// The picture itself, or the file where another program is to take it
fn copy(file: &Path) -> Result<(), String> {
    let bytes = fs::read(file).map_err(|e| format!("{}: {e}", file.display()))?;
    if bytes.starts_with(b"\x89PNG") {
        return feed("wl-copy", &["--type", "image/png"], &bytes);
    }
    let link = format!("file://{}\r\n", escaped(&file.to_string_lossy()));
    feed("wl-copy", &["--type", "text/uri-list"], link.as_bytes())
}

/// A path as an address has it
fn escaped(path: &str) -> String {
    let plain = |byte: u8| byte.is_ascii_alphanumeric() || b"/-._~".contains(&byte);
    path.bytes()
        .map(|byte| {
            if plain(byte) {
                (byte as char).to_string()
            } else {
                format!("%{byte:02X}")
            }
        })
        .collect()
}

/// The newest files of a folder, with the time in seconds and their size
fn latest(folder: &Path, count: usize) -> Vec<(PathBuf, u64, u64)> {
    let mut all: Vec<(PathBuf, u64, u64)> = fs::read_dir(folder)
        .into_iter()
        .flatten()
        .flatten()
        .filter(|entry| !entry.file_name().to_string_lossy().starts_with('.'))
        .filter_map(|entry| {
            let about = entry.metadata().ok().filter(|about| about.is_file())?;
            let at = about.modified().ok()?.duration_since(UNIX_EPOCH).ok()?;
            Some((entry.path(), at.as_secs(), about.len()))
        })
        // One that is still being written, or that nothing came of
        .filter(|(_, _, size)| *size > 0)
        .collect();
    all.sort_by(|a, b| (b.1, &b.0).cmp(&(a.1, &a.0)));
    all.truncate(count);
    all
}

/// Only what these tools made: a message with the name of another file cannot take that away
fn trash(file: &Path) -> Result<(), String> {
    let whole = file
        .canonicalize()
        .map_err(|e| format!("{}: {e}", file.display()))?;
    let ours = [screenshots(), recordings()]
        .iter()
        .filter_map(|folder| folder.canonicalize().ok())
        .any(|folder| whole.parent() == Some(&folder));
    if !ours {
        return Err(format!("{} is no picture of mine", file.display()));
    }
    if quiet("gio", &["trash", &whole.to_string_lossy()]) {
        Ok(())
    } else {
        Err(format!("{} does not go into the trash", file.display()))
    }
}

// ------------------------------------------------------------------ reading

/// What a picture says goes to the clipboard: a QR code before any words
fn words_of(picture: &Picture) -> Result<(), String> {
    let codes = picture.codes();
    if !codes.is_empty() {
        let text = codes.join("\n");
        feed("wl-copy", &[], text.as_bytes())?;
        say_text("Code read", &text);
        return Ok(());
    }
    found(&tesseract(&["-"], Some(&picture.for_reading())).unwrap_or_default())
}

fn found(text: &str) -> Result<(), String> {
    let words = lines_with_words(text);
    if words.is_empty() {
        say("No text found", "Nothing readable there", &[]);
        return Ok(());
    }
    feed("wl-copy", &[], words.as_bytes())?;
    say_text("Text copied", &words);
    Ok(())
}

fn tesseract(place: &[&str], input: Option<&[u8]>) -> Option<String> {
    use std::io::Write;
    let mut child = Command::new("tesseract")
        .args(place)
        .args(["stdout", "-l", "deu+eng+fra+ita", "--dpi", "300"])
        .stdin(if input.is_some() {
            Stdio::piped()
        } else {
            Stdio::null()
        })
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .ok()?;
    if let (Some(mut stdin), Some(input)) = (child.stdin.take(), input) {
        stdin.write_all(input).ok()?;
    }
    let output = child.wait_with_output().ok()?;
    output
        .status
        .success()
        .then(|| String::from_utf8_lossy(&output.stdout).into_owned())
}

/// The text without its empty lines
fn lines_with_words(text: &str) -> String {
    let lines: Vec<&str> = text
        .lines()
        .map(str::trim_end)
        .filter(|line| !line.trim().is_empty())
        .collect();
    lines.join("\n")
}

/// The address a text is, when it is nothing else
fn address(text: &str) -> Option<&str> {
    let text = text.trim();
    let is = (text.starts_with("https://") || text.starts_with("http://"))
        && text.len() > 8
        && !text.contains(char::is_whitespace);
    is.then_some(text)
}

// ------------------------------------------------------------------ recording

fn mark(call: &Call) -> PathBuf {
    runtime_dir().join(&call.id).join("recording")
}

/// How the video is written: by the graphics card where it can, which leaves the processor to what
/// is recorded, else by the processor in a hurry. At most sixty pictures a second.
fn encoders() -> Vec<Vec<&'static str>> {
    let mut all = Vec::new();
    if Path::new("/run/opengl-driver/lib/libnvidia-encode.so.1").exists() {
        all.push(vec![
            "-c",
            "h264_nvenc",
            "-p",
            "preset=p5",
            "-p",
            "rc=vbr",
            "-p",
            "cq=21",
            "-p",
            "b:v=0",
        ]);
    }
    all.push(vec![
        "-c",
        "libx264",
        "-p",
        "preset=veryfast",
        "-p",
        "crf=20",
    ]);
    all
}

/// Which sound a recording has, as wf-recorder takes it: what the machine plays, the microphone, or
/// none
fn sound(choice: &str) -> Option<&'static str> {
    match choice {
        "none" => None,
        "microphone" => Some("--audio=@DEFAULT_SOURCE@"),
        _ => Some("--audio=@DEFAULT_MONITOR@"),
    }
}

/// Records until the recorder is told to stop, and keeps the mark for the bar as long as it runs.
/// `place` is what wf-recorder is given: a region of the desktop or a screen.
fn record(call: &Call, place: &[&str]) -> Result<ExitCode, String> {
    let mark = mark(call);
    let file = new_file(&recordings(), "mp4")?;
    let name = file.to_string_lossy();
    let wanted = sound(&setting(call, "sound").unwrap_or_default());
    // Ctrl C in a terminal and the end of the session stop the recorder. This only waits for it,
    // so the mark goes with it.
    // SAFETY: ignoring a signal runs no code
    unsafe {
        for signal in [libc::SIGINT, libc::SIGTERM, libc::SIGHUP] {
            libc::signal(signal, libc::SIG_IGN);
        }
    }
    // The bar reads the number and since when, the frame around the region (Capture.qml) the rest
    let region = if place[0] == "-g" { place[1] } else { "" };
    let encoders = encoders();
    // The best way first. What gives up at once could not write in this way (the graphics card
    // takes no very small region) or hear anything; what ran is not started anew behind the back.
    let mut ways: Vec<(&[&str], Option<&str>)> = encoders
        .iter()
        .map(|encoder| (&encoder[..], wanted))
        .collect();
    if wanted.is_some() {
        ways.extend(encoders.iter().map(|encoder| (&encoder[..], None)));
    }
    for (count, (encoder, sound)) in ways.into_iter().enumerate() {
        let begun = Instant::now();
        let mut recorder = Command::new("wf-recorder")
            .args(place)
            .args(["-y", "-r", "60", "-x", "yuv420p", "-f", &name])
            .args(encoder)
            .args(sound)
            .stdout(Stdio::null())
            .spawn()
            .map_err(|e| format!("wf-recorder: {e}"))?;
        let since = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_or(0, |time| time.as_secs());
        let marked = fs::create_dir_all(mark.parent().unwrap_or(&mark))
            .and_then(|()| fs::write(&mark, format!("{} {since} {region}\n", recorder.id())));
        if let Err(e) = marked {
            // Without the mark nobody would see that it runs, and no key would stop it
            let _ = recorder.kill();
            let _ = recorder.wait();
            return Err(format!("{}: {e}", mark.display()));
        }
        if count == 0 {
            begins(wanted);
        }
        let ended = recorder.wait();
        let _ = fs::remove_file(&mark);
        let large = file.metadata().map_or(0, |about| about.len());
        if ended.is_ok_and(|status| status.success()) && large > 0 {
            let mut how = format!("{}, {}", length(begun.elapsed().as_secs()), weight(large));
            if wanted.is_some() && sound.is_none() {
                how.push_str(", without the sound, which could not be heard");
            }
            saved("Recording stopped", &how, &file);
            return Ok(ExitCode::SUCCESS);
        }
        let _ = fs::remove_file(&file);
        if begun.elapsed() > Duration::from_secs(2) {
            break;
        }
    }
    say("The recording failed", "Nothing was kept", &[]);
    Err("wf-recorder failed".into())
}

/// Says that a recording runs, for a moment only: the message may be in the picture
fn begins(sound: Option<&str>) {
    let heard = match sound {
        None => "Without sound",
        Some(source) if source.contains("SOURCE") => "With the microphone",
        Some(_) => "With the sound of this PC",
    };
    let app = format!("--app-name={APP}");
    let body = format!("{heard}. The red mark in the bar stops it");
    ok(
        "notify-send",
        &[&app, "--expire-time=2500", "Recording", &body],
    );
}

/// "0:07", "12:30"
fn length(seconds: u64) -> String {
    format!("{}:{:02}", seconds / 60, seconds % 60)
}

/// "640 kB", "12 MB"
fn weight(bytes: u64) -> String {
    match bytes {
        0..1_000_000 => format!("{} kB", bytes.div_ceil(1000)),
        1_000_000..10_000_000 => format!("{:.1} MB", bytes as f64 / 1e6),
        10_000_000..1_000_000_000 => format!("{} MB", bytes / 1_000_000),
        _ => format!("{:.1} GB", bytes as f64 / 1e9),
    }
}

/// The number of the recorder that runs in this session. A mark that was left behind goes, for its
/// number may be that of another program by now.
fn recorder(mark: &Path) -> Option<i32> {
    let text = fs::read_to_string(mark).ok()?;
    let number = text
        .split_whitespace()
        .next()
        .and_then(|number| number.parse::<i32>().ok())
        .filter(|number| {
            fs::read(format!("/proc/{number}/cmdline"))
                .is_ok_and(|line| started_as(&line, "wf-recorder"))
        });
    if number.is_none() {
        let _ = fs::remove_file(mark);
    }
    number
}

/// Whether a command line of /proc, its parts ended by zeros, is that of `program`
fn started_as(line: &[u8], program: &str) -> bool {
    let first = line.split(|byte| *byte == 0).next().unwrap_or_default();
    Path::new(&*String::from_utf8_lossy(first))
        .file_name()
        .is_some_and(|name| name == program)
}

// ------------------------------------------------------------------ files and messages

/// A message about a file: the shell shows the picture and what can be done with it
fn saved(title: &str, how: &str, file: &Path) {
    say(title, how, &[("x-strix-file", &file.to_string_lossy())]);
}

/// A message about a text: its first lines, and the address when it is one
fn say_text(title: &str, text: &str) {
    let start: Vec<&str> = text.lines().take(3).collect();
    let hints: Vec<(&str, &str)> = address(text)
        .map(|link| ("x-strix-link", link))
        .into_iter()
        .collect();
    say(title, &start.join("\n"), &hints);
}

fn say(title: &str, body: &str, hints: &[(&str, &str)]) {
    let mut args = vec![format!("--app-name={APP}")];
    args.extend(
        hints
            .iter()
            .map(|(name, value)| format!("--hint=string:{name}:{value}")),
    );
    // What was read may begin with a dash
    args.extend(["--".to_string(), title.to_string(), body.to_string()]);
    let args: Vec<&str> = args.iter().map(String::as_str).collect();
    ok("notify-send", &args);
}

fn screenshots() -> PathBuf {
    pictures_or("XDG_PICTURES_DIR", "Pictures").join("Screenshots")
}

fn recordings() -> PathBuf {
    pictures_or("XDG_VIDEOS_DIR", "Videos").join("Recordings")
}

/// A file of this moment that is not there yet, in a folder that is
fn new_file(folder: &Path, kind: &str) -> Result<PathBuf, String> {
    fs::create_dir_all(folder).map_err(|e| format!("{}: {e}", folder.display()))?;
    let stamp = stamp();
    let mut file = folder.join(format!("{stamp}.{kind}"));
    let mut count = 2;
    while file.exists() {
        file = folder.join(format!("{stamp}-{count}.{kind}"));
        count += 1;
    }
    Ok(file)
}

fn colours(call: &Call) -> PathBuf {
    state_home().join(&call.id).join("colours.json")
}

/// What was chosen in the shell (capture.json)
fn setting(call: &Call, name: &str) -> Option<String> {
    let text = fs::read_to_string(state_home().join(&call.id).join("capture.json")).ok()?;
    let all: Value = serde_json::from_str(&text).ok()?;
    all[name].as_str().map(String::from)
}

/// The screen that has the focus
fn here() -> Result<String, String> {
    read("hyprctl", &["-j", "monitors"])
        .and_then(|json| focused_screen(&json))
        .ok_or_else(|| "no screen has the focus".into())
}

/// The folder a variable names, else the one of that name in the home
fn pictures_or(variable: &str, folder: &str) -> PathBuf {
    std::env::var_os(variable)
        .filter(|dir| !dir.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| Path::new(&home()).join(folder))
}

/// Where the window with the focus stands, as grim takes it: "X,Y WxH"
fn window(json: &str) -> Option<String> {
    let window: Value = serde_json::from_str(json).ok()?;
    let at = window.get("at")?.as_array()?;
    let size = window.get("size")?.as_array()?;
    Some(format!(
        "{},{} {}x{}",
        at.first()?.as_i64()?,
        at.get(1)?.as_i64()?,
        size.first()?.as_i64()?,
        size.get(1)?.as_i64()?
    ))
}

/// The name of the screen that has the focus
fn focused_screen(json: &str) -> Option<String> {
    let screens: Value = serde_json::from_str(json).ok()?;
    screens
        .as_array()?
        .iter()
        .find(|screen| screen.get("focused").and_then(Value::as_bool) == Some(true))?
        .get("name")?
        .as_str()
        .map(String::from)
}

/// Now, as the name of a file: 2026-11-23_15-04-05, in the time of the machine
fn stamp() -> String {
    let mut text = [0u8; 32];
    // SAFETY: time and localtime_r only write the values they are handed, and strftime writes
    // at most the length of `text`, which it is told
    let length = unsafe {
        let now = libc::time(std::ptr::null_mut());
        let mut parts: libc::tm = std::mem::zeroed();
        libc::localtime_r(&now, &mut parts);
        libc::strftime(
            text.as_mut_ptr().cast(),
            text.len(),
            c"%Y-%m-%d_%H-%M-%S".as_ptr(),
            &parts,
        )
    };
    String::from_utf8_lossy(&text[..length]).into_owned()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_window_with_the_focus_is_a_region() {
        let json = r#"{"address": "0x1", "at": [12, 46], "size": [1896, 1022], "class": "x"}"#;
        assert_eq!(window(json).as_deref(), Some("12,46 1896x1022"));
        // Nothing has the focus: Hyprland answers an empty object
        assert_eq!(window("{}"), None);
    }

    #[test]
    fn the_focused_screen_is_found_by_name() {
        let json = r#"[{"name": "DP-1", "focused": false}, {"name": "eDP-1", "focused": true}]"#;
        assert_eq!(focused_screen(json).as_deref(), Some("eDP-1"));
        assert_eq!(focused_screen("[]"), None);
    }

    #[test]
    fn a_program_is_known_by_the_name_it_was_started_by() {
        assert!(started_as(b"wf-recorder\0-o\0DP-1\0", "wf-recorder"));
        assert!(started_as(b"/nix/store/x/bin/wf-recorder\0", "wf-recorder"));
        assert!(!started_as(b"grep\0wf-recorder\0", "wf-recorder"));
        assert!(!started_as(b"", "wf-recorder"));
    }

    #[test]
    fn a_mark_that_was_left_behind_goes() {
        let mark = std::env::temp_dir().join(format!("recording-{}", std::process::id()));
        assert_eq!(recorder(&mark), None);
        // Another program has the number by now: this one
        fs::write(&mark, format!("{} 1798000000\n", std::process::id())).unwrap();
        assert_eq!(recorder(&mark), None);
        assert!(!mark.exists());
    }

    #[test]
    fn empty_lines_are_not_text() {
        assert_eq!(lines_with_words("one\n\n   \ntwo\n"), "one\ntwo");
        assert_eq!(lines_with_words(" \n\n"), "");
    }

    #[test]
    fn only_an_address_is_a_link() {
        assert_eq!(
            address(" https://strix-lab.ch\n"),
            Some("https://strix-lab.ch")
        );
        for text in [
            "see https://strix-lab.ch",
            "https://a b",
            "strix-lab.ch",
            "https://",
        ] {
            assert_eq!(address(text), None, "{text}");
        }
    }

    #[test]
    fn the_windows_one_sees_from_the_top() {
        let monitors = r#"[
            {"id": 0, "name": "DP-1", "x": 0, "y": 0, "activeWorkspace": {"id": 2}, "specialWorkspace": {"id": 0}},
            {"id": 1, "name": "HDMI-A-1", "x": 2560, "y": 100, "activeWorkspace": {"id": 1}, "specialWorkspace": {"id": -99}}]"#;
        let client = |title: &str, workspace: i64, monitor: i64, floating: bool, focus: i64| {
            json!({"title": title, "workspace": {"id": workspace}, "monitor": monitor, "mapped": true, "hidden": false,
                "floating": floating, "focusHistoryID": focus, "at": [2570, 150], "size": [400, 300]})
        };
        let clients = json!([
            client("tiled", 1, 1, false, 0),
            client("floats", 1, 1, true, 3),
            client("special", -99, 1, false, 5),
            client("elsewhere", 7, 1, false, 1),
            client("other screen", 2, 0, false, 2),
        ]);
        let seen = windows(monitors, &clients.to_string());
        let titles = |screen: &str| -> Vec<String> {
            let list = seen[screen].as_array().unwrap();
            list.iter()
                .map(|w| w["title"].as_str().unwrap().to_string())
                .collect()
        };
        assert_eq!(titles("HDMI-A-1"), ["special", "floats", "tiled"]);
        assert_eq!(titles("DP-1"), ["other screen"]);
        // From the corner of its screen
        assert_eq!(seen["HDMI-A-1"][0]["x"], 10);
        assert_eq!(seen["HDMI-A-1"][0]["y"], 50);
        assert_eq!(windows("", ""), json!({}));
        assert_eq!(corner(monitors, "HDMI-A-1"), Some((2560, 100)));
        assert_eq!(names(monitors), ["DP-1", "HDMI-A-1"]);
    }

    #[test]
    fn the_newest_files_come_first() {
        let folder = std::env::temp_dir().join(format!("latest-{}", std::process::id()));
        assert!(latest(&folder, 3).is_empty());
        fs::create_dir_all(folder.join("a folder")).unwrap();
        for name in ["1.png", "2.png", "3.png", ".hidden"] {
            fs::write(folder.join(name), name).unwrap();
        }
        fs::write(folder.join("empty.png"), "").unwrap();
        let found = latest(&folder, 2);
        let names: Vec<_> = found.iter().map(|f| f.0.file_name().unwrap()).collect();
        assert_eq!(names, ["3.png", "2.png"]);
        let _ = fs::remove_dir_all(folder);
    }

    #[test]
    fn a_path_as_an_address() {
        assert_eq!(escaped("/a b/ü.mp4"), "/a%20b/%C3%BC.mp4");
    }

    #[test]
    fn a_recording_in_words() {
        assert_eq!((length(7), length(750)), ("0:07".into(), "12:30".into()));
        assert_eq!(weight(640_000), "640 kB");
        assert_eq!(weight(1_250_000), "1.2 MB");
        assert_eq!(weight(48_000_000), "48 MB");
        assert_eq!(weight(2_300_000_000), "2.3 GB");
    }

    #[test]
    fn the_sound_of_a_recording() {
        assert_eq!(sound("none"), None);
        assert_eq!(sound("microphone"), Some("--audio=@DEFAULT_SOURCE@"));
        assert_eq!(sound(""), Some("--audio=@DEFAULT_MONITOR@"));
    }

    #[test]
    fn the_stamp_names_a_file() {
        let stamp = stamp();
        assert_eq!(stamp.len(), 19);
        assert!(
            stamp
                .chars()
                .all(|c| c.is_ascii_digit() || c == '-' || c == '_')
        );
    }
}
