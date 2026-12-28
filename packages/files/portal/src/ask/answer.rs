//! What the window answers, as the program that asked gets it.

use std::path::{Path, PathBuf};

use dbus::arg::{PropMap, RefArg, Variant};
use serde_json::Value;

use super::{Ask, Choice, Kind};
use crate::{names, uri};

impl Ask {
    /// The results for the program out of the window's answer, None when nothing was chosen. The
    /// paths have to be right. A filter or a choice that was never offered is not worth losing
    /// them: it counts as left alone.
    pub fn results(&self, answer: &[u8]) -> Result<Option<PropMap>, String> {
        let answer: Value = serde_json::from_slice(answer).map_err(|e| e.to_string())?;
        let paths = answer["paths"].as_array().ok_or("no list of paths")?;
        let paths = paths
            .iter()
            .map(chosen)
            .collect::<Option<Vec<PathBuf>>>()
            .ok_or("a path that is not absolute")?;
        if paths.is_empty() {
            return Ok(None);
        }
        if paths.len() > 1 && !self.many {
            return Err(format!("{} paths where one was asked for", paths.len()));
        }

        let paths = match self.kind {
            Kind::Saves => names::free(&paths[0], &self.names),
            _ => paths,
        };
        let uris: Vec<String> = paths.iter().map(|p| uri::of(p)).collect();
        let mut results = PropMap::new();
        let mut put = |key: &str, value: Box<dyn RefArg>| {
            results.insert(key.to_owned(), Variant(value));
        };
        put("uris", Box::new(uris));
        if matches!(self.kind, Kind::Open | Kind::Folder) {
            // Without it a sandboxed program could not save what it opened
            put("writable", Box::new(true));
        }
        let filter = answer["filter"].as_u64();
        if let Some(filter) = filter.and_then(|n| self.filters.get(usize::try_from(n).ok()?)) {
            put("current_filter", Box::new(filter.clone()));
        }
        if !self.choices.is_empty() {
            put("choices", Box::new(self.values(&answer["choices"])));
        }
        Ok(Some(results))
    }

    /// Each choice with the value it has in the answer, else with the one it had before
    fn values(&self, answer: &Value) -> Vec<(String, String)> {
        let value = |(id, _, options, before): &Choice| {
            let offered = |value: &&str| match options.as_slice() {
                [] => ["true", "false"].contains(value),
                options => options.iter().any(|(id, _)| id == value),
            };
            let new = answer[id.as_str()].as_str().filter(offered);
            (id.clone(), new.unwrap_or(before).to_owned())
        };
        self.choices.iter().map(value).collect()
    }
}

/// A path of the answer. Rebuilt from its parts: a folder ends without a slash, so that programs
/// find its name.
fn chosen(path: &Value) -> Option<PathBuf> {
    let path = path.as_str()?;
    (path.starts_with('/') && !path.contains('\0'))
        .then(|| Path::new(path).components().collect::<PathBuf>())
}
