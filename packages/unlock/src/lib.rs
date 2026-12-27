//! Unlocking the desktop with the finger on the phone. A key in the secure part of the phone,
//! which works only with the owner's finger, signs a new text for each unlock; a small service of
//! root keeps the public half of that key, writes the text, checks the signature and counts.
//!
//! It decides alone, and by these rules: one phone, enrolled with a password at the desktop; only
//! the session of its owner that runs on the desktop's own screen; only after the password was
//! typed since the start and within the last 24 hours; three questions without a yes, then only the
//! password. It knows no network and no link: what carries the question to the phone
//! ([`client::ask`], packages/link) may be anybody, it cannot sign.
//!
//! Nothing here opens the login, sudo or a password window: only the PAM service of the lock
//! screen asks (modules/desktop/unlock.nix).

pub mod client;
pub mod machine;
pub mod serve;
pub mod state;
pub mod verify;

/// The distro's id (branding.nix), set by the package while building: what runs as root, or for
/// PAM, takes no name from its environment.
pub const ID: &str = match option_env!("UNLOCK_ID") {
    Some(id) => id,
    None => "strix",
};
