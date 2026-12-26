//! The real program against the stand-in, with a home and a runtime folder of its own:
//! `notify-send` is a small script that writes down what it is told, so nothing here touches the
//! session the test is run from.

use serde_json::{Value, json};
use std::{
    env, fs,
    io::{BufRead, BufReader, Write},
    os::unix::{fs::PermissionsExt, net::UnixStream},
    path::PathBuf,
    process::{Child, Command, Stdio},
    thread,
    time::{Duration, Instant},
};

const NOTIFY: &str = "#!/bin/sh\necho \"$*\" >> \"$HOME/notified\"\n";

pub struct Desktop {
    dir: PathBuf,
    service: Child,
}

impl Desktop {
    /// The service, signed in or not, with the fifth message as the last one it has shown. Its
    /// file still names the staff service of older versions, which is nothing to it now
    pub fn new(name: &str, url: &str, signed_in: bool) -> Self {
        let dir = env::temp_dir().join(format!("assistant-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        for d in ["bin", "run", "config/strix", "state/strix/assistant"] {
            fs::create_dir_all(dir.join(d)).unwrap();
        }
        let notify = dir.join("bin/notify-send");
        fs::write(&notify, NOTIFY).unwrap();
        fs::set_permissions(&notify, fs::Permissions::from_mode(0o755)).unwrap();
        let config = format!("glados = \"{url}\"\napp = \"{url}\"\nissuer = \"{url}\"\n");
        fs::write(dir.join("config/strix/assistant.toml"), config).unwrap();
        let state = dir.join("state/strix/assistant");
        fs::write(state.join("last-message"), "5").unwrap();
        if signed_in {
            let token =
                json!({ "access": "a", "refresh": "r", "until": u64::MAX / 2, "user": "Livio" });
            fs::write(state.join("token.json"), token.to_string()).unwrap();
        }
        let path = env::var("PATH").unwrap_or_default();
        let service = Command::new(env!("CARGO_BIN_EXE_assistant"))
            .arg("serve")
            .env_clear()
            .env("PATH", format!("{}:{path}", dir.join("bin").display()))
            .env("HOME", &dir)
            .env("XDG_RUNTIME_DIR", dir.join("run"))
            .env("XDG_CONFIG_HOME", dir.join("config"))
            .env("XDG_STATE_HOME", dir.join("state"))
            .stderr(Stdio::null())
            .spawn()
            .unwrap();
        let desktop = Self { dir, service };
        until("the socket", || {
            desktop.dir.join("run/strix/assistant.sock").exists()
        });
        desktop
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
        }
    }

    /// What `notify-send` was told, a line for each time
    pub fn notified(&self) -> Vec<String> {
        let text = fs::read_to_string(self.dir.join("notified")).unwrap_or_default();
        text.lines().map(str::to_string).collect()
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

/// A client of the socket, as the shell is one
pub struct Client {
    stream: UnixStream,
    lines: BufReader<UnixStream>,
    last: u64,
}

impl Client {
    pub fn call(&mut self, method: &str, params: Value) -> Result<Value, String> {
        self.last += 1;
        let call = json!({ "id": self.last, "method": method, "params": params });
        self.stream
            .write_all(format!("{call}\n").as_bytes())
            .unwrap();
        let mut line = String::new();
        self.lines
            .read_line(&mut line)
            .expect("nothing came for 30 seconds");
        let v: Value = serde_json::from_str(&line).unwrap();
        assert_eq!(v["id"], self.last);
        v["error"]
            .as_str()
            .map_or(Ok(v["result"].clone()), |e| Err(e.into()))
    }
}
