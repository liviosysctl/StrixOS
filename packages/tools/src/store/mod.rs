//! `<id>-store [search <text> | install <app> | remove <app> | index …]`: finds an app in nixpkgs
//! and installs it. Started bare in a terminal it is an interface: a line to search in, the
//! packages that fit, the details of the selected one, and Enter installs or removes it. `search`
//! prints the same hits as lines, `serve` answers the Strix app (serve.rs).
//!
//! `install` and `remove` start a service of the machine (<id>-store-install@, <id>-store-remove@)
//! that runs the apps tool, which writes apps.json and rebuilds, and print how it goes. With
//! --no-wait they only start it. The service goes on when the terminal or the window is closed.
//!
//! The packages come from the list a channel of nixpkgs publishes (PACKAGE_LIST, brotli JSON).
//! A service of the machine fetches it into INDEX_FILE after a switch to another nixpkgs and once
//! a week; `index` fetches it by hand, for root into INDEX_FILE and for everyone else into their
//! own cache. The newer of the two is the one that counts.
//! Exit codes: 0 done, 1 something broke (no list yet, no network), 2 no such app, 3 the build
//! failed, 64 wrong call.

mod about;
mod index;
mod screen;
mod serve;

use crate::job::Kind;
use crate::machine::{Machine, setting};
use crate::{Call, Failure, Outcome, apps, follow, help, run, wrong_call};
use index::Index;
use std::collections::HashSet;
use std::fs;
use std::io::Read;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::{Duration, SystemTime};

const ARGUMENTS: &str = "[search <text> | install <app> [--no-wait] | remove <app> [--no-wait] | \
    serve | index [--if-stale] | index read <file> [<source>]]";

/// How old a list may get before `index --if-stale` fetches it again: less than the week of the
/// timer, so its run always fetches
const STALE: Duration = Duration::from_secs(6 * 24 * 3600);
/// Hits `search` prints
const PRINTED: usize = 20;

/// Where the index lies: the machine's, written by root and its service, and the user's own
#[derive(Clone)]
pub(crate) struct Places {
    system: Option<PathBuf>,
    user: Option<PathBuf>,
    root: bool,
}

impl Places {
    fn of(id: &str) -> Places {
        let cache = setting("XDG_CACHE_HOME")
            .map(PathBuf::from)
            .or_else(|| setting("HOME").map(|home| PathBuf::from(home).join(".cache")));
        Places {
            system: setting("INDEX_FILE").map(PathBuf::from),
            user: cache.map(|cache| cache.join(id).join("store").join("index.json")),
            // SAFETY: geteuid has no preconditions and cannot fail
            root: unsafe { libc::geteuid() } == 0,
        }
    }

    /// The index to read: the newer of the two that exist, and when it was written
    fn newest(&self) -> Option<(PathBuf, SystemTime)> {
        [&self.system, &self.user]
            .into_iter()
            .flatten()
            .filter_map(|path| Some((path.clone(), fs::metadata(path).ok()?.modified().ok()?)))
            .max_by_key(|(_, written)| *written)
    }

    /// The index this user writes: root the machine's, everyone else their own
    fn mine(&self) -> Result<&Path, String> {
        let place = if self.root {
            self.system.as_ref().or(self.user.as_ref())
        } else {
            self.user.as_ref()
        };
        place
            .map(PathBuf::as_path)
            .ok_or_else(|| "Neither INDEX_FILE nor HOME is set: nowhere to keep the list".into())
    }

    fn load(&self, name: &str) -> Result<(Index, SystemTime), String> {
        let (path, written) = self
            .newest()
            .ok_or_else(|| format!("No package list yet. `{name} index` fetches it."))?;
        Ok((index::load(&path)?, written))
    }
}

/// Writes a file so a reader sees the old or the new one, never half of it
fn write_atomic(path: &Path, text: &str) -> Result<(), String> {
    if let Some(dir) = path.parent() {
        fs::create_dir_all(dir).map_err(|e| format!("cannot create {}: {e}", dir.display()))?;
    }
    let tmp = path.with_extension(format!("{}.tmp", std::process::id()));
    fs::write(&tmp, text)
        .and_then(|()| fs::rename(&tmp, path))
        .map_err(|e| {
            let _ = fs::remove_file(&tmp);
            format!("cannot write {}: {e}", path.display())
        })
}

fn save(index: &Index, path: &Path) -> Result<(), String> {
    let text = serde_json::to_string(index).map_err(|e| e.to_string())?;
    write_atomic(path, &text)
}

/// Fetches the list of the channel and reads it: curl, then brotli. Nothing goes to the terminal;
/// what curl or brotli had to say comes back as the error.
fn fetch(url: &str) -> Result<Index, String> {
    let mut curl = Command::new("curl")
        .args(["--fail", "--silent", "--show-error", "--location"])
        .args(["--retry", "3", "--max-time", "600", url])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|e| format!("cannot run curl: {e}"))?;
    let packed = curl.stdout.take().expect("piped");
    let mut brotli = Command::new("brotli")
        .args(["--decompress", "--stdout"])
        .stdin(Stdio::from(packed))
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|e| format!("cannot run brotli: {e}"))?;
    let parsed = index::parse(brotli.stdout.take().expect("piped"), url);
    let unpacked = brotli.wait().is_ok_and(|status| status.success());
    let mut said = String::new();
    if let Some(mut errors) = curl.stderr.take() {
        let _ = errors.read_to_string(&mut said);
    }
    if !curl.wait().is_ok_and(|status| status.success()) {
        let said = said.trim();
        return Err(format!(
            "The package list could not be fetched{}",
            if said.is_empty() {
                ".".to_string()
            } else {
                format!(": {said}")
            }
        ));
    }
    if !unpacked {
        return Err(format!("{url} is not a brotli file"));
    }
    parsed
}

/// The unfree packages of `nixpkgs`, which the channel's list leaves out, through Nix and the
/// expression in UNFREE_LIST (modules/core/store-unfree.nix)
fn unfree(expr: &str, nixpkgs: &str) -> Result<Index, String> {
    let call = format!("import {expr} {{ nixpkgs = {nixpkgs}; }}");
    let output = Command::new("nix")
        .args(["--extra-experimental-features", "nix-command"])
        .args(["eval", "--json", "--impure", "--expr", &call])
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output()
        .map_err(|e| format!("cannot run nix: {e}"))?;
    if !output.status.success() {
        return Err("the unfree packages could not be read".into());
    }
    index::parse(output.stdout.as_slice(), nixpkgs)
}

/// Fetches the list and keeps it where this user keeps it
fn refresh(places: &Places) -> Result<(Index, PathBuf), String> {
    let url = setting("PACKAGE_LIST").ok_or("PACKAGE_LIST is not set")?;
    let path = places.mine()?.to_path_buf();
    let mut index = fetch(&url)?;
    index.nixpkgs = setting("NIXPKGS").unwrap_or_default();
    if let (Some(expr), false) = (setting("UNFREE_LIST"), index.nixpkgs.is_empty()) {
        // Without them the list still serves: Steam is missing, the rest is there
        if let Ok(unfree) = unfree(&expr, &index.nixpkgs) {
            index.add(unfree);
        }
    }
    save(&index, &path)?;
    Ok((index, path))
}

/// Whether the list this user keeps needs fetching: none yet, of another nixpkgs, or old
fn stale(places: &Places, now: SystemTime) -> bool {
    let Ok(path) = places.mine() else {
        return true;
    };
    let Some(written) = fs::metadata(path).ok().and_then(|m| m.modified().ok()) else {
        return true;
    };
    if now.duration_since(written).unwrap_or_default() >= STALE {
        return true;
    }
    let nixpkgs = setting("NIXPKGS").unwrap_or_default();
    index::load(path).map_or(true, |index| {
        !nixpkgs.is_empty() && index.nixpkgs != nixpkgs
    })
}

/// The attributes in apps.json of this machine. While a rebuild of the apps tool runs or after
/// one was interrupted, what is installed is the state in apps.json.prev.
fn installed(machine: Option<&Machine>) -> HashSet<String> {
    let Some(machine) = machine else {
        return HashSet::new();
    };
    let file = machine.config_dir.join("apps.json");
    let previous = PathBuf::from(format!("{}.prev", file.display()));
    index::installed(if previous.exists() { &previous } else { &file })
}

/// Installs or removes an app through the service of the machine, for which polkit asks for the
/// password. `wait`: prints how it goes and comes back with how it ended.
fn change(id: &str, kind: Kind, attr: &str, wait: bool) -> Outcome {
    if !apps::is_package_name(attr) {
        return Err(Failure::new(2, format!("Not a package name: '{attr}'")));
    }
    let unit = follow::instance(&format!("{id}-store-{}", kind.name()), attr);
    if wait {
        return follow::follow(&unit, kind, attr);
    }
    if run::ok("systemctl", &["start", "--no-block", &unit]) {
        Ok(0)
    } else {
        Err(Failure::quiet(1))
    }
}

/// One hit as a line: a star when installed, the attribute, the version, what it is
fn line(hit: &index::Hit) -> String {
    let package = hit.package;
    format!(
        "{} {:<32} {:<14} {}{}",
        if hit.installed { "*" } else { " " },
        package.attr,
        package.version,
        package.description,
        if package.unfree { " (unfree)" } else { "" }
    )
}

pub fn run(call: &Call, args: &[String]) -> Outcome {
    let args: Vec<&str> = args.iter().map(String::as_str).collect();
    let places = Places::of(&call.id);
    match args.as_slice() {
        ["-h" | "--help"] => help(call, ARGUMENTS),
        // SAFETY: isatty only looks at the descriptor
        [] if unsafe { libc::isatty(0) == 1 && libc::isatty(1) == 1 } => screen::run(call, places),
        ["search", text @ ..] if !text.is_empty() => {
            let (index, _) = places.load(&call.name)?;
            let machine = Machine::from_env().ok();
            let installed = installed(machine.as_ref());
            let hits = index::search(&index, &text.join(" "), &installed, PRINTED);
            for hit in &hits {
                println!("{}", line(hit));
            }
            if hits.is_empty() {
                eprintln!("Nothing in nixpkgs fits '{}'.", text.join(" "));
            }
            Ok(0)
        }
        ["install", attr] => change(&call.id, Kind::Install, attr, true),
        ["install", attr, "--no-wait"] => change(&call.id, Kind::Install, attr, false),
        ["remove", attr] => change(&call.id, Kind::Remove, attr, true),
        ["remove", attr, "--no-wait"] => change(&call.id, Kind::Remove, attr, false),
        ["serve"] => serve::run(places),
        ["index"] | ["index", "--if-stale"] => {
            if args.len() == 2 && !stale(&places, SystemTime::now()) {
                println!("The package list is still fresh.");
                return Ok(0);
            }
            let (index, path) = refresh(&places)?;
            println!("{} packages in {}", index.packages.len(), path.display());
            Ok(0)
        }
        ["index", "read", file, source @ ..] if source.len() <= 1 => {
            let source = source.first().unwrap_or(file);
            let reader = fs::File::open(file).map_err(|e| format!("cannot read {file}: {e}"))?;
            let mut index = index::parse(reader, source)?;
            index.nixpkgs = setting("NIXPKGS").unwrap_or_default();
            let path = places.mine()?;
            save(&index, path)?;
            println!("{} packages in {}", index.packages.len(), path.display());
            Ok(0)
        }
        _ => wrong_call(call, ARGUMENTS),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scratch::Scratch;

    fn places(dir: &Path, root: bool) -> Places {
        Places {
            system: Some(dir.join("system/index.json")),
            user: Some(dir.join("user/index.json")),
            root,
        }
    }

    #[test]
    fn root_keeps_the_list_of_the_machine_and_everyone_else_their_own() {
        let dir = Scratch::new().unwrap();
        assert!(
            places(dir.path(), true)
                .mine()
                .unwrap()
                .ends_with("system/index.json")
        );
        assert!(
            places(dir.path(), false)
                .mine()
                .unwrap()
                .ends_with("user/index.json")
        );
        let nowhere = Places {
            system: None,
            user: None,
            root: false,
        };
        assert!(nowhere.mine().is_err());
    }

    #[test]
    fn the_newer_list_counts_and_none_says_what_to_do() {
        let dir = Scratch::new().unwrap();
        let places = places(dir.path(), false);
        let error = places.load("strix-store").unwrap_err();
        assert!(error.contains("`strix-store index` fetches it"), "{error}");

        let mut index = index::tests::fixture();
        save(&index, places.system.as_ref().unwrap()).unwrap();
        assert_eq!(places.load("strix-store").unwrap().0.packages.len(), 7);

        // The user's own, written later, wins
        index.packages.truncate(2);
        let own = places.user.as_ref().unwrap();
        save(&index, own).unwrap();
        let later = SystemTime::now() + Duration::from_secs(60);
        fs::File::open(own).unwrap().set_modified(later).unwrap();
        assert_eq!(places.load("strix-store").unwrap().0.packages.len(), 2);
    }

    #[test]
    fn a_list_is_stale_when_it_is_missing_or_old() {
        let dir = Scratch::new().unwrap();
        let places = places(dir.path(), true);
        let now = SystemTime::now();
        assert!(stale(&places, now));
        save(&index::tests::fixture(), places.mine().unwrap()).unwrap();
        assert!(!stale(&places, now));
        assert!(!stale(&places, now + Duration::from_secs(5 * 24 * 3600)));
        assert!(stale(&places, now + Duration::from_secs(7 * 24 * 3600)));
    }

    #[test]
    fn a_hit_is_one_line() {
        let index = index::tests::fixture();
        let installed = HashSet::from(["spotify".to_string()]);
        let hits = index::search(&index, "spotify", &installed, 5);
        let text = line(&hits[0]);
        assert!(text.starts_with("* spotify "), "{text}");
        assert!(text.ends_with("(unfree)"), "{text}");
        let hits = index::search(&index, "gimp", &installed, 5);
        assert!(line(&hits[0]).starts_with("  gimp "));
    }
}
