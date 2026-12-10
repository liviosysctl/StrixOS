//! `<id>-backup [status [--json] | setup | run [--auto] | restore | off]`: backups of the home
//! folders and of what Clean Root keeps, with restic, away from the machine: to a server over
//! SSH, to Proton Drive (rclone), to a disk or to any repository restic knows.
//!
//!   status   where the backups go and how the last one went; --json for Settings
//!   setup    asks where they go, makes the key and the repository (backup_setup.rs)
//!   run      one backup now, then forgets old ones once a week; what <id>-backup.service runs.
//!            --auto (the timer, every hour): only when the last good one is older than
//!            BACKUP_INTERVAL hours, and waits for power, the network and the disk instead of
//!            failing
//!   restore  brings files of a backup back into ~/Restored (backup_setup.rs)
//!   off      stops the backups; the repository and the key stay where they are
//!
//! Everything lies in BACKUP_DIR (/var/lib/<id>/backup), which only root reads, except
//! status.json, which Settings and the shell watch.

use crate::machine::{require_root, setting};
use crate::{Call, Failure, Outcome, backup_setup, help, run, wrong_call};
use serde_json::{Value, json};
use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Output};
use std::time::{SystemTime, UNIX_EPOCH};

const ARGUMENTS: &str = "[status [--json] | setup | run [--auto] | restore | off]";

/// What the module set (modules/storage/backup.nix)
pub struct Config {
    pub dir: PathBuf,
    pub paths: Vec<String>,
    pub excludes: Option<PathBuf>,
    pub keep: Vec<(String, String)>,
    pub interval: u64,
    pub user: String,
    pub unit: String,
    pub host: String,
}

impl Config {
    pub fn from_env() -> Result<Config, Failure> {
        let dir = setting("BACKUP_DIR").ok_or_else(|| Failure::new(1, "BACKUP_DIR is not set"))?;
        let list = |name: &str, separator: char| {
            setting(name)
                .map(|value| value.split(separator).map(str::to_string).collect())
                .unwrap_or_default()
        };
        let keep: Vec<String> = list("BACKUP_KEEP", ',');
        Ok(Config {
            dir: PathBuf::from(dir),
            paths: list("BACKUP_PATHS", ':'),
            excludes: setting("BACKUP_EXCLUDES").map(PathBuf::from),
            keep: keep
                .iter()
                .filter_map(|k| k.split_once('='))
                .map(|(a, b)| (a.to_string(), b.to_string()))
                .collect(),
            interval: setting("BACKUP_INTERVAL")
                .and_then(|h| h.parse().ok())
                .unwrap_or(20),
            user: setting("BACKUP_USER").unwrap_or_default(),
            unit: setting("BACKUP_UNIT").unwrap_or_default(),
            host: fs::read_to_string("/proc/sys/kernel/hostname")
                .map(|h| h.trim().to_string())
                .unwrap_or_default(),
        })
    }

    pub fn file(&self, name: &str) -> PathBuf {
        self.dir.join(name)
    }

    fn read(&self, name: &str) -> Option<String> {
        fs::read_to_string(self.file(name))
            .ok()
            .map(|text| text.trim().to_string())
            .filter(|text| !text.is_empty())
    }

    /// The restic repository, once set up
    pub fn repository(&self) -> Option<String> {
        self.read("repository")
    }

    /// Where the backups go, in words
    pub fn place(&self) -> String {
        self.read("where")
            .unwrap_or_else(|| "the repository".to_string())
    }

    /// restic with the repository, its key and what reaches it
    pub fn restic(&self, repository: &str) -> Command {
        let mut command = Command::new("restic");
        command
            .env("RESTIC_REPOSITORY", repository)
            .env("RESTIC_PASSWORD_FILE", self.file("key"));
        if self.file("rclone.conf").exists() {
            command.env("RCLONE_CONFIG", self.file("rclone.conf"));
        }
        if repository.starts_with("sftp:") {
            let ssh = self.file("ssh");
            command.arg("-o").arg(format!(
                "sftp.args=-i {} -o UserKnownHostsFile={} -o StrictHostKeyChecking=accept-new -o BatchMode=yes",
                ssh.join("id_ed25519").display(),
                ssh.join("known_hosts").display()
            ));
        }
        command
    }
}

pub fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_secs())
}

/// status.json: state (off, ok, running, waiting, failed), where, message, at, and the last
/// backup that worked (at, snapshot, added, files, size) with the number kept
pub struct Status {
    value: Value,
}

impl Status {
    pub fn read(config: &Config) -> Status {
        let value = config
            .read("status.json")
            .and_then(|text| serde_json::from_str(&text).ok())
            .filter(Value::is_object)
            .unwrap_or_else(|| json!({}));
        Status { value }
    }

    pub fn set(&mut self, config: &Config, state: &str, message: &str) -> Result<(), Failure> {
        self.value["state"] = json!(state);
        self.value["message"] = json!(message);
        self.value["where"] = json!(if state == "off" {
            String::new()
        } else {
            config.place()
        });
        self.value["at"] = json!(now());
        self.write(config)
    }

    fn last_at(&self) -> Option<u64> {
        self.value["last"]["at"].as_u64()
    }

    fn write(&self, config: &Config) -> Result<(), Failure> {
        fs::create_dir_all(&config.dir)?;
        let path = config.file("status.json");
        let new = config.file("status.json.new");
        fs::write(&new, format!("{:#}\n", self.value))?;
        fs::set_permissions(&new, fs::Permissions::from_mode(0o644))?;
        fs::rename(&new, &path)?;
        Ok(())
    }
}

pub fn run(call: &Call, args: &[String]) -> Outcome {
    let words: Vec<&str> = args.iter().map(String::as_str).collect();
    let config = Config::from_env()?;
    match words.as_slice() {
        [] | ["status"] => status(&config, false),
        ["status", "--json"] => status(&config, true),
        ["setup"] => backup_setup::setup(&config),
        ["run"] => back_up(&config, false),
        ["run", "--auto"] => back_up(&config, true),
        ["restore"] => backup_setup::restore(&config),
        ["off"] => backup_setup::off(&config),
        ["-h" | "--help"] => help(call, ARGUMENTS),
        _ => wrong_call(call, ARGUMENTS),
    }
}

/// A moment as the machine's clock shows it
pub fn when(seconds: u64) -> String {
    run::read("date", &["-d", &format!("@{seconds}"), "+%Y-%m-%d %H:%M"])
}

/// 1234567 as "1.2 MB"
pub fn size(bytes: u64) -> String {
    let units = ["bytes", "kB", "MB", "GB", "TB"];
    let mut value = bytes as f64;
    let mut unit = 0;
    while value >= 1000.0 && unit < units.len() - 1 {
        value /= 1000.0;
        unit += 1;
    }
    if unit == 0 {
        format!("{bytes} bytes")
    } else {
        format!("{value:.1} {}", units[unit])
    }
}

fn status(config: &Config, as_json: bool) -> Outcome {
    let status = Status::read(config);
    if as_json {
        println!("{:#}", status.value);
        return Ok(0);
    }
    let Some(_) = config.repository() else {
        println!("No backup is set up: sudo {} setup", program());
        return Ok(0);
    };
    println!("Backups go to {}.", config.place());
    let last = &status.value["last"];
    match status.last_at() {
        Some(at) => println!(
            "The last one: {}, {} new, {} kept.",
            when(at),
            size(last["added"].as_u64().unwrap_or_default()),
            status.value["snapshots"].as_u64().unwrap_or_default()
        ),
        None => println!("None has worked yet."),
    }
    let state = status.value["state"].as_str().unwrap_or_default();
    let message = status.value["message"].as_str().unwrap_or_default();
    if matches!(state, "failed" | "waiting") && !message.is_empty() {
        println!("{message}");
    }
    Ok(if state == "failed" { 1 } else { 0 })
}

fn program() -> String {
    std::env::args().next().map_or_else(String::new, |p| {
        Path::new(&p)
            .file_name()
            .map_or(p.clone(), |n| n.to_string_lossy().into_owned())
    })
}

/// Whether the machine runs on its battery: a battery and no mains supply online
fn on_battery() -> bool {
    let Ok(supplies) = fs::read_dir("/sys/class/power_supply") else {
        return false;
    };
    let mut battery = false;
    for supply in supplies.flatten() {
        let read = |name: &str| fs::read_to_string(supply.path().join(name)).unwrap_or_default();
        match read("type").trim() {
            "Mains" | "USB" if read("online").trim() == "1" => return false,
            "Battery" => battery = true,
            _ => {}
        }
    }
    battery
}

/// The last lines restic complained with, as one message
fn complaint(output: &Output) -> String {
    let text = String::from_utf8_lossy(&output.stderr);
    let lines: Vec<&str> = text
        .lines()
        .map(str::trim)
        .filter(|l| !l.is_empty())
        .collect();
    lines[lines.len().saturating_sub(2)..].join(" ")
}

/// A repository that cannot be reached right now, which is no reason to alarm anyone
fn unreachable(message: &str) -> bool {
    let message = message.to_lowercase();
    [
        "unable to open repository",
        "connection",
        "no route to host",
        "network is unreachable",
        "timed out",
        "temporary failure in name resolution",
        "no such host",
    ]
    .iter()
    .any(|sign| message.contains(sign))
}

/// The summary line of `restic backup --json`
fn summary(stdout: &str) -> Option<Value> {
    stdout
        .lines()
        .filter_map(|line| serde_json::from_str::<Value>(line).ok())
        .find(|line| line["message_type"] == "summary")
}

fn back_up(config: &Config, auto: bool) -> Outcome {
    require_root()?;
    let mut status = Status::read(config);
    let Some(repository) = config.repository() else {
        status.set(config, "off", "")?;
        return Ok(0);
    };
    if auto {
        let due = status
            .last_at()
            .is_none_or(|at| now().saturating_sub(at) >= config.interval * 3600);
        if !due {
            return Ok(0);
        }
        if on_battery() {
            status.set(config, "waiting", "Waits for the power cable.")?;
            return Ok(0);
        }
    }
    if repository.starts_with("/run/media/") && !Path::new(&repository).exists() {
        let message = "Waits for the disk to be plugged in.";
        status.set(config, if auto { "waiting" } else { "failed" }, message)?;
        return Ok(if auto { 0 } else { 1 });
    }
    status.set(config, "running", "")?;

    let mut backup = config.restic(&repository);
    backup.args([
        "backup",
        "--json",
        "--quiet",
        "--exclude-caches",
        "--one-file-system",
    ]);
    backup.args(["--host", &config.host, "--tag", "auto"]);
    if let Some(excludes) = &config.excludes {
        backup.arg("--exclude-file").arg(excludes);
    }
    backup.args(&config.paths);
    let output = backup.output()?;
    // 3: a few files could not be read, the backup is there without them
    if !matches!(output.status.code(), Some(0 | 3)) {
        let message = complaint(&output);
        if auto && unreachable(&message) {
            let text = format!("Waits for {} to be reachable.", config.place());
            status.set(config, "waiting", &text)?;
            return Ok(0);
        }
        status.set(config, "failed", &message)?;
        return Err(Failure::new(1, message));
    }
    let found = summary(&String::from_utf8_lossy(&output.stdout)).unwrap_or_default();
    status.value["last"] = json!({
        "at": now(),
        "snapshot": found["snapshot_id"].as_str().unwrap_or_default().get(..8).unwrap_or_default(),
        "added": found["data_added"].as_u64().unwrap_or_default(),
        "files": found["total_files_processed"].as_u64().unwrap_or_default(),
        "size": found["total_bytes_processed"].as_u64().unwrap_or_default(),
    });
    let mut message = if output.status.code() == Some(3) {
        "A few files could not be read and are missing in this backup.".to_string()
    } else {
        String::new()
    };
    if let Err(problem) = forget(config, &repository) {
        message = format!("Old backups could not be tidied up: {problem}");
    }
    status.value["snapshots"] = json!(count(config, &repository));
    status.set(config, "ok", &message)?;
    Ok(0)
}

/// Once a week: what is past the kept days, weeks and months goes
fn forget(config: &Config, repository: &str) -> Result<(), String> {
    let pruned = config.read("pruned").and_then(|t| t.parse::<u64>().ok());
    if pruned.is_some_and(|at| now().saturating_sub(at) < 7 * 24 * 3600) || config.keep.is_empty() {
        return Ok(());
    }
    let mut command = config.restic(repository);
    command.args(["forget", "--prune", "--quiet", "--host", &config.host]);
    for (every, how_many) in &config.keep {
        command.arg(format!("--keep-{every}")).arg(how_many);
    }
    let output = command.output().map_err(|e| e.to_string())?;
    if !output.status.success() {
        return Err(complaint(&output));
    }
    fs::write(config.file("pruned"), now().to_string()).map_err(|e| e.to_string())
}

/// The backups of this machine in the repository, newest first: id and time
pub fn snapshots(config: &Config, repository: &str) -> Vec<(String, String)> {
    let output = config
        .restic(repository)
        .args(["snapshots", "--json", "--host", &config.host])
        .output();
    let list: Value = output
        .ok()
        .and_then(|o| serde_json::from_slice(&o.stdout).ok())
        .unwrap_or_default();
    let mut found: Vec<(String, String)> = list
        .as_array()
        .map_or(&[][..], Vec::as_slice)
        .iter()
        .filter_map(|s| Some((s["short_id"].as_str()?.into(), s["time"].as_str()?.into())))
        .collect();
    found.sort_by(|a, b| b.1.cmp(&a.1));
    found
}

fn count(config: &Config, repository: &str) -> usize {
    snapshots(config, repository).len()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sizes_read_as_people_say_them() {
        assert_eq!(size(512), "512 bytes");
        assert_eq!(size(1_234_567), "1.2 MB");
        assert_eq!(size(5_000_000_000), "5.0 GB");
    }

    #[test]
    fn a_server_that_is_away_is_no_failure() {
        assert!(unreachable(
            "Fatal: unable to open repository at sftp:x: connection lost"
        ));
        assert!(unreachable("dial tcp: lookup deg-hv-01: no such host"));
        assert!(!unreachable("Fatal: wrong password or no key found"));
    }

    #[test]
    fn finds_the_summary_among_the_lines() {
        let out = "{\"message_type\":\"status\"}\n{\"message_type\":\"summary\",\"snapshot_id\":\"abcdef1234\",\"data_added\":42}\n";
        let found = summary(out).unwrap();
        assert_eq!(found["data_added"], 42);
        assert!(summary("nothing").is_none());
    }

    #[test]
    fn the_status_keeps_the_last_good_backup_when_one_fails() {
        let dir = std::env::temp_dir().join(format!("tools-backup-{}", std::process::id()));
        let config = Config {
            dir: dir.clone(),
            paths: vec!["/home".into()],
            excludes: None,
            keep: vec![],
            interval: 20,
            user: "alice".into(),
            unit: "strix-backup.service".into(),
            host: "laptop".into(),
        };
        fs::create_dir_all(&dir).unwrap();
        fs::write(config.file("where"), "a disk\n").unwrap();
        let mut status = Status::read(&config);
        status.value["last"] = json!({ "at": 5 });
        assert!(status.set(&config, "ok", "").is_ok());
        let mut status = Status::read(&config);
        assert!(status.set(&config, "failed", "it broke").is_ok());
        let read = Status::read(&config);
        assert_eq!(read.value["state"], "failed");
        assert_eq!(read.value["where"], "a disk");
        assert_eq!(read.last_at(), Some(5));
        fs::remove_dir_all(&dir).unwrap();
    }
}
