//! The evening's question on its way: collects what the desktop is doing, tells the phones and
//! the shell how the plan stands, and does what the plan says (crate::evening decides).

use std::sync::{Arc, MutexGuard};
use std::time::Duration;

use link::{EVENING, Message, Session};
use serde_json::{Value, json};

use super::Daemon;
use crate::evening::{Act, Facts, Machine, Open, Seen, USED};
use crate::terminals::{Found, Terminals};
use crate::{desks, facts, hypr, media, paths, system};

/// A phone that does not take a message holds nothing up.
const TELLING: Duration = Duration::from_secs(2);

impl Daemon {
    /// Looks again when it is time, somebody comes back or the phone answers.
    pub(super) async fn follow_evening(self: Arc<Self>) {
        let mut unseen = None;
        loop {
            let now = facts::now();
            let (curious, soon, pause) = match self.evening.lock() {
                Ok(machine) => (
                    machine.curious(&now),
                    machine.soon(&now),
                    machine.pause(&now),
                ),
                Err(_) => return,
            };
            let facts = match curious {
                true => self.facts().await,
                false => Facts::default(),
            };
            if soon && !curious {
                tokio::task::block_in_place(|| self.in_terminals());
            }
            // why it asks nothing tonight, for whoever looks into the journal
            let now_unseen = facts.unseen().filter(|_| curious);
            if let Some((_, text)) = now_unseen.filter(|_| now_unseen != unseen) {
                eprintln!("the evening: {text}");
            }
            unseen = now_unseen;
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
                    Act::List => self.settle_list().await,
                    Act::CloseWindows => tokio::task::block_in_place(|| self.close_windows()),
                    Act::TurnOff if !self.wants(act) => {}
                    Act::TurnOff if self.is_back() => refused = Some(USED.to_owned()),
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
            let message = Message::Evening {
                evening: evening.clone(),
            };
            let _ = tokio::time::timeout(TELLING, session.send(&message)).await;
        }
    }

    /// Whether the plan still wants what it decided.
    fn wants(&self, act: Act) -> bool {
        self.evening.lock().is_ok_and(|machine| machine.wants(act))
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
        let ((backup, backup_end), outside, awake, plays, unused) = tokio::join!(
            facts::backup(&id),
            facts::outside(),
            system::awake(&id, None),
            media::plays(),
            self.unused(),
        );
        // also from far away: it only turns off, and whoever is here comes first
        let phone = !self.sessions(EVENING).is_empty();
        tokio::task::block_in_place(|| {
            let windows = facts::windows();
            let film = windows
                .as_ref()
                .is_some_and(|open| open.iter().any(|window| window.film));
            let terminals = self.in_terminals();
            Facts {
                unused,
                playing: plays.or(film.into()),
                outside,
                phone,
                update: facts::update(&id),
                backup,
                awake,
                terminal: terminals.works,
                editor: terminals.editor,
                open: terminals.open,
                backup_end,
                windows: windows.map(|open| open.into_iter().map(|w| w.app).collect()),
            }
        })
    }

    fn in_terminals(&self) -> Found {
        let nothing = Found {
            works: Seen::Unknown,
            editor: false,
            open: Open::default(),
        };
        let look = |mut t: MutexGuard<Terminals>| t.look(facts::awake_for(), facts::clock());
        self.terminals.lock().map_or(nothing, look)
    }

    /// The service that writes down the open apps for the next login rests while the windows
    /// close, or it would write down an empty desktop. It takes its time, and a cancel may come
    /// meanwhile: one after the other makes it so as the plan wants it by then.
    async fn settle_list(&self) {
        let mut rests = self.list_rests.lock().await;
        let held = self.evening.lock().is_ok_and(|machine| machine.held());
        if held == *rests {
            return;
        }
        let unit = format!("{}-session.service", paths::id());
        let verb = if held { "stop" } else { "start" };
        if let Err(e) = system::change("systemctl", &["--user", verb, &unit]).await {
            eprintln!("{verb} {unit}: {e}");
        }
        *rests = held;
    }

    /// Asks every window to close, as its own button does; one with something unsaved stays and
    /// asks. Who cancels waits for the one that is asked right now, and no other is asked then.
    fn close_windows(&self) {
        for window in facts::windows().unwrap_or_default() {
            let close = link::DeskControl::Close {
                window: window.address,
            };
            let Ok(machine) = self.evening.lock() else {
                return;
            };
            if !machine.wants(Act::CloseWindows) {
                return;
            }
            if let Some(dispatcher) = desks::dispatcher(&close) {
                hypr::dispatch(&dispatcher);
            }
        }
    }
}
