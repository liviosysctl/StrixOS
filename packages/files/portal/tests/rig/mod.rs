//! A session bus of its own for each test, on which the service is started by the bus itself, from
//! the files in data/. Nothing of the desktop's session is in its environment.

// Each file of tests uses its own part of this
#![allow(dead_code)]

use std::collections::BTreeMap;
use std::ffi::OsString;
use std::fs::{self, File};
use std::io::{BufRead, BufReader};
use std::os::unix::fs::{PermissionsExt, symlink};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::thread;
use std::time::{Duration, Instant};

use dbus::Message;
use dbus::arg::{AppendAll, Dict, Get, Iter, PropMap, RefArg, Variant, cast};
use dbus::channel::Channel;
use dbus::message::MessageType;
use serde_json::Value;

pub const BACKEND: &str = "org.freedesktop.impl.portal.desktop.strix";
pub const DESKTOP: &str = "/org/freedesktop/portal/desktop";
pub const MANAGER: &str = "org.freedesktop.FileManager1";
pub const GTK: &str = "org.freedesktop.impl.portal.desktop.gtk";
pub const NOTIFICATIONS: &str = "org.freedesktop.Notifications";
const CHOOSER: &str = "org.freedesktop.impl.portal.FileChooser";
const FOLDERS: &str = "/org/freedesktop/FileManager1";
const BUS: &str = "org.freedesktop.DBus";

const PROGRAM: &str = env!("CARGO_BIN_EXE_strix-files-portal");
const WINDOW: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/tests/window.sh");
/// Longer than a window may take to come up
const LONG: Duration = Duration::from_secs(20);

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

    /// The window is the real command `strix-files`, and this script the `qs` it starts
    pub fn real(name: &str, qs: &str) -> Rig {
        let command = place(name).join("strix-files");
        let rig = Rig::with(name, "", command.to_str().unwrap());
        symlink(PROGRAM, command).unwrap();
        let file = rig.dir.join("bin/qs");
        fs::write(&file, format!("#!/bin/sh\n{qs}\n")).unwrap();
        fs::set_permissions(file, fs::Permissions::from_mode(0o755)).unwrap();
        rig
    }

    pub fn with(name: &str, act: &str, window: &str) -> Rig {
        let dir = place(name);
        for folder in ["run", "services", "bin"] {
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
            .envs(environment(&dir))
            .env("FILES_COMMAND", window)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(File::create(dir.join("log")).unwrap())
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

    /// A program the service calls by this name, in place of the real one
    pub fn stand_in(&self, name: &str) -> Caller {
        let mut caller = self.caller();
        let call = caller.send(BUS, "/", BUS, "RequestName", (name, 4u32));
        assert_eq!(caller.reply(call).unwrap().get1(), Some(1u32));
        caller
    }

    /// `strix-files` as a person starts it, on this bus
    pub fn command(&self) -> Command {
        let mut command = Command::new(self.dir.join("strix-files"));
        command
            .env_clear()
            .envs(environment(&self.dir))
            .env("DBUS_SESSION_BUS_ADDRESS", &self.address)
            .stderr(Stdio::piped());
        command
    }

    /// What the service and its windows have said, line by line
    pub fn log(&self) -> Vec<String> {
        let log = fs::read_to_string(self.dir.join("log")).unwrap();
        // The bus of the test speaks there too
        let ours = log.lines().filter(|line| !line.starts_with("dbus-daemon["));
        ours.map(str::to_owned).collect()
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
        let all = fs::read_dir(self.dir.join("run")).unwrap();
        all.filter(|e| e.as_ref().unwrap().file_name() != "hypr")
            .count()
    }
}

impl Drop for Rig {
    fn drop(&mut self) {
        drop(self.session.stdin.take());
        let _ = self.session.wait();
        if thread::panicking() {
            eprintln!("{}", self.log().join("\n"));
        }
        let _ = fs::remove_dir_all(&self.dir);
    }
}

fn place(name: &str) -> PathBuf {
    std::env::temp_dir().join(format!("files-portal-{name}-{}", std::process::id()))
}

/// What a program of the rig has around it, with bin/ of the rig before everything else
fn environment(dir: &Path) -> [(&'static str, OsString); 5] {
    let mut path = dir.join("bin").into_os_string();
    path.push(":");
    path.push(std::env::var_os("PATH").unwrap());
    [
        ("PATH", path),
        ("XDG_RUNTIME_DIR", dir.join("run").into()),
        ("HYPRLAND_INSTANCE_SIGNATURE", "rig".into()),
        ("FILES_WINDOW", "/nowhere/Files.qml".into()),
        ("RIG", dir.into()),
    ]
}

/// A program on the bus
pub struct Caller {
    bus: Channel,
    /// Answers that came while waiting for another one
    early: Vec<Message>,
}

/// What the portal gets: a number and the results
pub struct Outcome(pub Message);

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
        self.bus.send(question(method, title, options)).unwrap()
    }

    /// Waits for the next call of this method, as the program that stands in for another one
    pub fn called(&mut self, method: &str) -> Message {
        let this = |m: &Message| m.member().is_some_and(|name| &*name == method);
        self.wait_for(|m| m.msg_type() == MessageType::MethodCall && this(m))
    }

    /// True when nobody calls for a while
    pub fn quiet(&mut self) -> bool {
        let end = Instant::now() + Duration::from_millis(400);
        while Instant::now() < end {
            let step = Duration::from_millis(50);
            self.early
                .extend(self.bus.blocking_pop_message(step).unwrap());
        }
        let call = |m: &Message| m.msg_type() == MessageType::MethodCall;
        !self.early.iter().any(call)
    }

    /// Sends a message that is made already
    pub fn say(&self, message: Message) -> u32 {
        self.bus.send(message).unwrap()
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
        let mut reply = self.wait_for(|m| m.get_reply_serial() == Some(call));
        match reply.as_result().map(|_| ()) {
            Ok(()) => Ok(reply),
            Err(error) => Err(error.name().unwrap().to_owned()),
        }
    }

    /// The first message of this kind that is not taken yet
    fn wait_for(&mut self, kind: impl Fn(&Message) -> bool) -> Message {
        let end = Instant::now() + LONG;
        loop {
            if let Some(at) = self.early.iter().position(&kind) {
                return self.early.remove(at);
            }
            assert!(Instant::now() < end, "nothing came");
            let step = Duration::from_millis(100);
            self.early
                .extend(self.bus.blocking_pop_message(step).unwrap());
        }
    }
}

/// A question as the portal asks it
pub fn question(method: &str, title: &str, options: Vec<(&str, Box<dyn RefArg>)>) -> Message {
    let options: PropMap = options
        .into_iter()
        .map(|(key, value)| (key.to_owned(), Variant(value)))
        .collect();
    let handle = dbus::Path::from(handle(title));
    let arguments = (handle, "org.example.App", "wayland:x", title, options);
    Message::call_with_args(BACKEND, DESKTOP, CHOOSER, method, arguments)
}

/// All that is in a message, to be compared: the options have no order
pub fn content(message: &Message) -> Vec<String> {
    let text = |part: Box<dyn RefArg>| match cast::<PropMap>(&part) {
        Some(options) => format!("{:?}", options.iter().collect::<BTreeMap<_, _>>()),
        None => format!("{part:?}"),
    };
    message.iter_init().map(text).collect()
}

pub fn handle(title: &str) -> String {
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
