//! Signed in to the homelab: who it is, and the two tokens that prove it. They lie sealed in
//! `session.bin` (Vault), and only this program knows them; they are never printed, sent to a
//! window or put into an error.

mod flow;
mod name;
#[cfg(test)]
mod tests;
mod tokens;

use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use serde_json::{Value, json};

use crate::http::Fault;
use crate::{Lab, lock};
use tokens::Tokens;

/// Why a vault gives back nothing.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Shut {
    /// It cannot be asked at the moment: a keyring still closed after the start, a Keystore that is
    /// not ready. What it sealed stays as it is and is tried again.
    NotNow,
    /// It was asked, and its key does not open this: another key, or changed bytes.
    Foreign,
}

/// Seals what must not lie open on the disk. Who runs this brings it: on a phone the key is in
/// the Keystore, on a desktop in the keyring.
pub trait Vault: Send + Sync {
    fn seal(&self, plain: &[u8]) -> Option<Vec<u8>>;
    fn open(&self, sealed: &[u8]) -> Result<Vec<u8>, Shut>;
}

/// The vault of a test: the file is its owner's alone, and nothing more.
pub struct NoVault;

impl Vault for NoVault {
    fn seal(&self, plain: &[u8]) -> Option<Vec<u8>> {
        Some(plain.to_vec())
    }
    fn open(&self, sealed: &[u8]) -> Result<Vec<u8>, Shut> {
        Ok(sealed.to_vec())
    }
}

/// A sign-in that waits for the owner to confirm the code.
struct Asking {
    code: String,
    url: String,
}

#[derive(Default)]
struct State {
    tokens: Option<Tokens>,
    asking: Option<Asking>,
    /// Counts the sign-ins: one that was given up or replaced stops asking.
    turn: u64,
    starting: bool,
    error: Option<String>,
    /// Why nobody is signed in any more: expired, updated, again.
    reason: Option<&'static str>,
    /// There is a sign-in, and the vault does not give it out yet.
    shut: bool,
    /// The vault did not take the tokens; they are only in memory until it does.
    unsealed: bool,
}

impl State {
    /// The sign-in is still the one this token came from.
    fn holds(&self, access: &str) -> bool {
        self.tokens.as_ref().is_some_and(|t| t.access == access)
    }
}

pub struct Session {
    path: PathBuf,
    vault: Box<dyn Vault>,
    state: Mutex<State>,
    renewing: tokio::sync::Mutex<()>,
}

impl Session {
    pub fn load(dir: &std::path::Path, vault: Box<dyn Vault>) -> Self {
        let session = Self {
            path: dir.join("session.bin"),
            vault,
            state: Mutex::default(),
            renewing: tokio::sync::Mutex::new(()),
        };
        session.open();
        session
    }

    /// Takes the sign-in out of the vault. False when that has to be tried again: only a sign-in
    /// that can never be read again is thrown away.
    fn open(&self) -> bool {
        // the file and what is in memory only change together, under this lock
        let mut state = lock(&self.state);
        let read = match std::fs::read(&self.path) {
            Ok(sealed) => self.vault.open(&sealed),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => {
                state.shut = false;
                return true;
            }
            Err(e) => {
                eprintln!("cannot read the sign-in: {e}");
                Err(Shut::NotNow)
            }
        };
        let tokens = match read {
            Ok(plain) => serde_json::from_slice(&plain).ok(),
            Err(Shut::NotNow) => {
                state.shut = true;
                return false;
            }
            Err(Shut::Foreign) => None,
        };
        state.shut = false;
        if tokens.is_none() {
            // the key is gone, as after a restore onto another device
            state.reason = Some("again");
            let _ = std::fs::remove_file(&self.path);
        }
        state.tokens = tokens;
        true
    }

    /// Somebody is signed in, also while the vault keeps it to itself.
    pub fn signed_in(&self) -> bool {
        let state = lock(&self.state);
        state.tokens.is_some() || state.shut
    }

    /// The tokens, if they can be had.
    fn tokens(&self) -> Result<Tokens, Fault> {
        let state = lock(&self.state);
        match &state.tokens {
            Some(tokens) => Ok(tokens.clone()),
            None if state.shut => Err(Fault::Down(
                "The sign-in cannot be read right now. It is tried again.".into(),
            )),
            None => Err(Fault::SignedOut),
        }
    }

    pub fn json(&self) -> Value {
        let state = lock(&self.state);
        json!({
            "signed_in": state.tokens.is_some() || state.shut,
            "user": state.tokens.as_ref().map_or("", |t| t.user.as_str()),
            "code": state.asking.as_ref().map(|a| &a.code),
            "url": state.asking.as_ref().map(|a| &a.url),
            "waiting": state.asking.is_some() || state.starting,
            "error": state.error,
            "reason": state.reason,
        })
    }

    /// Takes new tokens if nothing came in between that makes them unwanted, as a sign-out does;
    /// gives them back otherwise.
    fn keep_if(&self, tokens: Tokens, wanted: impl Fn(&State) -> bool) -> Result<(), Tokens> {
        let mut state = lock(&self.state);
        if !wanted(&state) {
            return Err(tokens);
        }
        state.unsealed = !self.seal(&tokens);
        state.tokens = Some(tokens);
        state.shut = false;
        state.error = None;
        state.reason = None;
        Ok(())
    }

    #[cfg(test)]
    fn keep(&self, tokens: Tokens) {
        assert!(self.keep_if(tokens, |_| true).is_ok());
    }

    fn seal(&self, tokens: &Tokens) -> bool {
        let plain = serde_json::to_vec(tokens).unwrap_or_default();
        let Some(sealed) = self.vault.seal(&plain) else {
            eprintln!("cannot seal the sign-in; it is tried again");
            return false;
        };
        match link::write_private(&self.path, &sealed) {
            Ok(()) => true,
            Err(e) => {
                eprintln!("cannot keep the sign-in: {e}");
                false
            }
        }
    }

    /// Tries again what the vault would not do before; true when nothing is left to try.
    fn settle(&self) -> bool {
        let shut = {
            let mut state = lock(&self.state);
            if state.unsealed
                && let Some(tokens) = &state.tokens
            {
                let sealed = self.seal(tokens);
                state.unsealed = !sealed;
                return sealed;
            }
            state.shut
        };
        !shut || self.open()
    }

    /// Forgets the sign-in and gives back what is to be revoked; an error where it is another one
    /// than the caller means.
    fn drop_if(
        &self,
        reason: Option<&'static str>,
        meant: impl Fn(&State) -> bool,
    ) -> Result<Option<Tokens>, ()> {
        let mut state = lock(&self.state);
        if !meant(&state) {
            return Err(());
        }
        let _ = std::fs::remove_file(&self.path);
        state.reason = reason;
        state.shut = false;
        state.unsealed = false;
        Ok(state.tokens.take())
    }
}

impl Lab {
    pub(crate) fn tell_account(&self) {
        self.events.emit("account", self.session.json());
    }

    /// Asks a vault that was closed again until it opens; after the start of a desktop that may
    /// take until the owner has typed the password.
    pub(crate) async fn tend_session(self: Arc<Self>) {
        let mut pauses = [2, 5, 10].into_iter();
        loop {
            tokio::time::sleep(Duration::from_secs(pauses.next().unwrap_or(30))).await;
            let shut = lock(&self.session.state).shut;
            if self.session.settle() && shut {
                self.tell_account();
                self.after_sign_in();
            }
        }
    }

    /// The sign-in this token came from is over without anybody asking for it.
    pub(crate) fn expired(&self, access: &str) {
        let _ = self.end(Some("expired"), |state| state.holds(access));
    }

    fn end(
        &self,
        reason: Option<&'static str>,
        meant: impl Fn(&State) -> bool,
    ) -> Result<Option<Tokens>, ()> {
        let dropped = self.session.drop_if(reason, meant)?;
        self.tell_account();
        self.tell(crate::Change::Account);
        Ok(dropped)
    }

    /// Signs out: the tokens go here, and Authelia is told if it can be reached.
    pub(crate) async fn sign_out(&self) {
        self.sign_in_stop();
        let dropped = self.end(None, |_| true);
        self.kept.clear();
        lock(&self.touched).clear();
        self.events.emit("home", Value::Null);
        if let Ok(Some(tokens)) = dropped {
            self.revoke(tokens).await;
        }
    }

    /// Waits for a renewal that is on its way: a program that ends in the middle of one loses the
    /// sign-in, because the old token is used up and the new one was never read.
    pub async fn rest(&self) {
        drop(self.session.renewing.lock().await);
    }
}
