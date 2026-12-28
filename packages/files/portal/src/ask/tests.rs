use std::os::unix::ffi::OsStringExt;

use dbus::arg::{PropMap, RefArg};

use super::*;

/// A call as the portal makes it, with these options
fn call(options: Vec<(&str, Box<dyn RefArg>)>) -> Message {
    let options: PropMap = options
        .into_iter()
        .map(|(key, value)| (key.to_owned(), Variant(value)))
        .collect();
    let mut call = Message::new_method_call("a.b", "/a", "a.b", "C").unwrap();
    call.append_all((
        dbus::Path::from("/request/1"),
        "org.example.App",
        "wayland:x",
        "Pick",
        options,
    ));
    call
}

fn ask(method: &str, options: Vec<(&str, Box<dyn RefArg>)>) -> Ask {
    let (handle, ask) = Ask::read(method, &call(options)).unwrap().unwrap();
    assert_eq!(handle, "/request/1");
    ask
}

fn bytes(text: &[u8]) -> Box<dyn RefArg> {
    Box::new(text.to_vec())
}

fn pictures() -> Filter {
    let patterns = [(0, "*.png"), (1, "image/webp"), (0, "*.[jJ]pg")];
    let patterns = patterns.map(|(kind, pattern)| (kind, pattern.to_owned()));
    ("Pictures".to_owned(), patterns.to_vec())
}

fn everything() -> Filter {
    ("All".to_owned(), vec![(0, "*".to_owned())])
}

fn choices() -> Vec<Choice> {
    let pair = |a: &str, b: &str| (a.to_owned(), b.to_owned());
    vec![
        (
            "encoding".into(),
            "Encoding".into(),
            vec![pair("utf8", "Unicode"), pair("latin15", "Western")],
            "latin15".into(),
        ),
        ("copy".into(), "Copy".into(), Vec::new(), String::new()),
        (
            "end".into(),
            "Line end".into(),
            vec![pair("lf", "Unix"), pair("crlf", "Windows")],
            String::new(),
        ),
    ]
}

/// What an answer gives, by the name of the result
fn result<T: 'static + Clone>(results: &PropMap, key: &str) -> Option<T> {
    let value = results.get(key)?;
    Some(dbus::arg::cast::<T>(&value.0).unwrap().clone())
}

fn uris(ask: &Ask, answer: &str) -> Vec<String> {
    let results = ask.results(answer.as_bytes()).unwrap().unwrap();
    result(&results, "uris").unwrap()
}

#[test]
fn a_question_without_options_has_everything_empty() {
    assert_eq!(
        ask("OpenFile", vec![]).request("/run/answer"),
        json!({
            "kind": "open", "title": "Pick", "accept": "", "many": false, "folder": null,
            "name": null, "names": [], "filters": [], "filter": null, "choices": [],
            "app": "org.example.App", "answer": "/run/answer",
        })
    );
    assert!(Ask::read("OpenFiles", &call(vec![])).is_none());
    let empty = Message::new_method_call("a.b", "/a", "a.b", "C").unwrap();
    assert!(Ask::read("OpenFile", &empty).unwrap().is_err());
}

#[test]
fn the_options_of_open_reach_the_window() {
    let request = ask(
        "OpenFile",
        vec![
            ("accept_label", Box::new("_Import".to_owned())),
            ("multiple", Box::new(true)),
            ("modal", Box::new(true)),
            ("filters", Box::new(vec![everything(), pictures()])),
            ("current_filter", Box::new(pictures())),
            ("choices", Box::new(choices())),
            ("current_folder", bytes(b"/home/me\0")),
        ],
    )
    .request("/a");
    assert_eq!(request["kind"], "open");
    assert_eq!(request["accept"], "Import");
    assert_eq!(request["many"], true);
    assert_eq!(request["folder"], "/home/me");
    assert_eq!(
        request["filters"],
        json!([
            { "name": "All", "globs": ["*"], "mimes": [] },
            { "name": "Pictures", "globs": ["*.png", "*.[jJ]pg"], "mimes": ["image/webp"] },
        ])
    );
    assert_eq!(request["filter"], 1);
    // A choice the program leaves open gets the value it will have when nobody touches it
    assert_eq!(
        request["choices"],
        json!([
            { "id": "encoding", "label": "Encoding", "value": "latin15",
              "options": [["utf8", "Unicode"], ["latin15", "Western"]] },
            { "id": "copy", "label": "Copy", "value": "false", "options": [] },
            { "id": "end", "label": "Line end", "value": "lf",
              "options": [["lf", "Unix"], ["crlf", "Windows"]] },
        ])
    );
}

#[test]
fn directory_asks_for_a_folder() {
    let request = ask("OpenFile", vec![("directory", Box::new(true))]).request("/a");
    assert_eq!(request["kind"], "folder");
}

#[test]
fn one_filter_alone_is_the_only_one() {
    let request = ask("SaveFile", vec![("current_filter", Box::new(pictures()))]).request("/a");
    assert_eq!(request["filters"][0]["name"], "Pictures");
    assert_eq!(request["filter"], 0);
    let other: Vec<(&str, Box<dyn RefArg>)> = vec![
        ("current_filter", Box::new(pictures())),
        ("filters", Box::new(vec![everything()])),
    ];
    assert_eq!(ask("SaveFile", other).request("/a")["filter"], Value::Null);
}

#[test]
fn the_file_that_is_saved_again_wins_over_a_folder_and_a_name() {
    let suggested = |more: Vec<(&'static str, Box<dyn RefArg>)>| {
        let mut options = vec![
            ("current_name", Box::new("new.txt".to_owned()) as _),
            ("current_folder", bytes(b"/home/me\0")),
        ];
        options.extend(more);
        let request = ask("SaveFile", options).request("/a");
        assert_eq!(request["kind"], "save");
        (request["folder"].clone(), request["name"].clone())
    };
    assert_eq!(suggested(vec![]), (json!("/home/me"), json!("new.txt")));
    assert_eq!(
        suggested(vec![("current_file", bytes(b"/data/old.txt\0"))]),
        (json!("/data"), json!("old.txt"))
    );
}

#[test]
fn a_suggested_name_cannot_choose_the_folder() {
    let name = |name: &str| {
        let options: Vec<(&str, Box<dyn RefArg>)> =
            vec![("current_name", Box::new(name.to_owned()))];
        ask("SaveFile", options).request("/a")["name"].clone()
    };
    assert_eq!(name("../../.profile"), ".profile");
    assert_eq!(name(".."), Value::Null);
    assert_eq!(name(""), Value::Null);
}

#[test]
fn what_is_not_utf8_or_no_path_does_no_harm() {
    let folder = |path: &[u8]| {
        ask("OpenFile", vec![("current_folder", bytes(path))]).request("/a")["folder"].clone()
    };
    assert_eq!(folder(b"/home/me/\xff\xfe/below\0"), "/home/me");
    assert_eq!(folder(b"/home/me"), "/home/me");
    assert_eq!(folder(b"home/me\0"), Value::Null);
    assert_eq!(folder(b"\0"), Value::Null);
    assert_eq!(folder(b""), Value::Null);
    let request = ask("SaveFile", vec![("current_file", bytes(b"/a/b\xff.txt\0"))]).request("/a");
    assert_eq!(request["name"], "b\u{fffd}.txt");
}

#[test]
fn options_of_the_wrong_type_count_as_not_given() {
    let request = ask(
        "OpenFile",
        vec![
            ("multiple", Box::new("yes".to_owned())),
            ("filters", Box::new(7u32)),
            ("current_filter", Box::new(true)),
            ("choices", Box::new("none".to_owned())),
            ("current_folder", Box::new("/home/me".to_owned())),
            ("accept_label", Box::new(1u32)),
        ],
    )
    .request("/a");
    assert_eq!(request, ask("OpenFile", vec![]).request("/a"));
}

#[test]
fn several_files_need_plain_names() {
    let read =
        |files: Vec<Vec<u8>>| Ask::read("SaveFiles", &call(vec![("files", Box::new(files))]));
    let (_, ask) = read(vec![b"a.txt\0".to_vec(), b"b\xff\0".to_vec()])
        .unwrap()
        .unwrap();
    let request = ask.request("/a");
    assert_eq!(request["kind"], "saves");
    assert_eq!(request["names"], json!(["a.txt", "b\u{fffd}"]));
    assert!(read(vec![]).unwrap().is_err());
    assert!(
        read(vec![b"a\0".to_vec(), b"../b\0".to_vec()])
            .unwrap()
            .is_err()
    );
}

#[test]
fn the_mark_of_a_key_is_not_part_of_a_label() {
    assert_eq!(label("_Open"), "Open");
    assert_eq!(label("Save _as"), "Save as");
    assert_eq!(label("snake__case"), "snake_case");
}

#[test]
fn an_answer_becomes_addresses() {
    let one = ask("OpenFile", vec![]);
    let results = one
        .results(br#"{"paths":["/a/B c.txt"]}"#)
        .unwrap()
        .unwrap();
    assert_eq!(
        result(&results, "uris"),
        Some(vec!["file:///a/B%20c.txt".to_owned()])
    );
    assert_eq!(result(&results, "writable"), Some(true));
    assert_eq!(results.len(), 2);

    let many = ask("OpenFile", vec![("multiple", Box::new(true))]);
    assert_eq!(
        uris(&many, r#"{"paths":["/a","/ü"]}"#),
        ["file:///a", "file:///%C3%BC"]
    );

    // A name in the letters of another system
    assert_eq!(
        uris(&one, r#"{"paths":["/M\ueffcller"]}"#),
        ["file:///M%FCller"]
    );

    let folder = ask("OpenFile", vec![("directory", Box::new(true))]);
    assert_eq!(
        uris(&folder, r#"{"paths":["/home//me/"]}"#),
        ["file:///home/me"]
    );

    let save = ask("SaveFile", vec![]);
    let results = save.results(br#"{"paths":["/a"]}"#).unwrap().unwrap();
    assert_eq!(result::<bool>(&results, "writable"), None);
}

#[test]
fn nothing_chosen_is_no_error_and_garbage_is_one() {
    let ask = ask("OpenFile", vec![]);
    assert!(ask.results(br#"{"paths":[]}"#).unwrap().is_none());
    for garbage in [
        &b""[..],
        b"{",
        b"\xff\xfe",
        b"null",
        b"[]",
        b"{}",
        br#"{"paths":"/a"}"#,
        br#"{"paths":[1]}"#,
        br#"{"paths":["a"]}"#,
        br#"{"paths":[""]}"#,
        br#"{"paths":["/a\u0000b"]}"#,
        br#"{"paths":["/a","/b"]}"#,
    ] {
        let text = String::from_utf8_lossy(garbage);
        assert!(ask.results(garbage).is_err(), "{text}");
    }
}

#[test]
fn filter_and_choices_come_back_as_they_were_offered() {
    let ask = ask(
        "SaveFile",
        vec![
            ("filters", Box::new(vec![everything(), pictures()])),
            ("choices", Box::new(choices())),
        ],
    );
    let back = |more: &str| {
        let answer = format!(r#"{{"paths":["/a"]{more}}}"#);
        let results = ask.results(answer.as_bytes()).unwrap().unwrap();
        let choices: Vec<(String, String)> = result(&results, "choices").unwrap();
        let ids: Vec<&str> = choices.iter().map(|(id, _)| id.as_str()).collect();
        assert_eq!(ids, ["encoding", "copy", "end"]);
        let values = choices.into_iter().map(|(_, value)| value);
        (
            result::<Filter>(&results, "current_filter"),
            values.collect::<Vec<_>>(),
        )
    };
    let (filter, values) =
        back(r#","filter":1,"choices":{"encoding":"utf8","copy":"true","end":"crlf"}"#);
    assert_eq!(filter, Some(pictures()));
    assert_eq!(values, ["utf8", "true", "crlf"]);
    // Left out, never offered, or of another type: as before
    for more in [
        "",
        r#","filter":null,"choices":null"#,
        r#","filter":2,"choices":{"encoding":"ebcdic","copy":"maybe","other":"x"}"#,
        r#","filter":-1,"choices":[1]"#,
        r#","filter":"All","choices":{"copy":true}"#,
    ] {
        let (filter, values) = back(more);
        assert_eq!(filter, None, "{more}");
        assert_eq!(values, ["latin15", "false", "lf"], "{more}");
    }
}

#[test]
fn several_files_go_into_the_one_folder() {
    let names = vec![
        b"a.txt\0".to_vec(),
        b"a.txt\0".to_vec(),
        b"b\xff\0".to_vec(),
    ];
    let ask = ask("SaveFiles", vec![("files", Box::new(names))]);
    assert_eq!(
        uris(&ask, r#"{"paths":["/nowhere/at all"]}"#),
        [
            "file:///nowhere/at%20all/a.txt",
            "file:///nowhere/at%20all/a%20(2).txt",
            "file:///nowhere/at%20all/b%FF",
        ]
    );
    let odd = OsString::from_vec(b"b\xff".to_vec());
    assert_eq!(ask.names[2], odd);
}
