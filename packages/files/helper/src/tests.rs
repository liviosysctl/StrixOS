use super::{
    change::{copy, free_name, rename, shift, split, taken, trip},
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
        json!({ "names": ["a"], "folders": 0 })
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

/// A folder on another file system: /dev/shm is one of its own on every Linux
fn far(name: &str) -> PathBuf {
    let far = PathBuf::from(format!(
        "/dev/shm/strix-files-{}-{name}",
        std::process::id()
    ));
    fs::create_dir(&far).unwrap();
    assert_ne!(
        fs::metadata(&far).unwrap().dev(),
        fs::metadata(std::env::temp_dir()).unwrap().dev()
    );
    far
}

fn names(dir: &Path) -> Vec<String> {
    let mut all: Vec<_> = fs::read_dir(dir)
        .unwrap()
        .flatten()
        .map(|e| as_text(e.file_name()))
        .collect();
    all.sort();
    all
}

#[test]
fn a_replacement_that_fails_leaves_the_old_one() {
    own_trash();
    let dir = place("fails");
    fs::create_dir(dir.join("in")).unwrap();
    fs::write(dir.join("in/a"), "old").unwrap();
    // A folder with a pipe in it cannot be copied whole to be moved, nor one nobody may read
    fs::write(dir.join("a"), "new").unwrap();
    fs::set_permissions(
        dir.join("a"),
        std::os::unix::fs::PermissionsExt::from_mode(0o0),
    )
    .unwrap();
    let got = copy(&[dir.join("a")], &dir.join("in"), "", "replace").unwrap();
    assert!(got["error"].is_string());
    assert_eq!(got["gone"], json!([]));
    assert_eq!(
        (names(&dir.join("in")), text(dir.join("in/a"))),
        (vec!["a".to_owned()], "old".to_owned())
    );
}

/// Where the drive cannot let two names change places it goes in steps, and each of them can be refused
#[test]
fn a_replacement_goes_in_steps_where_it_has_to() {
    own_trash();
    let dir = place("steps");
    let (new, to) = (dir.join("a"), dir.join("in"));
    fs::create_dir(&to).unwrap();
    let begin = || {
        fs::write(&new, "new").unwrap();
        fs::write(to.join("a"), "old").unwrap();
    };
    let no = Some(libc::EINVAL);
    begin();
    // Into the trash, exchange: refused, out of the trash, the old one into it, the new one to its place
    trip::set(&[None, no]);
    let got = shift(std::slice::from_ref(&new), &to, "", "replace").unwrap();
    assert_eq!(
        (got["error"].clone(), text(to.join("a"))),
        (Value::Null, "new".to_owned())
    );
    change::back(got["done"].as_array().unwrap(), "").unwrap();
    trash::restore(got["gone"].as_array().unwrap()).unwrap();
    assert_eq!(
        (text(&new), text(to.join("a"))),
        ("new".to_owned(), "old".to_owned())
    );
    // The last step is refused: the old one goes back, and the new one is where it was
    for wires in [
        vec![Some(libc::EACCES)],
        vec![None, Some(libc::EBUSY)],
        vec![None, no, None, Some(libc::EACCES)],
        vec![None, no, None, None, Some(libc::EIO)],
    ] {
        begin();
        let before = trash::trashed().unwrap()["entries"]
            .as_array()
            .unwrap()
            .iter()
            .filter(|e| e["from"] == json!(to.join("a")))
            .count();
        trip::set(&wires);
        let got = shift(std::slice::from_ref(&new), &to, "", "replace").unwrap();
        trip::set(&[]);
        assert!(got["error"].is_string(), "{wires:?}");
        assert_eq!(
            (got["gone"].clone(), got["done"].clone()),
            (json!([]), json!([]))
        );
        assert_eq!(
            (text(&new), text(to.join("a"))),
            ("new".to_owned(), "old".to_owned()),
            "{wires:?}"
        );
        let after = trash::trashed().unwrap()["entries"]
            .as_array()
            .unwrap()
            .iter()
            .filter(|e| e["from"] == json!(to.join("a")))
            .count();
        assert_eq!(before, after, "{wires:?}");
    }
}

#[test]
fn two_of_one_name_do_not_replace_each_other() {
    own_trash();
    let dir = place("twice");
    for (path, word) in [("one/a", "one"), ("two/a", "two"), ("in/a", "old")] {
        fs::create_dir_all(dir.join(path).parent().unwrap()).unwrap();
        fs::write(dir.join(path), word).unwrap();
    }
    let got = copy(
        &[dir.join("one/a"), dir.join("two/a")],
        &dir.join("in"),
        "",
        "replace",
    )
    .unwrap();
    assert_eq!(
        (text(dir.join("in/a")), text(dir.join("in/a (2)"))),
        ("one".to_owned(), "two".to_owned())
    );
    assert_eq!(got["gone"].as_array().unwrap().len(), 1);
}

#[test]
fn the_same_place_over_a_link_is_the_same_place() {
    own_trash();
    let dir = place("links");
    fs::create_dir(dir.join("a")).unwrap();
    fs::write(dir.join("a/f"), "only one").unwrap();
    std::os::unix::fs::symlink(dir.join("a"), dir.join("l")).unwrap();
    let (a, over) = (dir.join("a"), [dir.join("l/f")]);
    assert_eq!(taken(&over, &a).unwrap()["names"], json!([]));
    let got = shift(&over, &a, "", "replace").unwrap();
    assert_eq!(
        (got["gone"].clone(), names(&a)),
        (json!([]), vec!["f".to_owned()])
    );
    copy(&over, &a, "", "replace").unwrap();
    assert_eq!(names(&a), ["f", "f (2)"]);
    assert!(copy(std::slice::from_ref(&a), &dir.join("l"), "", "").unwrap()["error"].is_string());
    assert!(shift(&[a], &dir.join("l"), "", "").unwrap()["error"].is_string());
}

#[test]
fn only_what_is_as_it_was_goes_after_a_move() {
    let (dir, far) = (place("since"), far("since"));
    let from = dir.join("a");
    fs::create_dir_all(from.join("in")).unwrap();
    for name in ["written", "open", "in/quiet"] {
        fs::write(from.join(name), "one").unwrap();
    }
    // Two names of one file: that the first has gone is no change of the second
    fs::hard_link(from.join("in/quiet"), from.join("in/twin")).unwrap();
    let mut moved = change::Moved::default();
    let mut state = change::Copying::new("", &far, 0, true);
    let seat = || Ok(Some(change::Seat::Free(far.join("a"))));
    moved.carry(&from, seat, &mut state).unwrap();
    assert_eq!(names(&far).len(), 1);
    assert!(names(&far)[0].starts_with('.'), "it has no name yet");
    fs::write(from.join("written"), "two").unwrap();
    fs::write(from.join("in/new"), "came in").unwrap();
    let open = fs::File::options()
        .append(true)
        .open(from.join("open"))
        .unwrap();
    let mut one = moved.over.pop().unwrap();
    one.sift().unwrap();
    // It is let go of without a change; its copy is gone by now, so the original must not go either
    drop(open);
    moved.over.push(one);
    moved.land(&mut state).unwrap();
    assert_eq!(names(&far.join("a")), ["in"]);
    assert_eq!(names(&far.join("a/in")), ["quiet", "twin"]);
    assert_eq!(
        (names(&from), names(&from.join("in"))),
        (
            vec!["in".to_owned(), "open".to_owned(), "written".to_owned()],
            vec!["new".to_owned()]
        )
    );
    let (_, _, rest) = &moved.went[0];
    assert_eq!(
        rest.text(&from).unwrap(),
        "3 things in a changed or came in meanwhile and stay where they were"
    );
    // Undo joins them again, and what has the name now keeps it
    fs::write(from.join("in/quiet"), "another").unwrap();
    change::back(
        &[json!({ "from": from, "to": far.join("a"), "left": true })],
        "",
    )
    .unwrap();
    assert_eq!(
        names(&from.join("in")),
        ["new", "quiet", "quiet (2)", "twin"]
    );
    assert_eq!(text(from.join("in/quiet")), "another");
    assert_eq!(names(&far), Vec::<String>::new());
    // One file alone that is written in does not go at all
    let open = fs::File::options()
        .append(true)
        .open(from.join("open"))
        .unwrap();
    let got = shift(&[from.join("open")], &far, "", "").unwrap();
    assert_eq!(
        got["error"],
        "open changed meanwhile and stays where it was"
    );
    assert_eq!((names(&far), got["done"].clone()), (vec![], json!([])));
    drop(open);
    fs::remove_dir(&far).unwrap();
}

#[test]
fn a_copy_that_breaks_off_leaves_nothing_half() {
    use std::os::unix::fs::PermissionsExt;
    let dir = place("breaks");
    let mode = |path: &str, mode| {
        fs::set_permissions(dir.join(path), fs::Permissions::from_mode(mode)).unwrap()
    };
    // A folder nobody may write in is copied before the one that cannot be read
    fs::create_dir_all(dir.join("a/1/2")).unwrap();
    fs::create_dir(dir.join("in")).unwrap();
    fs::write(dir.join("a/1/2/f"), "f").unwrap();
    fs::write(dir.join("b"), "b").unwrap();
    mode("a/1/2", 0o555);
    mode("b", 0);
    let half = half::Half::within(&dir.join("in"), "");
    let mut state = change::Copying::new("", dir.as_path(), 0, false);
    state
        .one(&dir.join("a"), half.path())
        .unwrap_or_else(|_| panic!());
    assert_eq!(names(&dir.join("in")).len(), 1);
    drop(half);
    assert_eq!(names(&dir.join("in")), Vec::<String>::new());
    let got = copy(&[dir.join("a"), dir.join("b")], &dir.join("in"), "", "").unwrap();
    assert_eq!(got["error"], "You have no right to b");
    assert_eq!(
        (
            names(&dir.join("in")),
            got["made"].as_array().unwrap().len()
        ),
        (vec!["a".to_owned()], 1)
    );
}

#[test]
fn the_desktop_is_told_in_words() {
    let news = |ask: Value, got: Result<Value, String>| life::news(&ask, &got);
    let told = |a: &str, b: &str| Some((a.to_owned(), b.to_owned()));
    let copy = json!({ "do": "copy", "path": "/data/Backup" });
    assert_eq!(
        news(
            copy.clone(),
            Ok(json!({ "made": ["/data/Backup/film.mkv"], "error": null }))
        ),
        told("Copied to Backup", "film.mkv")
    );
    assert_eq!(
        news(
            copy.clone(),
            Ok(json!({ "made": ["/a", "/b"], "error": "Stopped" }))
        ),
        told("Not everything was copied", "Stopped.")
    );
    assert_eq!(
        news(copy, Err("There is not enough room for that".to_owned())),
        told("Nothing was copied", "There is not enough room for that.")
    );
    let shift = json!({ "do": "move", "path": "/data/Backup" });
    assert_eq!(
        news(
            shift,
            Ok(json!({ "done": [{ "to": "/data/Backup/a" }], "note": "b changed", "error": null }))
        ),
        told("Moved to Backup", "a. b changed.")
    );
    // What is quick is only worth a word when it failed
    assert_eq!(
        news(json!({ "do": "trash" }), Ok(json!({ "done": [1] }))),
        None
    );
    assert!(
        news(
            json!({ "do": "trash" }),
            Ok(json!({ "done": [], "error": "No" }))
        )
        .is_some()
    );
}

#[test]
fn there_is_no_trash_where_nobody_would_find_it() {
    own_trash();
    let (dir, far) = (place("nowhere"), far("nowhere"));
    fs::create_dir(far.join("sub")).unwrap();
    fs::write(far.join("sub/f"), "f").unwrap();
    std::os::unix::fs::symlink(far.join("sub"), dir.join("over")).unwrap();
    let got = trash::trash(&[dir.join("over/f")]).unwrap();
    assert_eq!(
        (got["none"].clone(), names(&far.join("sub"))),
        (json!(true), vec!["f".to_owned()])
    );
    // The other way round it is the trash of this drive, and it comes back to where it really lay
    fs::write(dir.join("g"), "g").unwrap();
    std::os::unix::fs::symlink(&dir, far.join("back")).unwrap();
    let got = trash::trash(&[far.join("back/g")]).unwrap();
    assert_eq!(
        got["done"][0]["from"],
        json!(dir.canonicalize().unwrap().join("g"))
    );
    trash::restore(got["done"].as_array().unwrap()).unwrap();
    assert_eq!(text(dir.join("g")), "g");
    let lost = json!({ "bin": far.join(".Trash-1"), "name": "f", "from": far.join("f") });
    assert!(trash::restore(&[lost]).unwrap()["error"].is_string());
    fs::remove_dir_all(&far).unwrap();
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

#[test]
fn a_move_to_another_drive_keeps_everything() {
    use std::os::unix::fs::{PermissionsExt, symlink};
    let (dir, far) = (place("near"), far("near"));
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
