//! The locked desktop: whether it is, and what a phone hears when it asks for something that has
//! to wait (crate::locked says which).

use std::sync::atomic::Ordering;
use std::time::{Duration, Instant};

use link::{Fingerprint, Message, Notice, NoticeKind, Session};
use serde_json::Value;

use super::Daemon;
use crate::locked::{self, Verdict};
use crate::{hypr, system};

/// The phone is told that something has to wait at most this often: a view may ask again by itself.
const AGAIN: Duration = Duration::from_secs(4);
/// The same for a phone that can only show it as a notification.
const AGAIN_NOTICE: Duration = Duration::from_secs(30);

/// What the shell says about the person at the desktop.
#[derive(Default)]
pub(super) struct Presence {
    /// The lock screen is up; `None` until the shell said anything.
    locked: Option<bool>,
    /// Seconds without a key and a pointer: 0, 300 or 1800.
    unused: u32,
    /// It was asked to say it again.
    asked: bool,
}

/// The shell answers at once; one that hangs does not.
const SOON: Duration = Duration::from_secs(2);

impl Daemon {
    /// The lock screen is up. The shell tells when it changes, the compositor is asked each time:
    /// it holds the lock also when the shell fell over behind it.
    pub(super) fn is_locked(&self) -> bool {
        let told = self.presence.lock().ok().and_then(|p| p.locked);
        // the compositor needs not be asked when the shell says so already
        let seen = match told {
            Some(true) => None,
            _ => tokio::task::block_in_place(|| hypr::json("locked")?["locked"].as_bool()),
        };
        locked::is_locked(told, seen)
    }

    /// Seconds without a key and a pointer, as the shell says right now: what it said before is
    /// worth nothing once it fell over or hangs, since nobody would tell when somebody comes back.
    pub(super) async fn unused(&self) -> Option<u32> {
        if !self.events.heard() {
            return None;
        }
        let mut told = std::pin::pin!(self.present.notified());
        told.as_mut().enable();
        self.presence.lock().ok()?.asked = true;
        self.events.emit("presence", Value::Null);
        tokio::time::timeout(SOON, told).await.ok()?;
        self.presence.lock().ok().map(|presence| presence.unused)
    }

    /// Somebody touched a key or the pointer since the last look.
    pub(super) fn is_back(&self) -> bool {
        self.presence
            .lock()
            .map_or(true, |presence| presence.unused == 0)
    }

    /// `presence { locked, unused }` of the shell. It comes without waiting for an answer, so it is
    /// done at once.
    pub(super) fn presence(&self, params: &Value) {
        let locked = params["locked"].as_bool().unwrap_or(false);
        let unused = params["unused"].as_u64().unwrap_or(0);
        let unused = u32::try_from(unused).unwrap_or(0);
        let (before, news) = match self.presence.lock() {
            Ok(mut presence) => {
                let asked = std::mem::take(&mut presence.asked);
                let same = std::mem::replace(&mut presence.unused, unused) == unused;
                let before = presence.locked.replace(locked);
                (before, !asked || !same || before != Some(locked))
            }
            Err(_) => return,
        };
        self.present.notify_waiters();
        // whoever comes back stops the countdown at once; the answer to a look needs no other look
        if news {
            self.evening_rung.notify_one();
        }
        if before == Some(locked) {
            return;
        }
        let sessions = self.sessions("locked");
        tokio::spawn(async move {
            for session in sessions {
                let _ = session.send(&Message::Locked { on: locked }).await;
            }
        });
        // the desks and the macro keys go from the phone's views, or come back
        self.watched_desks.notify_one();
    }

    /// Whether a message of the phone is done now. If not, the phone hears why, and a view that
    /// waits for an answer gets an empty one.
    pub(super) async fn may(
        &self,
        session: &Session,
        phone: Fingerprint,
        message: &Message,
    ) -> bool {
        // most messages ask for nothing: the compositor needs not be asked for them
        let verdict = locked::judge(message);
        if verdict == Verdict::Do || !self.is_locked() {
            return true;
        }
        let empty = match message {
            Message::Find { id, .. } => Some(Message::Found {
                id: *id,
                files: Vec::new(),
            }),
            Message::ClipsAsk => Some(Message::Clips { clips: Vec::new() }),
            _ => None,
        };
        if let Some(empty) = empty {
            let _ = session.send(&empty).await;
        }
        match verdict {
            Verdict::Do => {}
            Verdict::No(why) => self.not_done(session, phone, why).await,
            Verdict::Keep { text, what } => self.keep(session, phone, &text, what).await,
        }
        false
    }

    /// Something the phone sent for right now waits in the inbox until somebody is there.
    pub(super) async fn keep(&self, session: &Session, phone: Fingerprint, text: &str, what: &str) {
        if text.trim().is_empty() {
            return;
        }
        let number = self.transfers.fetch_add(1, Ordering::Relaxed);
        let origin = format!("{}:locked-{}-{number}", phone.encode(), super::tell::now());
        let new = self
            .inbox
            .lock()
            .is_ok_and(|mut inbox| inbox.add_note(&origin, &session.peer.name, text));
        if new {
            self.inbox_changed();
        }
        let why = format!("The PC is locked. {what} waits in its inbox.");
        self.not_done(session, phone, &why).await;
    }

    /// Tells the phone why something was not done. An older app knows no such message: it gets a
    /// notice, which it shows, not through the queue of the notices, because it is about now.
    pub(super) async fn not_done(&self, session: &Session, phone: Fingerprint, why: &str) {
        let knows = session.peer.supports("locked");
        let pause = if knows { AGAIN } else { AGAIN_NOTICE };
        {
            let Ok(mut phones) = self.phones.lock() else {
                return;
            };
            let Some(live) = phones.get_mut(&phone) else {
                return;
            };
            if let Some((said, at)) = &live.refused
                && said == why
                && at.elapsed() < pause
            {
                return;
            }
            live.refused = Some((why.to_owned(), Instant::now()));
        }
        let message = if knows {
            Message::NotDone { why: why.into() }
        } else if session.peer.supports("notices") {
            let (title, body) = why.split_once(". ").unwrap_or((why, ""));
            Message::Notice(Notice {
                id: self.notices.fetch_add(1, Ordering::Relaxed),
                kind: NoticeKind::Desktop,
                title: title.into(),
                body: body.into(),
                source: system::APP.into(),
            })
        } else {
            return;
        };
        let _ = session.send(&message).await;
    }
}
