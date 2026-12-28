//! The service on a bus of its own, with a script in place of the window: what the window gets,
//! what the program gets, and that nothing stays behind.

mod rig;

use std::ffi::OsStr;
use std::fs;
use std::os::unix::ffi::OsStrExt;

use rig::{BACKEND, DESKTOP, MANAGER, Rig, alive, bytes, until};
use serde_json::json;

const CHOSEN: u32 = 0;
const CANCELLED: u32 = 1;
const OTHERWISE: u32 = 2;

/// The window stays open until it is made to end, with a program of its own beside it
const STAYS: &str = r#"sleep 60 & echo "$$ $!" > "$RIG/pids"; wait"#;

type Filter = (String, Vec<(u32, String)>);

fn filter(name: &str, kind: u32, pattern: &str) -> Filter {
    (name.to_owned(), vec![(kind, pattern.to_owned())])
}

#[test]
fn one_file_is_opened() {
    let rig = Rig::new(
        "one",
        r#"stat -c %a "${question%/*}" > "$RIG/mode"
        printf '{"paths":["/tmp/a b.txt"],"filter":null,"choices":{}}' > "$answer""#,
    );
    let mut caller = rig.caller();
    let call = caller.ask("OpenFile", "Pick", vec![("current_folder", bytes("/tmp"))]);
    let outcome = caller.outcome(call);
    assert_eq!(outcome.response(), CHOSEN);
    assert_eq!(outcome.uris(), ["file:///tmp/a%20b.txt"]);
    assert_eq!(outcome.get("writable"), Some(true));

    let question = rig.question("Pick");
    assert_eq!(question["kind"], "open");
    assert_eq!(question["many"], false);
    assert_eq!(question["folder"], "/tmp");
    assert_eq!(question["app"], "org.example.App");
    assert_eq!(rig.said("mode"), "700");
    assert_eq!(rig.left(), 0);
}

#[test]
fn many_files_are_opened() {
    let rig = Rig::new(
        "many",
        r#"printf '{"paths":["/a","/50%%","/Größe #1"]}' > "$answer""#,
    );
    let mut caller = rig.caller();
    let call = caller.ask("OpenFile", "Pick", vec![("multiple", Box::new(true))]);
    let outcome = caller.outcome(call);
    assert_eq!(outcome.response(), CHOSEN);
    assert_eq!(
        outcome.uris(),
        [
            "file:///a",
            "file:///50%25",
            "file:///Gr%C3%B6%C3%9Fe%20%231"
        ]
    );
    assert_eq!(rig.question("Pick")["many"], true);
}

#[test]
fn a_folder_is_chosen() {
    let rig = Rig::new("folder", r#"printf '{"paths":["/home/me/"]}' > "$answer""#);
    let mut caller = rig.caller();
    let call = caller.ask("OpenFile", "Pick", vec![("directory", Box::new(true))]);
    assert_eq!(caller.outcome(call).uris(), ["file:///home/me"]);
    assert_eq!(rig.question("Pick")["kind"], "folder");
}

#[test]
fn a_file_is_saved_with_its_filter_and_choices() {
    let rig = Rig::new(
        "save",
        r#"printf '{"paths":["/data/new.png"],"filter":1,"choices":{"copy":"true"}}' > "$answer""#,
    );
    let mut caller = rig.caller();
    let filters = vec![filter("All", 0, "*"), filter("PNG", 1, "image/png")];
    let choices = vec![(
        "copy".to_owned(),
        "Keep a copy".to_owned(),
        Vec::<(String, String)>::new(),
        "false".to_owned(),
    )];
    let call = caller.ask(
        "SaveFile",
        "Save",
        vec![
            ("accept_label", Box::new("_Export".to_owned())),
            ("current_file", bytes("/data/old.png")),
            ("filters", Box::new(filters)),
            ("choices", Box::new(choices)),
        ],
    );
    let outcome = caller.outcome(call);
    assert_eq!(outcome.response(), CHOSEN);
    assert_eq!(outcome.uris(), ["file:///data/new.png"]);
    assert_eq!(
        outcome.get("current_filter"),
        Some(filter("PNG", 1, "image/png"))
    );
    let choices = vec![("copy".to_owned(), "true".to_owned())];
    assert_eq!(outcome.get("choices"), Some(choices));

    let question = rig.question("Save");
    assert_eq!(question["kind"], "save");
    assert_eq!(question["accept"], "Export");
    assert_eq!(question["folder"], "/data");
    assert_eq!(question["name"], "old.png");
    assert_eq!(question["filter"], json!(null));
}

#[test]
fn several_files_are_saved_beside_what_is_there() {
    let rig = Rig::new(
        "saves",
        r#"printf '{"paths":["%s"]}' "$RIG/into" > "$answer""#,
    );
    let into = rig.dir.join("into");
    fs::create_dir(&into).unwrap();
    fs::write(into.join("a.txt"), "there before").unwrap();
    fs::write(into.join(OsStr::from_bytes(b"b\xff")), "").unwrap();
    let mut caller = rig.caller();
    let files = vec![b"a.txt\0".to_vec(), b"b\xff\0".to_vec(), b"c\0".to_vec()];
    let call = caller.ask("SaveFiles", "Save", vec![("files", Box::new(files))]);
    let outcome = caller.outcome(call);
    assert_eq!(outcome.response(), CHOSEN);
    let expected = ["a%20(2).txt", "b%FF%20(2)", "c"];
    let expected = expected.map(|name| format!("file://{}/{name}", into.display()));
    assert_eq!(outcome.uris(), expected);
    let question = rig.question("Save");
    assert_eq!(question["kind"], "saves");
    assert_eq!(question["names"], json!(["a.txt", "b\u{fffd}", "c"]));
    assert_eq!(fs::read(into.join("a.txt")).unwrap(), b"there before");
}

#[test]
fn a_window_that_ends_without_an_answer_was_cancelled() {
    let rig = Rig::new("cancelled", "exit 0");
    let mut caller = rig.caller();
    let call = caller.ask("OpenFile", "Pick", vec![]);
    let outcome = caller.outcome(call);
    assert_eq!(outcome.response(), CANCELLED);
    assert!(outcome.uris().is_empty());
    assert_eq!(rig.left(), 0);
}

#[test]
fn garbage_is_no_answer_and_does_no_harm() {
    let rig = Rig::new(
        "garbage",
        r#"case $title in
            Bytes) printf '\377\000{' > "$answer" ;;
            Empty) : > "$answer" ;;
            Folder) mkdir "$answer" ;;
            Relative) printf '{"paths":["a"]}' > "$answer" ;;
            Two) printf '{"paths":["/a","/b"]}' > "$answer" ;;
            *) printf '{"paths":["/a"]}' > "$answer" ;;
        esac"#,
    );
    let mut caller = rig.caller();
    for title in ["Bytes", "Empty", "Folder", "Relative", "Two"] {
        let call = caller.ask("OpenFile", title, vec![]);
        let outcome = caller.outcome(call);
        assert_eq!(outcome.response(), OTHERWISE, "{title}");
        assert!(outcome.uris().is_empty(), "{title}");
    }
    let call = caller.ask("OpenFile", "Good", vec![]);
    assert_eq!(caller.outcome(call).uris(), ["file:///a"]);
    assert_eq!(rig.left(), 0);
}

#[test]
fn the_caller_closes_the_window() {
    let rig = Rig::new("closed", STAYS);
    let mut caller = rig.caller();
    let call = caller.ask("OpenFile", "Pick", vec![]);
    let pids = rig.said("pids");
    caller.close("Pick").unwrap();
    assert_eq!(caller.outcome(call).response(), OTHERWISE);
    for pid in pids.split(' ') {
        until("the window to end", || !alive(pid));
    }
    until("the folder to go", || rig.left() == 0);
    let again = caller.close("Pick").unwrap_err();
    assert_eq!(again, "org.freedesktop.DBus.Error.UnknownMethod");
}

#[test]
fn a_window_that_does_not_want_to_end_is_made_to() {
    let rig = Rig::new(
        "stubborn",
        r#"trap '' TERM; echo $$ > "$RIG/pids"; while :; do sleep 0.1; done"#,
    );
    let mut caller = rig.caller();
    let call = caller.ask("SaveFile", "Save", vec![]);
    let pid = rig.said("pids");
    caller.close("Save").unwrap();
    // The caller does not wait for that
    assert_eq!(caller.outcome(call).response(), OTHERWISE);
    assert!(alive(&pid));
    until("the window to end", || !alive(&pid));
    until("the folder to go", || rig.left() == 0);
}

#[test]
fn two_questions_at_once_are_two_windows() {
    let rig = Rig::new(
        "two",
        r#"while [ ! -e "$RIG/go-$title" ]; do sleep 0.02; done
        printf '{"paths":["/%s"]}' "$title" > "$answer""#,
    );
    let mut caller = rig.caller();
    let mut other = rig.caller();
    let first = caller.ask("OpenFile", "First", vec![]);
    let second = other.ask("SaveFile", "Second", vec![]);
    let third = caller.ask("OpenFile", "Third", vec![]);
    for title in ["First", "Second", "Third"] {
        rig.question(title);
    }
    assert_eq!(rig.left(), 3);
    // Answered in another order than asked, and one closed in between
    fs::write(rig.dir.join("go-Second"), "").unwrap();
    assert_eq!(other.outcome(second).uris(), ["file:///Second"]);
    caller.close("Third").unwrap();
    assert_eq!(caller.outcome(third).response(), OTHERWISE);
    fs::write(rig.dir.join("go-First"), "").unwrap();
    assert_eq!(caller.outcome(first).uris(), ["file:///First"]);
}

#[test]
fn a_caller_that_leaves_takes_its_window_with_it() {
    let rig = Rig::new("leaves", STAYS);
    let caller = rig.caller();
    caller.ask("OpenFile", "Pick", vec![]);
    let pids = rig.said("pids");
    drop(caller);
    for pid in pids.split(' ') {
        until("the window to end", || !alive(pid));
    }
}

#[test]
fn the_windows_go_when_the_service_ends() {
    let rig = Rig::new("ends", STAYS);
    let mut caller = rig.caller();
    let call = caller.ask("OpenFile", "Pick", vec![]);
    let pids = rig.said("pids");
    let service = caller.process(BACKEND).cast_signed();
    // SAFETY: a signal to the service of this test
    unsafe { libc::kill(service, libc::SIGTERM) };
    assert_eq!(caller.outcome(call).response(), OTHERWISE);
    for pid in pids.split(' ') {
        until("the window to end", || !alive(pid));
    }
    until("the service to end", || !alive(&service.to_string()));
}

#[test]
fn without_the_program_the_question_ends_at_once() {
    let rig = Rig::with("missing", "", "/nowhere/strix-files");
    let mut caller = rig.caller();
    let call = caller.ask("OpenFile", "Pick", vec![]);
    assert_eq!(caller.outcome(call).response(), OTHERWISE);
    assert_eq!(rig.left(), 0);
    // An error lets the program try another way
    let shown = caller.show("ShowItems", vec!["file:///a"], "");
    assert_eq!(shown.unwrap_err(), "org.freedesktop.DBus.Error.Failed");
}

#[test]
fn files_are_shown_together_and_folders_each_alone() {
    let rig = Rig::new("shown", "");
    let mut caller = rig.caller();
    let files = vec!["file:///a%20b", "https://example.org/", "file:///c%FF"];
    caller.show("ShowItems", files, "token-1").unwrap();
    let items: Vec<Vec<u8>> = [&b"token=token-1"[..], b"--show", b"/a b", b"/c\xff"]
        .map(<[u8]>::to_vec)
        .to_vec();
    assert_eq!(rig.shown(1), std::slice::from_ref(&items));

    let folders = vec!["file:///home", "file://localhost/tmp"];
    caller.show("ShowFolders", folders, "").unwrap();
    let folder = |path: &[u8]| vec![b"token=".to_vec(), path.to_vec()];
    assert_eq!(rig.shown(3), [folder(b"/home"), folder(b"/tmp"), items]);

    caller
        .show("ShowItemProperties", vec!["file:///d"], "")
        .unwrap();
    assert_eq!(rig.shown(4)[0][1..], [b"--show".to_vec(), b"/d".to_vec()]);

    for none in [vec![], vec!["https://example.org/"], vec!["file://other/a"]] {
        let refused = caller.show("ShowItems", none, "").unwrap_err();
        assert_eq!(refused, "org.freedesktop.DBus.Error.InvalidArgs");
    }
}

#[test]
fn both_objects_say_what_they_can() {
    let rig = Rig::new("introspect", "");
    let mut caller = rig.caller();
    let introspectable = "org.freedesktop.DBus.Introspectable";
    for (name, path, method) in [
        (BACKEND, DESKTOP, "SaveFiles"),
        (MANAGER, "/org/freedesktop/FileManager1", "ShowItems"),
    ] {
        let call = caller.send(name, path, introspectable, "Introspect", ());
        let xml: String = caller.reply(call).unwrap().get1().unwrap();
        assert!(xml.contains(&format!("<method name=\"{method}\">")));
    }
    // One process has both names
    assert_eq!(caller.process(BACKEND), caller.process(MANAGER));
    let call = caller.send(BACKEND, DESKTOP, "org.example.Other", "Do", ());
    let error = caller.reply(call).unwrap_err();
    assert_eq!(error, "org.freedesktop.DBus.Error.UnknownMethod");
    let call = caller.ask("SaveFiles", "Save", vec![]);
    let error = caller.reply(call).unwrap_err();
    assert_eq!(error, "org.freedesktop.DBus.Error.InvalidArgs");
}
