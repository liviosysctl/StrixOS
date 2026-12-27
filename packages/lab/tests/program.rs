//! The service itself, started as the session does, against a homelab that stands in. Only the
//! keyring is a file here; tests/lab-vm.nix has a real one.

mod standin;

use std::io::Read;
use std::path::PathBuf;
use std::process::{Child, Command, Output, Stdio};
use std::time::{Duration, Instant};

use serde_json::{Value, json};
use standin::Homelab;
use tempfile::TempDir;

const PATIENCE: Duration = Duration::from_secs(10);

/// A desktop with folders of its own.
struct Pc {
    dir: TempDir,
    service: Option<Child>,
}

impl Pc {
    fn new(address: &str) -> Self {
        let pc = Self {
            dir: tempfile::tempdir().unwrap(),
            service: None,
        };
        std::fs::create_dir_all(pc.path("config/strix")).unwrap();
        let homelab = format!("issuer = \"{address}\"\napp = \"{address}/\"\n");
        std::fs::write(pc.path("config/strix/lab.toml"), homelab).unwrap();
        pc
    }

    fn path(&self, name: &str) -> PathBuf {
        self.dir.path().join(name)
    }

    fn command(&self, args: &[&str]) -> Command {
        let mut command = Command::new(env!("CARGO_BIN_EXE_lab"));
        command
            .args(args)
            .env("XDG_CONFIG_HOME", self.path("config"))
            .env("XDG_STATE_HOME", self.path("state"))
            .env("XDG_RUNTIME_DIR", self.path("run"));
        command
    }

    fn run(&self, args: &[&str]) -> Output {
        self.command(args).output().unwrap()
    }

    fn says(&self, args: &[&str]) -> String {
        let output = self.run(args);
        assert!(output.status.success(), "{args:?}: {output:?}");
        String::from_utf8(output.stdout).unwrap()
    }

    fn start(&mut self) {
        let log = std::fs::File::options()
            .create(true)
            .append(true)
            .open(self.path("journal"))
            .unwrap();
        let key = self.path("key");
        let child = self
            .command(&["serve", "--trial", key.to_str().unwrap()])
            .stdin(Stdio::null())
            .stdout(log.try_clone().unwrap())
            .stderr(log)
            .spawn();
        self.service = Some(child.unwrap());
        wait("the socket", || self.ask("account", Value::Null).is_ok());
    }

    fn stop(&mut self) {
        let mut service = self.service.take().unwrap();
        // SAFETY: the process is a child that was not waited for yet, so the number is its own
        unsafe { libc::kill(service.id() as i32, libc::SIGTERM) };
        assert!(service.wait().unwrap().success());
    }

    fn ask(&self, method: &str, params: Value) -> Result<Value, String> {
        link::control::ask(&self.path("run/strix/lab.sock"), method, params, PATIENCE)
    }

    fn sign_in(&self, homelab: &Homelab) {
        self.ask("account.sign_in", Value::Null).unwrap();
        wait("the code", || self.account()["code"].is_string());
        homelab.approve();
        wait("the sign-in", || self.account()["signed_in"] == true);
    }

    fn account(&self) -> Value {
        self.ask("account", Value::Null).unwrap()
    }

    fn paid_elsewhere(&self) -> Vec<Value> {
        let paid = self.ask("paid.elsewhere", Value::Null).unwrap();
        paid.as_array().unwrap().clone()
    }
}

impl Drop for Pc {
    fn drop(&mut self) {
        if let Some(mut service) = self.service.take() {
            let _ = service.kill();
            let _ = service.wait();
        }
    }
}

fn wait(what: &str, mut done: impl FnMut() -> bool) {
    let start = Instant::now();
    while !done() {
        assert!(start.elapsed() < Duration::from_secs(20), "no {what}");
        std::thread::sleep(Duration::from_millis(30));
    }
}

/// A homelab on a thread of its own, and its address.
fn homelab() -> (Homelab, String) {
    let homelab = Homelab::new();
    let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    listener.set_nonblocking(true).unwrap();
    let address = format!("http://{}", listener.local_addr().unwrap());
    let served = homelab.clone();
    std::thread::spawn(move || {
        let runtime = tokio::runtime::Runtime::new().unwrap();
        runtime.block_on(async {
            let listener = tokio::net::TcpListener::from_std(listener).unwrap();
            served.serve(listener).await;
        });
    });
    (homelab, address)
}

#[test]
fn a_bill_paid_on_the_phone_is_told_once_also_after_a_night_off() {
    let (homelab, address) = homelab();
    let mut pc = Pc::new(&address);
    std::fs::write(pc.path("key"), [7; 32]).unwrap();
    pc.start();
    assert!(pc.says(&[]).contains("Not signed in"));
    pc.sign_in(&homelab);
    let status = pc.says(&["status"]);
    assert!(status.contains("Signed in as tester."), "{status}");
    assert!(status.contains("Bike shop, CHF 120.00, due 2026-12-30"));
    // while it runs
    wait("the line", || homelab.lines() == 1);
    wait("the open bills", || {
        pc.path("state/strix/lab/seen.json").exists()
    });
    homelab.pay(1, true, Some("phone"));
    let mut told = Vec::new();
    wait("the news", || {
        told = pc.paid_elsewhere();
        !told.is_empty()
    });
    assert_eq!(
        (told.len(), &told[0]["bill"]["paid_from"]),
        (1, &json!("phone"))
    );
    // while it is off
    pc.stop();
    homelab.pay(2, true, Some("phone"));
    pc.start();
    wait("the news of the night", || {
        told = pc.paid_elsewhere();
        !told.is_empty()
    });
    assert_eq!((told.len(), &told[0]["id"]), (1, &json!(2)));
    pc.stop();
    pc.start();
    pc.ask("home", Value::Null).unwrap();
    std::thread::sleep(Duration::from_millis(600));
    assert!(pc.paid_elsewhere().is_empty(), "it was told already");
    assert!(pc.says(&[]).contains("No bill is open."));
    // paid here: no news for here; and taken back
    assert!(pc.says(&["unpaid", "2"]).contains("due 2027-01-26"));
    wait("the bill", || pc.says(&[]).contains("City utilities"));
    assert!(pc.says(&["paid", "2"]).contains("paid on the PC"));
    std::thread::sleep(Duration::from_millis(600));
    assert!(pc.paid_elsewhere().is_empty());
    assert_eq!(homelab.thefts(), 0);
}

#[test]
fn no_token_is_seen_anywhere_and_only_one_service_runs() {
    let (homelab, address) = homelab();
    let mut pc = Pc::new(&address);
    std::fs::write(pc.path("key"), [7; 32]).unwrap();
    pc.start();
    let mut watch = pc
        .command(&["watch"])
        .stdout(std::fs::File::create(pc.path("watched")).unwrap())
        .spawn()
        .unwrap();
    pc.sign_in(&homelab);
    for args in [&["status"][..], &["documents", "bills"], &["document", "1"]] {
        pc.says(args);
    }
    homelab.forget_access();
    pc.says(&["status"]);
    assert_eq!(homelab.renewals(), 1);
    homelab.break_("down");
    let down = pc.says(&["status"]);
    assert!(down.contains("Paperless does not answer right now. This is from 20"));
    homelab.mend("down");

    let second = pc.run(&["serve", "--trial", pc.path("key").to_str().unwrap()]);
    assert!(!second.status.success());
    assert!(String::from_utf8_lossy(&second.stderr).contains("runs already"));

    let _ = watch.kill();
    let _ = watch.wait();
    let process = PathBuf::from(format!("/proc/{}", pc.service.as_ref().unwrap().id()));
    // no other program of the same user gets at its memory, and no core dump keeps it: the kernel
    // then guards all of this together
    let refused = Err(std::io::ErrorKind::PermissionDenied);
    let environ = std::fs::read(process.join("environ")).map(drop);
    assert_eq!(environ.map_err(|e| e.kind()), refused);
    let files = std::fs::read_dir(process.join("fd")).map(drop);
    assert_eq!(files.map_err(|e| e.kind()), refused);
    let mut places = vec![process.join("cmdline")];
    let mut folders = vec![pc.dir.path().to_owned()];
    while let Some(folder) = folders.pop() {
        for entry in std::fs::read_dir(folder).unwrap().flatten() {
            match entry.file_type().unwrap() {
                kind if kind.is_dir() => folders.push(entry.path()),
                kind if kind.is_file() => places.push(entry.path()),
                _ => {}
            }
        }
    }
    assert!(places.iter().any(|p| p.ends_with("session.bin")));
    assert!(places.iter().any(|p| p.ends_with("watched")));
    for place in places {
        let mut text = Vec::new();
        let _ = std::fs::File::open(&place).map(|mut f| f.read_to_end(&mut text));
        let text = String::from_utf8_lossy(&text);
        assert!(!text.contains("made-up-"), "a token in {}", place.display());
    }
}

#[test]
fn a_keyring_that_opens_late_or_changed_its_key() {
    let (homelab, address) = homelab();
    let mut pc = Pc::new(&address);
    std::fs::write(pc.path("key"), [7; 32]).unwrap();
    pc.start();
    pc.sign_in(&homelab);
    pc.stop();
    // it is still closed at the start
    std::fs::rename(pc.path("key"), pc.path("away")).unwrap();
    pc.start();
    assert_eq!(pc.account()["signed_in"], true);
    let home = pc.ask("home", Value::Null).unwrap();
    assert_eq!(home["error"]["kind"], "down");
    std::fs::rename(pc.path("away"), pc.path("key")).unwrap();
    wait("the keyring", || pc.account()["user"] == "tester");
    pc.stop();
    // another key: signed out for good, and it does not go round in circles
    std::fs::write(pc.path("key"), [8; 32]).unwrap();
    pc.start();
    assert_eq!(pc.account()["reason"], "again");
    assert_eq!(pc.account()["signed_in"], false);
    assert_eq!(homelab.thefts(), 0);
}

#[test]
fn without_a_homelab_it_ends_quietly() {
    let pc = Pc::new("http://127.0.0.1:9");
    std::fs::remove_file(pc.path("config/strix/lab.toml")).unwrap();
    assert!(pc.says(&["serve"]).contains("no homelab is set up"));
    let alone = pc.run(&["status"]);
    assert!(!alone.status.success());
    assert!(String::from_utf8_lossy(&alone.stderr).contains("not running"));
}
