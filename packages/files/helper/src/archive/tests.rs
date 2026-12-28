use super::{inside, pack, unpack};
use crate::{
    change,
    tool::{self, Input, Trouble},
};
use serde_json::{Value, json};
use std::{
    ffi::OsStr,
    fs::{self, File},
    io::Write,
    os::unix::fs::{PermissionsExt, symlink},
    path::{Path, PathBuf},
    process::{Command, Stdio},
    thread,
    time::{Duration, Instant},
};

const LOCKED: &str = "It has a password";
const WRONG: &str = "That was not the right one";
const DOUBT: &str = "That was not the right one, or the archive is damaged";

/// A new folder of its own for each test
fn place(name: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!("strix-files-arc-{}-{name}", std::process::id()));
    fs::create_dir_all(&dir).unwrap();
    fs::canonicalize(dir).unwrap()
}

/// Runs a program in a folder; what it says is of interest to nobody
fn start(dir: &Path, program: &str, args: &[&str]) {
    let done = Command::new(program)
        .current_dir(dir)
        .args(args)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .unwrap();
    assert!(done.success(), "{program} {args:?}");
}

/// Everything in a folder, the hidden things as well
fn held(dir: &Path) -> Vec<String> {
    let mut names: Vec<String> = fs::read_dir(dir)
        .unwrap()
        .flatten()
        .map(|e| e.file_name().to_string_lossy().into_owned())
        .collect();
    names.sort();
    names
}

/// What is being made in there, under its hidden name
fn half(dir: &Path) -> Option<PathBuf> {
    let name = held(dir)
        .into_iter()
        .find(|n| n.starts_with(".strix-files-"))?;
    Some(dir.join(name))
}

/// Waits for something that is about to happen
fn until(what: impl Fn() -> bool) {
    let begun = Instant::now();
    while !what() {
        assert!(
            begun.elapsed() < Duration::from_secs(20),
            "it did not happen"
        );
        thread::sleep(Duration::from_millis(10));
    }
}

/// Two files to be packed
fn things(dir: &Path) {
    fs::create_dir_all(dir.join("d")).unwrap();
    fs::write(dir.join("a.txt"), "one\n").unwrap();
    fs::write(dir.join("d/b.txt"), "two\n".repeat(900)).unwrap();
}

fn text(made: &Value, name: &str) -> String {
    fs::read_to_string(Path::new(made.as_str().unwrap()).join(name)).unwrap()
}

/// An archive with a password by itself in a folder
fn locked(name: &str, word: &str, args: &[&str]) -> PathBuf {
    let from = place(&format!("{name}-from"));
    things(&from);
    let to = place(name);
    let archive = to.join(name);
    let word = format!("-p{word}");
    let args = [
        &["a", &word],
        args,
        &[archive.to_str().unwrap(), "a.txt", "d"],
    ]
    .concat();
    start(&from, "7zz", &args);
    archive
}

#[test]
fn a_password_is_asked_for_until_it_is_right() {
    for (name, word, args, wrong) in [
        ("aes.zip", "geheim 7", vec!["-tzip", "-mem=AES256"], WRONG),
        (
            "old.zip",
            "geheim 7",
            vec!["-tzip", "-mem=ZipCrypto"],
            WRONG,
        ),
        ("in.7z", "geheim ü", vec!["-t7z"], DOUBT),
        ("names.7z", "geheim ü", vec!["-t7z", "-mhe=on"], DOUBT),
    ] {
        let archive = locked(name, word, &args);
        let dir = archive.parent().unwrap();
        let begun = Instant::now();
        assert_eq!(unpack(&archive, "", "").unwrap_err(), LOCKED, "{name}");
        assert_eq!(unpack(&archive, "", "nein").unwrap_err(), wrong, "{name}");
        // The ten thousand tries bsdtar makes by itself take six seconds
        assert!(begun.elapsed() < Duration::from_secs(5), "{name}");
        assert_eq!(held(dir), [name], "{name}: something was left behind");
        let made = unpack(&archive, "", word).unwrap();
        assert_eq!(text(&made, "a.txt"), "one\n", "{name}");
        assert_eq!(text(&made, "d/b.txt").len(), 3600, "{name}");
        assert_eq!(held(dir).len(), 2, "{name}");
    }
}

/// What bsdtar does not know goes to 7-Zip, and a right password is not called a wrong one
#[test]
fn a_zip_in_a_way_only_7_zip_knows() {
    let dir = place("strange");
    things(&dir);
    start(&dir, "7zz", &["a", "-tzip", "-mm=Deflate64", "x.zip", "d"]);
    let made = unpack(&dir.join("x.zip"), "", "").unwrap();
    assert_eq!(text(&made, "b.txt").len(), 3600);

    let archive = locked("strange.zip", "geheim 7", &["-tzip", "-mm=Deflate64"]);
    assert_eq!(unpack(&archive, "", "").unwrap_err(), LOCKED);
    // Mostly bsdtar knows a wrong one before it comes to the way of packing
    let wrong = unpack(&archive, "", "nein").unwrap_err();
    assert!([WRONG, DOUBT].contains(&wrong.as_str()), "{wrong}");
    let made = unpack(&archive, "", "geheim 7").unwrap();
    assert_eq!(text(&made, "d/b.txt").len(), 3600);

    let dir = place("strange-link");
    things(&dir);
    std::os::unix::fs::symlink("b.txt", dir.join("d/link")).unwrap();
    let args = [
        "a",
        "-tzip",
        "-snl",
        "-mem=AES256",
        "-pgeheim 7",
        "l.zip",
        "d",
    ];
    start(&dir, "7zz", &args);
    assert_eq!(unpack(&dir.join("l.zip"), "", "").unwrap_err(), LOCKED);
    assert_eq!(held(&dir).len(), 3);
    let made = unpack(&dir.join("l.zip"), "", "geheim 7").unwrap();
    assert_eq!(text(&made, "link").len(), 3600);
}

/// The old way is so quick that bsdtar may be through with all its tries before anybody looks
#[test]
fn a_question_is_heard_after_the_end_as_well() {
    let archive = locked("quick.zip", "geheim 7", &["-tzip", "-mem=ZipCrypto"]);
    let into = place("quick-into");
    for (word, tries) in [("", 1), ("nein", 2)] {
        let args = [
            "-c".into(),
            format!("printf 'Enter passphrase:%.0s' $(seq {tries}) >&2; exit 1").into(),
        ];
        let run = tool::run(
            tool::command("sh", &args),
            Input::Password(word),
            None,
            &into,
            "",
        );
        assert!(matches!(run, Err(Trouble::Asked)), "{word}");
    }
    for _ in 0..30 {
        assert_eq!(unpack(&archive, "", "").unwrap_err(), LOCKED);
        assert_eq!(unpack(&archive, "", "nein").unwrap_err(), WRONG);
    }
}

#[test]
fn a_password_too_many_does_no_harm() {
    let dir = place("open");
    things(&dir);
    for name in ["open.zip", "open.7z", "open.tar.zst"] {
        pack(&[dir.join("a.txt"), dir.join("d")], name, "").unwrap();
        let made = unpack(&dir.join(name), "", "geheim").unwrap();
        assert_eq!(text(&made, "a.txt"), "one\n");
    }
}

/// The arguments of a program can be read by everybody on the machine
#[test]
fn a_password_stands_in_no_arguments() {
    let word = "nobody-reads-this";
    let from = place("quiet-from");
    let big = File::create(from.join("big")).unwrap();
    big.set_len(600 << 20).unwrap();
    for (name, kind) in [("quiet.zip", "-tzip"), ("quiet.7z", "-t7z")] {
        let archive = place(name).join(name);
        let secret = format!("-p{word}");
        start(
            &from,
            "7zz",
            &[
                "a",
                "-mx=1",
                &secret,
                kind,
                archive.to_str().unwrap(),
                "big",
            ],
        );
        let run = thread::spawn(move || unpack(&archive, "", word));
        let mut seen = 0;
        while !run.is_finished() {
            for process in fs::read_dir("/proc").unwrap().flatten() {
                for file in ["cmdline", "environ"] {
                    let Ok(said) = fs::read(process.path().join(file)) else {
                        continue;
                    };
                    let said = String::from_utf8_lossy(&said);
                    seen += usize::from(
                        said.contains(name) && said.contains("-o") | said.contains("-C"),
                    );
                    assert!(!said.contains(word), "{name}: {said}");
                }
            }
        }
        run.join().unwrap().unwrap();
        assert!(seen > 0, "{name}: it was over before anybody looked");
        // More than half a gigabyte
        fs::remove_dir_all(place(name)).unwrap();
    }
}

/// A rar of the fourth kind as short as it can be, its file with a password
fn rar(flags: u16) -> Vec<u8> {
    let mut held = b"Rar!\x1a\x07\x00".to_vec();
    held.extend([0xcf, 0x90, 0x73, 0, 0, 13, 0, 0, 0, 0, 0, 0, 0]);
    let mut head = vec![0x74];
    head.extend((0x8000 | flags).to_le_bytes());
    head.extend(37u16.to_le_bytes());
    head.extend(16u32.to_le_bytes());
    head.extend(5u32.to_le_bytes());
    head.push(3);
    head.extend([0; 8]);
    head.extend([29, 0x33]);
    head.extend(5u16.to_le_bytes());
    head.extend(0o100644u32.to_le_bytes());
    head.extend(b"a.txt");
    let mut sum = !0u32;
    for byte in &head {
        sum ^= u32::from(*byte);
        for _ in 0..8 {
            sum = (sum >> 1) ^ (0xedb8_8320 & (sum & 1).wrapping_neg());
        }
    }
    held.extend(((!sum & 0xffff) as u16).to_le_bytes());
    held.extend(head);
    held.extend([0x5a; 16]);
    held
}

#[test]
fn what_cannot_be_unpacked_says_why() {
    let dir = place("why");
    things(&dir);
    fs::write(dir.join("noise"), noise(300_000)).unwrap();
    pack(&[dir.join("noise"), dir.join("a.txt")], "ok.zip", "").unwrap();
    pack(&[dir.join("noise"), dir.join("a.txt")], "ok.tar.gz", "").unwrap();
    let cut = |from: &str, to: &str| {
        let whole = fs::read(dir.join(from)).unwrap();
        fs::write(dir.join(to), &whole[..whole.len() / 2]).unwrap();
    };
    cut("ok.zip", "cut.zip");
    cut("ok.tar.gz", "cut.tar.gz");
    let mut flip = fs::read(dir.join("ok.zip")).unwrap();
    flip[100_000] ^= 0xff;
    fs::write(dir.join("flip.zip"), flip).unwrap();
    fs::write(dir.join("text.zip"), "nothing").unwrap();
    fs::write(dir.join("empty.zip"), "").unwrap();
    fs::write(dir.join("locked.rar"), rar(4)).unwrap();
    fs::write(dir.join("rest.rar"), rar(0)).unwrap();
    fs::create_dir(dir.join("folder.zip")).unwrap();
    let before = held(&dir);
    let why = |name: &str| unpack(&dir.join(name), "", "").unwrap_err();
    for (name, word) in [
        ("cut.zip", "noise: zip decompression failed"),
        ("cut.tar.gz", "truncated"),
        ("flip.zip", "zip bad crc"),
        ("text.zip", "that is no archive"),
        ("empty.zip", "there is nothing in it"),
        ("gone.zip", "gone.zip is not there any more"),
        ("folder.zip", "that is no archive"),
        ("locked.rar", "files cannot open a rar with one"),
    ] {
        let said = why(name);
        assert!(said.to_lowercase().contains(word), "{name}: {said}");
        assert!(
            !said.contains("delayed") && !said.contains("bsdtar"),
            "{name}: {said}"
        );
        assert!(!said.contains("Unknown error"), "{name}: {said}");
    }
    assert!(!why("rest.rar").contains("password"));
    assert_eq!(held(&dir), before);
}

/// Bytes that cannot be packed any smaller
fn noise(many: usize) -> Vec<u8> {
    let mut now = 0x9e37_79b9_7f4a_7c15u64;
    (0..many)
        .map(|_| {
            now ^= now << 13;
            now ^= now >> 7;
            now ^= now << 17;
            now as u8
        })
        .collect()
}

#[test]
fn a_locked_folder_in_it_does_not_stand_in_the_way() {
    let dir = place("locked-folder");
    fs::create_dir_all(dir.join("in/ro")).unwrap();
    fs::write(dir.join("in/ro/x"), "x").unwrap();
    symlink("ro/x", dir.join("in/link")).unwrap();
    fs::write(dir.join("noise"), noise(300_000)).unwrap();
    let rights = |mode| fs::set_permissions(dir.join("in/ro"), fs::Permissions::from_mode(mode));
    rights(0o555).unwrap();
    pack(&[dir.join("in/ro")], "one.tar.gz", "").unwrap_or_default();
    start(&dir, "bsdtar", &["-czf", "one.tar.gz", "-C", "in", "./ro"]);
    start(&dir, "bsdtar", &["-cf", "all.tar", "./in", "./noise"]);
    rights(0o755).unwrap();
    // Alone in the archive, but it may not change its folder: it keeps the one around it
    let made = unpack(&dir.join("one.tar.gz"), "", "").unwrap();
    assert_eq!(text(&made, "ro/x"), "x");
    // Damaged at the end, when the folder is locked already
    let whole = fs::read(dir.join("all.tar")).unwrap();
    fs::write(dir.join("cut.tar"), &whole[..whole.len() - 200_000]).unwrap();
    let before = held(&dir);
    assert!(unpack(&dir.join("cut.tar"), "", "").is_err());
    assert_eq!(held(&dir), before);
}

// Files that are packed one by one

/// Packs a file with a program: `name` with the ending of its kind
fn single(dir: &Path, program: &str, name: &str, ending: &str) -> PathBuf {
    let to = dir.join(format!("{name}{ending}"));
    let done = Command::new(program)
        .arg("-c")
        .stdin(File::open(dir.join(name)).unwrap())
        .stdout(File::create(&to).unwrap())
        .status()
        .unwrap();
    assert!(done.success());
    to
}

const KINDS: [(&str, &str); 4] = [
    ("gzip", ".gz"),
    ("xz", ".xz"),
    ("zstd", ".zst"),
    ("bzip2", ".bz2"),
];

#[test]
fn a_file_packed_alone_lies_beside_it() {
    for (program, ending) in KINDS {
        let dir = place(&format!("single-{program}"));
        // What bsdcat would take for something packed once more
        let dump = "select 1;\nbegin 644 a.txt\n#0V%T\n`\nend\n".repeat(400);
        fs::write(dir.join("dump.sql"), &dump).unwrap();
        let packed = single(&dir, program, "dump.sql", ending);
        fs::set_permissions(&packed, fs::Permissions::from_mode(0o600)).unwrap();
        assert_eq!(
            inside(&packed).unwrap(),
            json!({ "names": ["dump.sql"], "whole": true }),
            "{program}"
        );
        for (made, count) in [("dump (2).sql", 3), ("dump (3).sql", 4)] {
            assert_eq!(unpack(&packed, "", "").unwrap(), json!(dir.join(made)));
            assert_eq!(fs::read_to_string(dir.join(made)).unwrap(), dump);
            assert_eq!(held(&dir).len(), count);
        }
        // What only its owner may read stays so
        let rights = fs::metadata(dir.join("dump (2).sql"))
            .unwrap()
            .permissions();
        assert_eq!(rights.mode() & 0o777, 0o600);
        // Packed twice, it comes out one by one
        let twice = single(&dir, "gzip", &format!("dump.sql{ending}"), ".gz");
        let made = unpack(&twice, "", "").unwrap();
        assert_eq!(
            fs::read(Path::new(made.as_str().unwrap())).unwrap(),
            fs::read(&packed).unwrap()
        );
        // Cut off, it leaves nothing behind
        let whole = fs::read(&packed).unwrap();
        fs::write(dir.join(format!("cut{ending}")), &whole[..whole.len() - 9]).unwrap();
        let before = held(&dir);
        let error = unpack(&dir.join(format!("cut{ending}")), "", "").unwrap_err();
        assert!(
            !error.is_empty() && !error.contains("stdin"),
            "{program}: {error}"
        );
        assert_eq!(held(&dir), before);
    }
}

#[test]
fn the_content_says_whether_it_is_a_tar() {
    let dir = place("tar-or-not");
    things(&dir);
    for (program, ending) in KINDS {
        // An archive by its content, whatever its name
        start(&dir, "bsdtar", &["-cf", "all", "a.txt", "d"]);
        let packed = single(&dir, program, "all", ending);
        fs::remove_file(dir.join("all")).unwrap();
        let names = inside(&packed).unwrap();
        assert!(
            names["names"]
                .as_array()
                .unwrap()
                .contains(&json!("d/b.txt"))
        );
        let made = unpack(&packed, "", "").unwrap();
        assert_eq!(text(&made, "a.txt"), "one\n");
        fs::remove_dir_all(made.as_str().unwrap()).unwrap();
    }
    // No tar in spite of its name
    fs::write(dir.join("list.tar"), "nothing").unwrap();
    let packed = single(&dir, "gzip", "list.tar", ".gz");
    fs::remove_file(dir.join("list.tar")).unwrap();
    assert_eq!(inside(&packed).unwrap()["names"], json!(["list.tar"]));
    assert_eq!(
        unpack(&packed, "", "").unwrap(),
        json!(dir.join("list.tar"))
    );
    // Nothing at all is something, too
    fs::write(dir.join("empty.log"), "").unwrap();
    let packed = single(&dir, "xz", "empty.log", ".xz");
    let made = unpack(&packed, "", "").unwrap();
    assert_eq!(made, json!(dir.join("empty (2).log")));
}

/// The most a program that ran for this one had in memory, in MB
fn most() -> i64 {
    // SAFETY: a struct of numbers, for which zero is a value like any other, filled by the call
    let mut used = unsafe { std::mem::zeroed::<libc::rusage>() };
    unsafe { libc::getrusage(libc::RUSAGE_CHILDREN, &raw mut used) };
    used.ru_maxrss / 1024
}

/// 300 kB that become 300 GB, or as much as there are zeros for
#[test]
fn a_small_file_that_is_huge_inside_can_be_stopped() {
    let dir = place("huge");
    // A frame of zstd can be written again and again behind itself
    let zeros = Command::new("zstd")
        .args(["-19", "-c"])
        .stdin(File::from({
            let path = dir.join("zeros");
            File::create(&path).unwrap().set_len(1 << 30).unwrap();
            std::os::fd::OwnedFd::from(File::open(path).unwrap())
        }))
        .output()
        .unwrap()
        .stdout;
    fs::remove_file(dir.join("zeros")).unwrap();
    let packed = dir.join("huge.img.zst");
    let mut file = File::create(&packed).unwrap();
    for _ in 0..300 {
        file.write_all(&zeros).unwrap();
    }
    assert!(fs::metadata(&packed).unwrap().len() < 40 << 20);
    let begun = Instant::now();
    assert_eq!(inside(&packed).unwrap()["names"], json!(["huge.img"]));
    assert!(begun.elapsed() < Duration::from_secs(5));

    let run = thread::spawn(move || unpack(&packed, "job-huge", ""));
    // It is there under a name nobody sees, and grows
    let long = || half(&dir).map_or(0, |p| fs::metadata(p).map_or(0, |m| m.len()));
    until(|| long() > 0);
    let one = long();
    until(|| long() > one);
    assert_eq!(held(&dir)[1..], ["huge.img.zst"]);
    change::stop("job-huge");
    let begun = Instant::now();
    assert_eq!(run.join().unwrap().unwrap_err(), "Stopped");
    assert!(begun.elapsed() < Duration::from_secs(10));
    assert_eq!(held(&dir), ["huge.img.zst"]);
    assert!(most() < 1500, "{} MB in memory", most());
}

#[test]
fn a_stopped_archive_leaves_nothing() {
    let dir = place("stopped");
    File::create(dir.join("big"))
        .unwrap()
        .set_len(3 << 30)
        .unwrap();
    things(&dir);
    let args = [
        "--zstd",
        "--no-read-sparse",
        "-cf",
        "big.tar.zst",
        "a.txt",
        "d",
        "big",
    ];
    start(&dir, "bsdtar", &args);
    fs::remove_file(dir.join("big")).unwrap();
    let (before, archive) = (held(&dir), dir.join("big.tar.zst"));
    let run = thread::spawn(move || unpack(&archive, "job-archive", ""));
    until(|| half(&dir).is_some_and(|p| fs::metadata(p.join("big")).is_ok_and(|m| m.len() > 0)));
    change::stop("job-archive");
    assert_eq!(run.join().unwrap().unwrap_err(), "Stopped");
    assert_eq!(held(&dir), before);
}

#[test]
fn a_name_that_is_no_text_is_unpacked_as_well() {
    use std::os::unix::ffi::OsStrExt;
    let dir = place("bytes");
    let odd = dir.join(OsStr::from_bytes(b"M\xfcller.txt"));
    fs::write(&odd, "x").unwrap();
    let mut name = odd.clone().into_os_string();
    name.push(".gz");
    fs::write(
        &name,
        Command::new("gzip")
            .arg("-c")
            .arg(&odd)
            .output()
            .unwrap()
            .stdout,
    )
    .unwrap();
    let made = unpack(Path::new(&name), "", "").unwrap();
    let made = crate::from_text(made.as_str().unwrap());
    assert_eq!(made, dir.join(OsStr::from_bytes(b"M\xfcller (2).txt")));
    assert_eq!(fs::read_to_string(made).unwrap(), "x");
}
