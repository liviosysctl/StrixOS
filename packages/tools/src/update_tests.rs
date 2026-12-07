//! The decisions of the update with the theme repositories, with a stand-in for the machine:
//! when it fetches, when it rebuilds, that a theme repository never stops an update, and
//! `--themes` alone.

use super::*;
use crate::scratch::Scratch;
use crate::stand::Stand;

/// Runs one case in a folder of its own: the exit code, what was asked of the machine, and
/// flake.lock afterwards
fn case(with_repos: bool, themes: Option<Option<&str>>, mut stand: Stand) -> (u8, String, String) {
    let dir = Scratch::new().unwrap();
    let files = Files {
        lock: dir.path().join("flake.lock"),
        repos: dir.path().join("themes.json"),
    };
    fs::write(&files.lock, "old\n").unwrap();
    if with_repos {
        let repos = json!({ "version": 1, "repos": [{ "url": "https://x.org/a/b", "rev": "aaa", "themes": ["t"] }] });
        fs::write(&files.repos, repos.to_string()).unwrap();
    }
    stand.lock = files.lock.clone();
    stand.repos = files.repos.clone();
    let code = match update(&mut stand, &files, themes, None) {
        Ok(code) => code,
        Err(failure) => failure.code,
    };
    assert!(!files.saved().exists(), "flake.lock.prev was left behind");
    (
        code,
        stand.asked.join(", "),
        fs::read_to_string(&files.lock).unwrap(),
    )
}

fn ran(with_repos: bool, themes: Option<Option<&str>>, stand: Stand) -> (u8, String) {
    let (code, asked, _) = case(with_repos, themes, stand);
    (code, asked)
}

const ALL: Option<Option<&str>> = None;
const THEMES: Option<Option<&str>> = Some(None);

#[test]
fn without_repositories() {
    assert_eq!(ran(false, ALL, Stand::default()), (0, "nix".into()));
    let new = Stand {
        nix_changes: true,
        ..Stand::default()
    };
    assert_eq!(ran(false, ALL, new), (0, "nix, rebuild".into()));
}

#[test]
fn a_theme_repository_that_moved_needs_a_rebuild() {
    let asked = "theme repos update, nix";
    assert_eq!(ran(true, ALL, Stand::default()), (0, asked.into()));
    let moved = Stand {
        theme_rev: Some("bbb"),
        ..Stand::default()
    };
    assert_eq!(ran(true, ALL, moved), (0, format!("{asked}, rebuild")));
}

#[test]
fn a_problem_note_alone_needs_no_rebuild() {
    let noted = Stand {
        theme_problem: Some("x"),
        theme_fails: true,
        ..Stand::default()
    };
    assert_eq!(ran(true, ALL, noted), (0, "theme repos update, nix".into()));
}

#[test]
fn a_failing_repository_never_stops_the_update() {
    let failing = Stand {
        theme_fails: true,
        nix_changes: true,
        ..Stand::default()
    };
    assert_eq!(
        ran(true, ALL, failing),
        (0, "theme repos update, nix, rebuild".into())
    );
}

#[test]
fn a_failed_rebuild_keeps_the_old_lock() {
    let failing = Stand {
        nix_changes: true,
        rebuild_fails: true,
        ..Stand::default()
    };
    let (code, asked, lock) = case(true, ALL, failing);
    assert_eq!(
        (code, asked.as_str()),
        (3, "theme repos update, nix, rebuild")
    );
    assert_eq!(lock, "old\n");
}

#[test]
fn no_network() {
    let offline = Stand {
        nix_fails: true,
        ..Stand::default()
    };
    let (code, asked, lock) = case(true, ALL, offline);
    assert_eq!((code, asked.as_str()), (5, "theme repos update, nix"));
    assert_eq!(lock, "old\n");
}

#[test]
fn a_desktop_that_does_not_come_up_goes_back() {
    let broken = Stand {
        nix_changes: true,
        desktop_fails: true,
        ..Stand::default()
    };
    let (code, asked, lock) = case(false, ALL, broken);
    assert_eq!(
        (code, asked.as_str()),
        (7, "nix, rebuild, rebuild --rollback")
    );
    assert_eq!(lock, "old\n");
}

#[test]
fn only_the_themes() {
    assert_eq!(
        ran(true, THEMES, Stand::default()),
        (0, "theme repos update".into())
    );
    let moved = || Stand {
        theme_rev: Some("bbb"),
        ..Stand::default()
    };
    assert_eq!(
        ran(true, THEMES, moved()),
        (0, "theme repos update, rebuild".into())
    );
    let named = ran(true, Some(Some("Odd")), moved());
    assert_eq!(named, (0, "theme repos update Odd, rebuild".into()));
    let failing = Stand {
        theme_fails: true,
        ..Stand::default()
    };
    assert_eq!(ran(true, THEMES, failing), (6, "theme repos update".into()));
    // Without themes.json it still asks the engine
    assert_eq!(
        ran(false, THEMES, Stand::default()),
        (0, "theme repos update".into())
    );
}

#[test]
fn only_the_themes_on_a_system_without_themes() {
    let server = Stand {
        no_themes: true,
        ..Stand::default()
    };
    assert_eq!(ran(false, THEMES, server), (64, String::new()));
}

#[test]
fn an_interrupted_update_is_undone_first() {
    let dir = Scratch::new().unwrap();
    let files = Files {
        lock: dir.path().join("flake.lock"),
        repos: dir.path().join("themes.json"),
    };
    fs::write(&files.lock, "half\n").unwrap();
    fs::write(files.saved(), "old\n").unwrap();
    let mut stand = Stand {
        lock: files.lock.clone(),
        ..Stand::default()
    };
    assert_eq!(update(&mut stand, &files, ALL, None).ok(), Some(0));
    assert_eq!(fs::read_to_string(&files.lock).unwrap(), "old\n");
}

#[test]
fn a_named_commit_is_the_one_fetched_and_the_steps_are_told_in_order() {
    let dir = Scratch::new().unwrap();
    let files = Files {
        lock: dir.path().join("flake.lock"),
        repos: dir.path().join("themes.json"),
    };
    fs::write(&files.lock, "old\n").unwrap();
    let mut stand = Stand {
        lock: files.lock.clone(),
        nix_changes: true,
        ..Stand::default()
    };
    assert_eq!(update(&mut stand, &files, ALL, Some("abc")).ok(), Some(0));
    assert_eq!(stand.asked.join(", "), "nix abc, rebuild");
    // the build and the switch are told by the rebuild itself
    assert_eq!(stand.stages, [Stage::Fetch, Stage::Check, Stage::Firmware]);
}

#[test]
fn the_arguments() {
    let args = |words: &[&str]| {
        words
            .iter()
            .map(|word| word.to_string())
            .collect::<Vec<_>>()
    };
    assert_eq!(mode(&args(&[])), Some(Mode::Everything));
    assert_eq!(mode(&args(&["--themes"])), Some(Mode::Themes(None)));
    assert_eq!(
        mode(&args(&["--themes", "Odd"])),
        Some(Mode::Themes(Some("Odd".into())))
    );
    assert_eq!(mode(&args(&["--service"])), Some(Mode::Service(None)));
    let commit = "0123456789abcdef0123456789abcdef01234567";
    assert_eq!(
        mode(&args(&["--service", commit])),
        Some(Mode::Service(Some(commit.to_string())))
    );
    assert_eq!(mode(&args(&["--service", "main"])), None);
    assert_eq!(mode(&args(&["--help"])), Some(Mode::Help));
    assert_eq!(mode(&args(&["--nope"])), None);
}
