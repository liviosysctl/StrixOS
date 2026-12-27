use super::tokens::{name_in, tokens_of};
use super::*;

#[test]
fn the_name_stands_in_the_id_token() {
    let claims = data_encoding::BASE64URL_NOPAD.encode(br#"{"preferred_username":"ada"}"#);
    assert_eq!(name_in(&format!("x.{claims}.y")).as_deref(), Some("ada"));
    assert_eq!(name_in("nonsense"), None);
}

#[test]
fn a_new_token_without_a_refresh_token_keeps_the_old_one() {
    let before = some_tokens();
    let next = tokens_of(
        &json!({ "access_token": "b", "expires_in": 60 }),
        Some(&before),
    );
    let next = next.unwrap();
    assert_eq!(
        (next.refresh.as_deref(), next.user.as_str()),
        (Some("r"), "ada")
    );
}

/// A vault that can be closed, and whose key can change.
#[derive(Default)]
struct Keyring {
    closed: std::sync::atomic::AtomicBool,
    key: u8,
}

impl Vault for Arc<Keyring> {
    fn seal(&self, plain: &[u8]) -> Option<Vec<u8>> {
        let open = !self.closed.load(std::sync::atomic::Ordering::Relaxed);
        open.then(|| [&[self.key], plain].concat())
    }
    fn open(&self, sealed: &[u8]) -> Result<Vec<u8>, Shut> {
        if self.closed.load(std::sync::atomic::Ordering::Relaxed) {
            return Err(Shut::NotNow);
        }
        match sealed {
            [key, plain @ ..] if *key == self.key => Ok(plain.to_vec()),
            _ => Err(Shut::Foreign),
        }
    }
}

fn some_tokens() -> Tokens {
    Tokens {
        access: "a".into(),
        refresh: Some("r".into()),
        until: 0,
        user: "ada".into(),
    }
}

#[test]
fn a_vault_that_is_closed_at_the_start_costs_nobody_their_sign_in() {
    let dir = tempfile::tempdir().unwrap();
    let keyring = Arc::new(Keyring::default());
    Session::load(dir.path(), Box::new(keyring.clone())).keep(some_tokens());
    keyring
        .closed
        .store(true, std::sync::atomic::Ordering::Relaxed);
    let session = Session::load(dir.path(), Box::new(keyring.clone()));
    assert!(session.signed_in() && session.json()["reason"].is_null());
    assert!(matches!(session.tokens(), Err(Fault::Down(_))));
    assert!(!session.settle());
    assert!(dir.path().join("session.bin").exists());
    keyring
        .closed
        .store(false, std::sync::atomic::Ordering::Relaxed);
    assert!(session.settle());
    assert_eq!(session.tokens().unwrap().user, "ada");
    // and new tokens that could not be sealed are sealed when it opens
    keyring
        .closed
        .store(true, std::sync::atomic::Ordering::Relaxed);
    let mut newer = some_tokens();
    newer.access = "b".into();
    session.keep(newer);
    keyring
        .closed
        .store(false, std::sync::atomic::Ordering::Relaxed);
    assert!(session.settle());
    let again = Session::load(dir.path(), Box::new(keyring));
    assert_eq!(again.tokens().unwrap().access, "b");
}

#[test]
fn what_another_key_sealed_means_sign_in_again() {
    let dir = tempfile::tempdir().unwrap();
    Session::load(dir.path(), Box::new(Arc::new(Keyring::default()))).keep(some_tokens());
    let other = Keyring {
        key: 7,
        ..Keyring::default()
    };
    let session = Session::load(dir.path(), Box::new(Arc::new(other)));
    assert!(!session.signed_in());
    assert_eq!(session.json()["reason"], "again");
    assert!(!dir.path().join("session.bin").exists());
}

#[test]
fn a_sign_out_is_not_undone_by_what_was_on_its_way() {
    let dir = tempfile::tempdir().unwrap();
    let session = Session::load(dir.path(), Box::new(NoVault));
    session.keep(some_tokens());
    // another sign-in is not the one that is over
    let other = session.drop_if(Some("expired"), |state| state.holds("older"));
    assert!(other.is_err());
    assert!(matches!(session.drop_if(None, |_| true), Ok(Some(_))));
    let late = session.keep_if(some_tokens(), |state| state.holds("a"));
    assert!(late.is_err(), "it is given back, to be revoked");
    assert!(!session.signed_in() && !dir.path().join("session.bin").exists());
}
