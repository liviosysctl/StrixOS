//! The person's side: the keyring that opens with the login (oo7-daemon, the Secret Service).
//! Every item of this program carries the schema <id>.Key, its name and its kind: "token" for
//! what apps ask for, "ssh" for the passphrase of an SSH key. The note is an attribute too, so
//! listing the keys never reads a secret.

use crate::{ID, Result, name, ssh};
use oo7::{Item, Keyring};
use serde_json::json;
use std::collections::HashMap;
use std::io::Write;

pub const TOKEN: &str = "token";
pub const SSH: &str = "ssh";

/// A key as the list shows it: never its value
pub struct Entry {
    pub name: String,
    pub kind: String,
    pub note: String,
    /// Seconds since 1970
    pub changed: u64,
}

fn schema() -> String {
    format!("{ID}.Key")
}

fn attributes(key: &str, kind: &str) -> Vec<(String, String)> {
    vec![
        ("xdg:schema".into(), schema()),
        ("name".into(), key.into()),
        ("kind".into(), kind.into()),
    ]
}

/// One call into the keyring: D-Bus is async, this program is not
fn block<T>(work: impl Future<Output = Result<T>>) -> Result<T> {
    tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .map_err(|e| format!("cannot start: {e}"))?
        .block_on(work)
}

async fn open() -> Result<Keyring> {
    let keyring = Keyring::new()
        .await
        .map_err(|e| format!("The keyring cannot be reached: {e}"))?;
    keyring
        .unlock()
        .await
        .map_err(|e| format!("The keyring stays locked: {e}"))?;
    Ok(keyring)
}

async fn find(keyring: &Keyring, key: &str, kind: &str) -> Result<Option<Item>> {
    let found = keyring
        .search_items(&attributes(key, kind))
        .await
        .map_err(|e| format!("cannot search the keyring: {e}"))?;
    Ok(found.into_iter().next())
}

pub fn entries() -> Result<Vec<Entry>> {
    block(async {
        let keyring = open().await?;
        let items = keyring
            .search_items(&vec![("xdg:schema", schema())])
            .await
            .map_err(|e| format!("cannot search the keyring: {e}"))?;
        let mut entries = Vec::new();
        for item in items {
            let found: HashMap<String, String> = item.attributes().await.unwrap_or_default();
            let changed = item.modified().await.map(|d| d.as_secs()).unwrap_or(0);
            entries.push(Entry {
                name: found.get("name").cloned().unwrap_or_default(),
                kind: found.get("kind").cloned().unwrap_or_default(),
                note: found.get("note").cloned().unwrap_or_default(),
                changed,
            });
        }
        entries.sort_by(|a, b| a.name.cmp(&b.name));
        Ok(entries)
    })
}

/// The value of a key, None if there is no such key
pub fn secret(key: &str, kind: &str) -> Result<Option<Vec<u8>>> {
    block(async {
        let keyring = open().await?;
        let Some(item) = find(&keyring, key, kind).await? else {
            return Ok(None);
        };
        let value = item
            .secret()
            .await
            .map_err(|e| format!("cannot read {key}: {e}"))?;
        Ok(Some(value.as_bytes().to_vec()))
    })
}

/// Keeps a key, or changes the one of that name and kind
pub fn store(key: &str, kind: &str, note: &str, value: &[u8]) -> Result<()> {
    name::check(key)?;
    let mut found = attributes(key, kind);
    if !note.is_empty() {
        found.push(("note".into(), note.into()));
    }
    let label = format!("{key} ({ID})");
    block(async {
        let keyring = open().await?;
        // A changed note is a new set of attributes: the old item would stay beside it
        if let Some(old) = find(&keyring, key, kind).await? {
            old.delete()
                .await
                .map_err(|e| format!("cannot change {key}: {e}"))?;
        }
        keyring
            .create_item(&label, &found, value, true)
            .await
            .map_err(|e| format!("cannot keep {key}: {e}"))
    })
}

/// Forgets a key; false if there was none
pub fn forget(key: &str, kind: &str) -> Result<bool> {
    block(async {
        let keyring = open().await?;
        let Some(item) = find(&keyring, key, kind).await? else {
            return Ok(false);
        };
        item.delete()
            .await
            .map_err(|e| format!("cannot forget {key}: {e}"))?;
        Ok(true)
    })
}

/// `list`: the tokens, and the SSH keys with whether the keyring keeps their passphrase
pub fn list() -> Result<()> {
    let entries = entries()?;
    let kept: Vec<String> = entries
        .iter()
        .filter(|e| e.kind == SSH)
        .map(|e| e.name.clone())
        .collect();
    let tokens: Vec<_> = entries
        .iter()
        .filter(|e| e.kind == TOKEN)
        .map(|e| json!({ "name": e.name, "note": e.note, "changed": e.changed }))
        .collect();
    let out = json!({ "keys": tokens, "ssh": ssh::listing(&kept)? });
    println!("{out}");
    Ok(())
}

pub fn get(key: &str) -> Result<()> {
    name::check(key)?;
    let value = secret(key, TOKEN)?.ok_or_else(|| format!("There is no key {key}."))?;
    let mut out = std::io::stdout();
    out.write_all(&value)
        .and_then(|()| out.write_all(b"\n"))
        .map_err(|e| format!("cannot write: {e}"))
}

pub fn set(key: &str, note: &str, value: &str) -> Result<()> {
    store(key, TOKEN, note, value.as_bytes())
}

pub fn delete(key: &str) -> Result<()> {
    name::check(key)?;
    if forget(key, TOKEN)? {
        Ok(())
    } else {
        Err(format!("There is no key {key}."))
    }
}
