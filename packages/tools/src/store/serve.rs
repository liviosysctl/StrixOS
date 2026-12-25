//! `<id>-store serve`: answers the store page of the Strix app over its input and output, one
//! JSON object per line, for as long as the page is open. So the list of a hundred thousand
//! packages is read once and only while someone looks at it.
//!
//!   it says first      {"list": {"packages": 119000, "at": 1766660000}} or {"list": null}
//!   {"search": text}   {"search": text, "hits": [app…]}; without text, what is installed
//!   {"about": attr}    {"about": attr, "app": facts} and then {"about": attr, "size": …}
//!   {"fetch": true}    {"list": …}, or {"problem": …} when it could not be fetched
//!
//! An app has attr, name, version, text, unfree, and its state: "installed" (in apps.json),
//! "system" (it comes with the distribution) or "".

use super::index::{self, Index, Package};
use super::{Places, about, installed, refresh};
use crate::machine::Machine;
use crate::{Outcome, run};
use serde_json::{Value, json};
use std::collections::HashSet;
use std::io::{BufRead, Write};
use std::sync::{Arc, RwLock};
use std::time::{SystemTime, UNIX_EPOCH};

/// Hits for one search: a person looks at the first ones and types on
const HITS: usize = 60;

type Shared = Arc<RwLock<Option<(Index, SystemTime)>>>;

fn say(answer: &Value) {
    let mut out = std::io::stdout().lock();
    let _ = writeln!(out, "{answer}");
    let _ = out.flush();
}

/// The name of a package from its place in the store: `<hash>-gimp-3.0.6` is gimp
fn name_of(path: &str) -> Option<String> {
    let full = path.rsplit('/').next()?.split_once('-')?.1;
    let version = full
        .match_indices('-')
        .find(|(at, _)| full[at + 1..].starts_with(|c: char| c.is_ascii_digit()));
    Some(version.map_or(full, |(at, _)| &full[..at]).to_string())
}

/// What the system brings by itself, by name
fn system() -> HashSet<String> {
    let args = ["--query", "--references", "/run/current-system/sw"];
    run::read("nix-store", &args)
        .lines()
        .filter_map(name_of)
        .collect()
}

/// The state of one app, for its button
fn state(package: &Package, chosen: &HashSet<String>, system: &HashSet<String>) -> &'static str {
    if chosen.contains(&package.attr) {
        "installed"
    } else if system.contains(&package.pname) && !package.in_library() {
        "system"
    } else {
        ""
    }
}

fn app(package: &Package, state: &str) -> Value {
    json!({
        "attr": package.attr, "name": package.pname, "version": package.version,
        "text": package.description, "unfree": package.unfree, "state": state,
    })
}

fn search(shared: &Shared, text: &str, system: &HashSet<String>) -> Value {
    let chosen = installed(Machine::from_env().ok().as_ref());
    let list = shared.read().ok();
    let list = list.as_deref().and_then(Option::as_ref);
    let mut hits: Vec<Value> = list.map_or_else(Vec::new, |(index, _)| {
        index::search(index, text, &chosen, HITS)
            .iter()
            .map(|hit| app(hit.package, state(hit.package, &chosen, system)))
            .collect()
    });
    if text.trim().is_empty() {
        // One the list lacks, or no list at all: it is installed all the same
        let mut missing: Vec<&String> = chosen
            .iter()
            .filter(|attr| !hits.iter().any(|hit| hit["attr"] == attr.as_str()))
            .collect();
        missing.sort();
        hits.extend(missing.into_iter().map(|attr| {
            json!({
                "attr": attr, "name": attr.rsplit('.').next(), "version": "", "text": "",
                "unfree": false, "state": "installed",
            })
        }));
    }
    json!({ "search": text, "hits": hits })
}

/// How many packages the list has and from when it is
fn list(shared: &Shared) -> Value {
    let list = shared.read().ok();
    let list = list.as_deref().and_then(Option::as_ref);
    json!({ "list": list.map(|(index, written)| json!({
        "packages": index.packages.len(),
        "at": written.duration_since(UNIX_EPOCH).map_or(0, |since| since.as_secs()),
    })) })
}

pub fn run(places: Places) -> Outcome {
    let shared: Shared = Arc::new(RwLock::new(places.load("").ok()));
    say(&list(&shared));
    for line in std::io::stdin().lock().lines() {
        let Ok(asked) = serde_json::from_str::<Value>(&line?) else {
            continue;
        };
        if let Some(text) = asked["search"].as_str() {
            say(&search(&shared, text, &system()));
        } else if let Some(attr) = asked["about"].as_str() {
            // Nix takes a second or two for each: meanwhile the search goes on
            let attr = attr.to_string();
            std::thread::spawn(move || {
                let mut facts = about::facts(&attr);
                let out = facts["app"]["out"].as_str().unwrap_or("").to_string();
                facts["about"] = json!(attr);
                let works = facts["app"]["works"] == true;
                say(&facts);
                if works {
                    say(&json!({ "about": attr, "size": about::size(&attr, &out) }));
                }
            });
        } else if asked["fetch"] == true {
            let (shared, places) = (shared.clone(), places.clone());
            std::thread::spawn(move || match refresh(&places) {
                Ok((index, _)) => {
                    if let Ok(mut place) = shared.write() {
                        *place = Some((index, SystemTime::now()));
                    }
                    say(&list(&shared));
                }
                Err(problem) => say(&json!({ "problem": problem })),
            });
        }
    }
    Ok(0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_store_path_names_its_package() {
        let name = |path| name_of(path).unwrap();
        assert_eq!(name("/nix/store/sfbba1n5-gimp-3.2.8"), "gimp");
        assert_eq!(name("/nix/store/x-google-chrome-150.0"), "google-chrome");
        assert_eq!(name("/nix/store/x-7zip"), "7zip");
        assert_eq!(name_of("/nix/store/x"), None);
    }

    #[test]
    fn an_app_is_installed_part_of_the_system_or_neither() {
        let index = index::tests::fixture();
        let get = |attr: &str| index.packages.iter().find(|p| p.attr == attr).unwrap();
        let chosen = HashSet::from(["gimp".to_string()]);
        let system = HashSet::from(["firefox".to_string(), "gimp".into(), "kate".into()]);
        assert_eq!(state(get("gimp"), &chosen, &system), "installed");
        assert_eq!(state(get("firefox"), &chosen, &system), "system");
        assert_eq!(state(get("kdePackages.kate"), &chosen, &system), "system");
        assert_eq!(state(get("spotify"), &chosen, &system), "");
        // A set of libraries can hold another package of the same name
        let mut library = get("firefox").clone();
        library.attr = "python3Packages.firefox".into();
        assert_eq!(state(&library, &chosen, &system), "");
    }

    #[test]
    fn a_search_answers_with_apps() {
        let shared: Shared = Arc::new(RwLock::new(Some((
            index::tests::fixture(),
            SystemTime::now(),
        ))));
        let answer = search(&shared, "firefox", &HashSet::new());
        assert_eq!(answer["search"], "firefox");
        assert_eq!(answer["hits"][0]["attr"], "firefox");
        assert_eq!(answer["hits"][0]["state"], "");
        assert_eq!(list(&shared)["list"]["packages"], 7);
        let none: Shared = Arc::new(RwLock::new(None));
        assert_eq!(list(&none)["list"], Value::Null);
        assert_eq!(search(&none, "x", &HashSet::new())["hits"], json!([]));
    }
}
