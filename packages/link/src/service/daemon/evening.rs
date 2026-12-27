//! The evening's question on its way: collects what the desktop is doing, tells the phones and
//! the shell how the plan stands, and does what the plan says (crate::evening decides).

use std::sync::Arc;

use link::{EVENING, Message, Session};
use serde_json::{Value, json};

use super::Daemon;
use crate::evening::{Act, Facts, Machine};
use crate::{desks, facts, hypr, net, paths, system};

impl Daemon {
    /// Looks again when it is time, somebody comes back or the phone answers.
    pub(super) async fn follow_evening(self: Arc<Self>) {
        loop {
            let now = facts::now();
            let (curious, pause) = match self.evening.lock() {
                Ok(machine) => (machine.curious(&now), machine.pause(&now)),
                Err(_) => return,
            };
            let facts = match curious {
                true => self.facts().await,
                false => Facts::default(),
            };
            // the facts took a moment
            let now = facts::now();
            self.plan(|machine| machine.step(&now, &facts)).await;
            tokio::select! {
                () = tokio::time::sleep(pause) => {}
                () = self.evening_rung.notified() => {}
            }
        }
    }

    /// Lets the machine decide something and does what comes of it.
    async fn plan(&self, decide: impl FnOnce(&mut Machine) -> Vec<Act>) {
        let mut acts = match self.evening.lock() {
            Ok(mut machine) => {
                let acts = decide(&mut machine);
                if let Ok(mut kept) = self.evening_kept.lock()
                    && let Err(e) = kept.save(machine.from(), machine.asked())
                {
                    eprintln!("{e}");
                }
                acts
            }
            Err(_) => return,
        };
        while !acts.is_empty() {
            let mut refused = None;
            for act in acts {
                match act {
                    Act::Tell => self.evening_told().await,
                    Act::HoldList(on) => self.hold_list(on).await,
                    Act::CloseWindows => tokio::task::block_in_place(close_windows),
                    Act::TurnOff => refused = system::power(link::Power::Shutdown).await.err(),
                }
            }
            acts = match (refused, self.evening.lock()) {
                (Some(why), Ok(mut machine)) => machine.refused(&why),
                _ => Vec::new(),
            };
        }
    }

    /// The phones that show the question hear how it stands; never through the queue of the
    /// notices, since a question from yesterday must not arrive tomorrow.
    async fn evening_told(&self) {
        let evening = self.evening.lock().ok().and_then(|machine| machine.told());
        self.events.emit("evening", self.evening_status());
        for session in self.sessions(EVENING) {
            let evening = evening.clone();
            let _ = session.send(&Message::Evening { evening }).await;
        }
    }

    /// A phone that connects hears it too, also that there is nothing (any more).
    pub(super) async fn evening_greet(&self, session: &Session) {
        if session.peer.supports(EVENING) {
            let evening = self.evening.lock().ok().and_then(|machine| machine.told());
            let _ = session.send(&Message::Evening { evening }).await;
        }
    }

    pub(super) async fn evening_answer(&self, id: u64, off: bool, anyway: bool) {
        let facts = self.facts().await;
        let now = facts::now();
        self.plan(|machine| machine.answer(id, off, anyway, &now, &facts))
            .await;
        self.evening_rung.notify_one();
    }

    /// `evening`, `evening.cancel` and `evening.set { hour | off }` of the shell.
    pub(super) async fn evening_call(&self, method: &str, params: &Value) -> Result<Value, String> {
        match method {
            "evening" => {}
            "evening.cancel" => self.plan(Machine::end).await,
            "evening.set" => {
                let hour = params["hour"].as_u64().filter(|hour| *hour < 24);
                let hour = hour.and_then(|hour| u32::try_from(hour).ok());
                if hour.is_none() && params["off"] != true {
                    return Err("which hour, or off?".into());
                }
                self.plan(|machine| machine.set(hour)).await;
                self.evening_rung.notify_one();
            }
            other => return Err(format!("unknown call {other}")),
        }
        Ok(self.evening_status())
    }

    /// The hour (`null` when it never asks), how the plan stands (`null` when there is none), and
    /// the seconds left while it counts.
    fn evening_status(&self) -> Value {
        let machine = self.evening.lock();
        let (from, plan) = machine.map_or((None, None), |m| (m.from(), m.told()));
        let until = plan.as_ref().and_then(|plan| plan.until);
        let left = until.map(|until| until.saturating_sub(facts::now().unix));
        json!({ "from": from, "plan": plan, "left": left })
    }

    async fn facts(&self) -> Facts {
        let id = paths::id();
        let ((backup, backup_end), outside, awake) = tokio::join!(
            facts::backup(&id),
            facts::outside(),
            system::awake(&id, None)
        );
        let media = self.media.lock().ok().and_then(|media| media.clone());
        let phones = self.sessions(EVENING);
        tokio::task::block_in_place(|| Facts {
            unused: self.unused(),
            playing: media.is_some_and(|media| media.playing),
            outside,
            phone: phones.iter().any(|p| net::at_home(&p.address().ip())),
            update: facts::update(&id),
            backup,
            awake,
            terminal: facts::terminal(),
            backup_end,
            windows: facts::windows().into_iter().map(|w| w.app).collect(),
        })
    }

    /// The service that writes down the open apps for the next login rests while the windows
    /// close, or it would write down an empty desktop.
    async fn hold_list(&self, on: bool) {
        let unit = format!("{}-session.service", paths::id());
        let verb = if on { "stop" } else { "start" };
        if let Err(e) = system::change("systemctl", &["--user", verb, &unit]).await {
            eprintln!("{verb} {unit}: {e}");
        }
    }
}

/// Asks every window to close, as its own button does; one with something unsaved stays and asks.
fn close_windows() {
    for window in facts::windows() {
        let close = link::DeskControl::Close {
            window: window.address,
        };
        if let Some(dispatcher) = desks::dispatcher(&close) {
            hypr::dispatch(&dispatcher);
        }
    }
}
