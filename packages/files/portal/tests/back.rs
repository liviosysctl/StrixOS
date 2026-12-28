//! The way back, when the window of Files is not to be had: the dialog of GTK asks, which this test
//! plays itself, and somebody who wanted to see a folder gets a message.

mod rig;

use std::fs;
use std::io::{Read, Write};
use std::os::unix::net::UnixListener;
use std::os::unix::process::CommandExt;
use std::process::Command;
use std::thread;
use std::time::{Duration, Instant};

use dbus::Message;
use dbus::arg::{PropMap, RefArg, Variant};
use rig::{
    BACKEND, Caller, GTK, NOTIFICATIONS, Rig, alive, bytes, content, handle, question, until,
};

const CHOSEN: u32 = 0;
const CANCELLED: u32 = 1;
const OTHERWISE: u32 = 2;

const UNKNOWN: &str = "org.freedesktop.DBus.Error.UnknownMethod";
/// What the log says each time
const INSTEAD: &str = "; the dialog of GTK asks instead";

type Options = Vec<(&'static str, Box<dyn RefArg>)>;

/// What the dialog of GTK answers when somebody chooses this
fn chosen(call: &Message, uri: &str) -> Message {
    let mut results = PropMap::new();
    results.insert("uris".into(), Variant(Box::new(vec![uri.to_owned()])));
    call.method_return().append2(CHOSEN, results)
}

/// How often GTK was asked, as the log tells it
fn passed_on(rig: &Rig) -> usize {
    let log = rig.log();
    log.iter().filter(|line| line.ends_with(INSTEAD)).count()
}

#[test]
fn a_window_that_fails_makes_room_for_gtk() {
    let rig = Rig::new(
        "fails",
        r#"case $title in
            Exit) exit 1 ;;
            Crash) kill -USR1 $$ ;;
            Killed) kill -KILL $$ ;;
            Bytes) printf '\377\000{' > "$answer" ;;
            Empty) : > "$answer" ;;
            Folder) mkdir "$answer" ;;
            Relative) printf '{"paths":["Secret"]}' > "$answer" ;;
            Two) printf '{"paths":["/Secret","/b"]}' > "$answer" ;;
        esac"#,
    );
    let mut gtk = rig.stand_in(GTK);
    let mut caller = rig.caller();
    let titles = [
        "Exit", "Crash", "Killed", "Bytes", "Empty", "Folder", "Relative", "Two",
    ];
    for (count, title) in titles.iter().enumerate() {
        let call = caller.ask("OpenFile", title, vec![]);
        let asked = gtk.called("OpenFile");
        assert_eq!(asked.path().unwrap().to_string(), rig::DESKTOP, "{title}");
        assert_eq!(rig.left(), 0, "{title}");
        gtk.say(chosen(&asked, "file:///from/gtk"));
        let outcome = caller.outcome(call);
        assert_eq!(outcome.response(), CHOSEN, "{title}");
        assert_eq!(outcome.uris(), ["file:///from/gtk"], "{title}");
        assert_eq!(passed_on(&rig), count + 1, "{title}");
    }
    assert!(gtk.quiet());
    // One line each, and nothing in it of what was asked or answered
    let log = rig.log();
    assert_eq!(log.len(), titles.len(), "{log:?}");
    assert!(!log.iter().any(|l| l.contains("Secret") || l.contains('/')));
}

#[test]
fn a_command_that_is_not_there_makes_room_for_gtk() {
    let rig = Rig::with("nowhere", "", "/nowhere/strix-files");
    let mut gtk = rig.stand_in(GTK);
    let mut caller = rig.caller();
    let call = caller.ask("SaveFile", "Save", vec![]);
    let asked = gtk.called("SaveFile");
    // Somebody who cancels there has cancelled
    gtk.say(asked.method_return().append2(CANCELLED, PropMap::new()));
    assert_eq!(caller.outcome(call).response(), CANCELLED);
    assert_eq!(passed_on(&rig), 1);
}

#[test]
fn who_cancels_is_not_asked_again() {
    let rig = Rig::new(
        "cancels",
        r#"case $title in
            Closed) exit 0 ;;
            Nothing) printf '{"paths":[]}' > "$answer"; exit 1 ;;
            Told) kill -TERM $$ ;;
            Answered) printf '{"paths":["/a"]}' > "$answer"; kill -USR1 $$ ;;
        esac"#,
    );
    let mut gtk = rig.stand_in(GTK);
    let mut caller = rig.caller();
    for title in ["Closed", "Nothing", "Told"] {
        let call = caller.ask("OpenFile", title, vec![]);
        assert_eq!(caller.outcome(call).response(), CANCELLED, "{title}");
    }
    // An answer counts, however the window ends after it
    let call = caller.ask("OpenFile", "Answered", vec![]);
    assert_eq!(caller.outcome(call).uris(), ["file:///a"]);
    assert!(gtk.quiet());
    assert_eq!(rig.log(), Vec::<String>::new());
}

/// Every option there is, one that nobody knows, and bytes that are no text
fn options(method: &str) -> Options {
    let filter = |name: &str| (name.to_owned(), vec![(0u32, "*.png".to_owned())]);
    let pair = |a: &str, b: &str| (a.to_owned(), b.to_owned());
    let encodings = vec![pair("utf8", "Unicode"), pair("latin1", "Western")];
    let mut options: Options = vec![
        ("accept_label", Box::new("_Import".to_owned())),
        ("modal", Box::new(true)),
        ("current_folder", Box::new(b"/M\xfcller\0".to_vec())),
        (
            "choices",
            Box::new(vec![
                (
                    "enc".to_owned(),
                    "Encoding".to_owned(),
                    encodings,
                    "latin1".to_owned(),
                ),
                (
                    "copy".to_owned(),
                    "Copy".to_owned(),
                    vec![],
                    "false".to_owned(),
                ),
            ]),
        ),
        ("of_tomorrow", Box::new((7u64, vec![1.5f64], -3i16))),
    ];
    if method == "SaveFiles" {
        let files = vec![b"a.txt\0".to_vec(), b"b\xff\0".to_vec()];
        options.push(("files", Box::new(files)));
        return options;
    }
    options.push(("filters", Box::new(vec![filter("Pictures"), filter("All")])));
    options.push(("current_filter", Box::new(filter("All"))));
    if method == "OpenFile" {
        options.push(("multiple", Box::new(true)));
        options.push(("directory", Box::new(true)));
    } else {
        options.push(("current_name", Box::new("new.png".to_owned())));
        options.push(("current_file", Box::new(b"/M\xfcller/\xff.png\0".to_vec())));
    }
    options
}

#[test]
fn gtk_gets_the_question_and_the_program_the_answer_as_they_are() {
    let rig = Rig::new("same", "exit 1");
    let mut gtk = rig.stand_in(GTK);
    let mut caller = rig.caller();
    for method in ["OpenFile", "SaveFile", "SaveFiles"] {
        let asks = question(method, "Pick", options(method));
        let expected = content(&asks);
        assert_eq!(expected.len(), 5);
        let call = caller.say(asks);
        let asked = gtk.called(method);
        assert_eq!(content(&asked), expected, "{method}");

        let mut results: PropMap = options(method)
            .into_iter()
            .map(|(key, value)| (key.to_owned(), Variant(value)))
            .collect();
        let uris = vec!["file:///M%FCller".to_owned(), "file:///b".to_owned()];
        results.insert("uris".into(), Variant(Box::new(uris)));
        results.insert("none".into(), Variant(Box::new(Vec::<String>::new())));
        let answer = asked.method_return().append2(CHOSEN, results);
        let expected = content(&answer);
        gtk.say(answer);
        assert_eq!(content(&caller.outcome(call).0), expected, "{method}");
    }
}

#[test]
fn two_questions_at_gtk_get_their_own_answers() {
    let rig = Rig::new("both", "exit 1");
    let mut gtk = rig.stand_in(GTK);
    let (mut one, mut other) = (rig.caller(), rig.caller());
    let first = one.ask("OpenFile", "First", vec![]);
    let asked_first = gtk.called("OpenFile");
    let second = other.ask("OpenFile", "Second", vec![]);
    let asked_second = gtk.called("OpenFile");
    gtk.say(chosen(&asked_second, "file:///second"));
    assert_eq!(other.outcome(second).uris(), ["file:///second"]);
    gtk.say(chosen(&asked_first, "file:///first"));
    assert_eq!(one.outcome(first).uris(), ["file:///first"]);
}

/// Waits until the dialog of GTK is told to close, which is not known to it at first
fn closes(gtk: &mut Caller, title: &str) {
    for refused in [true, true, false] {
        let close = gtk.called("Close");
        assert_eq!(close.path().unwrap().to_string(), handle(title));
        gtk.say(if refused {
            close.error(&UNKNOWN.into(), c"not yet")
        } else {
            close.method_return()
        });
    }
}

#[test]
fn the_caller_closes_the_dialog_of_gtk() {
    let rig = Rig::new("gtk-closed", "exit 1");
    let mut gtk = rig.stand_in(GTK);
    let mut caller = rig.caller();
    let call = caller.ask("OpenFile", "Pick", vec![]);
    let asked = gtk.called("OpenFile");
    caller.close("Pick").unwrap();
    // The caller does not wait for GTK
    assert_eq!(caller.outcome(call).response(), OTHERWISE);
    closes(&mut gtk, "Pick");
    // The answer to the question comes too late for anybody
    gtk.say(asked.method_return().append2(OTHERWISE, PropMap::new()));
    assert!(gtk.quiet());
    assert_eq!(caller.close("Pick").unwrap_err(), UNKNOWN);

    // One that has answered is not told again, whatever it says to that
    let call = caller.ask("OpenFile", "Late", vec![]);
    let asked = gtk.called("OpenFile");
    caller.close("Late").unwrap();
    assert_eq!(caller.outcome(call).response(), OTHERWISE);
    let close = gtk.called("Close");
    gtk.say(chosen(&asked, "file:///late"));
    gtk.say(close.error(&UNKNOWN.into(), c"gone"));
    assert!(gtk.quiet());
}

#[test]
fn the_dialog_of_gtk_goes_with_the_caller_and_with_the_service() {
    let rig = Rig::new("gtk-leaves", "exit 1");
    let mut gtk = rig.stand_in(GTK);
    let mut caller = rig.caller();
    caller.ask("OpenFile", "Pick", vec![]);
    gtk.called("OpenFile");
    let service = caller.process(BACKEND).cast_signed();
    drop(caller);
    closes(&mut gtk, "Pick");

    let mut caller = rig.caller();
    let call = caller.ask("OpenFile", "Other", vec![]);
    gtk.called("OpenFile");
    // SAFETY: a signal to the service of this test
    unsafe { libc::kill(service, libc::SIGTERM) };
    assert_eq!(caller.outcome(call).response(), OTHERWISE);
    let close = gtk.called("Close");
    assert_eq!(close.path().unwrap().to_string(), handle("Other"));
}

#[test]
fn without_gtk_the_question_ends() {
    let rig = Rig::new("alone", "exit 1");
    let mut caller = rig.caller();
    let call = caller.ask("OpenFile", "Nobody", vec![]);
    let outcome = caller.outcome(call);
    assert_eq!(outcome.response(), OTHERWISE);
    assert!(outcome.uris().is_empty());
    let log = rig.log();
    assert_eq!(log.len(), 2, "{log:?}");
    assert!(log[1].starts_with("nor is the dialog of GTK to be had: org.freedesktop.DBus.Error."));

    // It is there, but cannot be started
    let name = format!("services/{GTK}.service");
    let service = format!("[D-BUS Service]\nName={GTK}\nExec=/bin/sh -c 'exit 1'\n");
    fs::write(rig.dir.join(name), service).unwrap();
    let call = caller.ask("OpenFile", "Broken", vec![]);
    assert_eq!(caller.outcome(call).response(), OTHERWISE);
}

#[test]
fn a_dialog_of_gtk_that_crashes_ends_the_question() {
    let rig = Rig::new("gtk-crash", "exit 1");
    let mut gtk = rig.stand_in(GTK);
    let mut caller = rig.caller();
    let call = caller.ask("OpenFile", "Pick", vec![]);
    gtk.called("OpenFile");
    drop(gtk);
    assert_eq!(caller.outcome(call).response(), OTHERWISE);
}

#[test]
fn a_window_that_does_not_come_up_makes_room_for_gtk() {
    let rig = Rig::new("blind", r#"echo $$ > "$RIG/pid-$title"; exec sleep 60"#);
    // Hyprland, which has a window of the one and none of the other
    let socket = rig.dir.join("run/hypr/rig");
    fs::create_dir_all(&socket).unwrap();
    let hyprland = UnixListener::bind(socket.join(".socket.sock")).unwrap();
    let mut gtk = rig.stand_in(GTK);
    let mut caller = rig.caller();
    let began = Instant::now();
    let seen = caller.ask("OpenFile", "Seen", vec![]);
    let blind = caller.ask("OpenFile", "Blind", vec![]);
    let [seen_pid, blind_pid] = ["pid-Seen", "pid-Blind"].map(|name| rig.said(name));
    let windows = format!(r#"[{{"pid":-1}},{{"pid":1}},{{"pid":{seen_pid},"class":"x"}}]"#);
    let answers = thread::spawn(move || {
        for _ in 0..2 {
            let (mut asked, _) = hyprland.accept().unwrap();
            let mut words = [0; 9];
            asked.read_exact(&mut words).unwrap();
            assert_eq!(&words, b"j/clients");
            asked.write_all(windows.as_bytes()).unwrap();
        }
    });

    let asked = gtk.called("OpenFile");
    assert!(began.elapsed() >= Duration::from_secs(10));
    assert_eq!(content(&asked)[3], "\"Blind\"");
    until("the window to end", || !alive(&blind_pid));
    gtk.say(chosen(&asked, "file:///gtk"));
    assert_eq!(caller.outcome(blind).uris(), ["file:///gtk"]);
    // The other one has all the time it wants
    answers.join().unwrap();
    assert!(gtk.quiet());
    assert!(alive(&seen_pid));
    assert_eq!(rig.log(), [format!("no window came up{INSTEAD}")]);
    caller.close("Seen").unwrap();
    assert_eq!(caller.outcome(seen).response(), OTHERWISE);
}

/// Exactly one message about a window that does not come
fn one_message(desktop: &mut Caller) {
    let notify = content(&desktop.called("Notify"));
    assert_eq!(notify.len(), 8);
    assert!(notify[2].contains("strix-files"), "{notify:?}");
    assert!(notify[3].contains("Files could not open"), "{notify:?}");
    assert!(desktop.quiet());
}

#[test]
fn somebody_who_wanted_to_see_a_folder_is_told_once() {
    let rig = Rig::with("told", "", "/nowhere/strix-files");
    let mut desktop = rig.stand_in(NOTIFICATIONS);
    let mut caller = rig.caller();
    let shown = caller.show("ShowItems", vec!["file:///Secret"], "");
    assert_eq!(shown.unwrap_err(), "org.freedesktop.DBus.Error.Failed");
    one_message(&mut desktop);
    let log = rig.log();
    assert_eq!(log.len(), 1, "{log:?}");
    assert!(log[0].starts_with("the window could not start: "));
    assert!(!log[0].contains("Secret"));
}

#[test]
fn the_real_command_tells_it_itself() {
    let rig = Rig::real(
        "real",
        r#"case $FILES_AT in /usr) exit 0 ;; esac; echo broken >&2; exit 255"#,
    );
    let mut desktop = rig.stand_in(NOTIFICATIONS);
    let mut caller = rig.caller();
    // Two folders are two windows, and still one message
    let folders = vec!["file:///tmp", "file:///"];
    caller.show("ShowFolders", folders, "").unwrap();
    one_message(&mut desktop);
    caller.show("ShowItems", vec!["file:///tmp/a"], "").unwrap();
    one_message(&mut desktop);
    let why = "strix-files: the window ended with exit status: 255";
    assert_eq!(rig.log().iter().filter(|line| *line == why).count(), 2);

    // A person starts it, and there is no Quickshell at all
    fs::remove_file(rig.dir.join("bin/qs")).unwrap();
    let ended = rig.command().env("PATH", rig.dir.join("bin")).output();
    let ended = ended.unwrap();
    assert_eq!(ended.status.code(), Some(69));
    let said = String::from_utf8(ended.stderr).unwrap();
    assert!(said.starts_with("strix-files: qs: "), "{said}");
    one_message(&mut desktop);

    // What is wrong on the command line is said where it was typed
    let ended = rig.command().arg("smb://nas/films").output().unwrap();
    assert_eq!(ended.status.code(), Some(64));
    assert!(desktop.quiet());
}

#[test]
fn a_window_that_is_closed_is_no_message() {
    let rig = Rig::real(
        "fine",
        r#"echo $$ > "$RIG/pid"; [ "$FILES_AT" = /tmp ] && exec sleep 60; exit 0"#,
    );
    let mut desktop = rig.stand_in(NOTIFICATIONS);
    assert_eq!(rig.command().status().unwrap().code(), Some(0));
    fs::remove_file(rig.dir.join("pid")).unwrap();

    let window = |command: &mut Command| {
        let started = command.arg("/tmp").process_group(0).spawn().unwrap();
        let pid = rig.said("pid");
        fs::remove_file(rig.dir.join("pid")).unwrap();
        (started, pid)
    };
    // Somebody ends the window
    let (mut command, pid) = window(&mut rig.command());
    // SAFETY: a signal to a program of this test
    unsafe { libc::kill(pid.parse().unwrap(), libc::SIGTERM) };
    assert_eq!(command.wait().unwrap().code(), Some(128 + libc::SIGTERM));
    // Somebody ends the command, and the window with it
    let (mut command, pid) = window(&mut rig.command());
    command.kill().unwrap();
    command.wait().unwrap();
    until("the window to end", || !alive(&pid));
    assert!(desktop.quiet());
}

#[test]
fn a_question_of_the_real_command_goes_to_gtk_without_a_message() {
    let rig = Rig::real(
        "real-ask",
        r#"echo "$QS_DISABLE_CRASH_HANDLER" > "$RIG/crash"; exit 255"#,
    );
    let mut desktop = rig.stand_in(NOTIFICATIONS);
    let mut gtk = rig.stand_in(GTK);
    let mut caller = rig.caller();
    let call = caller.ask("OpenFile", "Pick", vec![("current_folder", bytes("/tmp"))]);
    let asked = gtk.called("OpenFile");
    gtk.say(chosen(&asked, "file:///a"));
    assert_eq!(caller.outcome(call).uris(), ["file:///a"]);
    assert_eq!(rig.said("crash"), "1");
    assert!(desktop.quiet());
}
