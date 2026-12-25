//! The cursors of the staff on this desktop, one each, drawn by the shell (StaffCursors.qml) from
//! `$XDG_RUNTIME_DIR/<id>/cursors.json`: `{ "<who>": { x, y, label, asks, acting, at } }`, in
//! layout pixels. `acting` is the task Livio said yes to while it runs, and the bar with the Stop
//! button stands for as long as there is one; without a point there is only the bar.

use super::write_whole;
use crate::config;
use serde_json::{Map, Value, json};
use std::{
    env,
    path::PathBuf,
    sync::{LazyLock, Mutex, MutexGuard},
    time::{SystemTime, UNIX_EPOCH},
};

static ALL: LazyLock<Mutex<Map<String, Value>>> = LazyLock::new(Mutex::default);

fn file() -> Option<PathBuf> {
    // A test must not move a cursor in the session it is run from
    if cfg!(test) {
        return None;
    }
    let dir = env::var_os("XDG_RUNTIME_DIR")?;
    Some(PathBuf::from(dir).join(config::id()).join("cursors.json"))
}

pub fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_millis() as u64)
}

fn all() -> MutexGuard<'static, Map<String, Value>> {
    ALL.lock().unwrap_or_else(|broken| broken.into_inner())
}

fn change(with: impl FnOnce(&mut Map<String, Value>)) {
    let mut all = all();
    with(&mut all);
    if let Some(file) = file()
        && let Err(e) = write_whole(&file, &format!("{}\n", Value::Object(all.clone())))
    {
        eprintln!("the cursors: {e}");
    }
}

fn entry<'a>(all: &'a mut Map<String, Value>, who: &str) -> &'a mut Value {
    let empty = || json!({ "x": null, "y": null, "label": "", "asks": false, "acting": "" });
    let one = all.entry(who).or_insert_with(empty);
    one["at"] = json!(now_ms());
    one
}

/// Nothing of the time before this service
pub fn clear() {
    change(Map::clear);
}

/// The cursor of a member goes to a point, with a few words on what it does there
pub fn point(who: &str, (x, y): (i64, i64), label: &str) {
    change(|all| {
        let one = entry(all, who);
        one["x"] = json!(x);
        one["y"] = json!(y);
        one["label"] = json!(label);
    });
}

/// It waits for Livio's yes, or does not any more; asking, it stands where it was, and where it
/// was nowhere the chat asks alone
pub fn asks(who: &str, label: &str, waits: bool) {
    change(|all| {
        if waits || all.contains_key(who) {
            let one = entry(all, who);
            one["asks"] = json!(waits);
            one["label"] = json!(label);
        }
    });
}

/// A task of a member runs
pub fn acts(who: &str, goal: &str) {
    change(|all| {
        let one = entry(all, who);
        one["acting"] = json!(goal);
        one["asks"] = json!(false);
        one["label"] = json!("");
    });
}

pub fn leave(who: &str) {
    change(|all| {
        all.remove(who);
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn each_has_its_own() {
        clear();
        point("glados", (10, 20), "Looks at the browser");
        acts("wheatley", "Fill in the form");
        asks("atlas", "Nothing of it is there", false);
        {
            let all = all();
            assert_eq!(all["glados"]["x"], 10);
            assert_eq!(all["glados"]["acting"], "");
            assert_eq!(all["wheatley"]["acting"], "Fill in the form");
            assert!(all["wheatley"]["x"].is_null());
            assert!(!all.contains_key("atlas"));
        }
        leave("glados");
        assert!(!all().contains_key("glados"));
        clear();
    }
}
