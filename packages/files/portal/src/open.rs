//! `<id>-files`, the command that opens the window: a folder, things shown in their folder, or a
//! question of the portal service. The window itself is QML; what it is for stands in its
//! environment, which this fills in. For a question it becomes the window, which the service watches;
//! else it stays until the window ends, and says so when that could not start.
//!
//! | Variable | What |
//! |---|---|
//! | `FILES_AT` | the folder to open, or `trash:` |
//! | `FILES_SHOW` | what is chosen in it, one path per line |
//! | `FILES_LOOK` | `1`: the look at the first of these opens at once |
//! | `FILES_ASK` | the question of another program (window.rs) |
//! | `FILES_EDITOR`, `FILES_PHONE`, `FILES_ASSISTANT` | `<id>-code`, `<id>-link` and `<id>-app-pc`, where they are installed |
//! | `QS_APP_ID` | the class of the window, `<id>-files` or `<id>-files-ask` |
//! | `QS_DISABLE_CRASH_HANDLER` | `1` for a question: a crash is its end, without a window about it |
//!
//! A window hands its environment to every terminal it opens, so what is not meant is taken out.

use std::env;
use std::ffi::{OsStr, OsString};
use std::io;
use std::os::unix::ffi::{OsStrExt, OsStringExt};
use std::os::unix::process::{CommandExt, ExitStatusExt};
use std::path::{Path, PathBuf, absolute};
use std::process::{Command, ExitCode, ExitStatus};
use std::time::Instant;

use crate::{notice, signals, uri, window};

const TRASH: &str = "trash:";

/// The QML of the window, set by the package
const WINDOW: &str = "FILES_WINDOW";

/// One window
#[derive(Debug, Default, PartialEq)]
struct Start {
    at: Option<PathBuf>,
    show: Vec<PathBuf>,
    look: bool,
    ask: Option<PathBuf>,
}

/// What stands on the command line. `Err` is a word for the person who typed it.
fn read(id: &str, host: &str, args: &[OsString]) -> Result<Vec<Start>, String> {
    let usage =
        || format!("Usage: {id}-files [FOLDER|FILE|ADDRESS...] | --show PATH... | --ask FILE");
    let places = |given: &[OsString]| -> Result<Vec<PathBuf>, String> {
        given.iter().map(|arg| place(arg, host)).collect()
    };
    match args {
        [] => Ok(vec![Start::default()]),
        [ask, question] if ask == "--ask" => Ok(vec![Start {
            ask: Some(place(question, host)?),
            ..Start::default()
        }]),
        [show, paths @ ..] if show == "--show" && !paths.is_empty() => {
            Ok(vec![chosen(places(paths)?, false)])
        }
        [end, paths @ ..] if end == "--" => Ok(opened(places(paths)?)),
        [option, ..] if option.as_bytes().starts_with(b"-") => Err(usage()),
        paths => Ok(opened(places(paths)?)),
    }
}

/// The path of an argument: an address of this machine, the trash, or a path as it is typed
fn place(arg: &OsStr, host: &str) -> Result<PathBuf, String> {
    let text = arg.to_str().unwrap_or_default();
    if text.starts_with(TRASH) {
        return Ok(PathBuf::from(TRASH));
    }
    if let Some(path) = uri::path(text, host) {
        return Ok(path);
    }
    // smb://nas/films: the window connects to those itself, from its list at the left
    let scheme = text.split_once("://").map(|(scheme, _)| scheme);
    if scheme.is_some_and(|s| s.bytes().all(|b| b.is_ascii_alphanumeric()))
        && !Path::new(arg).exists()
    {
        return Err(format!("{text} is no folder of this machine"));
    }
    absolute(arg).map_err(|e| format!("{}: {e}", arg.display()))
}

/// A window for every folder, and one for all files together
fn opened(paths: Vec<PathBuf>) -> Vec<Start> {
    let folder = |path: &PathBuf| path.as_os_str() == TRASH || path.is_dir();
    let (folders, rest): (Vec<PathBuf>, Vec<PathBuf>) = paths.into_iter().partition(folder);
    let (files, gone): (Vec<PathBuf>, Vec<PathBuf>) = rest
        .into_iter()
        .partition(|path| path.symlink_metadata().is_ok());
    // Something that was there a moment ago: the folder it was in
    let places = folders
        .into_iter()
        .chain(gone.iter().map(|path| there(path)));
    let mut starts: Vec<Start> = places
        .map(|at| Start {
            at: Some(at),
            ..Start::default()
        })
        .collect();
    if !files.is_empty() {
        starts.push(chosen(files, true));
    }
    if starts.is_empty() {
        starts.push(Start::default());
    }
    starts
}

/// These in the folder of the first
fn chosen(paths: Vec<PathBuf>, look: bool) -> Start {
    // A list of lines cannot hold a name with a line break; its folder opens all the same
    let one_line = |path: &PathBuf| !path.as_os_str().as_bytes().contains(&b'\n');
    Start {
        at: paths
            .first()
            .map(|path| there(path.parent().unwrap_or(path))),
        show: paths.into_iter().filter(one_line).collect(),
        look,
        ask: None,
    }
}

/// The folder itself, or the nearest one above it that is still there
fn there(path: &Path) -> PathBuf {
    let found = path.ancestors().find(|folder| folder.is_dir());
    found.unwrap_or(Path::new("/")).to_owned()
}

/// A program that is installed, by its name
fn installed(name: &str) -> Option<OsString> {
    let path = env::var_os("PATH")?;
    let found = env::split_paths(&path).any(|folder| folder.join(name).is_file());
    found.then(|| name.into())
}

fn command(id: &str, window: &OsStr, start: &Start) -> Command {
    let lines: Vec<&[u8]> = start
        .show
        .iter()
        .map(|path| path.as_os_str().as_bytes())
        .collect();
    let show = (!lines.is_empty()).then(|| OsString::from_vec(lines.join(&b'\n')));
    let path = |place: &Option<PathBuf>| place.as_ref().map(|p| p.as_os_str().to_owned());
    let part = if start.ask.is_some() { "-ask" } else { "" };
    let mut command = Command::new("qs");
    command.arg("-p").arg(window);
    for (name, value) in [
        ("FILES_AT", path(&start.at)),
        ("FILES_SHOW", show),
        ("FILES_LOOK", start.look.then(|| "1".into())),
        ("FILES_ASK", path(&start.ask)),
        ("FILES_EDITOR", installed(&format!("{id}-code"))),
        ("FILES_PHONE", installed(&format!("{id}-link"))),
        ("FILES_ASSISTANT", installed(&format!("{id}-app-pc"))),
        ("QS_APP_ID", Some(format!("{id}-files{part}").into())),
        (
            "QS_DISABLE_CRASH_HANDLER",
            start.ask.is_some().then(|| "1".into()),
        ),
    ] {
        match value {
            Some(value) => command.env(name, value),
            None => command.env_remove(name),
        };
    }
    // Not in a folder of a stick: it could not be pulled out while the window is open
    let home = env::home_dir().filter(|home| home.is_dir());
    command.current_dir(home.unwrap_or_else(|| "/".into()));
    command
}

/// Opens the windows and stays as long as the last one. `Err` is a word for the person who typed
/// something wrong.
pub fn run(id: &str, host: &str, args: &[OsString]) -> Result<ExitCode, String> {
    let starts = read(id, host, args)?;
    let asks = starts.iter().any(|start| start.ask.is_some());
    Ok(open(id, &starts).unwrap_or_else(|why| {
        eprintln!("{id}-files: {why}");
        if asks {
            return ExitCode::FAILURE;
        }
        notice::show(id);
        ExitCode::from(notice::TOLD)
    }))
}

/// `Err` says why there is no window
fn open(id: &str, starts: &[Start]) -> Result<ExitCode, String> {
    let window = env::var_os(WINDOW).ok_or_else(|| format!("{WINDOW} is not set"))?;
    let failed = |e: io::Error| format!("qs: {e}");
    let Some((last, others)) = starts.split_last() else {
        return Ok(ExitCode::SUCCESS);
    };
    for start in others {
        command(id, &window, start)
            .process_group(0)
            .spawn()
            .map_err(failed)?;
    }
    let mut command = command(id, &window, last);
    if last.ask.is_some() {
        return Err(failed(command.exec()));
    }
    // Who ends this program means the window.
    // SAFETY: only makes a call that is allowed after a fork
    unsafe { command.pre_exec(signals::end_with_parent) };
    let began = Instant::now();
    let status = command.status().map_err(failed)?;
    window::started(window::end(status), began)?;
    Ok(code(status))
}

/// The same end for this program, with a signal as shells count it
fn code(status: ExitStatus) -> ExitCode {
    let code = status
        .code()
        .or(status.signal().map(|signal| 128 + signal))
        .and_then(|code| u8::try_from(code).ok());
    code.map_or(ExitCode::FAILURE, ExitCode::from)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;

    /// A folder with a folder and two files in it
    fn home(name: &str) -> PathBuf {
        let dir = env::temp_dir().join(format!("files-open-{name}-{}", std::process::id()));
        fs::create_dir_all(dir.join("Pictures")).unwrap();
        fs::write(dir.join("a b.zip"), "").unwrap();
        fs::write(dir.join("c.txt"), "").unwrap();
        dir
    }

    fn starts(args: &[&OsStr]) -> Result<Vec<Start>, String> {
        let args: Vec<OsString> = args.iter().map(|a| OsString::from(*a)).collect();
        read("strix", "desk", &args)
    }

    fn at(path: PathBuf) -> Start {
        Start {
            at: Some(path),
            ..Start::default()
        }
    }

    #[test]
    fn nothing_said_is_the_home() {
        assert_eq!(starts(&[]), Ok(vec![Start::default()]));
        assert_eq!(starts(&["--".as_ref()]), Ok(vec![Start::default()]));
    }

    #[test]
    fn a_folder_is_opened_and_a_file_is_looked_at_in_its_folder() {
        let dir = home("both");
        let (pictures, file) = (dir.join("Pictures"), dir.join("a b.zip"));
        let address = uri::of(&file);
        let found = starts(&[
            address.as_ref(),
            pictures.as_ref(),
            dir.join("c.txt").as_ref(),
        ]);
        let gone = starts(&[dir.join("gone/deep/x").as_ref()]);
        fs::remove_dir_all(&dir).unwrap();
        let files = Start {
            at: Some(dir.clone()),
            show: vec![file, dir.join("c.txt")],
            look: true,
            ask: None,
        };
        assert_eq!(found, Ok(vec![at(pictures), files]));
        // What is not there any more: the nearest folder that is
        assert_eq!(gone, Ok(vec![at(dir)]));
    }

    #[test]
    fn show_only_chooses() {
        let dir = home("show");
        let odd = dir.join("two\nlines");
        let found = starts(&["--show".as_ref(), odd.as_ref(), dir.join("c.txt").as_ref()]);
        fs::remove_dir_all(&dir).unwrap();
        let start = Start {
            show: vec![dir.join("c.txt")],
            ..at(dir)
        };
        assert_eq!(found, Ok(vec![start]));
    }

    #[test]
    fn the_trash_has_an_address() {
        for address in ["trash:", "trash:///", "trash:///a.txt"] {
            assert_eq!(
                starts(&[address.as_ref()]),
                Ok(vec![at(TRASH.into())]),
                "{address}"
            );
        }
    }

    #[test]
    fn what_is_no_folder_here_is_refused() {
        for args in [
            &["smb://nas/films"][..],
            &["--help"],
            &["--show"],
            &["--ask"],
            &["--ask", "a", "b"],
        ] {
            let args: Vec<&OsStr> = args.iter().map(OsStr::new).collect();
            assert!(starts(&args).is_err(), "{args:?}");
        }
    }

    #[test]
    fn a_question_has_a_class_of_its_own() {
        let question = starts(&["--ask".as_ref(), "/run/x/request.json".as_ref()]).unwrap();
        let of = |command: &Command, name: &str| -> Option<Option<OsString>> {
            let found = command.get_envs().find(|(key, _)| *key == name);
            found.map(|(_, value)| value.map(OsStr::to_owned))
        };
        let asked = command("strix", OsStr::new("Files.qml"), &question[0]);
        assert_eq!(
            of(&asked, "QS_APP_ID"),
            Some(Some("strix-files-ask".into()))
        );
        assert_eq!(
            of(&asked, "FILES_ASK"),
            Some(Some("/run/x/request.json".into()))
        );
        // Taken out, should this window have been opened from a terminal of another one
        assert_eq!(of(&asked, "FILES_SHOW"), Some(None));
        assert_eq!(of(&asked, "FILES_AT"), Some(None));
    }
}
