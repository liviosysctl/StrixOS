//! The vault of the desktop: 32 random bytes in the keyring that opens with the login seal the
//! sign-in on the disk. The keyring is never asked to open: that would put a window in front of
//! somebody who did nothing. While it is closed the answer is "not now", and `Lab` asks again.

use std::path::PathBuf;
use std::sync::mpsc;
use std::sync::{Mutex, PoisonError};
use std::time::Duration;

use lab::{Shut, Vault};
use oo7::dbus::Service;
use ring::aead::{Aad, CHACHA20_POLY1305, LessSafeKey, NONCE_LEN, Nonce, UnboundKey};
use ring::rand::{SecureRandom, SystemRandom};

use crate::paths;

type Key = [u8; 32];
/// Tied into the seal, so that no other sealed file is taken for a sign-in.
const WHAT: &[u8] = b"lab session 1";
/// How long the keyring may take to answer.
const PATIENCE: Duration = Duration::from_secs(5);

pub struct Keyring {
    /// The key, once the keyring gave it out
    key: Mutex<Option<Key>>,
    /// A trial has it in this file instead
    file: Option<PathBuf>,
}

impl Keyring {
    pub fn new() -> Self {
        Self {
            key: Mutex::default(),
            file: None,
        }
    }

    pub fn trial(file: PathBuf) -> Self {
        Self {
            key: Mutex::default(),
            file: Some(file),
        }
    }

    pub fn is_trial(&self) -> bool {
        self.file.is_some()
    }

    /// The key; where there is none yet, one is made if `make` says so.
    fn key(&self, make: bool) -> Result<LessSafeKey, Shut> {
        let mut held = self.key.lock().unwrap_or_else(PoisonError::into_inner);
        let key = match (*held, &self.file) {
            (Some(key), _) => key,
            (None, Some(file)) => {
                let bytes = std::fs::read(file).map_err(|_| Shut::NotNow)?;
                bytes.try_into().map_err(|_| Shut::Foreign)?
            }
            (None, None) => ask(make)?,
        };
        *held = Some(key);
        let key = UnboundKey::new(&CHACHA20_POLY1305, &key).map_err(|_| Shut::Foreign)?;
        Ok(LessSafeKey::new(key))
    }
}

impl Vault for Keyring {
    fn seal(&self, plain: &[u8]) -> Option<Vec<u8>> {
        let key = self.key(true).ok()?;
        let mut nonce = [0; NONCE_LEN];
        SystemRandom::new().fill(&mut nonce).ok()?;
        let mut sealed = plain.to_vec();
        let once = Nonce::assume_unique_for_key(nonce);
        key.seal_in_place_append_tag(once, Aad::from(WHAT), &mut sealed)
            .ok()?;
        Some([&nonce[..], &sealed].concat())
    }

    fn open(&self, sealed: &[u8]) -> Result<Vec<u8>, Shut> {
        let key = self.key(false)?;
        let (nonce, sealed) = sealed
            .split_first_chunk::<NONCE_LEN>()
            .ok_or(Shut::Foreign)?;
        let mut plain = sealed.to_vec();
        let once = Nonce::assume_unique_for_key(*nonce);
        key.open_in_place(once, Aad::from(WHAT), &mut plain)
            .map(|plain| plain.to_vec())
            .map_err(|_| Shut::Foreign)
    }
}

/// Asks the keyring on a thread of its own: D-Bus is async, a vault is not.
fn ask(make: bool) -> Result<Key, Shut> {
    let (tell, told) = mpsc::channel();
    std::thread::spawn(move || {
        let runtime = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build();
        let found = match runtime {
            Ok(runtime) => runtime.block_on(find(make)),
            Err(e) => Err(e.to_string()),
        };
        let _ = tell.send(found);
    });
    match told.recv_timeout(PATIENCE) {
        Ok(Ok(Some(key))) => Ok(key),
        // it is open and has no key: what was sealed with it can never be read again
        Ok(Ok(None)) => Err(Shut::Foreign),
        Ok(Err(why)) => {
            eprintln!("the keyring gives no key yet: {why}");
            Err(Shut::NotNow)
        }
        Err(_) => {
            eprintln!("the keyring does not answer");
            Err(Shut::NotNow)
        }
    }
}

async fn find(make: bool) -> Result<Option<Key>, String> {
    let say = |e: oo7::dbus::Error| e.to_string();
    let service = Service::new().await.map_err(say)?;
    let collection = service
        .with_alias(Service::DEFAULT_COLLECTION)
        .await
        .map_err(say)?
        .ok_or("there is none")?;
    if collection.is_locked().await.map_err(say)? {
        return Err("it is closed".into());
    }
    // not `<id>.Key`: it is none of the keys Settings lists
    let id = paths::id();
    let schema = format!("{id}.Session");
    let attributes = [("xdg:schema", schema.as_str()), ("name", "lab")];
    let items = collection.search_items(&attributes).await.map_err(say)?;
    if let Some(item) = items.first() {
        let secret = item.secret().await.map_err(say)?;
        return Ok(secret.as_bytes().try_into().ok());
    }
    if !make {
        return Ok(None);
    }
    let mut key: Key = [0; 32];
    SystemRandom::new()
        .fill(&mut key)
        .map_err(|_| "no random numbers")?;
    let label = format!("Homelab sign-in ({id})");
    collection
        .create_item(&label, &attributes, key.as_slice(), true, None)
        .await
        .map_err(say)?;
    Ok(Some(key))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_its_own_key_opens_what_it_sealed() {
        let dir = tempfile::tempdir().unwrap();
        let file = dir.path().join("key");
        let vault = || Keyring::trial(file.clone());
        assert_eq!(vault().open(b"anything"), Err(Shut::NotNow));
        assert!(vault().seal(b"made up").is_none());
        std::fs::write(&file, [1; 32]).unwrap();
        let sealed = vault().seal(b"made up").unwrap();
        assert!(!sealed.windows(7).any(|w| w == b"made up"));
        assert_ne!(sealed, vault().seal(b"made up").unwrap());
        assert_eq!(vault().open(&sealed).unwrap(), b"made up");
        let mut changed = sealed.clone();
        changed[20] ^= 1;
        assert_eq!(vault().open(&changed), Err(Shut::Foreign));
        assert_eq!(vault().open(b"short"), Err(Shut::Foreign));
        std::fs::write(&file, [2; 32]).unwrap();
        assert_eq!(vault().open(&sealed), Err(Shut::Foreign));
    }
}
