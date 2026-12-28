//! The whole search with the real menu of the repository and the fixtures:
//! the golden queries of the plan (10-search.md), sources, places, ranking, the socket.

use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::UnixStream;
use std::path::PathBuf;
use std::sync::Arc;
use std::time::Instant;

use serde_json::{Value, json};

use crate::config::Config;
use crate::entry::{Entry, Kind, Run};
use crate::index::{Index, Query};
use crate::server::State;
use crate::usage::Usage;

fn here(p: &str) -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join(p)
}

fn config() -> Config {
    let mut c = Config::empty();
    c.menu = Some(here("../../shell/menu.toml"));
    c.settings = Some(here("fixtures/settings.toml"));
    c.app_dirs = vec![
        here("fixtures/data-home/applications"),
        here("fixtures/data-dir/applications"),
    ];
    c
}

fn index() -> Index {
    let i = Index::build(&config());
    assert!(i.warnings.is_empty(), "{:?}", i.warnings);
    i
}

fn first<'a>(i: &'a Index, text: &str, filter: Option<Kind>) -> &'a Entry {
    let q = Query {
        text: text.into(),
        filter,
        scope: None,
        limit: 10,
    };
    let hits = i.query(&q, &Usage::default(), 0);
    hits.first()
        .unwrap_or_else(|| panic!("nothing for {text}"))
        .entry
}

fn place(e: &Entry) -> String {
    e.path.join(" \u{203a} ")
}

#[test]
fn golden_queries() {
    let i = index();
    let cases: [(&str, Option<Kind>, &str, Kind, &str); 6] = [
        ("theme", None, "Theme", Kind::Action, "Style"),
        (
            "nl",
            None,
            "Night light",
            Kind::Setting,
            "Settings \u{203a} Display",
        ),
        ("rs", None, "Region screenshot", Kind::Action, "Capture"),
        ("fi", Some(Kind::App), "Files", Kind::App, "Apps"),
        (
            "clock",
            None,
            "Clock style",
            Kind::Setting,
            "Settings \u{203a} Lock screen",
        ),
        ("shut", None, "Shut down", Kind::Action, "System"),
    ];
    for (text, filter, title, kind, where_) in cases {
        let e = first(&i, text, filter);
        assert_eq!(
            (e.title.as_str(), e.kind, place(e).as_str()),
            (title, kind, where_),
            "query {text:?}"
        );
    }
}

#[test]
fn apps_follow_the_specification() {
    let i = index();
    let titles: Vec<&str> = i
        .entries
        .iter()
        .filter(|e| e.kind == Kind::App)
        .map(|e| e.title.as_str())
        .collect();
    for shown in [
        "Firefox",
        "Ghostty",
        "Files",
        "Text Editor",
        "Image Viewer",
        "Calculator",
        "Music",
        "Nested",
        "New private window",
    ] {
        assert!(titles.contains(&shown), "{shown} is missing in {titles:?}");
    }
    // Hidden in the first folder hides the same id in the second; NoDisplay, other desktops,
    // links and missing TryExec programs stay out
    for gone in [
        "Hidden by the user",
        "Mime handler",
        "Only for KDE",
        "A link",
        "Not installed",
    ] {
        assert!(!titles.contains(&gone), "{gone} should not be there");
    }
    assert!(i.get("app:sub-nested.desktop").is_some());
    let private = i.get("app:firefox.desktop:new-private-window").unwrap();
    assert_eq!(place(private), "Apps \u{203a} Firefox");
    assert_eq!(
        private.run,
        Run::Spawn(vec!["firefox".into(), "--private-window".into()])
    );
    assert!(i.get("app:firefox.desktop").unwrap().enter);
}

#[test]
fn localised_names() {
    let mut c = config();
    c.locale = crate::desktop::Locale::parse("de_CH.UTF-8");
    let i = Index::build(&c);
    assert_eq!(i.get("app:strix-files.desktop").unwrap().title, "Dateien");
    // still found by its keywords
    assert_eq!(first(&i, "filesystem", Some(Kind::App)).title, "Dateien");
}

#[test]
fn the_top_level_and_menus() {
    let i = index();
    let top: Vec<&str> = i
        .browse(None, None)
        .iter()
        .map(|e| e.title.as_str())
        .collect();
    assert_eq!(
        top,
        [
            "Apps",
            "Style",
            "Capture",
            "Clipboard",
            "Settings",
            "Maintenance",
            "System",
            "Learn"
        ]
    );
    let theme = i.get("action:theme").unwrap();
    assert!(theme.enter && theme.run == Run::None);
    let inside: Vec<&str> = i
        .browse(Some("action:theme"), None)
        .iter()
        .map(|e| e.title.as_str())
        .collect();
    assert_eq!(
        &inside[..4],
        [
            "Theme picker",
            "Keep this plate",
            "Light or dark",
            "Nocturne"
        ]
    );
    let night = i.get("setting:display/night-light").unwrap();
    assert_eq!(
        (night.value.as_deref(), night.detail.as_deref()),
        (Some("Off"), Some("Warmer colours in the evening"))
    );
    assert_eq!(
        night.run,
        Run::Spawn(
            ["strix-settings", "--page", "display", "--row=night-light"]
                .map(String::from)
                .to_vec()
        )
    );
    assert_eq!(
        i.get("setting:display").unwrap().run,
        Run::Spawn(
            ["strix-settings", "--page", "display"]
                .map(String::from)
                .to_vec()
        )
    );
}

#[test]
fn setting_values_from_commands_and_their_timeout() {
    let start = Instant::now();
    let i = index();
    assert!(start.elapsed().as_millis() < 2500);
    assert_eq!(
        i.get("setting:appearance/theme").unwrap().value.as_deref(),
        Some("Nocturne")
    );
    // a command that is too slow leaves the value empty instead of holding up the index
    assert_eq!(i.get("setting:sound/output").unwrap().value, None);
}

/// Every command of the distro with each of its values once filled the search ("st" found 67)
#[test]
fn the_commands_of_the_distro_are_not_in_the_search() {
    let i = index();
    assert!(i.entries.iter().all(|e| e.kind != Kind::Command));
    let q = Query {
        text: "strix-theme".into(),
        ..Query::default()
    };
    assert!(i.query(&q, &Usage::default(), 0).is_empty());
}

fn titles(index: &Index, text: &str) -> Vec<String> {
    let q = Query {
        text: text.into(),
        ..Query::default()
    };
    let hits = index.query(&q, &Usage::default(), 0);
    hits.iter().map(|h| h.entry.title.clone()).collect()
}

/// The first letters of words count only while no title has a word that begins so
#[test]
fn scattered_letters_give_way_to_words() {
    let i = index();
    let titles = |text: &str| -> Vec<String> {
        let q = Query {
            text: text.into(),
            limit: 100,
            ..Query::default()
        };
        i.query(&q, &Usage::default(), 0)
            .iter()
            .filter(|h| !h.hits.is_empty())
            .map(|h| h.entry.title.to_lowercase())
            .collect()
    };
    let st = titles("st");
    assert!(st.contains(&"style".to_string()), "{st:?}");
    assert!(
        st.iter().all(|t| t.split(' ').any(|w| w.starts_with("st"))),
        "{st:?}"
    );
    // No word begins with these: the first letters of two words still find it
    assert!(titles("rs").contains(&"region screenshot".to_string()));
    // A part of a word, long enough to be meant
    assert!(titles("shot").contains(&"region screenshot".to_string()));
}

/// What a person types, with letters left out or swapped, and what it was meant to find
#[test]
fn typed_words_find_what_was_meant() {
    let i = index();
    for (text, title) in [
        ("night light", "Night light"),
        ("nightlight", "Night light"),
        ("nigt light", "Night light"),
        ("night ligth", "Night light"),
        ("wallpapr", "Next wallpaper"),
        ("wallpaepr", "Next wallpaper"),
        ("screnshot", "Region screenshot"),
        ("screenshto", "Region screenshot"),
        ("setings", "Settings"),
        ("settigns", "Settings"),
        ("wifi", "Network"),
        ("wi-fi", "Network"),
        ("volume", "Sound"),
        ("shutdown", "Shut down"),
        ("logout", "Log out"),
        ("sign out", "Log out"),
        ("reboot", "Restart"),
    ] {
        let found = titles(&i, text);
        assert!(found.iter().any(|t| t == title), "{text}: {found:?}");
    }
}

/// Letters in the right order somewhere in an entry are no hit: Search offers the web instead
#[test]
fn scattered_letters_find_nothing() {
    let i = index();
    for text in [
        "hello",
        "reset",
        "asdf",
        "less motion",
        "whatsapp",
        "discord",
        "!",
        "- -",
        "----",
    ] {
        let found = titles(&i, text);
        assert!(found.is_empty(), "{text}: {found:?}");
    }
}

/// What ends the session or the machine answers only to the beginning of its own words, not to a
/// guess, a part of a word or the name of its place
#[test]
fn what_ends_the_session_is_only_found_by_its_words() {
    let i = index();
    let ends = ["Log out", "Restart", "Shut down"];
    for text in [
        "less motion",
        "stem",
        "own",
        "tart",
        "restrat",
        "shutdonw",
        "lgout",
        "system",
        "logs",
    ] {
        let found = titles(&i, text);
        assert!(
            !found.iter().any(|t| ends.contains(&t.as_str())),
            "{text}: {found:?}"
        );
    }
    for (text, title) in [
        ("log", "Log out"),
        ("rest", "Restart"),
        ("power off", "Shut down"),
    ] {
        assert_eq!(titles(&i, text)[0], title);
    }
    let marked: Vec<&str> = i
        .entries
        .iter()
        .filter(|e| e.ends)
        .map(|e| e.title.as_str())
        .collect();
    assert_eq!(marked, ends);
}

#[test]
fn scope_filter_and_hits() {
    let i = index();
    let q = Query {
        text: "s".into(),
        filter: None,
        scope: Some("menu:system".into()),
        limit: 50,
    };
    let hits = i.query(&q, &Usage::default(), 0);
    assert!(!hits.is_empty());
    assert!(
        hits.iter()
            .all(|h| h.entry.ancestors.iter().any(|a| a == "menu:system"))
    );
    let q = Query {
        text: "rs".into(),
        ..Query::default()
    };
    let h = &i.query(&q, &Usage::default(), 0)[0];
    assert_eq!(h.hits, [0, 7]);
    let q = Query {
        text: "theme".into(),
        filter: Some(Kind::Setting),
        ..Query::default()
    };
    assert!(
        i.query(&q, &Usage::default(), 0)
            .iter()
            .all(|h| h.entry.kind == Kind::Setting)
    );
}

#[test]
fn usage_lifts_a_result() {
    let i = index();
    let q = Query {
        text: "s".into(),
        filter: Some(Kind::Action),
        scope: Some("menu:system".into()),
        limit: 20,
    };
    let before = i.query(&q, &Usage::default(), 0)[0].entry.id.clone();
    let mut u = Usage::default();
    let target = "action:hibernate";
    assert_ne!(before, target);
    for _ in 0..20 {
        u.record(target, 1_000);
    }
    assert_eq!(i.query(&q, &u, 1_000)[0].entry.id, target);
}

#[test]
fn hidden_entries_and_own_ones() {
    let dir = std::env::temp_dir().join(format!("search-own-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let f = dir.join("entries.toml");
    std::fs::write(
        &f,
        "hide = [\"app:firefox.desktop\"]\n[[entry]]\nid = \"vpn\"\ntitle = \"Connect VPN\"\ngroup = \"system\"\nwords = [\"network\"]\nrun = [\"nmcli\", \"connection\", \"up\", \"vpn\"]\n",
    )
    .unwrap();
    let mut c = config();
    c.own_entries = Some(f);
    let i = Index::build(&c);
    assert!(i.warnings.is_empty(), "{:?}", i.warnings);
    assert!(i.get("app:firefox.desktop").is_none());
    assert!(
        i.get("app:firefox.desktop:new-window").is_none(),
        "the app's actions go with it"
    );
    let vpn = i.get("own:vpn").unwrap();
    assert_eq!(place(vpn), "System");
    assert_eq!(first(&i, "vpn", None).id, "own:vpn");
    let _ = std::fs::remove_dir_all(dir);
}

#[test]
fn the_real_files_pass_the_check() {
    let mut c = config();
    c.settings = None;
    let i = Index::build(&c);
    assert!(i.check(false).is_empty(), "{:?}", i.check(false));
    assert_eq!(
        i.get("action:check-updates").unwrap().run,
        Run::Spawn(vec!["strix-app".into(), "update".into()])
    );
}

/// The update and the store are pages of the window Strix, or a terminal where there is none; Enter
/// goes there, whatever Settings has and whatever an app offers inside itself (games.desktop has a
/// "Store" and "Settings")
#[test]
fn the_update_and_the_store_come_first() {
    let mut c = config();
    c.settings = Some(here("../../shell/settings.toml"));
    let i = Index::build(&c);
    for (text, page) in [
        ("update", "update"),
        ("upgrade", "update"),
        ("check for updates", "update"),
        ("install", "store"),
        ("store", "store"),
        ("remove app", "store"),
    ] {
        assert_eq!(
            first(&i, text, None).run,
            Run::Spawn(vec!["strix-app".into(), page.into()]),
            "{text}"
        );
    }
    let own = first(&i, "settings", None);
    assert_eq!((own.title.as_str(), own.kind), ("Settings", Kind::Menu));
    // What the app offers is still found, by its own name and with that of the app
    let all = |text: &str| {
        let q = Query {
            text: text.into(),
            ..Query::default()
        };
        let hits = i.query(&q, &Usage::default(), 0);
        hits.iter().map(|h| h.entry.id.clone()).collect::<Vec<_>>()
    };
    let offered = String::from("app:games.desktop:Store");
    assert!(all("store").contains(&offered));
    assert_eq!(all("games store")[0], offered);
}

/// The window has the name of the distro, which some actions have in theirs: typing it opens the
/// window, and nothing else is called so
#[test]
fn strix_is_one_window() {
    let dir = std::env::temp_dir().join(format!("search-window-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    std::fs::write(
        dir.join("strix-app-pc.desktop"),
        "[Desktop Entry]\nType=Application\nName=Strix\nExec=strix-app-pc\nIcon=strix-app\n\
         Comment=What this PC does, the chat with GLaDOS, the store and the update\n",
    )
    .unwrap();
    let mut c = config();
    c.settings = Some(here("../../shell/settings.toml"));
    c.app_dirs.push(dir.clone());
    let i = Index::build(&c);
    for text in ["strix", "Strix", "stri"] {
        assert_eq!(
            first(&i, text, None).id,
            "app:strix-app-pc.desktop",
            "{text}"
        );
    }
    let named = i.entries.iter().filter(|e| e.title == "Strix").count();
    assert_eq!(named, 1);
    let _ = std::fs::remove_dir_all(dir);
}

#[test]
fn the_check_finds_emoji_and_twins() {
    let mut a = Entry::new("action:a", Kind::Action, "Launch \u{1F680}");
    a.run = Run::Spawn(vec!["true".into()]);
    let mut b = Entry::new("action:a", Kind::Action, "Twin");
    b.run = Run::Spawn(vec!["true".into()]);
    let mut c = Entry::new("action:c", Kind::Action, "Nowhere");
    c.parent = Some("menu:missing".into());
    c.run = Run::Spawn(vec!["definitely-not-installed-program".into()]);
    let i = Index::from_entries(vec![a, b, c], &[]);
    let problems = i.check(true).join("\n");
    assert!(
        problems.contains("action:a: the title has an emoji"),
        "{problems}"
    );
    assert!(problems.contains("action:a is there twice"), "{problems}");
    assert!(
        problems.contains("action:c sits in menu:missing"),
        "{problems}"
    );
    assert!(
        problems.contains("runs definitely-not-installed-program, which is not installed"),
        "{problems}"
    );
}

#[test]
fn five_thousand_entries_in_five_milliseconds() {
    let mut entries = index().entries;
    for n in 0..5000 {
        let mut e = Entry::new(
            format!("app:generated-{n}.desktop"),
            Kind::App,
            format!("Generated app number {n} with a longer name"),
        );
        e.words = "utility office tool graphics".into();
        e.run = Run::Spawn(vec!["true".into()]);
        entries.push(e);
    }
    let i = Index::from_entries(entries, &[]);
    let q = Query {
        text: "nl".into(),
        ..Query::default()
    };
    let u = Usage::default();
    i.query(&q, &u, 0);
    let runs = 20;
    let start = Instant::now();
    for _ in 0..runs {
        assert_eq!(i.query(&q, &u, 0)[0].entry.title, "Night light");
    }
    let each = start.elapsed().as_secs_f64() * 1000.0 / f64::from(runs);
    // the budget holds for the release build, which `nix build` tests; a debug build gets ten times
    let budget = if cfg!(debug_assertions) { 50.0 } else { 5.0 };
    assert!(each < budget, "{each:.2} ms per query");
}

#[test]
fn calls_over_the_socket() {
    let state = Arc::new(State::new(config()));
    let (a, b) = UnixStream::pair().unwrap();
    let s = Arc::clone(&state);
    std::thread::spawn(move || crate::server::client(s, a));
    let mut out = b.try_clone().unwrap();
    let mut lines = BufReader::new(b).lines();
    let mut ask = |call: Value| -> Value {
        writeln!(out, "{call}").unwrap();
        serde_json::from_str(&lines.next().unwrap().unwrap()).unwrap()
    };
    let r = ask(json!({"id": 1, "method": "query", "params": {"text": "shut"}}));
    assert_eq!(r["id"], 1);
    assert_eq!(r["result"]["results"][0]["title"], "Shut down");
    assert_eq!(r["result"]["results"][0]["path"], json!(["System"]));
    let r = ask(
        json!({"id": 2, "method": "activate", "params": {"id": "action:shut-down", "dry_run": true}}),
    );
    // It leads to the question of the session panel, not to the end itself
    let asks = [
        "qs",
        "-c",
        "strix",
        "ipc",
        "call",
        "bar",
        "ask",
        "shut-down",
    ];
    assert_eq!(r["result"]["ran"], json!(asks));
    let r = ask(json!({"id": 3, "method": "activate", "params": {"id": "menu:style"}}));
    assert_eq!(r["result"]["enter"], true);
    // an app with actions starts; with `inside` (Tab) its actions open
    let r = ask(
        json!({"id": 3, "method": "activate", "params": {"id": "app:firefox.desktop", "dry_run": true}}),
    );
    assert_eq!(r["result"]["enter"], false, "{r}");
    let r = ask(
        json!({"id": 3, "method": "activate", "params": {"id": "app:firefox.desktop", "inside": true, "dry_run": true}}),
    );
    assert_eq!(r["result"]["enter"], true, "{r}");
    let r = ask(json!({"id": 4, "method": "run", "params": {"text": "ls -l", "dry_run": true}}));
    assert_eq!(
        r["result"]["ran"],
        json!(["term", "-e", "sh", "-c", "ls -l"])
    );
    let r = ask(json!({"id": 5, "method": "nothing"}));
    assert_eq!(r["error"], "unknown method \"nothing\"");
    let r = ask(json!({"id": 6, "method": "query", "params": {"text": "x", "filter": "planet"}}));
    assert!(r["error"].as_str().unwrap().starts_with("unknown filter"));
    // a rebuild tells every client; the event comes before the answer
    writeln!(out, "{}", json!({"id": 7, "method": "reload"})).unwrap();
    let two: Vec<Value> = (0..2)
        .map(|_| serde_json::from_str(&lines.next().unwrap().unwrap()).unwrap())
        .collect();
    assert_eq!(two[0]["event"], "changed");
    assert_eq!(two[1]["id"], 7);
    assert!(two[1]["result"]["entries"].as_u64().unwrap() > 50);
}

#[test]
fn hotkeys_of_ones_own() {
    let dir = std::env::temp_dir().join(format!("search-added-keys-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    let mut cfg = config();
    cfg.keys_dir = Some(dir.clone());
    let state = State::new(cfg);
    let call = |method: &str, params: Value| state.handle(method, &params);

    let files = call(
        "add_key",
        json!({"title": "Files", "entry": "app:strix-files.desktop"}),
    )
    .unwrap();
    assert_eq!(files["id"], "added-1");
    assert!(
        call("set_key", json!({"id": "added-1", "keys": "Super Space"}))
            .unwrap_err()
            .contains("already \"Search\"")
    );
    call("set_key", json!({"id": "added-1", "keys": "Super Shift F"})).unwrap();
    // Taken now for the keys of Strix as well
    assert!(
        call("set_key", json!({"id": "search", "keys": "Super Shift F"}))
            .unwrap_err()
            .contains("already \"Files\"")
    );
    assert!(call("reset_key", json!({"id": "added-1"})).is_err());

    call(
        "add_key",
        json!({"title": "Processes", "run": "btop", "terminal": true}),
    )
    .unwrap();
    let rows = call("hotkeys", json!({})).unwrap();
    let rows = rows.as_array().unwrap();
    let mine: Vec<&Value> = rows.iter().filter(|r| r["added"] == true).collect();
    assert_eq!(mine.len(), 2);
    assert_eq!(mine[0]["group"], "Your hotkeys");
    assert_eq!(mine[0]["target"], "Apps › Files");
    assert_eq!(mine[0]["keys"], "Super Shift F");
    assert_eq!(mine[1]["target"], "Term: btop");
    // After every key of Strix
    let at = |id: &str| rows.iter().position(|r| r["id"] == id).unwrap();
    assert!(at("added-1") > at("search"));

    // What only opens inside Search, or is not there, is no hotkey
    assert!(
        call("add_key", json!({"title": "Style", "entry": "menu:style"}))
            .unwrap_err()
            .contains("only opens inside Search")
    );
    assert!(
        call(
            "add_key",
            json!({"title": "No", "entry": "app:nothing.desktop"})
        )
        .unwrap_err()
        .contains("nothing with the id")
    );
    assert!(call("add_key", json!({"title": "No", "planet": "earth"})).is_err());

    let left = call("remove_key", json!({"id": "added-1"})).unwrap();
    assert_eq!(left.as_array().unwrap().len(), 1);
    let lua = std::fs::read_to_string(dir.join("added-keys.lua")).unwrap();
    assert!(!lua.contains("strix-files"), "{lua}");
}
