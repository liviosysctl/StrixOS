use super::{
    change::{copy, free_name, rename, shift, split, taken},
    *,
};

/// A new folder of its own for each test
fn place(name: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!("strix-files-{}-{name}", std::process::id()));
    fs::create_dir_all(&dir).unwrap();
    dir
}

/// The tests share one trash of their own, never that of the person
fn own_trash() {
    static ONCE: std::sync::Once = std::sync::Once::new();
    ONCE.call_once(|| std::env::set_var("XDG_DATA_HOME", place("data")));
}

fn text(path: impl AsRef<Path>) -> String {
    fs::read_to_string(path).unwrap()
}

#[test]
fn a_taken_name_gets_a_number() {
    let dir = place("names");
    fs::write(dir.join("notes.md"), "a").unwrap();
    assert_eq!(free_name(&dir, "notes.md"), dir.join("notes (2).md"));
    fs::create_dir(dir.join("v1.2")).unwrap();
    assert_eq!(free_name(&dir, "v1.2"), dir.join("v1.2 (2)"));
    assert_eq!(free_name(&dir, ".env"), dir.join(".env"));
    assert_eq!(split("backup.tar.zst", false), ("backup", ".tar.zst"));
}

#[test]
fn nothing_is_written_over() {
    let dir = place("over");
    fs::write(dir.join("a"), "first").unwrap();
    fs::write(dir.join("b"), "second").unwrap();
    assert!(rename(&dir.join("a"), &dir.join("b")).is_err());
    assert_eq!(text(dir.join("b")), "second");
    fs::create_dir(dir.join("in")).unwrap();
    fs::write(dir.join("in/a"), "third").unwrap();
    assert_eq!(
        taken(&[dir.join("a"), dir.join("b")], &dir.join("in")).unwrap(),
        json!(["a"])
    );
    copy(&[dir.join("a")], &dir.join("in"), "", "both").unwrap();
    shift(&[dir.join("a")], &dir.join("in"), "", "").unwrap();
    assert_eq!(text(dir.join("in/a")), "third");
    assert_eq!(text(dir.join("in/a (2)")), "first");
    assert_eq!(text(dir.join("in/a (3)")), "first");
}

#[test]
fn what_is_replaced_goes_to_the_trash() {
    own_trash();
    let dir = place("replace");
    fs::create_dir(dir.join("in")).unwrap();
    fs::write(dir.join("a"), "new").unwrap();
    fs::write(dir.join("in/a"), "old").unwrap();
    assert_eq!(
        copy(&[dir.join("a")], &dir.join("in"), "", "skip").unwrap()["made"],
        json!([])
    );
    assert_eq!(text(dir.join("in/a")), "old");
    let got = copy(&[dir.join("a")], &dir.join("in"), "", "replace").unwrap();
    assert_eq!(text(dir.join("in/a")), "new");
    trash::restore(got["gone"].as_array().unwrap()).unwrap();
    assert_eq!(text(dir.join("in/a (2)")), "old");
}

#[test]
fn a_folder_does_not_go_into_itself() {
    let dir = place("itself");
    fs::create_dir_all(dir.join("a/b")).unwrap();
    assert!(copy(&[dir.join("a")], &dir.join("a/b"), "", "").unwrap()["error"].is_string());
    assert!(shift(&[dir.join("a")], &dir.join("a/b"), "", "").unwrap()["error"].is_string());
    assert!(dir.join("a/b").is_dir());
}

#[test]
fn a_move_can_be_taken_back() {
    let dir = place("back");
    fs::create_dir(dir.join("in")).unwrap();
    fs::write(dir.join("a"), "a").unwrap();
    fs::write(dir.join("in/a"), "other").unwrap();
    let got = shift(&[dir.join("a")], &dir.join("in"), "", "both").unwrap();
    assert_eq!(got["done"][0]["to"], json!(dir.join("in/a (2)")));
    assert_eq!(
        change::back(got["done"].as_array().unwrap(), "").unwrap(),
        1
    );
    assert_eq!(
        (text(dir.join("a")), text(dir.join("in/a"))),
        ("a".to_owned(), "other".to_owned())
    );
}

/// /dev/shm is a file system of its own on every Linux
#[test]
fn a_move_to_another_drive_keeps_everything() {
    use std::os::unix::fs::{PermissionsExt, symlink};
    let (dir, far) = (
        place("near"),
        PathBuf::from(format!("/dev/shm/strix-files-{}", std::process::id())),
    );
    fs::create_dir(&far).unwrap();
    assert_ne!(
        fs::metadata(&far).unwrap().dev(),
        fs::metadata(&dir).unwrap().dev()
    );
    fs::create_dir_all(dir.join("a/deep")).unwrap();
    fs::write(dir.join("a/deep/run.sh"), "echo").unwrap();
    fs::set_permissions(dir.join("a/deep/run.sh"), fs::Permissions::from_mode(0o750)).unwrap();
    symlink("deep/run.sh", dir.join("a/link")).unwrap();
    let got = shift(&[dir.join("a")], &far, "", "").unwrap();
    assert!(!dir.join("a").exists());
    assert_eq!(text(far.join("a/link")), "echo");
    assert_eq!(
        fs::metadata(far.join("a/deep/run.sh")).unwrap().mode() & 0o777,
        0o750
    );
    change::back(got["done"].as_array().unwrap(), "").unwrap();
    assert_eq!(text(dir.join("a/link")), "echo");
    // What cannot be copied stays, and nothing half is left on the other side
    let _held = std::os::unix::net::UnixListener::bind(dir.join("a/socket")).unwrap();
    assert!(shift(&[dir.join("a")], &far, "", "").unwrap()["error"].is_string());
    assert!(dir.join("a/link").exists() && !far.join("a").exists());
    fs::remove_dir(&far).unwrap();
}

#[test]
fn a_stopped_copy_leaves_nothing_half() {
    let dir = place("stopped");
    fs::create_dir(dir.join("in")).unwrap();
    fs::write(dir.join("a"), "a").unwrap();
    change::stop("job-stopped");
    assert_eq!(
        copy(&[dir.join("a")], &dir.join("in"), "job-stopped", "").unwrap()["error"],
        "Stopped"
    );
    assert_eq!(fs::read_dir(dir.join("in")).unwrap().count(), 0);
}

#[test]
fn the_trash_gives_everything_back() {
    own_trash();
    let dir = place("trash");
    let file = dir.join("über 100 %.txt");
    for word in ["one", "two"] {
        fs::write(&file, word).unwrap();
        assert_eq!(
            trash::trash(std::slice::from_ref(&file)).unwrap()["error"],
            Value::Null
        );
    }
    assert!(!file.exists());
    let held = trash::trashed().unwrap();
    let held = held["entries"]
        .as_array()
        .unwrap()
        .iter()
        .filter(|e| e["from"] == json!(file));
    let back: Vec<Value> = held
        .map(|e| json!({ "bin": e["bin"], "name": e["kept"], "from": e["from"] }))
        .collect();
    assert_eq!(back.len(), 2);
    trash::restore(&back).unwrap();
    let mut texts = [text(&file), text(dir.join("über 100 % (2).txt"))];
    texts.sort();
    assert_eq!(texts, ["one", "two"]);
}

#[test]
fn a_search_reads_names_and_lines() {
    let dir = place("find");
    fs::create_dir_all(dir.join("deep/target")).unwrap();
    fs::write(dir.join("deep/plan.md"), "one\nThe Moon rises late\n").unwrap();
    fs::write(dir.join("deep/target/moon.txt"), "").unwrap();
    let shared = Shared::default();
    let hits = |words: &str, inside: bool| {
        find(&dir, words, inside, &shared).unwrap()["hits"]
            .as_array()
            .unwrap()
            .clone()
    };
    assert_eq!(hits("moon", false).len(), 0);
    assert_eq!(hits("moon rises", true)[0]["line"]["number"], 2);
    assert_eq!(hits("PLAN", false).len(), 1);
    assert_eq!(hits("  ", true).len(), 0);
    for name in ["tide 10", "deep/tide 1", "tide 9"] {
        fs::write(dir.join(name), "").unwrap();
    }
    let tides: Vec<Value> = hits("tide", false)
        .iter()
        .map(|h| h["name"].clone())
        .collect();
    assert_eq!(tides, ["tide 9", "tide 10", "tide 1"]);
}

#[test]
fn an_archive_goes_there_and_back() {
    let dir = place("archive");
    fs::create_dir(dir.join("@photos")).unwrap();
    fs::write(dir.join("@photos/one.txt"), "one").unwrap();
    fs::write(dir.join("-n"), "dash").unwrap();
    for name in ["all.zip", "all.tar.zst", "all.7z"] {
        archive::pack(&[dir.join("@photos"), dir.join("-n")], name, "").unwrap();
        let names = archive::inside(&dir.join(name)).unwrap();
        assert!(
            names["names"]
                .as_array()
                .unwrap()
                .iter()
                .any(|n| n == "@photos/one.txt"),
            "{name}: {names}"
        );
        let out = archive::unpack(&dir.join(name), "", "").unwrap();
        assert_eq!(
            text(Path::new(out.as_str().unwrap()).join("@photos/one.txt")),
            "one"
        );
    }
    // One thing alone lies there by itself
    archive::pack(&[dir.join("@photos")], "one.zip", "").unwrap();
    assert_eq!(
        archive::unpack(&dir.join("one.zip"), "", "").unwrap(),
        json!(dir.join("@photos (2)"))
    );
    // What is none leaves nothing behind
    fs::write(dir.join("bad.zip"), "no").unwrap();
    assert!(archive::unpack(&dir.join("bad.zip"), "", "").is_err());
    assert!(!dir.join("bad").exists());
}

#[test]
fn a_program_of_the_terminal_gets_the_file() {
    let file = Path::new("/tmp/a \"b\" $c.md");
    assert_eq!(
        extras::words("nvim %F", "Neovim", file),
        ["nvim", "/tmp/a \"b\" $c.md"]
    );
    assert_eq!(
        extras::words(
            r#""/opt/my \"own\" one" --title=%c %i 100%% %u"#,
            "It",
            file
        ),
        [
            r#"/opt/my "own" one"#,
            "--title=It",
            "100%",
            "/tmp/a \"b\" $c.md"
        ]
    );
}

#[test]
fn a_name_that_is_no_text_does_not_stand_in_the_way() {
    use std::os::unix::ffi::OsStrExt;
    own_trash();
    let dir = place("bytes");
    let odd = dir.join(OsStr::from_bytes(b"M\xfcller.pdf"));
    fs::write(&odd, "x").unwrap();
    let shared = Shared::default();
    let got = list(&dir, None, &shared).unwrap();
    assert_eq!(got["entries"][0]["name"], "M\u{fffd}ller.pdf");
    let said = got["entries"][0]["path"].as_str().unwrap();
    assert_eq!(from_text(said), odd);
    // To the trash and back under the name it had
    let gone = trash::trash(&[from_text(said)]).unwrap();
    assert!(!odd.exists());
    trash::restore(gone["done"].as_array().unwrap()).unwrap();
    assert_eq!(text(&odd), "x");
    let made = copy(&[odd], &dir, "", "both").unwrap();
    assert!(from_text(made["made"][0].as_str().unwrap()).exists());
}
