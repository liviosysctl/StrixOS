//! The real program against the stand-in, with a home, a runtime folder and a desktop of its own:
//! `hyprctl` and `grim` are small scripts that tell of two made-up windows, so nothing here
//! touches the session the test is run from.

use serde_json::{Value, json};
use std::{
    env, fs,
    io::{BufRead, BufReader, Write},
    os::unix::{fs::PermissionsExt, fs::symlink, net::UnixStream},
    path::PathBuf,
    process::{Child, Command, Stdio},
    thread,
    time::{Duration, Instant},
};

/// A tiled browser and a terminal beside it, on one screen
const HYPRCTL: &str = r#"#!/bin/sh
case "$*" in
"-j locked") cat "$HOME/locked" 2>/dev/null || echo '{"locked": false}' ;;
"-j clients") echo '[
  {"address":"0xa1","mapped":true,"hidden":false,"visible":true,"at":[0,40],"size":[960,1040],"workspace":{"id":1},"floating":false,"class":"zen","title":"A form","pid":4000001,"fullscreen":0,"focusHistoryID":1,"stableId":"1800000a"},
  {"address":"0xb2","mapped":true,"hidden":false,"visible":true,"at":[960,40],"size":[960,1040],"workspace":{"id":1},"floating":false,"class":"com.mitchellh.ghostty","title":"Terminal","pid":4000002,"fullscreen":0,"focusHistoryID":0,"stableId":"1800000b"}]' ;;
"-j monitors") echo '[{"name":"A","x":0,"y":0,"width":1920,"height":1080,"scale":1,"transform":0,"focused":true,"activeWorkspace":{"id":1}}]' ;;
"-j activewindow") echo '{"address":"0xb2"}' ;;
"-j cursorpos") echo '{"x":5,"y":5}' ;;
"-j layers") echo '{}' ;;
*) echo "$*" >> "$HOME/dispatched"; echo ok ;;
esac
"#;

/// The head of a PNG of 800 by 600, and no picture
const GRIM: &str =
    "#!/bin/sh\nprintf '\\211PNG\\r\\n\\032\\n\\0\\0\\0\\rIHDR\\0\\0\\003\\040\\0\\0\\002\\130'\n";

pub struct Desktop {
    pub dir: PathBuf,
    service: Child,
}

impl Desktop {
    /// The service, signed in at a server that may not be there yet
    pub fn new(name: &str, url: &str, signed_in: bool) -> Self {
        let dir = env::temp_dir().join(format!("assistant-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        for d in [
            "bin",
            "run",
            "config/strix",
            "state/strix/assistant",
            "Downloads",
        ] {
            fs::create_dir_all(dir.join(d)).unwrap();
        }
        for (tool, script) in [("hyprctl", HYPRCTL), ("grim", GRIM)] {
            let path = dir.join("bin").join(tool);
            fs::write(&path, script).unwrap();
            fs::set_permissions(&path, fs::Permissions::from_mode(0o755)).unwrap();
        }
        let config = format!("glados = \"{url}\"\napp = \"{url}\"\nissuer = \"{url}\"\n");
        fs::write(dir.join("config/strix/assistant.toml"), config).unwrap();
        if signed_in {
            let token =
                json!({ "access": "a", "refresh": "r", "until": u64::MAX / 2, "user": "Livio" });
            let path = dir.join("state/strix/assistant/token.json");
            fs::write(path, token.to_string()).unwrap();
        }
        symlink(env!("CARGO_BIN_EXE_assistant"), dir.join("bin/glados")).unwrap();
        let service = Self::command(&dir, env!("CARGO_BIN_EXE_assistant"))
            .arg("serve")
            .stderr(Stdio::null())
            .spawn()
            .unwrap();
        let desktop = Self { dir, service };
        until("the socket", || {
            desktop.dir.join("run/strix/assistant.sock").exists()
        });
        desktop
    }

    fn command(dir: &std::path::Path, program: impl AsRef<std::ffi::OsStr>) -> Command {
        let mut cmd = Command::new(program);
        let path = env::var("PATH").unwrap_or_default();
        cmd.env_clear()
            .env("PATH", format!("{}:{path}", dir.join("bin").display()))
            .env("HOME", dir)
            .env("XDG_RUNTIME_DIR", dir.join("run"))
            .env("XDG_CONFIG_HOME", dir.join("config"))
            .env("XDG_STATE_HOME", dir.join("state"))
            .env("XDG_CACHE_HOME", dir.join("cache"))
            .env("HYPRLAND_INSTANCE_SIGNATURE", "made-up");
        cmd
    }

    /// What `glados` writes when it is not a terminal
    pub fn glados(&self, args: &[&str], typed: &str) -> String {
        let mut cmd = Self::command(&self.dir, self.dir.join("bin/glados"));
        let cmd = cmd.args(args).stdin(Stdio::piped()).stdout(Stdio::piped());
        let mut child = cmd.stderr(Stdio::piped()).spawn().unwrap();
        child
            .stdin
            .take()
            .unwrap()
            .write_all(typed.as_bytes())
            .unwrap();
        let out = child.wait_with_output().unwrap();
        String::from_utf8_lossy(&out.stdout).into_owned() + &String::from_utf8_lossy(&out.stderr)
    }

    pub fn connect(&self) -> Client {
        let stream = UnixStream::connect(self.dir.join("run/strix/assistant.sock")).unwrap();
        stream
            .set_read_timeout(Some(Duration::from_secs(30)))
            .unwrap();
        Client {
            lines: BufReader::new(stream.try_clone().unwrap()),
            stream,
            last: 0,
            events: vec![],
        }
    }

    pub fn cursors(&self) -> Value {
        let text = fs::read_to_string(self.dir.join("run/strix/cursors.json"));
        serde_json::from_str(&text.unwrap_or_default()).unwrap_or(json!({}))
    }
}

impl Drop for Desktop {
    fn drop(&mut self) {
        let _ = self.service.kill();
        let _ = self.service.wait();
        let _ = fs::remove_dir_all(&self.dir);
    }
}

pub fn until(what: &str, ready: impl Fn() -> bool) {
    let end = Instant::now() + Duration::from_secs(20);
    while !ready() {
        assert!(Instant::now() < end, "{what} did not come");
        thread::sleep(Duration::from_millis(20));
    }
}

/// A client of the socket, as the chat window is one
pub struct Client {
    stream: UnixStream,
    lines: BufReader<UnixStream>,
    last: u64,
    /// Every event since the last `heard`, in its order
    events: Vec<(String, Value)>,
}

impl Client {
    pub fn send(&mut self, method: &str, params: Value) -> u64 {
        self.last += 1;
        let call = json!({ "id": self.last, "method": method, "params": params });
        self.stream
            .write_all(format!("{call}\n").as_bytes())
            .unwrap();
        self.last
    }

    fn next(&mut self) -> Value {
        let mut line = String::new();
        self.lines
            .read_line(&mut line)
            .expect("nothing came for 30 seconds");
        let v: Value = serde_json::from_str(&line).unwrap();
        if let Some(name) = v["event"].as_str() {
            self.events.push((name.into(), v["data"].clone()));
        }
        v
    }

    /// The next answer, whichever call it belongs to
    pub fn answer(&mut self) -> Value {
        loop {
            let v = self.next();
            if v["event"].is_null() {
                return v;
            }
        }
    }

    pub fn call(&mut self, method: &str, params: Value) -> Result<Value, String> {
        let id = self.send(method, params);
        let v = self.answer();
        assert_eq!(v["id"], id);
        v["error"]
            .as_str()
            .map_or(Ok(v["result"].clone()), |e| Err(e.into()))
    }

    /// Reads on until an event is what is looked for, and gives everything that came until then
    pub fn heard(&mut self, wanted: impl Fn(&str, &Value) -> bool) -> Vec<(String, Value)> {
        let found = |events: &[(String, Value)]| events.iter().position(|(n, d)| wanted(n, d));
        loop {
            if let Some(at) = found(&self.events) {
                return self.events.drain(..=at).collect();
            }
            self.next();
        }
    }

    /// A new talk in which this is said; gives its id
    pub fn begin(&mut self, who: &[&str], text: &str) -> String {
        let talk = self.call("talk_new", json!({ "who": who })).unwrap();
        let id = talk["id"].as_str().unwrap().to_string();
        self.call("say", json!({ "talk": id, "text": text }))
            .unwrap();
        id
    }
}
