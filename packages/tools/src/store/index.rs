//! The package index: every package of a channel of nixpkgs with its name, version and
//! description, read from the list the channel publishes (or from `nix-env -qaP --json --meta`).
//! A search takes what is typed as words; only when they are found nowhere the matcher of Search
//! forgives a slip.

use nucleo_matcher::pattern::{CaseMatching, Normalization, Pattern};
use nucleo_matcher::{Config as MatcherConfig, Matcher, Utf32Str};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, HashSet};
use std::fs;
use std::io::Read;
use std::path::Path;

/// One package as the store shows it
#[derive(Serialize, Deserialize, Debug, Clone, PartialEq)]
pub struct Package {
    /// The attribute path, what apps.json stores ("firefox", "kdePackages.kate")
    pub attr: String,
    pub pname: String,
    pub version: String,
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub description: String,
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub unfree: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub homepage: Option<String>,
}

/// The file the index is kept in
#[derive(Serialize, Deserialize, Debug, PartialEq)]
pub struct Index {
    /// Where the packages came from: the address of the channel's list, or a file
    pub source: String,
    /// The nixpkgs of the system when the list was fetched: after an update to another one the
    /// list is fetched again
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub nixpkgs: String,
    pub packages: Vec<Package>,
}

#[derive(Deserialize)]
struct RawPackage {
    #[serde(default)]
    pname: Option<String>,
    #[serde(default)]
    name: Option<String>,
    #[serde(default)]
    version: Option<String>,
    #[serde(default)]
    meta: RawMeta,
}

#[derive(Deserialize, Default)]
struct RawMeta {
    #[serde(default)]
    description: Option<String>,
    #[serde(default)]
    homepage: Option<serde_json::Value>,
    #[serde(default)]
    unfree: Option<bool>,
    #[serde(default)]
    broken: Option<bool>,
    #[serde(default)]
    available: Option<bool>,
    #[serde(default)]
    license: Option<serde_json::Value>,
}

/// A license is free unless it says `"free": false`; a list is free when every entry is
fn license_unfree(license: &serde_json::Value) -> bool {
    match license {
        serde_json::Value::Object(map) => map.get("free").and_then(|f| f.as_bool()) == Some(false),
        serde_json::Value::Array(list) => list.iter().any(license_unfree),
        _ => false,
    }
}

/// The package list a NixOS channel publishes (`packages.json.br`, unpacked): the same entries
/// as nix-env, under `packages`
#[derive(Deserialize)]
struct ChannelList {
    #[serde(default)]
    packages: Option<BTreeMap<String, RawPackage>>,
}

/// Reads the package list of a channel or the output of `nix-env -qaP --json --meta`. Broken and
/// unavailable packages are left out; the rest is sorted by attribute.
pub fn parse(mut reader: impl Read, source: &str) -> Result<Index, String> {
    let mut text = String::new();
    reader
        .read_to_string(&mut text)
        .map_err(|e| format!("cannot read the package list: {e}"))?;
    let raw: BTreeMap<String, RawPackage> = match serde_json::from_str::<ChannelList>(&text) {
        Ok(ChannelList {
            packages: Some(packages),
        }) => packages,
        _ => serde_json::from_str(&text)
            .map_err(|e| format!("not a package list of nixpkgs: {e}"))?,
    };
    let packages = raw
        .into_iter()
        .filter(|(_, p)| p.meta.broken != Some(true) && p.meta.available != Some(false))
        .map(|(attr, p)| {
            let pname = p
                .pname
                .or_else(|| p.name.clone())
                .unwrap_or_else(|| attr.rsplit('.').next().unwrap_or(&attr).to_string());
            let homepage = match p.meta.homepage {
                Some(serde_json::Value::String(s)) => Some(s),
                Some(serde_json::Value::Array(list)) => {
                    list.first().and_then(|v| v.as_str()).map(String::from)
                }
                _ => None,
            };
            Package {
                pname,
                version: p.version.unwrap_or_default(),
                description: p.meta.description.unwrap_or_default().trim().to_string(),
                unfree: p.meta.unfree.unwrap_or(false)
                    || p.meta.license.as_ref().is_some_and(license_unfree),
                homepage,
                attr,
            }
        })
        .collect();
    Ok(Index {
        source: source.to_string(),
        nixpkgs: String::new(),
        packages,
    })
}

pub fn load(path: &Path) -> Result<Index, String> {
    let text =
        fs::read_to_string(path).map_err(|e| format!("cannot read {}: {e}", path.display()))?;
    serde_json::from_str(&text).map_err(|e| format!("{} is not an index: {e}", path.display()))
}

/// The sets of nixpkgs that hold apps rather than libraries
const APP_SETS: [&str; 8] = [
    "kdePackages",
    "libsForQt5",
    "gnome",
    "xfce",
    "mate",
    "pantheon",
    "cinnamon",
    "lxqt",
];

impl Index {
    /// Adds the packages of `other` this list lacks, sorted by attribute like the rest
    pub fn add(&mut self, other: Index) {
        let known: HashSet<String> = self.packages.iter().map(|p| p.attr.clone()).collect();
        self.packages.extend(
            other
                .packages
                .into_iter()
                .filter(|p| !known.contains(&p.attr)),
        );
        self.packages.sort_by(|a, b| a.attr.cmp(&b.attr));
    }
}

impl Package {
    /// A set of libraries (rPackages.gim, python3Packages.x) holds it, not one of apps
    pub fn in_library(&self) -> bool {
        let set = self.attr.split_once('.').map(|(set, _)| set);
        set.is_some_and(|set| !APP_SETS.contains(&set))
    }
}

/// One search result
#[derive(Debug, PartialEq)]
pub struct Hit<'a> {
    /// Its place among the packages of the index
    pub at: usize,
    pub package: &'a Package,
    pub installed: bool,
    pub score: u32,
}

/// How well a word fits a name or a text: at its start, at the start of a word in it, inside
fn fit(word: &str, text: &str) -> Option<u32> {
    let mut best = None;
    for (at, _) in text.match_indices(word) {
        let begins = !text[..at].ends_with(char::is_alphanumeric);
        let score = match (at, begins) {
            (0, _) => 4,
            (_, true) => 3,
            _ => 1,
        };
        best = best.max(Some(score));
    }
    best
}

/// Every word has to be in the name or in the description; the name counts more, the exact name
/// is what was meant
fn score(package: &Package, text: &str, words: &[&str]) -> Option<u32> {
    let name = package.pname.to_lowercase();
    let attr = package.attr.to_lowercase();
    let about = package.description.to_lowercase();
    let mut score = 0;
    for word in words {
        let named = fit(word, &name).or_else(|| fit(word, &attr).map(|fit| fit.min(3)));
        let told = fit(word, &about);
        score += named.map(|fit| fit * 10).max(told.map(|fit| fit * 4))?;
    }
    if words.len() > 1 && about.contains(text) {
        score += 10;
    }
    if package.in_library() {
        return Some(score / 10);
    }
    if name == text || attr == text {
        score += 1000;
    }
    Some(score)
}

/// The same with a slip of the hand forgiven, in the name only
fn guess(package: &Package, pattern: &Pattern, matcher: &mut Matcher) -> Option<u32> {
    let mut buffer = Vec::new();
    let name = Utf32Str::new(&package.pname, &mut buffer);
    let score = pattern.score(name, matcher)?;
    Some(if package.in_library() {
        score / 10
    } else {
        score
    })
}

/// The packages that fit `text`, best first. Without text: the installed ones.
pub fn search<'a>(
    index: &'a Index,
    text: &str,
    installed: &HashSet<String>,
    limit: usize,
) -> Vec<Hit<'a>> {
    let text = text.trim().to_lowercase();
    let words: Vec<&str> = text.split_whitespace().collect();
    let find = |score: &mut dyn FnMut(&Package) -> Option<u32>| -> Vec<Hit<'a>> {
        let hit = |(at, package): (usize, &'a Package)| {
            Some(Hit {
                at,
                package,
                installed: installed.contains(&package.attr),
                score: score(package)?,
            })
        };
        index.packages.iter().enumerate().filter_map(hit).collect()
    };
    let mut hits = if words.is_empty() {
        find(&mut |package| installed.contains(&package.attr).then_some(0))
    } else {
        find(&mut |package| score(package, &text, &words))
    };
    if hits.is_empty() && !words.is_empty() {
        let mut matcher = Matcher::new(MatcherConfig::DEFAULT);
        let pattern = Pattern::parse(&text, CaseMatching::Ignore, Normalization::Smart);
        hits = find(&mut |package| guess(package, &pattern, &mut matcher));
    }
    hits.sort_by(|a, b| {
        b.score
            .cmp(&a.score)
            .then(a.package.pname.len().cmp(&b.package.pname.len()))
            .then(a.package.attr.cmp(&b.package.attr))
    });
    // The same program under several attributes (qt5, qt6, an older set) is one hit, the best of them
    let mut seen = HashSet::new();
    hits.retain(|hit| {
        let new = seen.insert((&hit.package.pname, &hit.package.description));
        new || hit.installed
    });
    hits.truncate(limit);
    hits
}

/// The attributes in apps.json
pub fn installed(apps_file: &Path) -> HashSet<String> {
    #[derive(Deserialize)]
    struct Apps {
        #[serde(default)]
        packages: Vec<Entry>,
    }
    #[derive(Deserialize)]
    struct Entry {
        attr: String,
    }
    fs::read_to_string(apps_file)
        .ok()
        .and_then(|t| serde_json::from_str::<Apps>(&t).ok())
        .map(|a| a.packages.into_iter().map(|e| e.attr).collect())
        .unwrap_or_default()
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;

    pub(crate) fn fixture() -> Index {
        let file = fs::File::open(concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/fixtures/nix-env.json"
        ))
        .unwrap();
        parse(file, "/nix/store/x-source").unwrap()
    }

    #[test]
    fn reads_nix_env_and_leaves_broken_ones_out() {
        let index = fixture();
        let attrs: Vec<&str> = index.packages.iter().map(|p| p.attr.as_str()).collect();
        assert_eq!(
            attrs,
            [
                "discord",
                "firefox",
                "firefox-esr",
                "gimp",
                "kdePackages.kate",
                "nodesc",
                "spotify"
            ]
        );
        let get = |a: &str| index.packages.iter().find(|p| p.attr == a).unwrap();
        assert!(get("spotify").unfree);
        assert!(get("discord").unfree, "license free = false");
        assert!(!get("gimp").unfree, "a list of free licenses");
        assert_eq!(
            get("firefox").homepage.as_deref(),
            Some("https://www.mozilla.org/firefox/")
        );
        assert_eq!(get("kdePackages.kate").pname, "kate");
        assert_eq!(get("nodesc").description, "");
        assert!(
            parse("[1, 2]".as_bytes(), "x")
                .unwrap_err()
                .contains("not a package list")
        );
    }

    #[test]
    fn reads_the_list_of_a_channel_too() {
        let text = fs::read_to_string(concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/fixtures/nix-env.json"
        ))
        .unwrap();
        let channel = format!("{{\"version\": 2, \"packages\": {text}}}");
        let index = parse(
            channel.as_bytes(),
            "https://channels.example/packages.json.br",
        )
        .unwrap();
        assert_eq!(index.packages.len(), fixture().packages.len());
        assert_eq!(index.source, "https://channels.example/packages.json.br");
    }

    #[test]
    fn the_exact_name_comes_first() {
        let index = fixture();
        let none = HashSet::new();
        let hits = search(&index, "firefox", &none, 10);
        assert_eq!(hits[0].package.attr, "firefox");
        assert_eq!(hits[1].package.attr, "firefox-esr");
        assert_eq!(
            search(&index, "kate", &none, 10)[0].package.attr,
            "kdePackages.kate"
        );
        // The description finds it, below any name
        let hits = search(&index, "image manipulation", &none, 10);
        assert_eq!(hits[0].package.attr, "gimp");
        assert!(search(&index, "zzzzqqq", &none, 10).is_empty());
        assert_eq!(search(&index, "e", &none, 2).len(), 2);
        // A slip still finds it, once nothing fits as typed
        assert_eq!(
            search(&index, "firfox", &none, 10)[0].package.attr,
            "firefox"
        );
    }

    #[test]
    fn a_program_in_two_sets_is_one_hit_but_never_hides_an_installed_one() {
        let kate = |set: &str| {
            format!(
                r#""{set}.kate": {{"pname": "kate", "version": "1", "meta": {{"description": "Text editor"}}}}"#
            )
        };
        let text = format!("{{{}, {}}}", kate("kdePackages"), kate("plasma5Packages"));
        let index = parse(text.as_bytes(), "x").unwrap();
        let attrs = |installed: &HashSet<String>| -> Vec<String> {
            let hits = search(&index, "kate", installed, 10);
            hits.iter().map(|h| h.package.attr.clone()).collect()
        };
        assert_eq!(attrs(&HashSet::new()), ["kdePackages.kate"]);
        let old = HashSet::from(["plasma5Packages.kate".to_string()]);
        assert_eq!(attrs(&old), ["kdePackages.kate", "plasma5Packages.kate"]);
    }

    #[test]
    fn an_unfree_list_is_added_without_doubles() {
        let mut index = fixture();
        let before = index.packages.len();
        let unfree = parse(
            r#"{"steam": {"pname": "steam", "version": "1.0", "meta": {"description": "Games", "unfree": true}},
                "firefox": {"pname": "firefox", "version": "0", "meta": {}}}"#
                .as_bytes(),
            "nixpkgs",
        )
        .unwrap();
        index.add(unfree);
        assert_eq!(index.packages.len(), before + 1);
        let attrs: Vec<&str> = index.packages.iter().map(|p| p.attr.as_str()).collect();
        let mut sorted = attrs.clone();
        sorted.sort();
        assert_eq!(attrs, sorted);
        let hits = search(&index, "steam", &HashSet::new(), 5);
        assert_eq!(hits[0].package.attr, "steam");
        assert!(hits[0].package.unfree);
    }

    #[test]
    fn apps_before_libraries() {
        let package = |attr: &str, pname: &str| Package {
            attr: attr.into(),
            pname: pname.into(),
            version: "1".into(),
            description: String::new(),
            unfree: false,
            homepage: None,
        };
        let index = Index {
            source: "x".into(),
            nixpkgs: String::new(),
            packages: vec![
                package("rPackages.gim", "gim"),
                package("gimp", "gimp"),
                package("emacsPackages.python", "python"),
                package("python3", "python3"),
                package("kdePackages.kate", "kate"),
                package("katex", "katex"),
            ],
        };
        let none = HashSet::new();
        let first = |text: &str| search(&index, text, &none, 5)[0].package.attr.clone();
        assert_eq!(first("gim"), "gimp");
        assert_eq!(first("python"), "python3");
        // A set of apps is no set of libraries
        assert_eq!(first("kate"), "kdePackages.kate");
    }

    #[test]
    fn every_word_has_to_be_there_and_the_start_of_one_counts_more() {
        let mut editor = fixture().packages.remove(0);
        editor.pname = "kdenlive".into();
        editor.attr = "kdePackages.kdenlive".into();
        editor.description = "Free and open source video editor".into();
        let words = |text: &str| score(&editor, text, &text.split(' ').collect::<Vec<_>>());
        assert!(words("video editor") > words("editor video"));
        assert!(words("kden editor") > words("video editor"));
        assert_eq!(words("video player"), None);
        assert!(fit("import", "go-import-lint") > fit("mpor", "go-import-lint"));
    }

    #[test]
    fn installed_ones_are_marked_and_listed_without_text() {
        let index = fixture();
        let dir = std::env::temp_dir().join(format!("store-test-{}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        let apps = dir.join("apps.json");
        fs::write(&apps, r#"{"version": 1, "packages": [{"attr": "gimp"}, {"attr": "spotify", "unfree": "spotify"}]}"#).unwrap();
        let installed = installed(&apps);
        assert_eq!(installed.len(), 2);
        let hits = search(&index, "", &installed, 10);
        assert_eq!(
            hits.iter()
                .map(|h| h.package.attr.as_str())
                .collect::<Vec<_>>(),
            ["gimp", "spotify"]
        );
        assert!(search(&index, "gimp", &installed, 10)[0].installed);
        assert!(super::installed(&dir.join("missing.json")).is_empty());
    }

    #[test]
    fn the_index_file_round_trips() {
        let mut index = fixture();
        index.nixpkgs = "/nix/store/x-source".into();
        let text = serde_json::to_string(&index).unwrap();
        let back: Index = serde_json::from_str(&text).unwrap();
        assert_eq!(back, index);
        assert!(
            !text.contains("\"unfree\":false"),
            "false is left out to keep the file small"
        );
        // A file written before the field existed
        let old: Index = serde_json::from_str(r#"{"source": "x", "packages": []}"#).unwrap();
        assert_eq!(old.nixpkgs, "");
    }
}
