//! What the desktop tells the phone on its own: a command that ended, a notification that came
//! while the screen was locked, a login over SSH, and where the distribution's update stands.

use std::sync::Arc;
use std::sync::atomic::Ordering;
use std::time::Duration;

use link::{Message, Notice, NoticeKind, Session, UpdateControl};
use serde_json::Value;

use super::Daemon;
use crate::{paths, system, update};

/// How often the update is looked at while a phone is connected: while one runs, and otherwise.
const LOOK_RUNNING: Duration = Duration::from_secs(1);
const LOOK_IDLE: Duration = Duration::from_secs(5);
/// A notice is a line or two on a phone, not a log.
const MAX_TITLE: usize = 120;
const MAX_BODY: usize = 600;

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
fn took(seconds: u64) -> String {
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

    /// Sends a notice to every phone that shows its kind; whether there was one. Warnings came
    /// with the monitor: a phone that shows notices but knows no monitor could not read one. A
    /// kind the owner switched off in Settings › Phone goes to none.
    pub(super) async fn tell(
        &self,
        kind: NoticeKind,
        title: &str,
        body: &str,
        source: &str,
    ) -> bool {
        if !self.choices.lock().is_ok_and(|c| c.allows(kind)) {
            return false;
        }
        let sessions = self.sessions(match kind {
            NoticeKind::Warning => "monitor",
            _ => "notices",
        });
        let notice = Notice {
            id: self.notices.fetch_add(1, Ordering::Relaxed),
            kind,
            title: cut(title, MAX_TITLE),
            body: cut(body, MAX_BODY),
            source: cut(source, MAX_TITLE),
        };
        let message = Message::Notice(notice);
        for session in &sessions {
            let _ = session.send(&message).await;
        }
        !sessions.is_empty()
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
        self.tell(NoticeKind::Desktop, summary, body, app).await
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
                    self.tell(NoticeKind::Update, &title, &end.message, &self.hello.name)
                        .await;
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
            self.tell(NoticeKind::Update, &title, &reason, &self.hello.name)
                .await;
        }
        self.arrived.notify_one();
    }
}
