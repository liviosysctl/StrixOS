//! A desktop for the tests of the service: the real program as a trial (src/service/trial.rs) with
//! folders of its own, a compositor that only answers, and stand-ins for every tool it starts.
//! Nothing else is on its PATH, and whatever would change the machine goes to the stand-in
//! `hand`: nothing here can turn off, lock or change the machine the tests run on.

use std::io::{BufRead, BufReader, Read, Write};
use std::net::{Ipv4Addr, SocketAddr, UdpSocket};
use std::os::unix::fs::PermissionsExt;
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use link::{Brand, Endpoint, Event, Fingerprint, Hello, Identity, Invite, Kind, Message, Session};
use serde_json::{Value, json};
use tempfile::TempDir;

/// Every tool writes down what it was called with; some have something to say, `say FILE` what the
/// test wrote into that file.
const TOOLS: [(&str, &str); 15] = [
    ("wl-paste", "exit 1"),
    (
        "wl-copy",
        "while IFS= read -r line || [ -n \"$line\" ]; do echo \"copied $line\" >> \"$LOG\"; done",
    ),
    ("cliphist", "printf '7\\ta copied secret\\n'"),
    ("fd", "echo Documents/plan.pdf"),
    ("xdg-open", ""),
    ("systemctl", "[ -e \"$DESK/broken\" ] && exit 1; say units"),
    ("systemd-inhibit", "say inhibitors"),
    (
        "loginctl",
        "case $1 in list-sessions) say sessions ;; *) say logins ;; esac",
    ),
    ("notify-send", ""),
    ("strix-idle", "echo off"),
    (
        "playerctl",
        "[ -s \"$DESK/players\" ] && [ \"$1\" != --follow ] && { say players; exit; }; echo 'No players found' >&2; exit 1",
    ),
    ("wpctl", "echo 'Volume: 0.40'"),
    ("uwsm", ""),
    ("pw-cat", "exit 1"),
    ("tesseract", "echo 'the text of a photo'"),
];

/// No unit of the backup runs.
pub const IDLE: &str = "ActiveState=inactive\n\nActiveState=inactive\n";

pub struct Desk {
    dir: TempDir,
    service: Child,
    port: u16,
    /// What the compositor says when it is asked whether it is locked.
    pub compositor_locked: Arc<AtomicBool>,
    /// A window with something unsaved: it stays open when it is asked to close.
    pub unsaved: Arc<AtomicBool>,
    /// What the compositor says instead when it is asked for its windows, byte by byte.
    pub windows: Arc<Mutex<Option<Vec<u8>>>>,
    asked: Arc<Mutex<Vec<String>>>,
    /// The connection the shell holds as long as it runs, and what it last said about the person
    /// at the desktop; it says that again when it is asked.
    shell: Mutex<UnixStream>,
    present: Arc<Mutex<String>>,
}

pub struct Phone {
    pub session: Arc<Session>,
    pub heard: Arc<Mutex<Vec<Message>>>,
    pub files: Arc<Mutex<Vec<String>>>,
    _endpoint: Endpoint,
}

pub fn wait<T>(what: &str, mut look: impl FnMut() -> Option<T>) -> T {
    let start = Instant::now();
    loop {
        if let Some(found) = look() {
            return found;
        }
        assert!(
            start.elapsed() < Duration::from_secs(15),
            "waited in vain for {what}"
        );
        std::thread::sleep(Duration::from_millis(20));
    }
}

fn free_port() -> u16 {
    let socket = UdpSocket::bind((Ipv4Addr::LOCALHOST, 0)).unwrap();
    socket.local_addr().unwrap().port()
}

fn tools(dir: &Path) {
    std::fs::create_dir_all(dir).unwrap();
    for (name, does) in TOOLS {
        let path = dir.join(name);
        script(&path, name, does);
    }
}

fn script(path: &Path, name: &str, does: &str) {
    let say = "say() { while IFS= read -r line; do echo \"$line\"; done < \"$DESK/$1\"; }";
    let text = format!("#!/bin/sh\n{say}\necho \"{name} $*\" >> \"$LOG\"\n{does}\n");
    std::fs::write(path, text).unwrap();
    std::fs::set_permissions(path, std::fs::Permissions::from_mode(0o755)).unwrap();
}

/// A compositor without a screen: one window, one desk, and whether it is locked.
fn compositor(
    dir: &Path,
    locked: Arc<AtomicBool>,
    unsaved: Arc<AtomicBool>,
    windows: Arc<Mutex<Option<Vec<u8>>>>,
    asked: Arc<Mutex<Vec<String>>>,
) {
    std::fs::create_dir_all(dir).unwrap();
    let events = UnixListener::bind(dir.join(".socket2.sock")).unwrap();
    std::thread::spawn(move || {
        let mut open = Vec::new();
        while let Ok((stream, _)) = events.accept() {
            open.push(stream);
        }
    });
    let requests = UnixListener::bind(dir.join(".socket.sock")).unwrap();
    std::thread::spawn(move || {
        let mut closed = false;
        while let Ok((mut stream, _)) = requests.accept() {
            let mut buffer = [0u8; 4096];
            let n = stream.read(&mut buffer).unwrap_or(0);
            let request = String::from_utf8_lossy(&buffer[..n]).into_owned();
            let window = json!({ "address": "0xaa", "workspace": { "id": 1 }, "class": "notes", "title": "A private title", "mapped": true });
            let answer = match request.as_str() {
                "j/locked" => json!({ "locked": locked.load(Ordering::SeqCst) }).to_string(),
                "j/workspaces" => json!([{ "id": 1 }]).to_string(),
                "j/activeworkspace" => json!({ "id": 1 }).to_string(),
                "j/clients" if closed => "[]".into(),
                "j/clients" => json!([window]).to_string(),
                "j/activewindow" => window.to_string(),
                close if close.contains("window.close") => {
                    closed = !unsaved.load(Ordering::SeqCst);
                    "ok".into()
                }
                _ => "ok".into(),
            };
            let instead = windows.lock().unwrap().clone();
            let instead = instead.filter(|_| request == "j/clients");
            asked.lock().unwrap().push(request);
            let _ = stream.write_all(&instead.unwrap_or(answer.into_bytes()));
        }
    });
}

/// The shell says again who is there whenever the service asks.
fn answers(mut shell: UnixStream, present: Arc<Mutex<String>>) {
    let lines = BufReader::new(shell.try_clone().unwrap()).lines();
    std::thread::spawn(move || {
        for line in lines.map_while(Result::ok) {
            let line: Value = serde_json::from_str(&line).unwrap_or_default();
            if line["event"] == "presence" {
                let _ = shell.write_all(present.lock().unwrap().as_bytes());
            }
        }
    });
}

impl Desk {
    pub fn new() -> Self {
        let dir = tempfile::tempdir().unwrap();
        let at = |name: &str| dir.path().join(name);
        tools(&at("bin"));
        std::fs::create_dir_all(at("home/Documents")).unwrap();
        std::fs::write(at("home/Documents/plan.pdf"), b"%PDF a plan").unwrap();
        let compositor_locked = Arc::new(AtomicBool::new(false));
        let unsaved = Arc::new(AtomicBool::new(false));
        let windows = Arc::new(Mutex::new(None));
        let asked = Arc::new(Mutex::new(Vec::new()));
        compositor(
            &at("run/hypr/test"),
            compositor_locked.clone(),
            unsaved.clone(),
            windows.clone(),
            asked.clone(),
        );
        for name in ["inhibitors", "sessions", "logins", "players"] {
            std::fs::write(at(name), "").unwrap();
        }
        std::fs::write(at("units"), IDLE).unwrap();
        // no process runs in a terminal
        std::fs::create_dir(at("proc")).unwrap();
        script(&at("hand"), "hand", "");
        let port = free_port();
        let service = Command::new(env!("CARGO_BIN_EXE_link"))
            .args(["serve", "--trial", &port.to_string()])
            .arg(dir.path())
            .env_clear()
            .env("TZ", "UTC0")
            .env("DESK", dir.path())
            .env("LINK_ID", "strix")
            .env("LOG", at("log"))
            .env("PATH", at("bin"))
            .env("HOME", at("home"))
            .env("XDG_RUNTIME_DIR", at("run"))
            .env("XDG_STATE_HOME", at("state"))
            .env("XDG_DATA_HOME", at("data"))
            .env("XDG_CONFIG_HOME", at("config"))
            .env("HYPRLAND_INSTANCE_SIGNATURE", "test")
            // nobody answers there: a real bus of the machine is out of reach
            .env("DBUS_SYSTEM_BUS_ADDRESS", "unix:path=/nonexistent")
            .env("DBUS_SESSION_BUS_ADDRESS", "unix:path=/nonexistent")
            .stdin(Stdio::null())
            .spawn()
            .unwrap();
        let shell = wait("the socket of the service", || {
            UnixStream::connect(at("run/strix/link.sock")).ok()
        });
        let present = Arc::new(Mutex::new(String::new()));
        answers(shell.try_clone().unwrap(), present.clone());
        Self {
            dir,
            service,
            port,
            compositor_locked,
            unsaved,
            windows,
            asked,
            shell: Mutex::new(shell),
            present,
        }
    }

    pub fn path(&self, name: &str) -> PathBuf {
        self.dir.path().join(name)
    }

    pub fn socket(&self) -> PathBuf {
        self.path("run/strix/link.sock")
    }

    /// What the phones know this desktop by.
    pub fn fingerprint(&self) -> Fingerprint {
        let identity = Identity::load_or_create(&self.path("state/strix/link/identity.json"));
        identity.unwrap().fingerprint()
    }

    /// A file of the desktop: what a stand-in says (`units`), or one of the machine (`var/lib/...`).
    pub fn write(&self, name: &str, text: &str) {
        let path = self.dir.path().join(name);
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        std::fs::write(path, text).unwrap();
    }

    /// What `hand`, which stands in for everything that changes the machine, does from now on.
    pub fn hand(&self, does: &str) {
        script(&self.dir.path().join("hand"), "hand", does);
    }

    /// One call of the shell.
    pub fn call(&self, method: &str, params: Value) -> Result<Value, String> {
        let mut stream = UnixStream::connect(self.socket()).unwrap();
        stream
            .set_read_timeout(Some(Duration::from_secs(10)))
            .unwrap();
        writeln!(
            stream,
            "{}",
            json!({ "id": 1, "method": method, "params": params })
        )
        .unwrap();
        for line in BufReader::new(stream).lines() {
            let answer: Value = serde_json::from_str(&line.unwrap()).unwrap();
            if answer["id"] == 1 {
                return match answer["error"].as_str() {
                    Some(error) => Err(error.to_owned()),
                    None => Ok(answer["result"].clone()),
                };
            }
        }
        panic!("the service closed the connection");
    }

    /// What the shell says when the lock screen comes up or goes.
    pub fn locks(&self, locked: bool) {
        self.compositor_locked.store(locked, Ordering::SeqCst);
        self.present(locked, &[0]);
    }

    /// The shell says how long nobody was there, as it does: several steps in a row, without
    /// waiting for an answer.
    pub fn present(&self, locked: bool, unused: &[u32]) {
        let line = |unused: &u32| {
            let params = json!({ "locked": locked, "unused": unused });
            format!("{}\n", json!({ "method": "presence", "params": params }))
        };
        let lines: String = unused.iter().map(line).collect();
        *self.present.lock().unwrap() = unused.last().map(line).unwrap_or_default();
        let mut shell = self.shell.lock().unwrap();
        shell.write_all(lines.as_bytes()).unwrap();
    }

    /// The shell hangs: its connection stays, and it says nothing any more.
    pub fn shell_hangs(&self) {
        self.present.lock().unwrap().clear();
    }

    /// The lines the stand-ins wrote down.
    pub fn log(&self) -> String {
        std::fs::read_to_string(self.dir.path().join("log")).unwrap_or_default()
    }

    /// What the compositor was asked to do.
    pub fn dispatched(&self) -> Vec<String> {
        let asked = self.asked.lock().unwrap();
        asked
            .iter()
            .filter(|r| r.starts_with("dispatch"))
            .cloned()
            .collect()
    }

    /// Pairs a phone that names these features, and keeps what it hears.
    pub async fn phone(&self, features: &[&str]) -> Phone {
        let uri = self.call("pair.start", Value::Null).unwrap();
        let brand = Brand::new("strix");
        let invite = Invite::parse(uri["uri"].as_str().unwrap(), &brand).unwrap();
        let endpoint = Endpoint::client(Identity::generate().unwrap(), brand).unwrap();
        let addr = SocketAddr::from((Ipv4Addr::LOCALHOST, self.port));
        let conn = endpoint.connect(addr, invite.fingerprint).await.unwrap();
        let hello = Hello {
            name: "Test phone".into(),
            kind: Kind::Phone,
            version: "test".into(),
            protocol: link::PROTOCOL,
            pair: Some(invite.token),
            wake: None,
            addresses: Vec::new(),
            features: features.iter().map(|f| (*f).to_owned()).collect(),
        };
        let (session, mut events) = link::open(conn, invite.fingerprint, hello).await.unwrap();
        // the code is used up: another phone gets a new one
        wait("the end of the pairing", || {
            let status = self.call("status", Value::Null).unwrap();
            status["pairing"].is_null().then_some(())
        });
        let heard = Arc::new(Mutex::new(Vec::new()));
        let files = Arc::new(Mutex::new(Vec::new()));
        let (messages, names) = (heard.clone(), files.clone());
        tokio::spawn(async move {
            while let Ok(event) = events.next().await {
                match event {
                    Event::Message(message) => messages.lock().unwrap().push(message),
                    Event::File(file) => names.lock().unwrap().push(file.header.name.clone()),
                    Event::Sound(sound) => sound.stop(),
                }
            }
        });
        Phone {
            session: Arc::new(session),
            heard,
            files,
            _endpoint: endpoint,
        }
    }
}

impl Drop for Desk {
    fn drop(&mut self) {
        let _ = self.service.kill();
        let _ = self.service.wait();
    }
}

impl Phone {
    pub async fn says(&self, message: Message) {
        self.session.send(&message).await.unwrap();
    }

    /// The first message `look` finds something in, among all it heard since it is there.
    pub fn hears<T>(&self, what: &str, mut look: impl FnMut(&Message) -> Option<T>) -> T {
        wait(what, || {
            self.heard.lock().unwrap().iter().find_map(&mut look)
        })
    }

    pub fn forgets(&self) {
        self.heard.lock().unwrap().clear();
    }
}
