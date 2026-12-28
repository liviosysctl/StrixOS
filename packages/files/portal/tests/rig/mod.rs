//! A session bus of its own for each test, on which the service is started by the bus itself, from
//! the files in data/. Nothing of the desktop's session is in its environment.

use std::fs;
use std::io::{BufRead, BufReader};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::thread;
use std::time::{Duration, Instant};

use dbus::Message;
use dbus::arg::{AppendAll, Dict, Get, Iter, PropMap, RefArg, Variant};
use dbus::channel::Channel;
use dbus::message::MessageType;
use serde_json::Value;

pub const BACKEND: &str = "org.freedesktop.impl.portal.desktop.strix";
pub const DESKTOP: &str = "/org/freedesktop/portal/desktop";
pub const MANAGER: &str = "org.freedesktop.FileManager1";
const FOLDERS: &str = "/org/freedesktop/FileManager1";
const BUS: &str = "org.freedesktop.DBus";

const PROGRAM: &str = env!("CARGO_BIN_EXE_strix-files-portal");
const WINDOW: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/tests/window.sh");
const LONG: Duration = Duration::from_secs(10);

/// The bus of one test and its folder
pub struct Rig {
    pub dir: PathBuf,
    session: Child,
    address: String,
}

impl Rig {
    /// `act` is what the window does with a question (tests/window.sh)
    pub fn new(name: &str, act: &str) -> Rig {
        Rig::with(name, act, WINDOW)
    }

    pub fn with(name: &str, act: &str, window: &str) -> Rig {
        let dir = std::env::temp_dir().join(format!("files-portal-{name}-{}", std::process::id()));
        for folder in ["run", "services"] {
            fs::create_dir_all(dir.join(folder)).unwrap();
        }
        fs::write(dir.join("act"), act).unwrap();
        for file in ["dbus-portal.service", "dbus-manager.service"] {
            let template = Path::new(env!("CARGO_MANIFEST_DIR"))
                .join("data")
                .join(file);
            let filled = fs::read_to_string(template)
                .unwrap()
                .replace("@id@", "strix")
                .replace("@program@", PROGRAM);
            assert!(!filled.contains('@'), "{filled}");
            fs::write(dir.join("services").join(file), filled).unwrap();
        }
        let place = dir.display();
        let config = format!(
            r#"<busconfig>
  <type>session</type>
  <listen>unix:path={place}/bus</listen>
  <servicedir>{place}/services</servicedir>
  <policy context="default">
    <allow send_destination="*"/>
    <allow receive_sender="*"/>
    <allow own="*"/>
  </policy>
</busconfig>"#
        );
        fs::write(dir.join("bus.conf"), config).unwrap();

        // The bus lives as long as its input: it goes with the test, however that one ends
        let mut session = Command::new("dbus-run-session")
            .arg(format!("--config-file={place}/bus.conf"))
            .args(["--", "sh", "-c", "echo $DBUS_SESSION_BUS_ADDRESS; exec cat"])
            .env_clear()
            .env("PATH", std::env::var_os("PATH").unwrap())
            .env("XDG_RUNTIME_DIR", dir.join("run"))
            .env("FILES_COMMAND", window)
            .env("RIG", &dir)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()
            .expect("dbus-run-session");
        let mut address = String::new();
        let output = session.stdout.take().unwrap();
        BufReader::new(output).read_line(&mut address).unwrap();
        let address = address.trim().to_owned();
        assert!(address.contains(&*dir.to_string_lossy()), "{address}");
        Rig {
            dir,
            session,
            address,
        }
    }

    pub fn caller(&self) -> Caller {
        let mut bus = Channel::open_private(&self.address).unwrap();
        bus.register().unwrap();
        Caller {
            bus,
            early: Vec::new(),
        }
    }

    /// The question the window got under this title
    pub fn question(&self, title: &str) -> Value {
        let file = self.dir.join(format!("question-{title}"));
        until("the question", || file.exists());
        serde_json::from_slice(&fs::read(file).unwrap()).unwrap()
    }

    /// What a file of the window says, once it is there
    pub fn said(&self, name: &str) -> String {
        let file = self.dir.join(name);
        until(name, || {
            fs::read_to_string(&file).is_ok_and(|said| said.ends_with('\n'))
        });
        fs::read_to_string(file).unwrap().trim_end().to_owned()
    }

    /// What so many windows were to show, each as its lines, sorted
    pub fn shown(&self, count: usize) -> Vec<Vec<Vec<u8>>> {
        let files = || -> Vec<PathBuf> {
            let all = fs::read_dir(&self.dir).unwrap().map(|e| e.unwrap().path());
            all.filter(|p| p.to_string_lossy().contains("/shown-"))
                .collect()
        };
        until("the windows", || files().len() == count);
        let lines = |file: &PathBuf| -> Vec<Vec<u8>> {
            let said = fs::read(file).unwrap();
            let lines = said.strip_suffix(b"\n").unwrap().split(|b| *b == b'\n');
            lines.map(<[u8]>::to_vec).collect()
        };
        let mut shown: Vec<_> = files().iter().map(lines).collect();
        shown.sort();
        shown
    }

    /// Folders of questions that are still there
    pub fn left(&self) -> usize {
        fs::read_dir(self.dir.join("run")).unwrap().count()
    }
}

impl Drop for Rig {
    fn drop(&mut self) {
        drop(self.session.stdin.take());
        let _ = self.session.wait();
        let _ = fs::remove_dir_all(&self.dir);
    }
}

/// A program on the bus
pub struct Caller {
    bus: Channel,
    /// Answers that came while waiting for another one
    early: Vec<Message>,
}

/// What the portal gets: a number and the results
pub struct Outcome(Message);

impl Outcome {
    pub fn response(&self) -> u32 {
        self.0.get1().unwrap()
    }

    pub fn uris(&self) -> Vec<String> {
        self.get("uris").unwrap_or_default()
    }

    pub fn get<T: for<'a> Get<'a>>(&self, key: &str) -> Option<T> {
        let mut parts = self.0.iter_init();
        parts.next();
        let mut results: Dict<&str, Variant<Iter>, _> = parts.get().unwrap();
        results.find(|(k, _)| *k == key)?.1.0.get()
    }
}

impl Caller {
    /// Asks a question and gives its number, without waiting. The title is also part of the
    /// object the request is closed by.
    pub fn ask(&self, method: &str, title: &str, options: Vec<(&str, Box<dyn RefArg>)>) -> u32 {
        let options: PropMap = options
            .into_iter()
            .map(|(key, value)| (key.to_owned(), Variant(value)))
            .collect();
        let interface = "org.freedesktop.impl.portal.FileChooser";
        let handle = dbus::Path::from(handle(title));
        let arguments = (handle, "org.example.App", "", title, options);
        self.send(BACKEND, DESKTOP, interface, method, arguments)
    }

    pub fn close(&mut self, title: &str) -> Result<(), String> {
        let interface = "org.freedesktop.impl.portal.Request";
        let call = self.send(BACKEND, &handle(title), interface, "Close", ());
        self.reply(call).map(|_| ())
    }

    pub fn show(&mut self, method: &str, uris: Vec<&str>, token: &str) -> Result<(), String> {
        let call = self.send(MANAGER, FOLDERS, MANAGER, method, (uris, token));
        self.reply(call).map(|_| ())
    }

    pub fn send<A: AppendAll>(
        &self,
        to: &str,
        path: &str,
        interface: &str,
        method: &str,
        arguments: A,
    ) -> u32 {
        let call = Message::call_with_args(to, path, interface, method, arguments);
        self.bus.send(call).unwrap()
    }

    /// The process behind a name
    pub fn process(&mut self, name: &str) -> u32 {
        let call = self.send(BUS, "/", BUS, "GetConnectionUnixProcessID", (name,));
        self.reply(call).unwrap().get1().unwrap()
    }

    pub fn outcome(&mut self, call: u32) -> Outcome {
        Outcome(self.reply(call).unwrap())
    }

    /// Waits for the answer to a call; an error is its name
    pub fn reply(&mut self, call: u32) -> Result<Message, String> {
        let end = Instant::now() + LONG;
        loop {
            let mine = |m: &Message| m.get_reply_serial() == Some(call);
            if let Some(at) = self.early.iter().position(mine) {
                let mut reply = self.early.swap_remove(at);
                if reply.msg_type() == MessageType::Error {
                    let error = reply.as_result().unwrap_err();
                    return Err(error.name().unwrap().to_owned());
                }
                return Ok(reply);
            }
            assert!(Instant::now() < end, "no answer");
            let step = Duration::from_millis(100);
            self.early
                .extend(self.bus.blocking_pop_message(step).unwrap());
        }
    }
}

fn handle(title: &str) -> String {
    format!("{DESKTOP}/request/1_5/{title}")
}

pub fn alive(process: &str) -> bool {
    Path::new("/proc").join(process).exists()
}

/// Waits until something is so
pub fn until(what: &str, so: impl Fn() -> bool) {
    let end = Instant::now() + LONG;
    while !so() {
        assert!(Instant::now() < end, "waited too long: {what}");
        thread::sleep(Duration::from_millis(10));
    }
}

/// A string of bytes with its closing zero, as paths come
pub fn bytes(text: &str) -> Box<dyn RefArg> {
    let mut bytes = text.as_bytes().to_vec();
    bytes.push(0);
    Box::new(bytes)
}
