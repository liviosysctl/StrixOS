//! `dev preview QML_DIR OUT_DIR`: renders every page of the graphical installer to PNG against
//! a mock back end (installer/gui/test). QML_DIR holds the Strix module (design-system/qml of
//! StrixUI). Needs the qml tool of Qt 6 (nix shell nixpkgs#qt6.qtdeclarative). Fails on any QML
//! warning, so a broken binding shows up here before the ISO is built.

use crate::run;
use crate::scratch::Scratch;
use std::env;
use std::fs;
use std::io::{BufRead, BufReader};
use std::os::fd::OwnedFd;
use std::path::Path;
use std::process::{Command, Stdio};

/// Copies the QML files of `from` into `to`
fn copy_qml(from: &Path, to: &Path) -> Result<(), String> {
    let entries = fs::read_dir(from).map_err(|e| format!("{}: {e}", from.display()))?;
    for entry in entries.flatten() {
        let path = entry.path();
        if path.extension().is_some_and(|extension| extension == "qml") {
            fs::copy(&path, to.join(entry.file_name()))
                .map_err(|e| format!("{}: {e}", path.display()))?;
        }
    }
    Ok(())
}

/// A JavaScript library for QML that holds one value
fn library(name: &str, value: &str) -> String {
    format!(".pragma library\nvar {name} = {value};\n")
}

pub fn run(qml_dir: &Path, out: &Path) -> Result<bool, String> {
    let gui = run::repository()?.join("installer/gui");
    let qml_dir = fs::canonicalize(qml_dir).map_err(|e| format!("{}: {e}", qml_dir.display()))?;
    fs::create_dir_all(out).map_err(|e| format!("{}: {e}", out.display()))?;
    let out = fs::canonicalize(out).map_err(|e| format!("{}: {e}", out.display()))?;

    // The window's folder as the package builds it: the QML, Texts.js and the test's own files
    let work = Scratch::new().map_err(|e| e.to_string())?;
    copy_qml(&gui.join("qml"), work.path())?;
    copy_qml(&gui.join("test"), work.path())?;
    let write = |name: &str, text: String| {
        fs::write(work.path().join(name), text).map_err(|e| format!("{name}: {e}"))
    };
    let _ = fs::remove_file(work.path().join("shell.qml"));
    let texts =
        fs::read_to_string(gui.join("texts.json")).map_err(|e| format!("texts.json: {e}"))?;
    write("Texts.js", library("all", texts.trim_end()))?;
    write("Out.js", library("dir", &format!("\"{}\"", out.display())))?;

    let mut imports = qml_dir.into_os_string();
    if let Some(more) = env::var_os("QML_IMPORT_PATH").filter(|more| !more.is_empty()) {
        imports.push(":");
        imports.push(more);
    }
    let (reader, writer) = std::io::pipe().map_err(|e| e.to_string())?;
    let writer: OwnedFd = writer.into();
    let errors = writer.try_clone().map_err(|e| e.to_string())?;
    let mut qml = Command::new("qml")
        .arg(work.path().join("Preview.qml"))
        .env("QT_QPA_PLATFORM", "offscreen")
        .env("QML_IMPORT_PATH", imports)
        .stdout(Stdio::from(writer))
        .stderr(Stdio::from(errors))
        .spawn()
        .map_err(|e| format!("qml: {e}"))?;

    // Every line that is not the "ok" of a page is a warning
    let mut warnings = false;
    for line in BufReader::new(reader).lines().map_while(Result::ok) {
        println!("{line}");
        warnings |= !line.is_empty() && !line.starts_with("qml: ok ");
    }
    let status = qml.wait().map_err(|e| format!("qml: {e}"))?;
    if !status.success() {
        return Err("qml failed".to_string());
    }
    if warnings {
        return Err("QML warnings, see above".to_string());
    }
    Ok(true)
}

#[cfg(test)]
mod tests {
    use super::library;

    #[test]
    fn a_library_holds_one_value() {
        let texts = library("all", "{ \"en\": {} }");
        assert_eq!(texts, ".pragma library\nvar all = { \"en\": {} };\n");
        assert_eq!(
            library("dir", "\"/tmp/out\""),
            ".pragma library\nvar dir = \"/tmp/out\";\n"
        );
    }
}
