//! `<id>-session watch|restore|show`: the apps of the last session open again after logging in.
//!
//!   watch    follows Hyprland's events and, three seconds after windows opened, closed or moved,
//!            writes which apps run on which workspace to ~/.local/state/<id>/session.json. It
//!            ends with the session without writing again: the windows that close while it ends
//!            are not the ones to bring back.
//!   restore  opens them again, each on its workspace (unless Settings › Power switched it off,
//!            ~/.config/<id>/desktop.json "restore"): by its desktop entry where one names the
//!            window's class, a terminal in the folder its shell was in, else by the command line
//!            it was started with. A program that opens several windows by itself (a browser) is
//!            started once.
//!   show     what restore would start
//!
//! Windows of the distro's own (Settings, the system monitor, drawing on a screenshot, file
//! choosers) are left out.

use crate::defaults::{Places, entry_value};
use crate::run::{config_home, home, read, runtime_dir};
use crate::{Call, usage};
use serde_json::{Value, json};
use std::fs;
use std::io::{BufRead, BufReader, ErrorKind};
use std::os::unix::net::UnixStream;
use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::time::{Duration, Instant};

/// Quiet this long after a change before the session is written
const SETTLE: Duration = Duration::from_secs(3);
/// The terminal of the distro, which is brought back in its folder
const TERMINAL: &str = "com.mitchellh.ghostty";

pub fn run(call: &Call, args: &[String]) -> Result<ExitCode, String> {
    let file = state_file(&call.id);
    match args.first().map(String::as_str) {
        Some("watch") => watch(&file),
        Some("restore") => restore(&call.id, &file, true),
        Some("show") => restore(&call.id, &file, false),
        _ => Ok(usage(call, "watch|restore|show")),
    }
}

fn state_file(id: &str) -> PathBuf {
    std::env::var_os("XDG_STATE_HOME")
        .filter(|d| !d.is_empty())
        .map_or_else(|| home().join(".local/state"), PathBuf::from)
        .join(id)
        .join("session.json")
}

/// One app to open again: the line Hyprland runs, and where its window goes
#[derive(Debug, PartialEq)]
pub struct Launch {
    pub command: String,
    pub workspace: i64,
    /// Floating: x, y, width, height
    pub place: Option<[i64; 4]>,
}

fn quote(word: &str) -> String {
    if !word.is_empty()
        && word
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || "-_./=:@+,".contains(c))
    {
        word.to_string()
    } else {
        format!("'{}'", word.replace('\'', r"'\''"))
    }
}

fn lua_string(text: &str) -> String {
    format!("\"{}\"", text.replace('\\', "\\\\").replace('"', "\\\""))
}

impl Launch {
    /// The dispatcher of Hyprland that starts it in its place
    pub fn dispatcher(&self) -> String {
        let mut rule = format!("workspace = \"{} silent\"", self.workspace);
        if let Some([x, y, w, h]) = self.place {
            rule.push_str(&format!(
                ", float = true, move = \"{x} {y}\", size = \"{w} {h}\""
            ));
        }
        format!(
            "hl.dsp.exec_cmd({}, {{ {rule} }})",
            lua_string(&self.command)
        )
    }
}

/// Classes of the distro's own windows, which its shell and keys open
fn own(class: &str) -> bool {
    class.is_empty()
        || class.starts_with("org.quickshell")
        || class.starts_with("strix.")
        || class.starts_with("xdg-desktop-portal")
        || class == "com.gabm.satty"
}

/// The desktop entry whose window has this class: by StartupWMClass, or by its name
fn entry_for(class: &str, entries: &[(String, String)]) -> Option<String> {
    let lower = class.to_lowercase();
    entries
        .iter()
        .find(|(_, wm)| wm.to_lowercase() == lower)
        .or_else(|| {
            entries.iter().find(|(id, _)| {
                let stem = id.trim_end_matches(".desktop").to_lowercase();
                stem == lower || stem.rsplit('.').next() == Some(lower.as_str())
            })
        })
        .map(|(id, _)| id.clone())
}

/// Every desktop entry that may be started: its id and the window class it names
fn entries() -> Vec<(String, String)> {
    let mut found = Vec::new();
    for dir in Places::from_env().data {
        let Ok(list) = fs::read_dir(dir.join("applications")) else {
            continue;
        };
        for entry in list.flatten() {
            let name = entry.file_name().to_string_lossy().into_owned();
            if !name.ends_with(".desktop") || found.iter().any(|(id, _)| *id == name) {
                continue;
            }
            let Ok(text) = fs::read_to_string(entry.path()) else {
                continue;
            };
            if entry_value(&text, "Type") != Some("Application")
                || entry_value(&text, "Hidden") == Some("true")
            {
                continue;
            }
            let wm = entry_value(&text, "StartupWMClass").unwrap_or_default();
            found.push((name, wm.to_string()));
        }
    }
    found
}

/// The command line of a process, the program by its name where the PATH has it: a path in the
/// store is gone after the next update
fn command_line(pid: i64) -> Option<Vec<String>> {
    let raw = fs::read(format!("/proc/{pid}/cmdline")).ok()?;
    let mut words: Vec<String> = raw
        .split(|b| *b == 0)
        .filter(|w| !w.is_empty())
        .map(|w| String::from_utf8_lossy(w).into_owned())
        .collect();
    let first = words.first()?.clone();
    let name = Path::new(&first)
        .file_name()?
        .to_string_lossy()
        .into_owned();
    let name = name
        .trim_start_matches('.')
        .trim_end_matches("-wrapped")
        .to_string();
    let on_path = std::env::var_os("PATH")
        .is_some_and(|path| std::env::split_paths(&path).any(|dir| dir.join(&name).exists()));
    if first.starts_with("/nix/store/") {
        if !on_path {
            return None;
        }
        words[0] = name;
    }
    Some(words)
}

/// The folders the shells of a terminal process are in, in the order they started
fn shell_folders(pid: i64) -> Vec<String> {
    let children =
        fs::read_to_string(format!("/proc/{pid}/task/{pid}/children")).unwrap_or_default();
    children
        .split_whitespace()
        .filter_map(|child| fs::read_link(format!("/proc/{child}/cwd")).ok())
        .map(|dir| dir.to_string_lossy().into_owned())
        .collect()
}

/// What to open again, from the clients Hyprland lists. `entries`: the desktop entries, `line`
/// and `folders` read a process (passed in for the tests).
pub fn plan(
    clients: &Value,
    entries: &[(String, String)],
    line: &dyn Fn(i64) -> Option<Vec<String>>,
    folders: &dyn Fn(i64) -> Vec<String>,
) -> Vec<Launch> {
    let mut launches = Vec::new();
    let mut started: Vec<i64> = Vec::new();
    let mut terminals: Vec<(i64, usize)> = Vec::new();
    let list = clients.as_array().map_or(&[][..], Vec::as_slice);
    for client in list {
        let class = client["class"].as_str().unwrap_or_default();
        let workspace = client["workspace"]["id"].as_i64().unwrap_or(-1);
        let pid = client["pid"].as_i64().unwrap_or(-1);
        if own(class) || workspace < 1 || pid < 1 || client["mapped"] == false {
            continue;
        }
        let place = (client["floating"] == true).then(|| {
            let n = |v: &Value, i: usize| v[i].as_i64().unwrap_or_default();
            [
                n(&client["at"], 0),
                n(&client["at"], 1),
                n(&client["size"], 0),
                n(&client["size"], 1),
            ]
        });
        if class == TERMINAL {
            // One window for each, in the folder of the next shell of that process
            let seen = terminals.iter().filter(|(p, _)| *p == pid).count();
            terminals.push((pid, seen));
            let dir = folders(pid)
                .get(seen)
                .cloned()
                .unwrap_or_else(|| home().to_string_lossy().into_owned());
            launches.push(Launch {
                command: format!("uwsm app -- ghostty --working-directory={}", quote(&dir)),
                workspace,
                place,
            });
            continue;
        }
        if started.contains(&pid) {
            continue;
        }
        started.push(pid);
        let command = match entry_for(class, entries) {
            Some(id) => format!("uwsm app -- {}", quote(&id)),
            None => match line(pid) {
                Some(words) => {
                    let words: Vec<String> = words.iter().map(|w| quote(w)).collect();
                    format!("uwsm app -- {}", words.join(" "))
                }
                None => continue,
            },
        };
        launches.push(Launch {
            command,
            workspace,
            place,
        });
    }
    launches
}

fn write(file: &Path, launches: &[Launch]) -> Result<(), String> {
    let list: Vec<Value> = launches
        .iter()
        .map(|l| json!({ "command": l.command, "workspace": l.workspace, "place": l.place }))
        .collect();
    if let Some(dir) = file.parent() {
        fs::create_dir_all(dir).map_err(|e| e.to_string())?;
    }
    let new = file.with_extension("new");
    fs::write(&new, format!("{:#}\n", Value::Array(list)))
        .and_then(|()| fs::rename(&new, file))
        .map_err(|e| format!("{}: {e}", file.display()))
}

fn read_back(file: &Path) -> Vec<Launch> {
    let text = fs::read_to_string(file).unwrap_or_default();
    let list: Value = serde_json::from_str(&text).unwrap_or_default();
    list.as_array()
        .map_or(&[][..], Vec::as_slice)
        .iter()
        .filter_map(|l| {
            let place = l["place"].as_array().and_then(|p| {
                let v: Vec<i64> = p.iter().filter_map(Value::as_i64).collect();
                <[i64; 4]>::try_from(v).ok()
            });
            Some(Launch {
                command: l["command"].as_str()?.to_string(),
                workspace: l["workspace"].as_i64()?,
                place,
            })
        })
        .collect()
}

fn save(file: &Path) {
    let Some(clients) =
        read("hyprctl", &["-j", "clients"]).and_then(|t| serde_json::from_str(&t).ok())
    else {
        return;
    };
    let launches = plan(&clients, &entries(), &command_line, &shell_folders);
    if let Err(e) = write(file, &launches) {
        eprintln!("cannot keep the session: {e}");
    }
}

/// The socket Hyprland tells its events on: of the session's instance, else the newest one
fn events() -> Option<UnixStream> {
    let all = runtime_dir().join("hypr");
    let socket = |dir: &Path| dir.join(".socket2.sock");
    let dir = std::env::var("HYPRLAND_INSTANCE_SIGNATURE")
        .ok()
        .map(|instance| all.join(instance))
        .filter(|dir| socket(dir).exists())
        .or_else(|| {
            fs::read_dir(&all)
                .ok()?
                .flatten()
                .map(|entry| entry.path())
                .filter(|dir| socket(dir).exists())
                .max_by_key(|dir| fs::metadata(dir).and_then(|m| m.modified()).ok())
        })?;
    UnixStream::connect(socket(&dir)).ok()
}

fn watch(file: &Path) -> Result<ExitCode, String> {
    let stream = events().ok_or("Hyprland's events cannot be reached")?;
    let mut reader = BufReader::new(stream);
    let mut changed: Option<Instant> = None;
    let mut line = String::new();
    loop {
        // Blocks until something happens; while a change waits to be written, only until then
        let wait = changed.map(|at| {
            SETTLE
                .saturating_sub(at.elapsed())
                .max(Duration::from_millis(50))
        });
        reader
            .get_ref()
            .set_read_timeout(wait)
            .map_err(|e| e.to_string())?;
        line.clear();
        match reader.read_line(&mut line) {
            Ok(0) => return Ok(ExitCode::SUCCESS),
            Ok(_) => {
                let event = line.split(">>").next().unwrap_or_default();
                if matches!(
                    event,
                    "openwindow" | "closewindow" | "movewindowv2" | "changefloatingmode"
                ) {
                    changed = Some(Instant::now());
                }
            }
            Err(e) if matches!(e.kind(), ErrorKind::WouldBlock | ErrorKind::TimedOut) => {}
            Err(e) => return Err(e.to_string()),
        }
        if changed.is_some_and(|at| at.elapsed() >= SETTLE) {
            save(file);
            changed = None;
        }
    }
}

/// Settings › Power, "Open the apps of the last session"
fn wanted(id: &str) -> bool {
    let file = config_home().join(id).join("desktop.json");
    let text = fs::read_to_string(file).unwrap_or_default();
    serde_json::from_str::<Value>(&text).map_or(true, |v| v["restore"] != false)
}

fn restore(id: &str, file: &Path, start: bool) -> Result<ExitCode, String> {
    let launches = read_back(file);
    if !start {
        for launch in &launches {
            println!("{}  {}", launch.workspace, launch.command);
        }
        return Ok(ExitCode::SUCCESS);
    }
    if !wanted(id) {
        return Ok(ExitCode::SUCCESS);
    }
    for launch in launches {
        let answer = read("hyprctl", &["dispatch", &launch.dispatcher()]).unwrap_or_default();
        if answer.trim() != "ok" {
            eprintln!(
                "could not open again: {} ({})",
                launch.command,
                answer.trim()
            );
        }
    }
    Ok(ExitCode::SUCCESS)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn clients() -> Value {
        json!([
            { "class": "zen", "pid": 10, "workspace": { "id": 2 }, "mapped": true, "floating": false },
            { "class": "zen", "pid": 10, "workspace": { "id": 3 }, "mapped": true, "floating": false },
            { "class": TERMINAL, "pid": 20, "workspace": { "id": 2 }, "mapped": true, "floating": false },
            { "class": TERMINAL, "pid": 20, "workspace": { "id": 4 }, "mapped": true, "floating": true,
              "at": [100, 200], "size": [800, 600] },
            { "class": "org.quickshell", "pid": 30, "workspace": { "id": 2 }, "mapped": true },
            { "class": "obscure", "pid": 40, "workspace": { "id": 5 }, "mapped": true, "floating": false },
            { "class": "gone", "pid": 50, "workspace": { "id": 5 }, "mapped": true, "floating": false },
            { "class": "hidden", "pid": 60, "workspace": { "id": -98 }, "mapped": true }
        ])
    }

    #[test]
    fn plans_each_app_once_and_each_terminal_in_its_folder() {
        let entries = vec![("zen-beta.desktop".to_string(), "zen".to_string())];
        let line =
            |pid: i64| (pid == 40).then(|| vec!["obscure".to_string(), "--file=a b".to_string()]);
        let folders = |_| vec!["/home/a/src".to_string(), "/home/a/Documents".to_string()];
        let plan = plan(&clients(), &entries, &line, &folders);
        let commands: Vec<&str> = plan.iter().map(|l| l.command.as_str()).collect();
        assert_eq!(
            commands,
            [
                "uwsm app -- zen-beta.desktop",
                "uwsm app -- ghostty --working-directory=/home/a/src",
                "uwsm app -- ghostty --working-directory=/home/a/Documents",
                "uwsm app -- obscure '--file=a b'",
            ]
        );
        assert_eq!(plan[0].workspace, 2);
        assert_eq!(plan[2].place, Some([100, 200, 800, 600]));
    }

    #[test]
    fn the_dispatcher_puts_it_on_its_workspace() {
        let launch = Launch {
            command: "uwsm app -- \"x\"".into(),
            workspace: 3,
            place: Some([1, 2, 3, 4]),
        };
        assert_eq!(
            launch.dispatcher(),
            r#"hl.dsp.exec_cmd("uwsm app -- \"x\"", { workspace = "3 silent", float = true, move = "1 2", size = "3 4" })"#
        );
    }

    #[test]
    fn an_entry_is_found_by_its_class_or_its_name() {
        let entries = vec![
            ("org.gnome.Nautilus.desktop".to_string(), String::new()),
            ("mpv.desktop".to_string(), "mpv".to_string()),
        ];
        assert_eq!(
            entry_for("org.gnome.Nautilus", &entries).as_deref(),
            Some("org.gnome.Nautilus.desktop")
        );
        assert_eq!(
            entry_for("nautilus", &entries).as_deref(),
            Some("org.gnome.Nautilus.desktop")
        );
        assert_eq!(entry_for("MPV", &entries).as_deref(), Some("mpv.desktop"));
        assert!(entry_for("other", &entries).is_none());
    }

    #[test]
    fn what_is_written_is_read_back() {
        let file = std::env::temp_dir().join(format!("desk-session-{}.json", std::process::id()));
        let launches = vec![Launch {
            command: "uwsm app -- mpv.desktop".into(),
            workspace: 2,
            place: None,
        }];
        write(&file, &launches).unwrap();
        assert_eq!(read_back(&file), launches);
        fs::remove_file(&file).unwrap();
    }
}
