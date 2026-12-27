//! Which computer a program in a terminal is connected to: read from what was typed to start it.
//!
//! The question goes to a phone, so nothing else of that line may get out: no name of a user, no
//! option and no command. What is not clearly a computer is none.

/// They keep a connection to another computer open. `scp`, `sftp`, `rsync` and `git` start `ssh`.
const CONNECTS: [&str; 3] = ["ssh", "mosh-client", "et"];
/// The longest name that still fits into the question.
const LONGEST: usize = 64;

/// The short options of a program.
struct Options {
    /// With a value: in the same word, or the next word.
    value: &'static str,
    flag: &'static str,
}

const SSH: Options = Options {
    value: "bceilmopwBDEFIJLOPQRSW",
    flag: "afgknqstvxyACGKMNTVXYZ1246",
};
const MOSH: Options = Options {
    value: "p",
    flag: "ano46",
};
const ET: Options = Options {
    value: "ceijklopruDFJLORSW",
    flag: "fhtvxGMNTV",
};

pub fn connects(name: &str) -> bool {
    CONNECTS.contains(&name)
}

/// The computer in the line of a program that [`connects`], as in /proc/PID/cmdline.
pub fn host(name: &str, line: &[u8]) -> Option<String> {
    let line = String::from_utf8_lossy(line);
    let mut words = line.split_terminator('\0').skip(1).peekable();
    match name {
        "ssh" => first(words, &SSH),
        "et" => first(words, &ET),
        // mosh-client "-# WHAT WAS TYPED AFTER mosh |" ADDRESS PORT
        _ => {
            let typed = words.next_if(|word| word.starts_with("-#"));
            typed
                .and_then(|typed| first(typed.trim_start_matches("-#").split(' '), &MOSH))
                .or_else(|| computer(words.next()?))
        }
    }
}

/// The first word that is no option.
fn first<'a>(words: impl Iterator<Item = &'a str>, options: &Options) -> Option<String> {
    let mut words = words.filter(|word| !word.is_empty());
    while let Some(word) = words.next() {
        let Some(letters) = word.strip_prefix('-') else {
            return computer(word);
        };
        if letters == "-" {
            return computer(words.next()?);
        }
        // a long option is not known here, nor whether the next word belongs to it
        let with_value = letters.find(|letter| !options.flag.contains(letter));
        if let Some(at) = with_value {
            let mut rest = letters[at..].chars();
            if !options.value.contains(rest.next()?) {
                return None;
            }
            if rest.next().is_none() {
                words.next()?;
            }
        }
    }
    None
}

/// `[ssh://][user@]host[:port]` without all but the host.
fn computer(word: &str) -> Option<String> {
    let word = word.strip_prefix("ssh://").unwrap_or(word);
    let word = word.rsplit('@').next()?.trim_end_matches('/');
    let host = match word.strip_prefix('[') {
        Some(inner) => inner.split(']').next()?,
        // more than one colon is an address
        None if word.matches(':').count() == 1 => word.split(':').next()?,
        None => word,
    };
    let fits = |c: char| c.is_ascii_alphanumeric() || "-._:%".contains(c);
    let is_one = (1..=LONGEST).contains(&host.len()) && host.chars().all(fits);
    (is_one && !host.starts_with('-')).then(|| host.to_owned())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn of(words: &[&str]) -> Option<String> {
        let line: String = words.iter().map(|word| format!("{word}\0")).collect();
        host(words[0], line.as_bytes())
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
    fn what_is_not_clearly_a_computer_is_none() {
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
            // it was renamed: a connection others share
            &["ssh: /home/ada/.ssh/hv01 [mux]"],
            &["ssh", "hv01\u{e9}"],
        ] {
            assert_eq!(of(words), None, "{words:?}");
        }
        assert_eq!(of(&["ssh", &"a".repeat(65)]), None);
        assert_eq!(host("ssh", b""), None);
        assert_eq!(host("ssh", b"ssh\0\xff\0"), None);
    }
}
