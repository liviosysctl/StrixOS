//! What a program asks for, as the window is told; what it gets is in ask/answer.rs. The options are
//! those of org.freedesktop.impl.portal.FileChooser in xdg-desktop-portal 1.22; one that is
//! unknown or of the wrong type counts as not given.

mod answer;

use std::ffi::{OsStr, OsString};
use std::os::unix::ffi::OsStrExt;
use std::path::{Path, PathBuf};

use dbus::Message;
use dbus::arg::{Dict, Iter, Variant};
use serde_json::{Value, json};

use crate::names;

/// The name, and its patterns: 0 and a glob, or 1 and a MIME type
type Filter = (String, Vec<(u32, String)>);
/// Id, label, the options as id and label, and the one that is chosen. Without options it is a
/// switch, "true" or "false".
type Choice = (String, String, Vec<(String, String)>, String);

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Kind {
    Open,
    Folder,
    Save,
    /// One folder for several files whose names the program has chosen
    Saves,
}

impl Kind {
    fn word(self) -> &'static str {
        match self {
            Kind::Open => "open",
            Kind::Folder => "folder",
            Kind::Save => "save",
            Kind::Saves => "saves",
        }
    }
}

#[derive(Debug)]
pub struct Ask {
    kind: Kind,
    /// The program, as far as the portal knows it
    app: String,
    title: String,
    accept: String,
    many: bool,
    folder: Option<PathBuf>,
    name: Option<OsString>,
    names: Vec<OsString>,
    filters: Vec<Filter>,
    filter: Option<usize>,
    choices: Vec<Choice>,
}

impl Ask {
    /// Reads a call of OpenFile, SaveFile or SaveFiles: the object its request is closed by, and
    /// what is asked. None for any other method.
    pub fn read(method: &str, call: &Message) -> Option<Result<(String, Ask), String>> {
        let kind = match method {
            "OpenFile" => Kind::Open,
            "SaveFile" => Kind::Save,
            "SaveFiles" => Kind::Saves,
            _ => return None,
        };
        Some(Ask::arguments(kind, call))
    }

    fn arguments(kind: Kind, call: &Message) -> Result<(String, Ask), String> {
        let wrong = |e: dbus::arg::TypeMismatchError| e.to_string();
        let mut given = call.iter_init();
        let handle: dbus::Path = given.read().map_err(wrong)?;
        let app = given.read().map_err(wrong)?;
        let _parent_window: &str = given.read().map_err(wrong)?;
        let title = given.read().map_err(wrong)?;
        let options: Dict<&str, Variant<Iter>, _> = given.read().map_err(wrong)?;

        let mut ask = Ask {
            kind,
            app,
            title,
            accept: String::new(),
            many: false,
            folder: None,
            name: None,
            names: Vec::new(),
            filters: Vec::new(),
            filter: None,
            choices: Vec::new(),
        };
        let mut file = None;
        let mut current: Option<Filter> = None;
        for (key, Variant(mut value)) in options {
            match (kind, key) {
                (_, "accept_label") => ask.accept = value.get().map(label).unwrap_or_default(),
                (_, "choices") => ask.choices = value.get().unwrap_or_default(),
                (_, "current_folder") => ask.folder = value.get().and_then(path),
                (Kind::Open, "multiple") => ask.many = value.get() == Some(true),
                (Kind::Open, "directory") => {
                    if value.get() == Some(true) {
                        ask.kind = Kind::Folder;
                    }
                }
                (Kind::Save, "current_name") => {
                    // Only the name: a program does not choose the folder this way
                    let name: Option<&str> = value.get();
                    ask.name = name.and_then(|n| Some(Path::new(n).file_name()?.to_owned()));
                }
                (Kind::Save, "current_file") => file = value.get().and_then(path),
                (Kind::Saves, "files") => {
                    let files: Vec<Vec<u8>> = value.get().unwrap_or_default();
                    ask.names = files.iter().map(|f| text(f).to_owned()).collect();
                }
                (Kind::Open | Kind::Save, "filters") => {
                    ask.filters = value.get().unwrap_or_default();
                }
                (Kind::Open | Kind::Save, "current_filter") => {
                    current = value.get();
                }
                _ => {}
            }
        }

        if kind == Kind::Saves
            && (ask.names.is_empty() || !ask.names.iter().all(|n| names::is_one(n)))
        {
            return Err("files: at least one, and only names without a folder".to_owned());
        }
        // The file that is saved again says more than a folder and a name beside it
        if let Some(file) = file
            && let (Some(folder), Some(name)) = (file.parent(), file.file_name())
        {
            ask.folder = Some(folder.to_owned());
            ask.name = Some(name.to_owned());
        }
        if let Some(current) = current {
            // Alone it is the only one there is
            if ask.filters.is_empty() {
                ask.filters.push(current.clone());
            }
            ask.filter = ask.filters.iter().position(|f| *f == current);
        }
        for (_, _, options, value) in &mut ask.choices {
            if value.is_empty() {
                *value = options
                    .first()
                    .map_or_else(|| "false".to_owned(), |(id, _)| id.clone());
            }
        }
        Ok((handle.to_string(), ask))
    }

    /// The request as the window reads it; its answer goes to the file `answer`. JSON is text: of
    /// a folder that is not UTF-8 the window gets the nearest one above it that is, and a name
    /// gets replacement signs.
    pub fn request(&self, answer: &str) -> Value {
        let lossy = |name: &OsString| name.to_string_lossy().into_owned();
        let patterns = |filter: &Filter, kind: u32| -> Vec<String> {
            let of_kind = filter.1.iter().filter(|(k, _)| *k == kind);
            of_kind.map(|(_, pattern)| pattern.clone()).collect()
        };
        json!({
            "kind": self.kind.word(),
            "title": self.title,
            "accept": self.accept,
            "many": self.many,
            "folder": self.folder.as_ref().and_then(|f| f.ancestors().find_map(Path::to_str)),
            "name": self.name.as_ref().map(lossy),
            "names": self.names.iter().map(lossy).collect::<Vec<_>>(),
            "filters": self.filters.iter().map(|f| json!({
                "name": f.0,
                "globs": patterns(f, 0),
                "mimes": patterns(f, 1),
            })).collect::<Vec<_>>(),
            "filter": self.filter,
            "choices": self.choices.iter().map(|(id, label, options, value)| json!({
                "id": id,
                "label": label,
                "options": options,
                "value": value,
            })).collect::<Vec<_>>(),
            "app": self.app,
            "answer": answer,
        })
    }
}

/// A string of bytes up to its closing zero
fn text(bytes: &[u8]) -> &OsStr {
    let end = bytes.iter().position(|b| *b == 0).unwrap_or(bytes.len());
    OsStr::from_bytes(&bytes[..end])
}

fn path(bytes: &[u8]) -> Option<PathBuf> {
    Some(PathBuf::from(text(bytes))).filter(|p| p.is_absolute())
}

/// A label without the underscore that marks its key; two of them are one that is meant
fn label(text: &str) -> String {
    text.split("__")
        .map(|part| part.replace('_', ""))
        .collect::<Vec<_>>()
        .join("_")
}

#[cfg(test)]
mod tests;
