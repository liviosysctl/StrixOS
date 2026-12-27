//! What a phone watches while one of its views is open: how busy the desktop is, the desks with
//! their windows, the macro keys for the window in front. A phone renews what it watches every
//! few seconds; what nobody renews runs out, and what nobody watches is not read. Apart from
//! that, a look at disk and temperature once a minute, for the warnings. While the desktop is locked,
//! the desks and the macro keys are empty and the monitor names no process.

use std::sync::Arc;
use std::time::{Duration, Instant};

use link::{DeskControl, Fingerprint, Macros, Message, NoticeKind, Session, Topic};
use tokio::io::{BufReader, Lines};
use tokio::net::UnixStream;

use super::Daemon;
use crate::evening::Seen;
use crate::input::Action;
use crate::macros::Do;
use crate::monitor::{Sampler, Watchdog};
use crate::{desks, hypr, monitor, paths, system};

/// How long a subscription lasts without being renewed.
const LASTS: Duration = Duration::from_secs(20);
/// Between two looks at how busy the desktop is; the first two come sooner, to have a share.
const SAMPLE: Duration = Duration::from_secs(2);
const FIRST: Duration = Duration::from_millis(600);
/// Between two looks at disk and temperature.
const GUARD: Duration = Duration::from_secs(60);
/// Events of the compositor come in bursts; the desks are read once it was quiet this long,
/// and at the latest after `SETTLED`.
const QUIET: Duration = Duration::from_millis(150);
const SETTLED: Duration = Duration::from_secs(1);
/// Before the next try to reach a compositor that does not answer.
const AGAIN: Duration = Duration::from_secs(2);

type Events = Lines<BufReader<UnixStream>>;

/// The next event, or `None` when the compositor is gone (after a pause, so it is not hammered).
async fn next(events: &mut Option<Events>) -> Option<String> {
    let line = match events {
        Some(lines) => lines.next_line().await.ok().flatten(),
        None => None,
    };
    if line.is_none() {
        tokio::time::sleep(AGAIN).await;
    }
    line
}

/// Lets a burst of events pass.
async fn settle(events: &mut Option<Events>) {
    let Some(lines) = events else { return };
    let until = Instant::now() + SETTLED;
    while Instant::now() < until {
        if !matches!(
            tokio::time::timeout(QUIET, lines.next_line()).await,
            Ok(Ok(Some(_)))
        ) {
            break;
        }
    }
}

impl Daemon {
    /// A phone starts, renews or ends watching a topic.
    pub(super) fn subscribe(&self, fingerprint: Fingerprint, topic: Topic, on: bool) {
        let mut new = false;
        if let Ok(mut phones) = self.phones.lock()
            && let Some(phone) = phones.get_mut(&fingerprint)
        {
            if on {
                let before = phone.watching.insert(topic, Instant::now());
                new = before.is_none_or(|at| at.elapsed() >= LASTS);
            } else {
                phone.watching.remove(&topic);
            }
        }
        // whoever follows the topic wakes up and tells the newcomer everything
        if new {
            match topic {
                Topic::Monitor => self.watched_monitor.notify_one(),
                Topic::Desks | Topic::Macros => self.watched_desks.notify_one(),
            }
        }
    }

    fn watchers(&self, topic: Topic) -> Vec<Arc<Session>> {
        self.phones
            .lock()
            .map(|phones| {
                phones
                    .values()
                    .filter(|phone| {
                        phone
                            .watching
                            .get(&topic)
                            .is_some_and(|at| at.elapsed() < LASTS)
                    })
                    .map(|phone| phone.session.clone())
                    .collect()
            })
            .unwrap_or_default()
    }

    /// Samples the machine every two seconds for the phones that watch.
    pub(super) async fn follow_monitor(self: Arc<Self>) {
        let mut sampler: Option<Sampler> = None;
        loop {
            let watchers = self.watchers(Topic::Monitor);
            if watchers.is_empty() {
                sampler = None;
                self.watched_monitor.notified().await;
                continue;
            }
            if sampler.is_none() {
                // the first look only sets the mark the share of the processor is measured from
                let mut first = Sampler::new();
                tokio::task::block_in_place(|| first.sample());
                sampler = Some(first);
                tokio::time::sleep(FIRST).await;
            }
            let Some(sampler) = sampler.as_mut() else {
                continue;
            };
            let mut stats = tokio::task::block_in_place(|| sampler.sample());
            // how busy it is may be known, what runs on it not
            if self.is_locked() {
                stats.processes.clear();
            }
            let message = Message::Stats { stats };
            for session in watchers {
                let _ = session.send(&message).await;
            }
            tokio::time::sleep(SAMPLE).await;
        }
    }

    /// Follows the compositor for the phones that watch the desks or the macro keys, and tells
    /// them whenever what they see changed.
    pub(super) async fn follow_desks(self: Arc<Self>) {
        loop {
            if self.watchers(Topic::Desks).is_empty() && self.watchers(Topic::Macros).is_empty() {
                self.watched_desks.notified().await;
                continue;
            }
            let mut events = hypr::events().await;
            let (mut told_desks, mut told_macros) = (None, None);
            loop {
                let (desk_watchers, macro_watchers) =
                    (self.watchers(Topic::Desks), self.watchers(Topic::Macros));
                if desk_watchers.is_empty() && macro_watchers.is_empty() {
                    break;
                }
                let locked = self.is_locked();
                if !desk_watchers.is_empty() {
                    let desks = if locked {
                        Vec::new()
                    } else {
                        tokio::task::block_in_place(desks::desks).unwrap_or_default()
                    };
                    if told_desks.as_ref() != Some(&desks) {
                        let message = Message::Desks {
                            desks: desks.clone(),
                        };
                        for session in desk_watchers {
                            let _ = session.send(&message).await;
                        }
                        told_desks = Some(desks);
                    }
                }
                if !macro_watchers.is_empty() {
                    let macros = if locked {
                        Some(Macros::default())
                    } else {
                        let app = tokio::task::block_in_place(desks::front_app);
                        let book = self.macros.lock().ok();
                        book.map(|mut book| book.keys_for(&app))
                    };
                    if let Some(macros) = macros
                        && told_macros.as_ref() != Some(&macros)
                    {
                        let message = Message::Macros {
                            macros: macros.clone(),
                        };
                        for session in macro_watchers {
                            let _ = session.send(&message).await;
                        }
                        told_macros = Some(macros);
                    }
                }
                tokio::select! {
                    event = next(&mut events) => match event {
                        Some(_) => settle(&mut events).await,
                        None => events = hypr::events().await,
                    },
                    // a phone began to watch: it gets everything, changed or not
                    () = self.watched_desks.notified() => (told_desks, told_macros) = (None, None),
                    // subscriptions run out without a word
                    () = tokio::time::sleep(LASTS) => {}
                }
            }
        }
    }

    /// Looks at disk and temperature once a minute while a phone could hear of it.
    pub(super) async fn guard(self: Arc<Self>) {
        let mut watchdog = Watchdog::default();
        loop {
            tokio::time::sleep(GUARD).await;
            if self.sessions("monitor").is_empty() {
                continue;
            }
            for (title, body) in tokio::task::block_in_place(|| watchdog.look()) {
                self.tell(NoticeKind::Warning, &title, &body, &self.hello.name);
            }
        }
    }

    pub(super) fn end_process(&self, pid: u32, started: u64) {
        if !monitor::end(pid, started) {
            eprintln!("process {pid} was not ended: not the owner's, or gone");
        }
    }

    pub(super) fn desk_control(&self, control: &DeskControl) {
        match desks::dispatcher(control) {
            Some(dispatcher) => {
                if !tokio::task::block_in_place(|| hypr::dispatch(&dispatcher)) {
                    eprintln!("the compositor did not take {dispatcher}");
                }
            }
            None => eprintln!("not a window of the compositor: {control:?}"),
        }
    }

    /// Presses a macro key: the phone names it, what it does stands in the file on the desktop.
    pub(super) fn macro_key(&self, id: &str) {
        let action = self.macros.lock().ok().and_then(|mut book| book.action(id));
        match action {
            Some(Do::Stroke { key, modifiers }) => self.input.send(Action::Key { key, modifiers }),
            Some(Do::Run(command_line)) => system::run(&command_line),
            Some(Do::Hypr(dispatcher)) => {
                tokio::task::block_in_place(|| hypr::dispatch(&dispatcher));
            }
            None => eprintln!("no macro key {id}"),
        }
    }

    /// Sets staying awake when the phone says so, and tells every phone how it is; the shell
    /// hears of a change too, for the cup in its bar.
    pub(super) async fn awake(&self, set: Option<bool>) {
        let on = system::awake(&paths::id(), set).await == Seen::Yes;
        if set.is_some() {
            self.events.emit("awake", serde_json::json!({ "on": on }));
        }
        let message = Message::Awake { on: Some(on) };
        for session in self.sessions("power") {
            let _ = session.send(&message).await;
        }
    }
}
