//! `<id>-instances`: the containers and machines of the owner's Incus servers, for the panel that
//! Aperture opens on a machine of the building. It speaks through the Incus client and so with
//! the certificate and the servers the owner has set up there (`incus remote add`); nothing about
//! them is known here.
//!
//!   list                          every instance of every server, as JSON
//!   show NAME                     one of them, with its snapshots
//!   start|stop|kill|restart|freeze|resume NAME
//!   snapshot NAME                 takes one, named after the time
//!   restore|forget NAME SNAPSHOT  goes back to one, or deletes it
//!   log NAME                      the last lines of its journal, plain
//!   shell NAME                    a terminal inside it, in a window of its own
//!   web NAME                      its page in the interface of its server
//!
//! What changes something answers `{"ok":true}` or `{"ok":false,"error":"…"}`.

use std::process::{Command, ExitCode, Stdio};
use std::thread;
use std::time::Duration;

use serde_json::{Value, json};

use crate::Call;
use crate::run::{become_it, read};

/// How long an instance may take to shut down before the panel is told that it did not
const PATIENCE: &str = "60";

pub fn run(call: &Call, args: &[String]) -> Result<ExitCode, String> {
    let words: Vec<&str> = args.iter().map(String::as_str).collect();
    match words[..] {
        ["list"] => {
            println!("{}", list()?);
            Ok(ExitCode::SUCCESS)
        }
        ["show", name] => {
            println!("{}", find(name)?);
            Ok(ExitCode::SUCCESS)
        }
        ["log", name] => {
            let at = find(name)?;
            let lines = ["journalctl", "--no-pager", "-o", "short", "-n", "200"];
            println!("{}", inside(&at, &lines)?);
            Ok(ExitCode::SUCCESS)
        }
        ["shell", name] => {
            let at = find(name)?;
            // A login of root, as `incus shell` does it
            become_it(
                "uwsm",
                &[
                    "app",
                    "--",
                    "ghostty",
                    &format!("--class={}.instance", call.id),
                    &format!("--title={}", text(&at, "name")),
                    "-e",
                    // The terminal gets the PATH of the session, where the client need not be
                    &whole("incus"),
                    "exec",
                    &address(&at),
                    "--",
                    "su",
                    "-l",
                ],
            )
        }
        ["web", name] => {
            let at = find(name)?;
            let page = page(&at).ok_or("its server has no interface of its own")?;
            become_it("xdg-open", &[&page])
        }
        [what, name] => told(steps(what, name, &stamp())),
        [what, name, snapshot] => told(back(what, name, snapshot)),
        _ => Err(format!(
            "{}-instances list | show|log|shell|web|start|stop|kill|restart|freeze|resume|snapshot NAME | restore|forget NAME SNAPSHOT",
            call.id
        )),
    }
}

/// A program with its path, as this command finds it
fn whole(program: &str) -> String {
    std::env::var_os("PATH")
        .and_then(|path| {
            std::env::split_paths(&path)
                .map(|folder| folder.join(program))
                .find(|file| file.is_file())
        })
        .map_or_else(|| program.to_string(), |file| file.display().to_string())
}

/// The answer to something that changes an instance
fn told(result: Result<(), String>) -> Result<ExitCode, String> {
    match result {
        Ok(()) => println!("{}", json!({ "ok": true })),
        Err(error) => println!("{}", json!({ "ok": false, "error": error })),
    }
    Ok(ExitCode::SUCCESS)
}

/// The arguments of the Incus client for one of the plain steps
fn arguments(what: &str, address: &str, stamp: &str) -> Option<Vec<String>> {
    let words: Vec<&str> = match what {
        "start" => vec!["start", address],
        "stop" => vec!["stop", address, "--timeout", PATIENCE],
        "kill" => vec!["stop", address, "--force"],
        "restart" => vec!["restart", address, "--timeout", PATIENCE],
        "freeze" => vec!["pause", address],
        "resume" => vec!["resume", address],
        "snapshot" => vec!["snapshot", "create", address, stamp],
        _ => return None,
    };
    Some(words.into_iter().map(String::from).collect())
}

fn steps(what: &str, name: &str, stamp: &str) -> Result<(), String> {
    if arguments(what, "", "").is_none() {
        return Err(format!("{what} is nothing it can do"));
    }
    let at = find(name)?;
    incus(&arguments(what, &address(&at), stamp).unwrap_or_default())
}

/// Back to a snapshot, or without it. Only one that is there: the name comes from outside
fn back(what: &str, name: &str, snapshot: &str) -> Result<(), String> {
    let step = match what {
        "restore" => "restore",
        "forget" => "delete",
        _ => return Err(format!("{what} is nothing it can do")),
    };
    let at = find(name)?;
    let known = at["snapshots"]
        .as_array()
        .is_some_and(|all| all.iter().any(|one| one["name"] == snapshot));
    if !known {
        return Err(format!("{name} has no snapshot {snapshot}"));
    }
    incus(&["snapshot", step, &address(&at), snapshot].map(String::from))
}

/// Runs the Incus client. It reads its configuration from a pipe if there is one, so it gets
/// nothing to read. The last line it writes is what went wrong
fn incus(args: &[String]) -> Result<(), String> {
    let output = Command::new("incus")
        .args(args)
        .stdin(Stdio::null())
        .output()
        .map_err(|e| format!("incus: {e}"))?;
    if output.status.success() {
        return Ok(());
    }
    Err(reason(&String::from_utf8_lossy(&output.stderr)))
}

/// What the client says went wrong, in one sentence without its "Error: "
fn reason(stderr: &str) -> String {
    let line = stderr
        .lines()
        .map(str::trim)
        .rfind(|l| !l.is_empty() && !l.starts_with("Try `incus"))
        .unwrap_or("the Incus client failed");
    line.trim_start_matches("Error: ").to_string()
}

/// What a command inside the instance prints
fn inside(at: &Value, command: &[&str]) -> Result<String, String> {
    let output = Command::new("incus")
        .args(["exec", &address(at), "-T", "--"])
        .args(command)
        .stdin(Stdio::null())
        .output()
        .map_err(|e| format!("incus: {e}"))?;
    if output.status.success() {
        Ok(String::from_utf8_lossy(&output.stdout)
            .trim_end()
            .to_string())
    } else {
        Err(reason(&String::from_utf8_lossy(&output.stderr)))
    }
}

/// The servers the client knows: those that speak Incus over the network
fn servers() -> Result<Vec<String>, String> {
    let known = read("incus", &["remote", "list", "--format", "json"])
        .ok_or("the Incus client is not set up")?;
    Ok(servers_in(
        &serde_json::from_str(&known).unwrap_or_default(),
    ))
}

fn servers_in(known: &Value) -> Vec<String> {
    let Some(known) = known.as_object() else {
        return Vec::new();
    };
    known
        .iter()
        .filter(|(_, r)| r["Protocol"] == "incus" && r["Public"] != true)
        .filter(|(_, r)| {
            // One address, or since Incus 7 a list of them
            let first = r["Addrs"][0].as_str().or(r["Addr"].as_str());
            first.is_some_and(|a| a.starts_with("https://"))
        })
        .map(|(name, _)| name.clone())
        .collect()
}

/// Every instance of every server. A server that does not answer is named in `silent`, so the
/// panel can tell a machine that is gone from one it cannot ask about
fn list() -> Result<Value, String> {
    let asked: Vec<_> = servers()?
        .into_iter()
        .map(|server| {
            thread::spawn(move || {
                let answer = ask(&server, "/1.0/instances?recursion=2");
                (server, answer)
            })
        })
        .collect();
    let (mut instances, mut silent) = (Vec::new(), Vec::new());
    for one in asked {
        let (server, answer) = one.join().map_err(|_| "a server could not be asked")?;
        match answer {
            Some(Value::Array(all)) => instances.extend(all.iter().map(|i| told_of(&server, i))),
            _ => silent.push(server),
        }
    }
    Ok(json!({ "instances": instances, "silent": silent }))
}

/// Asks a server, for ten seconds at most
fn ask(server: &str, path: &str) -> Option<Value> {
    let mut child = Command::new("incus")
        .args(["query", &format!("{server}:{path}")])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .ok()?;
    let mut out = child.stdout.take()?;
    let reader = thread::spawn(move || {
        let mut text = String::new();
        std::io::Read::read_to_string(&mut out, &mut text)
            .ok()
            .map(|_| text)
    });
    for _ in 0..200 {
        if reader.is_finished() {
            break;
        }
        thread::sleep(Duration::from_millis(50));
    }
    if !reader.is_finished() {
        let _ = child.kill();
    }
    let _ = child.wait();
    serde_json::from_str(&reader.join().ok()??).ok()
}

fn find(name: &str) -> Result<Value, String> {
    let all = list()?;
    let found = all["instances"]
        .as_array()
        .and_then(|i| i.iter().find(|one| one["name"] == name));
    if let Some(one) = found {
        return Ok(one.clone());
    }
    let silent: Vec<&str> = all["silent"]
        .as_array()
        .map(|s| s.iter().filter_map(Value::as_str).collect())
        .unwrap_or_default();
    Err(if silent.is_empty() {
        format!("no server has an instance {name}")
    } else {
        format!("{} does not answer", silent.join(" and "))
    })
}

fn text<'a>(at: &'a Value, key: &str) -> &'a str {
    at[key].as_str().unwrap_or_default()
}

/// `server:NAME`, as the client wants it
fn address(at: &Value) -> String {
    format!("{}:{}", text(at, "server"), text(at, "name"))
}

/// What the panel needs of an instance, out of all that Incus knows
fn told_of(server: &str, i: &Value) -> Value {
    let state = &i["state"];
    let addresses: Vec<&Value> = state["network"]
        .as_object()
        .into_iter()
        .flatten()
        .filter(|(name, _)| name.as_str() != "lo")
        .flat_map(|(_, net)| net["addresses"].as_array().into_iter().flatten())
        .filter(|a| a["family"] == "inet" && a["scope"] == "global")
        .map(|a| &a["address"])
        .collect();
    let snapshots: Vec<Value> = i["snapshots"]
        .as_array()
        .into_iter()
        .flatten()
        .map(|s| json!({ "name": s["name"], "at": s["created_at"] }))
        .collect();
    json!({
        "server": server,
        "name": i["name"],
        "kind": i["type"],
        "status": i["status"],
        "startedAt": state["started_at"],
        "autostart": i["expanded_config"]["boot.autostart"],
        "memory": state["memory"]["usage"],
        "memoryLimit": state["memory"]["total"],
        "disk": state["disk"]["root"]["usage"],
        "processes": state["processes"],
        "cpu": state["cpu"]["usage"],
        "addresses": addresses,
        "snapshots": snapshots,
    })
}

/// The page of an instance in the interface of its server, which names itself in the login it
/// asks for (OIDC): behind a proxy that is not the address the client uses
fn page(at: &Value) -> Option<String> {
    let known = ask(text(at, "server"), "/1.0")?;
    let base = known["config"]["oidc.audience"].as_str()?;
    base.starts_with("https://").then(|| {
        format!(
            "{}/ui/project/default/instance/{}",
            base.trim_end_matches('/'),
            text(at, "name")
        )
    })
}

/// The name of a snapshot that is taken by hand: by the time, in what Incus takes as a name
fn stamp() -> String {
    read("date", &["+by-hand-%Y%m%d-%H%M%S"]).unwrap_or_else(|| "by-hand".into())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_servers_over_the_network_are_asked() {
        let known = json!({
            "hv": { "Addrs": ["https://192.0.2.1:8443"], "Protocol": "incus", "Public": false },
            "old": { "Addr": "https://192.0.2.2:8443", "Protocol": "incus", "Public": false },
            "images": { "Addr": "https://images.example.org", "Protocol": "simplestreams", "Public": true },
            "local": { "Addr": "unix://", "Protocol": "incus", "Public": false }
        });
        assert_eq!(servers_in(&known), ["hv", "old"]);
        assert!(servers_in(&Value::Null).is_empty());
    }

    #[test]
    fn an_instance_is_told_in_a_few_words() {
        let told = told_of(
            "hv",
            &json!({
                "name": "DEG-GIT-01", "type": "container", "status": "Running",
                "expanded_config": { "boot.autostart": "true" },
                "snapshots": [{ "name": "snap0", "created_at": "2026-12-20T03:00:00Z", "size": 5 }],
                "state": {
                    "memory": { "usage": 100, "total": 400 }, "disk": { "root": { "usage": 7 } },
                    "processes": 31, "cpu": { "usage": 9 },
                    "network": {
                        "lo": { "addresses": [{ "family": "inet", "scope": "local", "address": "127.0.0.1" }] },
                        "eth0": { "addresses": [
                            { "family": "inet", "scope": "global", "address": "192.0.2.7" },
                            { "family": "inet6", "scope": "link", "address": "fe80::1" }
                        ] }
                    }
                }
            }),
        );
        assert_eq!(address(&told), "hv:DEG-GIT-01");
        assert_eq!(told["addresses"], json!(["192.0.2.7"]));
        assert_eq!(told["memoryLimit"], 400);
        assert_eq!(
            told["snapshots"],
            json!([{ "name": "snap0", "at": "2026-12-20T03:00:00Z" }])
        );
    }

    #[test]
    fn a_stopped_instance_has_no_state() {
        let told = told_of(
            "hv",
            &json!({ "name": "A", "status": "Stopped", "state": null, "snapshots": null }),
        );
        assert_eq!(told["addresses"], json!([]));
        assert_eq!(told["snapshots"], json!([]));
        assert_eq!(told["memory"], Value::Null);
    }

    #[test]
    fn a_step_is_one_call_of_the_client() {
        assert_eq!(
            arguments("stop", "hv:A", "").unwrap(),
            ["stop", "hv:A", "--timeout", "60"]
        );
        assert_eq!(
            arguments("kill", "hv:A", "").unwrap(),
            ["stop", "hv:A", "--force"]
        );
        assert_eq!(
            arguments("snapshot", "hv:A", "by-hand-1").unwrap(),
            ["snapshot", "create", "hv:A", "by-hand-1"]
        );
        assert!(arguments("delete", "hv:A", "").is_none());
    }

    #[test]
    fn what_went_wrong_is_one_sentence() {
        assert_eq!(
            reason(
                "Error: The instance is already running\nTry `incus info --show-log A` for more info\n"
            ),
            "The instance is already running"
        );
        assert_eq!(reason(""), "the Incus client failed");
    }
}
