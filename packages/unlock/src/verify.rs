//! The rules, and the check of the signature.

use data_encoding::HEXLOWER;
use ring::rand::{SecureRandom, SystemRandom};
use ring::signature::{ECDSA_P256_SHA256_ASN1, UnparsedPublicKey};
use serde_json::{Value, json};

use crate::machine::Machine;
use crate::state::{Counts, Folder, Phone};

/// The first line of what is signed (packages/link/src/unlock.rs reads the same text).
const PURPOSE: &str = "strix-unlock-1";
/// Seconds a question lives.
pub const LIVES: u64 = 30;
/// Seconds between two questions.
pub const PAUSE: u64 = 3;
/// Questions without a yes until only the password works.
pub const TRIES: u32 = 3;
/// How long the password lasts, in seconds.
pub const LASTS: u64 = 24 * 60 * 60;

/// Why not. The words are for the lock screen.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum No {
    /// No phone is enrolled, or not for this user.
    Off,
    /// The password was not typed since the start, or too long ago.
    Password,
    /// Too many questions without a yes.
    Tries,
    /// This user has no desktop session in front.
    Session,
    /// Another question is open, or the last one is too young.
    Busy,
    /// An answer nobody asked for on this connection.
    Unasked,
    Late,
    Wrong,
    /// Only root may.
    Root,
    /// What came cannot be used.
    Unfit,
    /// The state cannot be written: nothing opens that is not counted.
    Broken,
}

impl No {
    pub fn why(self) -> &'static str {
        match self {
            Self::Off => "off",
            Self::Password | Self::Tries => "password",
            Self::Session => "session",
            Self::Busy => "busy",
            Self::Unasked | Self::Wrong => "wrong",
            Self::Late => "late",
            Self::Root => "root",
            Self::Unfit => "unfit",
            Self::Broken => "broken",
        }
    }

    pub fn words(self) -> &'static str {
        match self {
            Self::Off => "No phone unlocks this desktop.",
            Self::Password | Self::Tries => "Your password, please",
            Self::Session => "The phone cannot unlock this session",
            Self::Busy => "The phone is being asked already",
            Self::Unasked | Self::Wrong => "The phone's answer was not right",
            Self::Late => "The phone did not answer",
            Self::Root => "Only the system may do that.",
            Self::Unfit => "That is not a phone that can unlock.",
            Self::Broken => "Unlocking with the phone does not work right now",
        }
    }
}

/// A question that waits for its answer.
struct Open {
    /// The connection it was asked on: only there it can be answered.
    line: u64,
    text: String,
    session: String,
    at: u64,
}

pub struct Verifier<M> {
    machine: M,
    folder: Folder,
    phone: Option<Phone>,
    counts: Counts,
    open: Option<Open>,
    asked_at: Option<u64>,
}

impl<M: Machine> Verifier<M> {
    pub fn new(machine: M, folder: Folder) -> Self {
        Self {
            phone: folder.phone(),
            counts: folder.counts(),
            machine,
            folder,
            open: None,
            asked_at: None,
        }
    }

    /// The user whose phone is enrolled.
    pub fn owner(&self) -> Option<u32> {
        self.phone.as_ref().map(|phone| phone.uid)
    }

    pub fn is_root(&self, uid: u32) -> bool {
        self.machine.is_root(uid)
    }

    pub fn status(&self, uid: u32) -> Value {
        let mine = |phone: &&Phone| phone.uid == uid || self.is_root(uid);
        let Some(phone) = self.phone.as_ref().filter(mine) else {
            return json!({ "on": false });
        };
        let closed = match self.count_rule() {
            Err(No::Password) => Some("password"),
            Err(_) if self.open.is_none() => Some("tries"),
            _ => None,
        };
        json!({
            "on": true,
            "name": phone.name,
            "phone": phone.phone,
            "since": phone.since,
            "last": self.counts.last,
            "closed": closed,
        })
    }

    /// The text to sign, for an answer on the same connection. It counts as a miss until that
    /// answer is good, on the disk too: whatever ends this service, the question was asked.
    pub fn ask(&mut self, uid: u32, line: u64) -> Result<(String, String), No> {
        let phone = self.phone_of(uid)?.clone();
        self.count_rule()?;
        let session = self.machine.session(uid).ok_or(No::Session)?;
        let up = self.machine.up();
        let young = |at: u64, seconds: u64| up.saturating_sub(at) < seconds;
        if self.open.as_ref().is_some_and(|open| young(open.at, LIVES))
            || self.asked_at.is_some_and(|at| young(at, PAUSE))
        {
            return Err(No::Busy);
        }
        let mut nonce = [0u8; 32];
        SystemRandom::new()
            .fill(&mut nonce)
            .map_err(|_| No::Broken)?;
        self.counts.misses += 1;
        self.keep()?;
        let session = format!("{}/{session}", self.machine.boot());
        let text = format!(
            "{PURPOSE}\npc {}\nphone {}\nuser {uid}\nsession {session}\nnonce {}\n",
            phone.pc,
            phone.phone,
            HEXLOWER.encode(&nonce)
        );
        self.asked_at = Some(up);
        self.open = Some(Open {
            line,
            text: text.clone(),
            session,
            at: up,
        });
        Ok((text, phone.phone))
    }

    /// The phone's signature, DER. Good or not, the question is over.
    pub fn answer(&mut self, uid: u32, line: u64, signature: &[u8]) -> Result<(), No> {
        let open = match self.open.take() {
            Some(open) if open.line == line => open,
            other => {
                self.open = other;
                return Err(No::Unasked);
            }
        };
        let checked = self.check(uid, &open, signature);
        let phone = self.phone.clone().ok_or(No::Off)?;
        match checked {
            Ok(()) => {
                self.counts.misses = 0;
                self.counts.last = Some(self.machine.now());
                // not kept: then it still counts as a miss, which is the safe side
                let _ = self.keep();
                self.tell(&phone, "unlocked");
            }
            Err(no) => self.missed(&phone, no.words()),
        }
        checked
    }

    fn check(&self, uid: u32, open: &Open, signature: &[u8]) -> Result<(), No> {
        let phone = self.phone_of(uid)?;
        if self.machine.up().saturating_sub(open.at) > LIVES {
            return Err(No::Late);
        }
        if !self.has_password() {
            return Err(No::Password);
        }
        let session = self.machine.session(uid).ok_or(No::Session)?;
        if format!("{}/{session}", self.machine.boot()) != open.session {
            return Err(No::Session);
        }
        let point = phone.point().ok_or(No::Unfit)?;
        UnparsedPublicKey::new(&ECDSA_P256_SHA256_ASN1, point)
            .verify(open.text.as_bytes(), signature)
            .map_err(|_| No::Wrong)
    }

    /// The connection is gone, and with it its question.
    pub fn gone(&mut self, line: u64) {
        if self.open.as_ref().is_some_and(|open| open.line == line) {
            self.open = None;
            if let Some(phone) = self.phone.clone() {
                self.missed(&phone, "no answer");
            }
        }
    }

    /// The owner typed the password at the lock screen.
    pub fn password(&mut self, uid: u32) -> Result<(), No> {
        self.phone_of(uid)?;
        self.count_from_now()
    }

    /// Somebody logged in with the password. Everybody who logs in passes here, the greeter too:
    /// `false` when it was not the owner of the phone.
    pub fn login(&mut self, uid: u32, who: u32) -> Result<bool, No> {
        if !self.is_root(uid) {
            return Err(No::Root);
        }
        if self.owner() != Some(who) {
            return Ok(false);
        }
        self.count_from_now().map(|()| true)
    }

    /// Root alone sets a phone up, after a password (pkexec).
    pub fn may_enrol(&self, uid: u32) -> Result<(), No> {
        if self.is_root(uid) {
            Ok(())
        } else {
            Err(No::Root)
        }
    }

    /// A phone, in place of the one before.
    pub fn enrol(&mut self, uid: u32, mut phone: Phone) -> Result<(), No> {
        self.may_enrol(uid)?;
        phone.since = self.machine.now();
        // a session of root is nothing a phone opens
        if !phone.is_sound() || phone.uid == 0 {
            return Err(No::Unfit);
        }
        self.open = None;
        self.counts.last = None;
        // the counts first: they were made for the phone before
        self.count_from_now()?;
        self.folder.keep_phone(&phone).map_err(|_| No::Broken)?;
        self.tell(&phone, "enrolled");
        self.phone = Some(phone);
        Ok(())
    }

    /// Takes the right away; that never needs a password. `false` when there was none.
    pub fn withdraw(&mut self, uid: u32) -> Result<bool, No> {
        let Some(phone) = self.phone.clone() else {
            return Ok(false);
        };
        if phone.uid != uid && !self.is_root(uid) {
            return Err(No::Off);
        }
        self.phone = None;
        self.open = None;
        self.tell(&phone, "withdrawn");
        self.folder.forget_phone().map_err(|_| No::Broken)?;
        Ok(true)
    }

    fn phone_of(&self, uid: u32) -> Result<&Phone, No> {
        self.phone
            .as_ref()
            .filter(|phone| phone.uid == uid)
            .ok_or(No::Off)
    }

    /// Since the start, and not too long ago.
    fn has_password(&self) -> bool {
        let boot = self.machine.boot();
        let age = self.machine.up().checked_sub(self.counts.password_at);
        !boot.is_empty() && self.counts.boot == boot && age.is_some_and(|age| age < LASTS)
    }

    fn count_rule(&self) -> Result<(), No> {
        if !self.has_password() {
            Err(No::Password)
        } else if self.counts.misses >= TRIES {
            Err(No::Tries)
        } else {
            Ok(())
        }
    }

    fn count_from_now(&mut self) -> Result<(), No> {
        self.counts.boot = self.machine.boot();
        self.counts.password_at = self.machine.up();
        self.counts.misses = 0;
        self.keep()
    }

    fn keep(&self) -> Result<(), No> {
        self.folder.keep_counts(&self.counts).map_err(|e| {
            self.machine.tell(&format!("the counts are not kept: {e}"));
            No::Broken
        })
    }

    fn missed(&self, phone: &Phone, why: &str) {
        self.tell(phone, &format!("not unlocked: {why}"));
        if self.counts.misses >= TRIES {
            self.tell(phone, "closed until the password is typed");
        }
    }

    fn tell(&self, phone: &Phone, what: &str) {
        self.machine.tell(&format!(
            "user {}, {} ({}): {what}",
            phone.uid,
            phone.name,
            phone.short()
        ));
    }
}

#[cfg(test)]
mod tests;
