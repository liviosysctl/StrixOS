//! Unlocking with the finger on the phone: the link carries the question of the verifier
//! (packages/unlock, a service of root) to the phone and the signature back. It holds no key and
//! decides nothing that opens the desktop; what it adds is what only it can know: that the phone is
//! at home (crate::net), that the desktop is locked, and that nobody pressed Enter with the phone
//! itself.

use std::sync::Arc;
use std::time::{Duration, Instant};

use data_encoding::BASE64;
use link::unlock::{Challenge, code};
use link::{Fingerprint, Message, Session, UNLOCK, control};
use serde_json::{Value, json};
use tokio::sync::oneshot;

use super::{Daemon, Phone};
use crate::net::{self, Place};
use crate::{paths, system};

/// The phone takes its question away by itself after so many seconds.
const ASKED: u32 = 25;
/// The first time the owner reads first and then touches.
const ENROLS: Duration = Duration::from_secs(90);
/// The desktop is not unlocked for an Enter that may have come from the phone itself.
const QUIET: Duration = Duration::from_secs(3);
/// The verifier answers at once or not at all.
const SOON: Duration = Duration::from_secs(2);
/// A key that was just made is not enrolled yet; so long the phone keeps it.
const NEW: Duration = Duration::from_secs(300);

const SILENT: &str = "The phone did not answer";

#[derive(Default)]
pub(super) struct Unlocks {
    /// What the verifier last said; null without one.
    said: Value,
    open: Option<Open>,
    /// Whose key was just made, and when.
    new: Option<(Fingerprint, Instant)>,
    asked: u64,
}

/// What a phone is asked right now.
struct Open {
    id: u64,
    phone: Fingerprint,
    answer: Option<oneshot::Sender<Result<String, String>>>,
}

/// Why this phone cannot be asked, for Settings and for the lock screen.
#[derive(Clone, Copy)]
struct Not {
    long: &'static str,
    short: &'static str,
}

impl Daemon {
    pub(super) async fn unlock_call(&self, method: &str, params: &Value) -> Result<Value, String> {
        let text = |key: &str| params[key].as_str().unwrap_or_default().to_owned();
        match method {
            "unlock" => {
                self.look_unlock().await;
                Ok(self.unlock_status())
            }
            "unlock.enrol" => {
                let phone = Fingerprint::decode(&text("fingerprint")).ok_or("which device?")?;
                self.enrol(phone).await
            }
            "unlock.cancel" => {
                self.not_enrolled().await;
                Ok(Value::Null)
            }
            "unlock.withdraw" => self.withdraw().await.map(Value::from),
            "unlock.ask" => {
                let phone = Fingerprint::decode(&text("phone")).ok_or(SILENT)?;
                let signature = self.ask_finger(phone, text("text")).await?;
                Ok(json!({ "signature": signature }))
            }
            "unlock.over" => {
                let why = params["why"].as_str();
                self.unlock_over(params["unlocked"] == true, why).await;
                Ok(Value::Null)
            }
            other => Err(format!("unknown call {other}")),
        }
    }

    /// Asks the verifier how it stands; the shell hears when that changed.
    pub(super) async fn look_unlock(&self) {
        let said = verifier("status", Value::Null).await.unwrap_or(Value::Null);
        let changed = self.unlocks.lock().is_ok_and(|mut unlocks| {
            if said["on"] == true {
                unlocks.new = None;
            }
            let before = std::mem::replace(&mut unlocks.said, said);
            before != unlocks.said
        });
        if changed {
            self.emit_status();
        }
    }

    /// For `status`: null without a verifier; whether a phone is set up, since when, when it was
    /// last used, why only the password works now, and whether that phone can be asked right now.
    pub(super) fn unlock_status(&self) -> Value {
        let said = self.unlocks.lock().map(|unlocks| unlocks.said.clone());
        let mut said = said.unwrap_or(Value::Null);
        if said["on"] == true {
            let phone = Fingerprint::decode(said["phone"].as_str().unwrap_or_default());
            let not = phone.and_then(|phone| self.can_ask(phone).err());
            said["why"] = json!(not.map(|not| not.long));
            said["ready"] = json!(phone.is_some() && not.is_none() && said["closed"].is_null());
        }
        said
    }

    /// Why this phone could not be set up now; `None` when it could.
    pub(super) fn unlock_why(live: Option<&Phone>) -> Option<&'static str> {
        Self::askable(live).err().map(|not| not.long)
    }

    fn can_ask(&self, phone: Fingerprint) -> Result<Arc<Session>, Not> {
        let phones = self.phones.lock().ok();
        Self::askable(phones.as_ref().and_then(|phones| phones.get(&phone)))
    }

    fn askable(live: Option<&Phone>) -> Result<Arc<Session>, Not> {
        let Some(session) = live.map(|phone| phone.session.clone()) else {
            return Err(Not {
                long: "The phone is not connected.",
                short: "The phone is not connected",
            });
        };
        if !session.peer.supports(UNLOCK) {
            return Err(Not {
                long: "The app on this phone cannot do it yet.",
                short: SILENT,
            });
        }
        let long = match net::place(&session.address().ip(), &session.peer.addresses) {
            Place::Home => return Ok(session),
            Place::Tailnet => {
                "The phone comes in over Tailscale, so the PC cannot tell that it is at home. \
                 Both have to be in the same network."
            }
            Place::Behind => {
                "Another device stands between the phone and the PC, so the phone may be anywhere."
            }
            Place::Away => "The phone is not in the network at home.",
        };
        let short = "Not at home, use your password";
        Err(Not { long, short })
    }

    /// The question of the lock screen: the text of the verifier goes to the phone it names.
    async fn ask_finger(&self, phone: Fingerprint, text: String) -> Result<String, String> {
        let said = Challenge::parse(&text).ok_or("That is not a question for a phone")?;
        if !said.is_between(&self.fingerprint, &phone) {
            return Err("That is a question for another phone".into());
        }
        if !self.is_locked() {
            return Err("The PC is not locked".into());
        }
        // whoever holds the phone could press Enter from there
        if self.input.quiet_for() < QUIET {
            return Err("Press Enter at the PC, not on the phone".into());
        }
        let session = self.can_ask(phone).map_err(|not| not.short)?;
        let question = |id| Message::UnlockAsk {
            id,
            text,
            seconds: ASKED,
        };
        let patience = Duration::from_secs(ASKED.into());
        let signature = self.put(&session, phone, question, patience).await?;
        // it may have left the house meanwhile
        self.can_ask(phone).map_err(|not| not.short)?;
        Ok(signature)
    }

    /// Puts one question to the phone and waits. The question stays open until `unlock.over` when
    /// an answer came, and is taken away when none did.
    async fn put(
        &self,
        session: &Session,
        phone: Fingerprint,
        question: impl FnOnce(u64) -> Message,
        patience: Duration,
    ) -> Result<String, String> {
        // one at a time: the one before is over
        self.take_away(None, false).await;
        let (answer, answered) = oneshot::channel();
        let id = {
            let mut unlocks = self.unlocks.lock().map_err(|_| SILENT)?;
            unlocks.asked = (unlocks.asked + 1).max(1000 * super::tell::now());
            unlocks.open = Some(Open {
                id: unlocks.asked,
                phone,
                answer: Some(answer),
            });
            unlocks.asked
        };
        let sent = session.send(&question(id)).await.is_ok();
        let answer = match tokio::time::timeout(patience, answered).await {
            Ok(Ok(answer)) if sent => answer,
            _ => Err(SILENT.into()),
        };
        if answer.is_err() {
            self.take_away(Some(id), false).await;
        }
        answer
    }

    /// What the phone said to a question; nothing when it is over, or was put to another phone.
    pub(super) fn finger_said(&self, phone: Fingerprint, id: u64, said: Result<String, String>) {
        let answer = self.unlocks.lock().ok().and_then(|mut unlocks| {
            let open = unlocks.open.as_mut()?;
            (open.id == id && open.phone == phone).then(|| open.answer.take())?
        });
        if let Some(answer) = answer {
            let _ = answer.send(said);
        }
    }

    /// The phone's words for "no", in ours.
    pub(super) fn finger_refused(why: Option<&str>) -> String {
        match why {
            Some("no") => "The phone said no",
            // its fingers changed, so its key is gone
            Some("finger") => "Your password, please",
            _ => SILENT,
        }
        .into()
    }

    /// The phone's question goes (this one, or whichever is open), and whoever waited for the
    /// answer hears that there is none.
    async fn take_away(&self, id: Option<u64>, unlocked: bool) -> Option<Fingerprint> {
        let open = {
            let mut unlocks = self.unlocks.lock().ok()?;
            unlocks
                .open
                .take_if(|open| id.is_none_or(|id| id == open.id))?
        };
        let phones = self.phones.lock().ok();
        let session = phones.and_then(|phones| Some(phones.get(&open.phone)?.session.clone()));
        if let Some(session) = session {
            let done = Message::UnlockDone {
                id: open.id,
                unlocked,
            };
            let _ = session.send(&done).await;
        }
        Some(open.phone)
    }

    /// `unlock.over { unlocked, why }` of the PAM service, which knows how it ended, or of the lock
    /// screen, where the password was faster.
    async fn unlock_over(&self, unlocked: bool, why: Option<&str>) {
        let phone = self.take_away(None, unlocked).await;
        let over = json!({ "unlocked": unlocked, "why": why });
        self.events.emit("unlock.over", over);
        self.look_unlock().await;
        if unlocked && phone.is_some() {
            let name = self.unlock_status()["name"].clone();
            let name = name.as_str().unwrap_or("Your phone").to_owned();
            let body = format!("{name} opened the lock screen.");
            system::notify("Unlocked with the phone", &body, "phone", &[], |_| {});
        }
    }

    /// Lets the phone make its key. The desktop shows the same six digits as the phone; after a
    /// yes the shell hands the key to the verifier, through the password window.
    async fn enrol(&self, phone: Fingerprint) -> Result<Value, String> {
        if self.is_locked() {
            return Err("The PC is locked.".into());
        }
        let session = self.can_ask(phone).map_err(|not| not.long)?;
        let question = |id| Message::UnlockEnrol { id };
        let key = self.put(&session, phone, question, ENROLS).await?;
        let bytes = BASE64.decode(key.as_bytes());
        let bytes = bytes.map_err(|_| "The phone sent no key.")?;
        if let Ok(mut unlocks) = self.unlocks.lock() {
            unlocks.open = None;
            unlocks.new = Some((phone, Instant::now()));
        }
        Ok(json!({
            "code": code(&bytes),
            "phone": {
                "name": session.peer.name,
                "phone": phone.encode(),
                "pc": self.fingerprint.encode(),
                "key": key,
            },
        }))
    }

    /// The set-up was given up: the question goes, and a key that was made already is deleted.
    async fn not_enrolled(&self) {
        self.take_away(None, false).await;
        let new = self.unlocks.lock().ok().and_then(|mut u| u.new.take());
        if let Some((phone, _)) = new {
            self.forget_key(phone).await;
        }
    }

    async fn withdraw(&self) -> Result<bool, String> {
        self.look_unlock().await;
        let phone = self.enrolled();
        let gone = verifier("withdraw", Value::Null).await?;
        if let Some(phone) = phone {
            self.forget_key(phone).await;
        }
        self.look_unlock().await;
        Ok(gone == true)
    }

    /// A phone that is not paired any more, or withdrew by itself, unlocks nothing.
    pub(super) async fn unlock_forgotten(&self, phone: Fingerprint) {
        self.look_unlock().await;
        if self.enrolled() == Some(phone)
            && let Err(e) = self.withdraw().await
        {
            eprintln!("the phone may still unlock: {e}");
        }
    }

    /// A phone that connects and is not the one that may unlock deletes what it may still have:
    /// the right was taken away while it was not there.
    pub(super) async fn unlock_greet(&self, session: &Session, phone: Fingerprint) {
        if !session.peer.supports(UNLOCK) {
            return;
        }
        self.look_unlock().await;
        let knows = self.unlocks.lock().is_ok_and(|unlocks| {
            let making = unlocks
                .new
                .is_some_and(|(of, at)| of == phone && at.elapsed() < NEW);
            unlocks.said["on"].is_boolean() && !making
        });
        if knows && self.enrolled() != Some(phone) {
            let _ = session.send(&Message::UnlockForget).await;
        }
    }

    /// A phone that left answers nothing more.
    pub(super) fn unlock_gone(&self, phone: Fingerprint) {
        if let Ok(mut unlocks) = self.unlocks.lock()
            && let Some(open) = &mut unlocks.open
            && open.phone == phone
        {
            open.answer = None;
        }
    }

    fn enrolled(&self) -> Option<Fingerprint> {
        let said = self.unlock_status();
        Fingerprint::decode(said["phone"].as_str()?)
    }

    async fn forget_key(&self, phone: Fingerprint) {
        let phones = self.phones.lock().ok();
        let session = phones.and_then(|phones| Some(phones.get(&phone)?.session.clone()));
        if let Some(session) = session
            && session.peer.supports(UNLOCK)
        {
            let _ = session.send(&Message::UnlockForget).await;
        }
    }
}

/// One call to the service of root.
async fn verifier(method: &'static str, params: Value) -> Result<Value, String> {
    let asked =
        tokio::task::spawn_blocking(move || control::ask(&paths::unlock(), method, params, SOON));
    asked.await.map_err(|e| e.to_string())?
}
