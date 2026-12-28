//! Where a program in a terminal leads: to another computer or into a container. Read from what was
//! typed to start it.
//!
//! The question goes to a phone, so nothing else of that line may get out: no name of a user, no
//! option and no command. What is not clearly a name is none.

/// They keep a connection to another computer open. `scp`, `sftp`, `rsync` and `git` start `ssh`.
const CONNECTS: [&str; 3] = ["ssh", "mosh-client", "et"];
/// The longest name that still fits into the question.
const LONGEST: usize = 64;

/// The options of a program, without the dashes. After one that is not in here nothing is clear:
/// the next word may belong to it.
struct Options {
    /// Short ones with a value: in the same word, or the next word.
    value: &'static str,
    flag: &'static str,
    /// Long ones, the same way.
    values: &'static [&'static str],
    flags: &'static [&'static str],
}

const SSH: Options = Options {
    value: "bceilmopwBDEFIJLOPQRSW",
    flag: "afgknqstvxyACGKMNTVXYZ1246",
    values: &[],
    flags: &[],
};
const MOSH: Options = Options {
    value: "p",
    flag: "ano46",
    values: &[],
    flags: &[],
};
const ET: Options = Options {
    value: "ceijklopruDFJLORSW",
    flag: "fhtvxGMNTV",
    values: &[],
    flags: &[],
};

/// A program that starts another one inside a container or a virtual machine, among other things.
struct Tool {
    name: &'static str,
    /// The words that do it; `incus shell` starts itself anew as `incus exec`.
    enters: &'static [&'static str],
    before: Options,
    after: Options,
}

const TOOLS: [Tool; 4] = [
    Tool {
        name: "incus",
        enters: &["exec", "shell"],
        before: INCUS,
        after: INCUS,
    },
    Tool {
        name: "machinectl",
        enters: &["shell"],
        before: MACHINECTL,
        after: MACHINECTL,
    },
    Tool {
        name: "podman",
        enters: &["exec"],
        before: Options {
            value: "c",
            flag: "r",
            values: &[
                "connection",
                "identity",
                "log-level",
                "root",
                "runroot",
                "url",
            ],
            flags: &["remote", "syslog"],
        },
        after: EXEC,
    },
    Tool {
        name: "docker",
        enters: &["exec"],
        before: Options {
            value: "cHl",
            flag: "D",
            values: &["config", "context", "host", "log-level"],
            flags: &["debug", "tls", "tlsverify"],
        },
        after: EXEC,
    },
];
const INCUS: Options = Options {
    value: "",
    flag: "nqtvT",
    values: &["cwd", "env", "group", "mode", "project", "user"],
    flags: &[
        "debug",
        "disable-stdin",
        "force-interactive",
        "force-local",
        "force-noninteractive",
        "quiet",
        "verbose",
    ],
};
const MACHINECTL: Options = Options {
    value: "E",
    flag: "q",
    values: &["setenv", "uid"],
    flags: &["no-ask-password", "no-pager", "quiet", "system", "user"],
};
/// Without `podman exec --latest`: no name follows it, but the command.
const EXEC: Options = Options {
    value: "euw",
    flag: "dit",
    values: &["detach-keys", "env", "env-file", "user", "workdir"],
    flags: &["detach", "interactive", "no-session", "privileged", "tty"],
};

pub fn connects(name: &str) -> bool {
    CONNECTS.contains(&name)
}

/// Whether it may lead into a container; its line says whether it does.
pub fn enters(name: &str) -> bool {
    TOOLS.iter().any(|tool| tool.name == name)
}

/// The other end, for the question, from a line of /proc/PID/cmdline; `None` when the program leads
/// nowhere else.
pub fn end(name: &str, line: &[u8]) -> Option<String> {
    let line = String::from_utf8_lossy(line);
    let words = line.split_terminator('\0').skip(1);
    if let Some(tool) = TOOLS.iter().find(|tool| tool.name == name) {
        return instance(tool, words);
    }
    connects(name).then(|| host(name, words).unwrap_or_else(|| "another computer".to_owned()))
}

fn host<'a>(name: &str, words: impl Iterator<Item = &'a str>) -> Option<String> {
    let mut words = words.peekable();
    match name {
        "ssh" => computer(next(&mut words, &SSH).ok()??),
        "et" => computer(next(&mut words, &ET).ok()??),
        // mosh-client "-# WHAT WAS TYPED AFTER mosh |" ADDRESS PORT, the first without its quotes
        _ => {
            let typed = words.next_if(|word| word.starts_with("-#"));
            let typed = typed.and_then(|typed| {
                let mut typed = typed.trim_start_matches("-#").split_whitespace();
                computer(next(&mut typed, &MOSH).ok()??)
            });
            typed.or_else(|| computer(words.next()?))
        }
    }
}

fn instance<'a>(tool: &Tool, mut words: impl Iterator<Item = &'a str>) -> Option<String> {
    let unclear = || Some("a container".to_owned());
    let mut verb = next(&mut words, &tool.before);
    // `docker container exec`
    if matches!(verb, Ok(Some("container"))) {
        verb = next(&mut words, &tool.before);
    }
    match verb {
        Ok(Some(verb)) if tool.enters.contains(&verb) => {}
        Err(Unclear) if words.any(|word| tool.enters.contains(&word)) => return unclear(),
        _ => return None,
    }
    let Ok(word) = next(&mut words, &tool.after) else {
        return unclear();
    };
    // [SERVER:]NAME of incus, [USER@]NAME of machinectl
    let name = word?.rsplit([':', '@']).next()?;
    if tool.name == "machinectl" && ["", ".host"].contains(&name) {
        // a login on this computer
        return None;
    }
    plain(name).or_else(unclear)
}

/// An option came that is not known here.
struct Unclear;

/// The next word that is no option; `None` at the end of the line.
fn next<'a>(
    words: &mut impl Iterator<Item = &'a str>,
    options: &Options,
) -> Result<Option<&'a str>, Unclear> {
    while let Some(word) = words.next() {
        let letters = match word.strip_prefix('-') {
            None | Some("") => return Ok(Some(word)),
            Some("-") => return Ok(words.next()),
            Some(letters) => letters,
        };
        if let Some(long) = letters.strip_prefix('-') {
            let (name, value) = long.split_once('=').unzip();
            let name = name.unwrap_or(long);
            if options.values.contains(&name) {
                if value.is_none() {
                    words.next();
                }
            } else if !options.flags.contains(&name) {
                return Err(Unclear);
            }
        } else if let Some(at) = letters.find(|letter| !options.flag.contains(letter)) {
            let mut rest = letters[at..].chars();
            if !rest.next().is_some_and(|c| options.value.contains(c)) {
                return Err(Unclear);
            }
            if rest.next().is_none() {
                words.next();
            }
        }
    }
    Ok(None)
}

/// `[ssh://][user@]host[:port]` without all but the host.
fn computer(word: &str) -> Option<String> {
    let word = word.strip_prefix("ssh://").unwrap_or(word);
    let word = word.rsplit('@').next()?.trim_end_matches('/');
    plain(match word.strip_prefix('[') {
        Some(inner) => inner.split(']').next()?,
        // more than one colon is an address
        None if word.matches(':').count() == 1 => word.split(':').next()?,
        None => word,
    })
}

fn plain(name: &str) -> Option<String> {
    let fits = |c: char| c.is_ascii_alphanumeric() || "-._:%".contains(c);
    let is_one = (1..=LONGEST).contains(&name.len()) && name.chars().all(fits);
    (is_one && !name.starts_with('-')).then(|| name.to_owned())
}

#[cfg(test)]
mod tests {
    use super::*;

    const OTHER: &str = "another computer";

    fn of(words: &[&str]) -> Option<String> {
        let line: String = words.iter().map(|word| format!("{word}\0")).collect();
        end(words[0], line.as_bytes())
    }

    #[test]
    fn the_computer_is_found_among_the_options() {
        for words in [
            &["ssh", "hv01"][..],
            &["ssh", "ada@hv01"],
            &["ssh", "-tt", "-p", "2222", "-ikey", "-vp", "22", "ada@hv01"],
            &["ssh", "-o", "User=ada", "-J", "ada@gate", "hv01", "-v"],
            &["ssh", "ssh://ada@hv01:2222/"],
            &["ssh", "hv01", "psql", "-c", "select 1"],
            // scp, rsync and git as they start it
            &[
                "ssh",
                "-x",
                "-oPermitLocalCommand=no",
                "-l",
                "ada",
                "-s",
                "--",
                "hv01",
                "sftp",
            ],
            &[
                "ssh", "-p", "2222", "-l", "ada", "hv01", "rsync", "--server", ".",
            ],
            &[
                "ssh",
                "-o",
                "SendEnv=GIT_PROTOCOL",
                "git@hv01",
                "git-upload-pack '/x.git'",
            ],
            &["mosh-client", "-# ada@hv01 |", "192.0.2.7", "60001"],
            &[
                "mosh-client",
                "-# -a -p 60010 ada@hv01 tmux a |",
                "192.0.2.7",
                "60001",
            ],
            &["et", "ada@hv01:2022"],
            &["et", "-p", "2222", "-u", "ada", "hv01"],
        ] {
            assert_eq!(of(words).as_deref(), Some("hv01"), "{words:?}");
        }
        let address = "2001:db8::7";
        for words in [&["ssh", address][..], &["ssh", "ssh://[2001:db8::7]:22"]] {
            assert_eq!(of(words).as_deref(), Some(address), "{words:?}");
        }
        // what was typed for mosh has lost its quotes: with a long option it may be anything
        let typed = "-# --server=env secret mosh-server ada@hv01 |";
        let address = of(&["mosh-client", typed, "192.0.2.7", "60001"]);
        assert_eq!(address.as_deref(), Some("192.0.2.7"));
        let bare = of(&["mosh-client", "192.0.2.7", "60001"]);
        assert_eq!(bare.as_deref(), Some("192.0.2.7"));
    }

    #[test]
    fn what_is_not_clearly_a_computer_is_not_shown() {
        for words in [
            &["ssh"][..],
            &["ssh", "-p"],
            &["ssh", "-p", "2222"],
            &["ssh", "ada@"],
            &["ssh", "hv01 secret"],
            &["ssh", "secret=1"],
            &["ssh", "--", "-hv01"],
            // an option of tomorrow, whose value would look like a computer
            &["ssh", "-H", "secret", "hv01"],
            &["et", "--command", "secret", "hv01"],
            &["ssh", "hv01\u{e9}"],
        ] {
            assert_eq!(of(words).as_deref(), Some(OTHER), "{words:?}");
        }
        // it was renamed: a connection others share
        let shared = end("ssh", b"ssh: /home/ada/.ssh/hv01 [mux]\0");
        assert_eq!(shared.as_deref(), Some(OTHER));
        assert_eq!(of(&["ssh", &"a".repeat(65)]).as_deref(), Some(OTHER));
        assert_eq!(end("ssh", b"").as_deref(), Some(OTHER));
        assert_eq!(end("ssh", b"ssh\0\xff\0").as_deref(), Some(OTHER));
    }

    #[test]
    fn an_empty_word_is_a_word() {
        let empty = of(&["ssh", "-l", "", "hv01", "secret"]);
        assert_eq!(empty.as_deref(), Some("hv01"));
        for words in [&["ssh", "", "secret"], &["ssh", "-", "secret"]] {
            assert_eq!(of(words).as_deref(), Some(OTHER), "{words:?}");
        }
        let empty = of(&["docker", "exec", "-e", "", "web", "secret"]);
        assert_eq!(empty.as_deref(), Some("web"));
    }

    #[test]
    fn the_instance_is_found_among_the_options() {
        for words in [
            // what `incus shell web` becomes, and how the list of instances of the desktop opens one
            &["incus", "exec", "web", "--", "@LOGIN@"][..],
            &["incus", "exec", "hv01:web", "--", "su", "-l"],
            &["incus", "shell", "web"],
            &[
                "incus",
                "--project",
                "secret",
                "exec",
                "-t",
                "--env",
                "A=secret",
                "web",
                "sh",
            ],
            &[
                "incus",
                "exec",
                "--env=A=secret",
                "--user",
                "1000",
                "--",
                "web",
                "secret",
            ],
            &["machinectl", "shell", "web"],
            &[
                "machinectl",
                "-q",
                "shell",
                "--uid=ada",
                "-E",
                "A=secret",
                "web",
                "/bin/sh",
            ],
            &["machinectl", "shell", "ada@web", "/bin/sh", "-c", "secret"],
            &["podman", "exec", "-it", "web", "secret"],
            &[
                "podman",
                "--url",
                "unix:///secret",
                "container",
                "exec",
                "-itu",
                "ada",
                "web",
                "sh",
            ],
            &[
                "docker", "exec", "-e", "A=secret", "-w/srv", "--user", "ada", "web", "secret",
            ],
            &[
                "docker",
                "-H",
                "ssh://ada@hv01",
                "exec",
                "--detach-keys=",
                "--tty",
                "web",
                "sh",
            ],
        ] {
            assert_eq!(of(words).as_deref(), Some("web"), "{words:?}");
        }
        for words in [
            &["podman", "exec", "-l", "secret"][..],
            &["podman", "exec", "--latest", "secret"],
            &["podman", "exec", "--cidfile", "file", "secret"],
            &["podman", "exec", "-itl", "secret"],
            &["docker", "--tomorrow", "secret", "exec", "web"],
            &["incus", "exec", "--tomorrow", "secret", "web"],
            &["incus", "exec", "hv01:", "secret"],
            &["machinectl", "-H", "ada@hv01", "shell", "web"],
        ] {
            assert_eq!(of(words).as_deref(), Some("a container"), "{words:?}");
        }
    }

    #[test]
    fn only_what_goes_into_an_instance_is_named() {
        for words in [
            &["incus"][..],
            &["incus", "list"],
            &["incus", "launch", "image", "exec"],
            &["podman", "build", "."],
            &["podman", "run", "-it", "web", "exec"],
            &["docker", "logs", "-f", "web"],
            &["docker", "--tomorrow", "ps"],
            // they are refused
            &["docker", "exec"],
            &["docker", "exec", "-it"],
            // a login on this computer
            &["machinectl", "shell"],
            &["machinectl", "shell", "ada@"],
            &["machinectl", "shell", "ada@.host"],
            &["make", "web"],
        ] {
            assert_eq!(of(words), None, "{words:?}");
        }
    }
}
