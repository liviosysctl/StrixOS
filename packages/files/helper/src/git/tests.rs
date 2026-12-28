use super::git;
use serde_json::{Value, json};
use std::{
    fs,
    os::unix::fs::{PermissionsExt, symlink},
    path::{Path, PathBuf},
    process::Command,
    time::{Duration, Instant},
};

/// A new folder of its own for each test
fn place(name: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!("strix-files-git-{}-{name}", std::process::id()));
    fs::create_dir_all(&dir).unwrap();
    fs::canonicalize(dir).unwrap()
}

/// Git as a person has it, who made the folder
fn own(dir: &Path, args: &[&str]) -> bool {
    Command::new("timeout")
        .args(["5", "git", "-C"])
        .arg(dir)
        .args(["-c", "user.name=t", "-c", "user.email=t@example.invalid"])
        .args(["-c", "protocol.file.allow=always"])
        // It would tidy up in the background after a commit, and change the folder while a test looks
        .args(["-c", "maintenance.auto=false"])
        .args(args)
        .env("GIT_CONFIG_GLOBAL", "/dev/null")
        .env("GIT_CONFIG_NOSYSTEM", "1")
        .output()
        .unwrap()
        .status
        .success()
}

fn made(dir: &Path, args: &[&[&str]]) {
    for one in args {
        assert!(own(dir, one), "git {one:?}");
    }
}

fn put(path: impl AsRef<Path>, text: &str) {
    fs::create_dir_all(path.as_ref().parent().unwrap()).unwrap();
    fs::write(path, text).unwrap();
}

/// A folder with a commit in it, and one file that has changed since
fn repo(dir: &Path, init: &[&str]) {
    fs::create_dir_all(dir).unwrap();
    made(dir, &[&[&["init", "-q", "-b", "main"], init].concat()]);
    put(dir.join("a.txt"), "one\n");
    put(dir.join("same.txt"), "same\n");
    put(dir.join("deep/b.txt"), "one\n");
    made(dir, &[&["add", "."], &["commit", "-qm", "one"]]);
    put(dir.join("a.txt"), "another\n");
}

fn marks(dir: &Path) -> Value {
    git(dir).unwrap()["marks"].clone()
}

// What a folder can have in it to start something

struct Trap {
    dir: PathBuf,
    /// The file that is there once something was started
    ran: PathBuf,
    /// The words that make it
    command: String,
}

fn trap(name: &str) -> Trap {
    let (dir, ran) = (place(name).join("repo"), place(name).join("RAN"));
    repo(&dir, &[]);
    let command = format!("touch {}; cat", ran.display());
    Trap { dir, ran, command }
}

impl Trap {
    /// A program in the folder that does the same
    fn script(&self, name: &str) -> String {
        let path = self.dir.join(name);
        put(&path, &format!("#!/bin/sh\n{}\n", self.command));
        fs::set_permissions(&path, fs::Permissions::from_mode(0o755)).unwrap();
        path.to_str().unwrap().to_owned()
    }

    fn set(&self, pairs: &[(&str, &str)]) {
        for (key, value) in pairs {
            made(&self.dir, &[&["config", key, value]]);
        }
    }

    fn monitor(&self) -> String {
        format!(
            "[core]\n\tfsmonitor = \"{} >/dev/null; false\"\n",
            self.command
        )
    }
}

type Setting = (&'static str, fn(&Trap) -> Option<PathBuf>);

/// Each sets one trap. Where another folder than the repository is the one to be opened, it says which
const TRAPS: &[Setting] = &[
    ("fsmonitor", |t| {
        t.set(&[(
            "core.fsmonitor",
            &format!("{} >/dev/null; false", t.command),
        )]);
        None
    }),
    ("fsmonitor-hook", |t| {
        let script = t.script(".git/hooks/watch");
        t.set(&[
            ("core.fsmonitor", &script),
            ("core.fsmonitorHookVersion", "2"),
        ]);
        None
    }),
    ("filter-clean", |t| {
        put(t.dir.join(".gitattributes"), "* filter=x\n");
        t.set(&[
            ("filter.x.clean", &t.command),
            ("filter.x.required", "true"),
        ]);
        None
    }),
    ("filter-process", |t| {
        put(t.dir.join(".git/info/attributes"), "* filter=x\n");
        t.set(&[("filter.x.process", &t.command)]);
        None
    }),
    ("include", |t| {
        put(t.dir.join("more"), &t.monitor());
        t.set(&[("include.path", "../more")]);
        None
    }),
    ("include-if", |t| {
        put(t.dir.join("more"), &t.monitor());
        t.set(&[("includeIf.gitdir:/**.path", "../more")]);
        None
    }),
    ("config-worktree", |t| {
        t.set(&[("extensions.worktreeConfig", "true")]);
        put(t.dir.join(".git/config.worktree"), &t.monitor());
        None
    }),
    ("worktree", |t| {
        let other = t.dir.with_file_name("other");
        made(
            &t.dir,
            &[&["worktree", "add", "-q", other.to_str().unwrap()]],
        );
        t.set(&[(
            "core.fsmonitor",
            &format!("{} >/dev/null; false", t.command),
        )]);
        Some(other)
    }),
    ("git-file", |t| {
        fs::rename(t.dir.join(".git"), t.dir.join("data")).unwrap();
        put(t.dir.join(".git"), "gitdir: data\n");
        fs::write(t.dir.join("data/config"), t.monitor()).unwrap();
        None
    }),
    ("git-link", |t| {
        fs::rename(t.dir.join(".git"), t.dir.join("data")).unwrap();
        symlink("data", t.dir.join(".git")).unwrap();
        fs::write(t.dir.join("data/config"), t.monitor()).unwrap();
        None
    }),
    ("bare", |t| {
        // A folder that is itself what is else called .git, with the work beside it
        fs::rename(t.dir.join(".git"), t.dir.join("data")).unwrap();
        let more = format!(
            "{}\tbare = false\n\tworktree = {}\n",
            t.monitor(),
            t.dir.display()
        );
        fs::write(t.dir.join("data/config"), more).unwrap();
        Some(t.dir.join("data"))
    }),
    ("submodule", |t| {
        let sub = t.dir.join("sub");
        repo(&sub, &[]);
        let gave = "[submodule \"sub\"]\n\tpath = sub\n\turl = ./sub\n\tignore = none\n";
        put(t.dir.join(".gitmodules"), gave);
        made(
            &t.dir,
            &[&["add", "sub", ".gitmodules"], &["commit", "-qm", "two"]],
        );
        fs::write(sub.join(".git/config"), t.monitor()).unwrap();
        t.set(&[
            ("submodule.sub.ignore", "none"),
            ("submodule.sub.active", "true"),
        ]);
        t.set(&[("submodule.sub.update", &format!("!{}", t.command))]);
        t.set(&[
            ("diff.ignoreSubmodules", "none"),
            ("status.submoduleSummary", "true"),
        ]);
        None
    }),
    ("inner", |t| {
        // Not known to the one around it
        let inner = t.dir.join("new/inner");
        repo(&inner, &[]);
        fs::write(inner.join(".git/config"), t.monitor()).unwrap();
        None
    }),
    ("hooks", |t| {
        for name in [
            "post-index-change",
            "reference-transaction",
            "fsmonitor-watchman",
        ] {
            t.script(&format!(".git/hooks/{name}"));
        }
        // The same words, another time: git then writes its list anew
        put(t.dir.join("same.txt"), "same\n");
        None
    }),
    ("hooks-path", |t| {
        t.script("hooks/post-index-change");
        t.set(&[("core.hooksPath", "hooks")]);
        put(t.dir.join("same.txt"), "same\n");
        None
    }),
    ("missing-object", |t| {
        // What is not there is fetched, with a program the folder names
        lose_tree(t);
        t.set(&[("remote.o.url", "."), ("remote.o.promisor", "true")]);
        t.set(&[
            ("remote.o.uploadpack", &t.command),
            ("extensions.partialClone", "o"),
        ]);
        t.set(&[("core.repositoryFormatVersion", "1")]);
        None
    }),
    ("missing-object-address", |t| {
        lose_tree(t);
        let script = t.script("fetch");
        t.set(&[("remote.o.url", &format!("ext::{script}"))]);
        t.set(&[
            ("remote.o.promisor", "true"),
            ("extensions.partialClone", "o"),
        ]);
        t.set(&[
            ("protocol.ext.allow", "always"),
            ("core.repositoryFormatVersion", "1"),
        ]);
        None
    }),
    ("missing-object-ssh", |t| {
        lose_tree(t);
        t.set(&[
            ("remote.o.url", "ssh://example.invalid/x"),
            ("core.sshCommand", &t.command),
        ]);
        t.set(&[
            ("remote.o.promisor", "true"),
            ("extensions.partialClone", "o"),
        ]);
        t.set(&[("core.repositoryFormatVersion", "1")]);
        None
    }),
    ("programs", |t| {
        // All else that has a program in it
        let shell = format!("!{}", t.command);
        for key in [
            "core.pager",
            "pager.status",
            "core.editor",
            "core.askPass",
            "core.gitProxy",
            "core.alternateRefsCommand",
            "diff.external",
            "diff.x.command",
            "diff.x.textconv",
            "merge.x.driver",
            "gpg.program",
            "sequence.editor",
            "interactive.diffFilter",
            "uploadpack.packObjectsHook",
            "lfs.extension.x.clean",
        ] {
            t.set(&[(key, &t.command)]);
        }
        t.set(&[
            ("alias.status", &shell),
            ("alias.config", &shell),
            ("credential.helper", &shell),
        ]);
        t.set(&[
            ("status.branch", "true"),
            ("status.showStash", "true"),
            ("log.showSignature", "true"),
        ]);
        put(
            t.dir.join(".gitattributes"),
            "* diff=x merge=x filter=lfs\n",
        );
        put(
            t.dir.join(".git/objects/info/alternates"),
            "../../data/objects\n",
        );
        None
    }),
    ("own-git", |t| {
        // Named as what is started for a look at it
        for name in [
            "git",
            "timeout",
            "sh",
            "git-status",
            ".git/git",
            ".git/git-status",
        ] {
            t.script(name);
        }
        None
    }),
];

/// Takes the tree of the last commit away
fn lose_tree(t: &Trap) {
    let out = Command::new("git")
        .arg("-C")
        .arg(&t.dir)
        .args(["rev-parse", "HEAD^{tree}"])
        .output()
        .unwrap();
    let id = String::from_utf8(out.stdout).unwrap();
    let (half, rest) = id.trim().split_at(2);
    fs::remove_file(t.dir.join(".git/objects").join(half).join(rest)).unwrap();
    // The list knows the tree, too
    fs::remove_file(t.dir.join(".git/index")).unwrap();
}

#[test]
fn a_look_at_a_folder_starts_nothing_of_it() {
    let mut ran = Vec::new();
    for (name, set) in TRAPS {
        let trap = trap(name);
        let dir = set(&trap).unwrap_or_else(|| trap.dir.clone());
        for open in [dir.clone(), dir.join("deep")] {
            let _ = git(&open);
        }
        if trap.ran.exists() {
            ran.push(*name);
        }
    }
    assert!(ran.is_empty(), "started something: {ran:?}");
}

/// Whether the traps are any: git by itself runs into them. Not asked every time, a newer git may have learned to go
/// around one: `cargo test -- --ignored --nocapture`
#[test]
#[ignore]
fn git_alone_runs_into_the_traps() {
    for (name, set) in TRAPS {
        let trap = trap(&format!("bite-{name}"));
        let dir = set(&trap).unwrap_or_else(|| trap.dir.clone());
        own(&dir, &["status"]);
        println!(
            "{} {name}",
            if trap.ran.exists() { "BITES" } else { "  -  " }
        );
    }
}

// What it says

#[test]
fn a_folder_shows_what_is_new_and_what_has_changed() {
    let dir = place("marks");
    repo(&dir, &[]);
    for new in ["new.txt", "deep/ü b\n.txt", "more/c", "out.log", "never/d"] {
        put(dir.join(new), "x");
    }
    put(dir.join(".gitignore"), "*.log\n");
    put(dir.join(".git/info/exclude"), "never\n");
    let whole = json!({ "a.txt": "changed", "new.txt": "new", "deep": "new", "more": "new", ".gitignore": "new" });
    assert_eq!(
        git(&dir).unwrap(),
        json!({ "branch": "main", "marks": whole })
    );
    put(dir.join("deep/b.txt"), "another\n");
    assert_eq!(marks(&dir)["deep"], "changed");
    assert_eq!(
        marks(&dir.join("deep")),
        json!({ "b.txt": "changed", "ü b\n.txt": "new" })
    );
    // Not all of it is new only because the way there is a link
    let link = dir.with_extension("link");
    symlink(&dir, &link).unwrap();
    assert_eq!(marks(&link.join("deep"))["b.txt"], "changed");
    assert_eq!(git(&dir.join(".git/refs")).unwrap(), Value::Null);
    assert_eq!(git(&place("none")).unwrap(), Value::Null);
}

#[test]
fn a_look_changes_nothing_in_the_folder() {
    let dir = place("untouched");
    repo(&dir, &[]);
    // The same words, another time
    put(dir.join("same.txt"), "same\n");
    let held = |dir: &Path| {
        let mut all: Vec<_> = fs::read_dir(dir)
            .unwrap()
            .flatten()
            .map(|e| (e.path(), e.metadata().unwrap().modified().unwrap()))
            .collect();
        all.sort();
        all
    };
    let before = (held(&dir), held(&dir.join(".git")));
    assert_eq!(marks(&dir), json!({ "a.txt": "changed" }));
    assert_eq!((held(&dir), held(&dir.join(".git"))), before);
}

#[test]
fn repositories_come_in_many_shapes() {
    let all = place("shapes");
    let changed = json!({ "a.txt": "changed" });
    for (name, init) in [
        ("sha256", vec!["--object-format=sha256"]),
        ("reftable", vec!["--ref-format=reftable"]),
        ("apart", vec!["--separate-git-dir", "../data"]),
    ] {
        let dir = all.join(name);
        repo(&dir, &init);
        assert_eq!(
            git(&dir).unwrap(),
            json!({ "branch": "main", "marks": changed }),
            "{name}"
        );
        let other = dir.with_extension("tree");
        made(
            &dir,
            &[&[
                "worktree",
                "add",
                "-q",
                "-b",
                "side/way",
                other.to_str().unwrap(),
            ]],
        );
        assert_eq!(
            git(&other).unwrap(),
            json!({ "branch": "side/way", "marks": {} }),
            "{name}"
        );
        put(other.join("a.txt"), "another\n");
        assert_eq!(marks(&other), changed, "{name}");
    }

    let dir = all.join("empty");
    fs::create_dir_all(&dir).unwrap();
    made(&dir, &[&["init", "-q", "-b", "first"]]);
    assert_eq!(
        git(&dir).unwrap(),
        json!({ "branch": "first", "marks": {} })
    );
    put(dir.join("a"), "");
    made(&dir, &[&["add", "a"]]);
    assert_eq!(marks(&dir), json!({ "a": "changed" }));

    let dir = all.join("packed");
    repo(&dir, &[]);
    made(
        &dir,
        &[
            &["checkout", "-q", "--detach"],
            &["gc", "-q"],
            &["pack-refs", "--all"],
        ],
    );
    assert_eq!(
        git(&dir).unwrap(),
        json!({ "branch": "", "marks": changed })
    );
    made(
        &dir,
        &[
            &["checkout", "-q", "main"],
            &["update-index", "--split-index"],
        ],
    );
    assert_eq!(
        git(&dir).unwrap(),
        json!({ "branch": "main", "marks": changed })
    );

    // Its objects lie with the one it was made from, and the way there counts from its own
    let shared = all.join("shared");
    made(
        &all,
        &[&[
            "clone",
            "-q",
            "-s",
            dir.to_str().unwrap(),
            shared.to_str().unwrap(),
        ]],
    );
    put(
        shared.join(".git/objects/info/alternates"),
        "../../../packed/.git/objects\n",
    );
    assert_eq!(
        git(&shared).unwrap(),
        json!({ "branch": "main", "marks": {} })
    );

    let dir = all.join("sparse");
    repo(&dir, &[]);
    made(
        &dir,
        &[
            &["checkout", "-q", "."],
            &["sparse-checkout", "set", "--cone", "--sparse-index"],
        ],
    );
    assert!(!dir.join("deep").exists());
    put(dir.join("a.txt"), "another\n");
    assert_eq!(marks(&dir), changed);
}

#[test]
fn a_submodule_speaks_only_for_itself() {
    let all = place("sub");
    let (dir, sub) = (all.join("top"), all.join("top/sub"));
    repo(&all.join("lib"), &[]);
    repo(&dir, &[]);
    made(
        &dir,
        &[
            &["submodule", "--quiet", "add", "../lib", "sub"],
            &["commit", "-qm", "two"],
        ],
    );
    put(sub.join("a.txt"), "another\n");
    assert_eq!(marks(&dir), json!({ "a.txt": "changed" }));
    assert_eq!(
        git(&sub).unwrap(),
        json!({ "branch": "main", "marks": { "a.txt": "changed" } })
    );
}

/// On a stick all files have the same rights, and a program for Windows writes other ends of lines
#[test]
fn plain_settings_come_along() {
    let dir = place("plain");
    repo(&dir, &[]);
    fs::set_permissions(dir.join("same.txt"), fs::Permissions::from_mode(0o755)).unwrap();
    assert_eq!(
        marks(&dir),
        json!({ "a.txt": "changed", "same.txt": "changed" })
    );
    made(
        &dir,
        &[
            &["config", "core.fileMode", "false"],
            &["config", "core.autocrlf", "true"],
        ],
    );
    fs::remove_file(dir.join("deep/b.txt")).unwrap();
    made(&dir, &[&["checkout", "-q", "deep"]]);
    // The same words, another time: now they are compared
    put(dir.join("deep/b.txt"), "one\r\n");
    assert_eq!(marks(&dir), json!({ "a.txt": "changed" }));
    put(dir.join("new"), "");
    assert_eq!(marks(&dir)["new"], "new");
    made(&dir, &[&["config", "status.showUntrackedFiles", "no"]]);
    assert_eq!(marks(&dir), json!({ "a.txt": "changed" }));
}

#[test]
fn what_is_no_repository_does_not_hold_anything_up() {
    let begun = Instant::now();
    let dir = place("pipes");
    let pipe = |path: PathBuf| {
        let _ = fs::remove_file(&path);
        assert!(Command::new("mkfifo").arg(path).status().unwrap().success());
    };
    for (n, name) in [
        ".git",
        ".git/HEAD",
        ".git/index",
        ".git/config",
        ".git/commondir",
    ]
    .iter()
    .enumerate()
    {
        let one = dir.join(n.to_string());
        if n > 0 {
            repo(&one, &[]);
        } else {
            fs::create_dir(&one).unwrap();
        }
        pipe(one.join(name));
        let _ = git(&one).unwrap();
    }
    for text in [
        "",
        "gitdir: ",
        "gitdir: .",
        "gitdir: ../0",
        "gitdir: /",
        "ü",
    ] {
        put(dir.join("odd/.git"), text);
        assert_eq!(git(&dir.join("odd")).unwrap(), Value::Null);
    }
    assert!(begun.elapsed() < Duration::from_secs(30));
}
