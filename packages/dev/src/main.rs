//! The commands for working on the distribution, in the Nix dev shell as `dev`:
//!
//!   dev commit-msg FILE           the Git hook: refuses a message that breaks CONTRIBUTING.md
//!   dev system-drv [REF]          the system a commit builds, to see that moved code changed
//!                                 nothing
//!   dev preview QML_DIR OUT_DIR   every page of the graphical installer as a PNG
//!   dev package-iso ISO OUT_DIR   the release files of an ISO (CI)
//!   dev completion PACKAGE NAME   the tab completion of a command in bash, zsh and fish
//!                                 (tests/eval.nix)
//!   dev shots compare|accept ...  the screenshots of a VM test against the ones before

mod commit_msg;
mod completion;
mod package_iso;
mod preview;
mod run;
mod scratch;
mod shots;
mod system_drv;

use std::path::Path;
use std::process::ExitCode;

const USAGE: &str = "\
Usage: dev <command>

  commit-msg FILE           Check the commit message in FILE (the Git hook)
  system-drv [REF]          Print the derivation of the reference machine's system at REF
                            (a branch, a tag or a commit; default: the working tree)
  preview QML_DIR OUT_DIR   Render every page of the graphical installer to OUT_DIR;
                            QML_DIR holds the Strix module (design-system/qml of StrixUI)
  package-iso ISO OUT_DIR   Write the release files of ISO to OUT_DIR: the ISO, or parts
                            of it below 2 GiB, and SHA256SUMS
  completion PACKAGE NAME   Check the tab completion of the command NAME in PACKAGE
  shots compare REFERENCES SHOTS OUT_DIR
                            Compare every shot in SHOTS with the picture of its name in
                            REFERENCES; write <name>-diff.png to OUT_DIR where they differ
  shots accept SHOTS REFERENCES NAME...
                            Make the shots NAME of a test's result the references
";

fn main() -> ExitCode {
    let mut args: Vec<String> = std::env::args().collect();
    // Git starts its hooks by their name
    let hook = Path::new(&args[0])
        .file_name()
        .is_some_and(|name| name == "commit-msg");
    if hook {
        args.insert(1, "commit-msg".to_string());
    }
    let words: Vec<&str> = args.iter().skip(1).map(String::as_str).collect();
    let result = match words.as_slice() {
        ["commit-msg", file] => commit_msg::run(Path::new(file)),
        ["system-drv"] => system_drv::run(None),
        ["system-drv", reference] => system_drv::run(Some(reference)),
        ["preview", qml, out] => preview::run(Path::new(qml), Path::new(out)),
        ["package-iso", iso, out] => package_iso::run(Path::new(iso), Path::new(out)),
        ["completion", package, name] => completion::run(Path::new(package), name),
        ["shots", "compare", references, shots, out] => {
            shots::compare(Path::new(references), Path::new(shots), Path::new(out))
        }
        ["shots", "accept", shots, references, names @ ..] if !names.is_empty() => {
            shots::accept(Path::new(shots), Path::new(references), names)
        }
        ["help" | "--help" | "-h"] => {
            print!("{USAGE}");
            Ok(true)
        }
        _ => {
            eprint!("{USAGE}");
            return ExitCode::from(64);
        }
    };
    match result {
        Ok(true) => ExitCode::SUCCESS,
        Ok(false) => ExitCode::FAILURE,
        Err(message) => {
            eprintln!("dev: {message}");
            ExitCode::FAILURE
        }
    }
}
