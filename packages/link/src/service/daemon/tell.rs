//! What the desktop tells the phone on its own: a command that ended, a notification that came
//! while the screen was locked, a login over SSH, and where the distribution's update stands.

use std::sync::Arc;
use std::sync::atomic::Ordering;
use std::time::{Duration, SystemTime};

use link::{Fingerprint, Message, Notice, NoticeKind, Session, UpdateControl};
use serde_json::Value;
use tokio::sync::mpsc;

use super::Daemon;
use crate::{paths, system, update};

/// How often the update is looked at while a phone is connected: while one runs, and otherwise.
const LOOK_RUNNING: Duration = Duration::from_secs(1);
const LOOK_IDLE: Duration = Duration::from_secs(5);
/// A notice is a line or two on a phone, not a log.
const MAX_TITLE: usize = 120;
const MAX_BODY: usize = 600;
/// How long a caller waits to hear that a phone has the notice; the program on the command line
/// waits 5 seconds for its answer.
const PATIENCE: Duration = Duration::from_secs(4);

/// A notice on its way; it goes there whether or not somebody waits for it.
pub(super) struct Told(Option<mpsc::Receiver<()>>);

impl Told {
    /// Whether a phone has it by now. If not, it may still get it later.
    async fn heard(self) -> bool {
        let Some(mut told) = self.0 else {
            return false;
        };
        let heard = tokio::time::timeout(PATIENCE, told.recv()).await;
        heard.is_ok_and(|told| told.is_some())
    }
}

/// Seconds since 1970.
pub(super) fn now() -> u64 {
    let since = SystemTime::now().duration_since(SystemTime::UNIX_EPOCH);
    since.map_or(0, |since| since.as_secs())
}

/// `text` cut to `max` characters, with a mark where it was cut.
fn cut(text: &str, max: usize) -> String {
    let text = text.trim();
    if text.chars().count() <= max {
        return text.to_owned();
    }
    let mut short: String = text.chars().take(max.saturating_sub(1)).collect();
    short.push('\u{2026}');
    short
}

/// 75 as "1 min 15 s", 3700 as "1 h 1 min".
pub(super) fn took(seconds: u64) -> String {
    match seconds {
        0..60 => format!("{seconds} s"),
        60..3600 => format!("{} min {} s", seconds / 60, seconds % 60),
        _ => format!("{} h {} min", seconds / 3600, seconds % 3600 / 60),
    }
}

impl Daemon {
    pub(super) fn sessions(&self, feature: &str) -> Vec<Arc<Session>> {
        self.phones
            .lock()
            .map(|phones| {
                phones
                    .values()
                    .map(|phone| phone.session.clone())
                    .filter(|session| session.peer.supports(feature))
                    .collect()
            })
            .unwrap_or_default()
    }

    /// Tells every paired phone something. What a phone does not get now waits until it is there
    /// again (waiting.rs). A kind the owner switched off in Settings › Phone goes to none.
    pub(super) fn tell(&self, kind: NoticeKind, title: &str, body: &str, source: &str) -> Told {
        let phones: Vec<Fingerprint> = match (self.choices.lock(), self.store.lock()) {
            (Ok(choices), Ok(store)) if choices.allows(kind) => {
                store.devices().iter().map(|d| d.fingerprint).collect()
            }
            _ => Vec::new(),
        };
        let notice = Notice {
            id: self.notices.fetch_add(1, Ordering::Relaxed),
            kind,
            title: cut(title, MAX_TITLE),
            body: cut(body, MAX_BODY),
            source: cut(source, MAX_TITLE),
        };
        let told = self
            .waiting
            .lock()
            .map(|mut waiting| waiting.add(phones, &notice));
        self.noted.send_replace(());
        Told(told.ok())
    }

    /// Hands a phone the notices that wait for it, one after the other, while it is connected.
    pub(super) async fn hand_over(self: Arc<Self>, phone: Fingerprint, session: Arc<Session>) {
        let mut noted = self.noted.subscribe();
        let next = || self.waiting.lock().ok()?.next(&phone);
        loop {
            while let Some(notice) = next() {
                // Warnings came with the monitor: a phone that shows notices but knows no
                // monitor could not read one
                let shows = session.peer.supports(match notice.kind {
                    NoticeKind::Warning => "monitor",
                    _ => "notices",
                });
                let id = notice.id;
                if shows && session.deliver(&Message::Notice(notice)).await.is_err() {
                    return;
                }
                if let Ok(mut waiting) = self.waiting.lock() {
                    waiting.done(&phone, id, shows);
                }
            }
            tokio::select! {
                _ = noted.changed() => {}
                _ = session.closed() => return,
            }
        }
    }

    /// `<id>-link done`: a command that ran for a while has ended. The phone hears of it unless
    /// the owner looks at it: its terminal in front and the screen not locked.
    pub(super) async fn command_ended(&self, params: &Value) -> bool {
        let focused = params["focused"].as_bool().unwrap_or(false);
        if focused && !self.locked.load(Ordering::Relaxed) {
            return false;
        }
        let command = params["command"].as_str().unwrap_or_default();
        let status = params["status"].as_i64().unwrap_or(0);
        let seconds = took(params["seconds"].as_u64().unwrap_or(0));
        let body = match status {
            0 => format!("Done after {seconds}"),
            _ => format!("Failed with exit code {status} after {seconds}"),
        };
        self.tell(NoticeKind::Command, command, &body, &self.hello.name)
            .heard()
            .await
    }

    /// The shell passes on every notification; the phone gets the ones that come while the
    /// screen is locked. What the link shows itself is about the phone and stays here.
    pub(super) async fn desktop_notified(&self, params: &Value) -> bool {
        let app = params["app"].as_str().unwrap_or_default();
        if !self.locked.load(Ordering::Relaxed) || app == system::APP {
            return false;
        }
        let summary = params["summary"].as_str().unwrap_or_default();
        let body = params["body"].as_str().unwrap_or_default();
        if summary.is_empty() && body.is_empty() {
            return false;
        }
        self.tell(NoticeKind::Desktop, summary, body, app)
            .heard()
            .await
    }

    /// `<id>-link ssh-login`, called by sshd when a session opens.
    pub(super) async fn logged_in(&self, params: &Value) -> bool {
        let user = params["user"].as_str().unwrap_or("somebody");
        let host = params["host"].as_str().filter(|h| !h.is_empty());
        let title = format!("SSH login on {}", self.hello.name);
        let body = match host {
            Some(host) => format!("{user} logged in from {host}"),
            None => format!("{user} logged in"),
        };
        self.tell(NoticeKind::Login, &title, &body, host.unwrap_or_default())
            .heard()
            .await
    }

    /// Follows the update of the distribution while a phone that shows it is connected.
    pub(super) async fn follow_update(self: Arc<Self>) {
        let id = paths::id();
        let mut watch = update::Watch::new(update::Sources::of(&id));
        loop {
            if self.sessions("update").is_empty() {
                self.arrived.notified().await;
                continue;
            }
            if let Some(change) = watch.look().await {
                if let Ok(mut update) = self.update.lock() {
                    *update = Some(change.state.clone());
                }
                let message = Message::Update {
                    state: change.state,
                };
                for session in self.sessions("update") {
                    let _ = session.send(&message).await;
                }
                if let Some(update::Ended { version, end }) = change.ended {
                    let title = match (version, end.code) {
                        (None, 0) => "Update finished".to_owned(),
                        (None, _) => "Update failed".to_owned(),
                        (Some(version), 0) => format!("Version {version} runs"),
                        (Some(version), _) => format!("The switch to version {version} failed"),
                    };
                    self.tell(NoticeKind::Update, &title, &end.message, &self.hello.name);
                }
            }
            let pause = if watch.running() {
                LOOK_RUNNING
            } else {
                LOOK_IDLE
            };
            tokio::select! {
                () = tokio::time::sleep(pause) => {}
                // a phone that connects gets what changed while none was there
                () = self.arrived.notified() => {}
            }
        }
    }

    /// The phone starts the update, goes to another installed version or looks for a newer one.
    /// The units of the machine do the work; what stops one from starting goes back as a notice.
    pub(super) async fn update_control(&self, control: UpdateControl) {
        let id = paths::id();
        let (unit, user, what) = match control {
            UpdateControl::Start => (format!("{id}-link-update.service"), false, "The update"),
            UpdateControl::Switch { generation } => (
                format!("{id}-link-generation@{generation}.service"),
                false,
                "The switch to another version",
            ),
            UpdateControl::Look => (format!("{id}-update-check.service"), true, "The check"),
        };
        if let Err(reason) = update::start(&unit, user).await {
            let title = format!("{what} did not start");
            self.tell(NoticeKind::Update, &title, &reason, &self.hello.name);
        }
        self.arrived.notify_one();
    }
}
