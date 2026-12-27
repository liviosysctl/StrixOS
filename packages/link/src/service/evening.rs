//! "The PC is still on": the question late in the evening and the plan after a yes, as a machine
//! without a clock, processes or network. `daemon/evening.rs` collects what it looks at and does
//! what it says.
//!
//!   rests -> asks -> waits -> counts -> closes -> off
//!                      any of them -> stays, with the reason
//!
//! What it does not know keeps the desktop on: it asks nothing, waits, and in the end stays.
//!
//! It lives in memory: when the link starts anew the plan is gone and the desktop stays on. Only
//! the hour and that this evening was asked already are kept (kept.rs).

pub mod kept;
#[cfg(test)]
mod tests;

use std::collections::BTreeSet;
use std::time::Duration;

use link::{BackupEnd, Evening, EveningState, Why};

use crate::terminals;

/// Nobody at the desktop for this long, then it asks.
const UNUSED_TO_ASK: u32 = 1800;
/// Nobody at the desktop for this long, then it may turn off.
const UNUSED_TO_END: u32 = 300;
/// It asks until three in the morning, in minutes of the day.
const UNTIL: u32 = 3 * 60;
const NOON: u32 = 12 * 60;
/// A yes waits this long for what runs, in seconds.
const PATIENCE: u64 = 3 * 3600;
/// The last minute, in which any key stops it.
const COUNTDOWN: u64 = 60;
/// How long the windows have to close.
const CLOSING: u64 = 20;
/// Still there this long after it was turned off: something held it.
const GOING: u64 = 120;
/// It begins to look into the terminals so many minutes before it asks: whether a program there
/// rests shows only after a while.
const EARLY: u32 = terminals::REST / 60 + 5;
/// A look that comes this much later: the desktop slept in between, and was woken for a reason.
const SLEPT: u64 = 600;

pub const USED: &str = "Somebody is using it.";
const PLAYING: &str = "Something is playing on it.";
const OUTSIDE: &str = "Somebody is logged in from outside.";
/// The phone adds that this would be lost.
const EDITOR: &str = "An editor is open in a terminal, maybe with unsaved text.";

/// A moment as the desktop's clock shows it.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Moment {
    /// Seconds since 1970.
    pub unix: u64,
    /// The minute of the day here.
    pub minute: u32,
    /// The number of the day here.
    pub day: i64,
    /// How far the clock here is ahead of UTC, in seconds.
    offset: i64,
}

impl Moment {
    /// Seconds since 1970 where the clock is `offset` seconds ahead of UTC.
    pub fn new(unix: u64, offset: i64) -> Self {
        let here = i64::try_from(unix).unwrap_or_default() + offset;
        Self {
            unix,
            minute: u32::try_from(here.rem_euclid(86400) / 60).unwrap_or_default(),
            day: here.div_euclid(86400),
            offset,
        }
    }

    /// The evening it belongs to, which lasts from noon to noon.
    fn evening(&self) -> i64 {
        if self.minute < NOON {
            self.day - 1
        } else {
            self.day
        }
    }
}

/// What a look at the desktop found. Where it could not look, that is neither a yes nor a no.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub enum Seen {
    Yes,
    No,
    #[default]
    Unknown,
}

impl Seen {
    /// The same asked in two places: one yes is enough, a no needs both.
    pub fn or(self, other: Self) -> Self {
        match (self, other) {
            (Self::Yes, _) | (_, Self::Yes) => Self::Yes,
            (Self::No, Self::No) => Self::No,
            _ => Self::Unknown,
        }
    }
}

impl From<bool> for Seen {
    fn from(yes: bool) -> Self {
        if yes { Self::Yes } else { Self::No }
    }
}

/// What is open in the terminals and may be at work where nobody sees it. It keeps nothing on, so
/// every question names it.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Open {
    /// The other ends of the connections, as far as they are known.
    pub hosts: BTreeSet<String>,
    /// Programs whose use is told to nobody but their owner: whether that is root.
    pub closed: BTreeSet<bool>,
}

impl Open {
    fn add(&mut self, other: &Self) {
        self.hosts.extend(other.hosts.iter().cloned());
        self.closed.extend(&other.closed);
    }

    /// "Connected to hv01 and hv02 in terminals.": always in the same order.
    fn connected(&self) -> Option<String> {
        let hosts: Vec<&str> = self.hosts.iter().map(String::as_str).collect();
        let (last, others) = hosts.split_last()?;
        Some(if others.is_empty() {
            format!("Connected to {last} in a terminal.")
        } else {
            format!(
                "Connected to {} and {last} in terminals.",
                others.join(", ")
            )
        })
    }

    fn sentences(&self) -> Vec<String> {
        let closed = self.closed.iter().map(|is_root| {
            let of_root = if *is_root { " of root" } else { "" };
            format!("A program{of_root} is open in a terminal, it cannot be read.")
        });
        self.connected().into_iter().chain(closed).collect()
    }
}

/// What the desktop is doing, all of it looked at right now. By default nothing is known.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Facts {
    /// Seconds without a key and a pointer, in steps: 0, 300, 1800.
    pub unused: Option<u32>,
    pub playing: Seen,
    /// Somebody is logged in over the network.
    pub outside: Seen,
    /// A phone that shows the question is connected.
    pub phone: bool,
    pub update: Seen,
    pub backup: Seen,
    pub awake: Seen,
    /// A program works in a terminal.
    pub terminal: Seen,
    /// An editor is open in one.
    pub editor: bool,
    pub open: Open,
    /// How the last backup ended.
    pub backup_end: Option<BackupEnd>,
    /// The apps that have a window open.
    pub windows: Option<Vec<String>>,
}

/// What it is still on for, for the phone, and the same as a sentence.
type Reason = (Why, &'static str);

impl Facts {
    /// What it is still on for, the first that fits, and the text of the question.
    fn why(&self) -> (Why, String) {
        let why = match self {
            Self {
                update: Seen::Yes, ..
            } => Why::Update,
            Self {
                backup: Seen::Yes, ..
            } => Why::Backup,
            Self {
                awake: Seen::Yes, ..
            } => Why::Awake,
            // nothing to wait for: it does not close by itself
            Self { editor: true, .. } => return (Why::Nothing, self.asks(EDITOR)),
            Self {
                terminal: Seen::Yes,
                ..
            } => Why::Terminal,
            Self { open, .. } if *open != Open::default() => {
                return (Why::Nothing, open.sentences().join(" "));
            }
            _ => Why::Nothing,
        };
        (why, self.asks(sentence(why)))
    }

    /// The text of a question.
    fn asks(&self, text: &str) -> String {
        let open = self.open.sentences();
        let texts = std::iter::once(text.to_owned()).chain(open);
        texts.collect::<Vec<_>>().join(" ")
    }

    /// What could not be looked at, the first of it.
    pub fn unseen(&self) -> Option<Reason> {
        let known = |known: bool| if known { Seen::No } else { Seen::Unknown };
        let looks = [
            (
                self.update,
                Why::Update,
                "It cannot see whether an update is running.",
            ),
            (
                self.backup,
                Why::Backup,
                "It cannot see whether its backup is running.",
            ),
            (
                self.terminal,
                Why::Terminal,
                "It cannot see whether a program in a terminal is at work.",
            ),
            (
                self.awake,
                Why::Awake,
                "It cannot see whether it was told to stay awake.",
            ),
            (
                known(self.unused.is_some()),
                Why::Nothing,
                "It cannot see whether somebody is using it.",
            ),
            (
                self.playing,
                Why::Nothing,
                "It cannot see whether something is playing.",
            ),
            (
                self.outside,
                Why::Nothing,
                "It cannot see whether somebody is logged in from outside.",
            ),
            (
                known(self.windows.is_some()),
                Why::Nothing,
                "It cannot see which windows are open.",
            ),
        ];
        looks
            .into_iter()
            .find(|(seen, ..)| *seen == Seen::Unknown)
            .map(|(_, why, text)| (why, text))
    }

    /// Somebody is there, as far as one can see.
    fn used(&self) -> Option<&'static str> {
        if self.unused.is_some_and(|unused| unused < UNUSED_TO_END) {
            Some(USED)
        } else {
            (self.playing == Seen::Yes).then_some(PLAYING)
        }
    }
}

fn sentence(why: Why) -> &'static str {
    match why {
        Why::Update => "An update is running.",
        Why::Backup => "Its backup is running.",
        Why::Awake => "It was told to stay awake.",
        Why::Terminal => "A program is still running in a terminal.",
        // it knows of no download in a browser or a game store
        Why::Nothing => "It sees nothing running, but it cannot see downloads.",
    }
}

/// What is to be done now.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Act {
    /// The phones and the shell hear how it stands.
    Tell,
    /// The list of open apps for tomorrow is kept as it is, or followed again: [`Machine::held`].
    List,
    /// The windows are asked to close, each only as long as [`Machine::wants`] it.
    CloseWindows,
    /// The same holds for this.
    TurnOff,
}

#[derive(Debug, Clone, PartialEq, Eq)]
enum Plan {
    Rests,
    Asks,
    Waits,
    Counts {
        until: u64,
    },
    /// `until` stands once the windows were asked, on a look of its own.
    Closes {
        until: Option<u64>,
    },
    Stays {
        text: String,
        anyway: bool,
    },
    Off {
        since: u64,
    },
}

/// What stands in the way of turning off.
enum Hindrance {
    Wait(Reason),
    Stay { text: String, anyway: bool },
}

pub struct Machine {
    /// The hour it asks from; `None` when it never asks.
    from: Option<u32>,
    /// The evening it asked last.
    asked: Option<i64>,
    plan: Plan,
    /// The question, and what the desktop was on for.
    id: u64,
    why: (Why, String),
    /// What it has named: a short `ssh` that comes and goes must not change a question that stands,
    /// since a yes only counts for the words it was given to.
    named: Open,
    /// When the yes came.
    yes: u64,
    /// It waited for a backup, so the phone hears how that ended.
    backup: bool,
    ended: Option<BackupEnd>,
    /// The phone said that what is in the terminals may be lost.
    anyway: bool,
    /// The list of open apps is held.
    held: bool,
    looked: u64,
}

impl Machine {
    pub fn new(from: Option<u32>, asked: Option<i64>) -> Self {
        Self {
            from,
            asked,
            plan: Plan::Rests,
            id: 0,
            why: (Why::Nothing, String::new()),
            named: Open::default(),
            yes: 0,
            backup: false,
            ended: None,
            anyway: false,
            held: false,
            looked: 0,
        }
    }

    pub fn from(&self) -> Option<u32> {
        self.from
    }

    pub fn asked(&self) -> Option<i64> {
        self.asked
    }

    /// The list of open apps is to stay as it is.
    pub fn held(&self) -> bool {
        self.held
    }

    /// Whether what was decided still stands: somebody may have cancelled meanwhile.
    pub fn wants(&self, act: Act) -> bool {
        match act {
            Act::CloseWindows => matches!(self.plan, Plan::Closes { .. }),
            Act::TurnOff => matches!(self.plan, Plan::Off { .. }),
            Act::Tell | Act::List => true,
        }
    }

    /// The hour it asks from, or never; what is planned ends with "never".
    pub fn set(&mut self, from: Option<u32>) -> Vec<Act> {
        self.from = from;
        if from.is_none() {
            self.end()
        } else {
            Vec::new()
        }
    }

    /// How long until the next look; `None` while there is nothing to look at.
    pub fn pause(&self, now: &Moment) -> Duration {
        Duration::from_secs(match self.plan {
            Plan::Rests | Plan::Stays { .. } => 60 - now.unix % 60,
            Plan::Asks | Plan::Waits | Plan::Off { .. } => 5,
            Plan::Counts { until } => until.saturating_sub(now.unix).clamp(1, 5),
            Plan::Closes { .. } => 1,
        })
    }

    /// Whether the next step looks at the facts: most of the day it needs none.
    pub fn curious(&self, now: &Moment) -> bool {
        match self.plan {
            Plan::Rests => self.late(now) && self.asked != Some(now.evening()),
            Plan::Stays { .. } | Plan::Off { .. } => false,
            _ => true,
        }
    }

    /// Whether to look into the terminals already, though nothing else matters yet.
    pub fn soon(&self, now: &Moment) -> bool {
        let then = Moment::new(now.unix + u64::from(EARLY) * 60, now.offset);
        self.plan == Plan::Rests && self.asked != Some(then.evening()) && self.late(&then)
    }

    fn late(&self, now: &Moment) -> bool {
        let Some(from) = self.from.map(|hour| hour * 60) else {
            return false;
        };
        if from < UNTIL {
            (from..UNTIL).contains(&now.minute)
        } else {
            now.minute >= from || now.minute < UNTIL
        }
    }

    /// What stands now, for the phone and the shell; `None` when nothing does.
    pub fn told(&self) -> Option<Evening> {
        let (state, text) = match &self.plan {
            Plan::Rests => return None,
            Plan::Asks => (EveningState::Asks, self.why.1.as_str()),
            Plan::Waits => (EveningState::Waits, self.why.1.as_str()),
            Plan::Counts { .. } => (EveningState::Counts, "It turns off in a minute."),
            Plan::Closes { .. } => (EveningState::Closes, "Its windows are closing."),
            Plan::Stays { text, .. } => (EveningState::Stays, text.as_str()),
            Plan::Off { .. } => (
                EveningState::Off,
                match self.ended {
                    Some(BackupEnd::Done) => "The backup finished before.",
                    Some(BackupEnd::Failed) => "The backup did not work. It tries again tomorrow.",
                    Some(BackupEnd::Unfinished) => {
                        "The backup is not finished. It goes on tomorrow."
                    }
                    None => "",
                },
            ),
        };
        let until = match self.plan {
            Plan::Counts { until } => Some(until),
            _ => None,
        };
        let off = matches!(self.plan, Plan::Off { .. });
        Some(Evening {
            id: self.id,
            state,
            why: self.why.0,
            text: text.to_owned(),
            until,
            backup: self.ended.filter(|_| off),
            anyway: matches!(self.plan, Plan::Stays { anyway: true, .. }),
        })
    }

    /// A look at the desktop.
    pub fn step(&mut self, now: &Moment, facts: &Facts) -> Vec<Act> {
        let old = self.is_old(now);
        self.looked = now.unix;
        let over = self.asked != Some(now.evening());
        match self.plan.clone() {
            Plan::Rests => self.ask(now, facts),
            Plan::Stays { .. } if over => self.end(),
            Plan::Stays { text, anyway: true } if old => self.stays(&text, false),
            Plan::Stays { .. } => Vec::new(),
            Plan::Off { since } if now.unix >= since + GOING => {
                self.stays("It did not turn off.", false)
            }
            Plan::Off { .. } => Vec::new(),
            _ if old => self.end(),
            Plan::Asks if !self.late(now) => self.end(),
            Plan::Asks if facts.unused.is_some_and(|unused| unused < UNUSED_TO_ASK) => self.end(),
            // the question stands as it was put until it knows better
            Plan::Asks if facts.unseen().is_some() => Vec::new(),
            Plan::Asks => {
                self.named.add(&facts.open);
                let facts = Facts {
                    open: self.named.clone(),
                    ..facts.clone()
                };
                self.because(facts.why())
            }
            Plan::Waits => match self.hindrance(now, facts) {
                Some(Hindrance::Wait((why, text))) => self.because((why, text.to_owned())),
                Some(Hindrance::Stay { text, anyway }) => self.stays(&text, anyway),
                None => self.count(now),
            },
            Plan::Counts { until } => match self.last_look(now, facts) {
                Some(acts) => acts,
                None if now.unix < until => Vec::new(),
                None => {
                    self.plan = Plan::Closes { until: None };
                    self.held = true;
                    vec![Act::Tell, Act::List]
                }
            },
            Plan::Closes { until } => match self.last_look(now, facts) {
                Some(acts) => acts,
                None => self.close(now, until, facts),
            },
        }
    }

    /// A question and its yes hold for their evening, and not for the morning after a sleep.
    fn is_old(&self, now: &Moment) -> bool {
        let slept = self.looked > 0 && now.unix.saturating_sub(self.looked) > SLEPT;
        slept || self.asked != Some(now.evening())
    }

    /// Nothing speaks against it: the windows go, then the desktop.
    fn close(&mut self, now: &Moment, until: Option<u64>, facts: &Facts) -> Vec<Act> {
        let open = facts.windows.as_deref().map(<[String]>::first);
        match (open, until) {
            (Some(None), _) => self.off(now, facts),
            (Some(Some(_)), None) => {
                self.plan = Plan::Closes {
                    until: Some(now.unix + CLOSING),
                };
                vec![Act::CloseWindows]
            }
            (Some(Some(app)), Some(until)) if now.unix >= until => {
                let text = format!("{app} wants to know something first.");
                self.stays(&facts.asks(&text), true)
            }
            (Some(Some(_)), Some(_)) | (None, _) => Vec::new(),
        }
    }

    fn ask(&mut self, now: &Moment, facts: &Facts) -> Vec<Act> {
        let quiet = facts.unused >= Some(UNUSED_TO_ASK)
            && facts.playing == Seen::No
            && facts.outside == Seen::No;
        // it could keep no promise about what it cannot see
        let sees = facts.unseen().is_none();
        let asked = self.asked == Some(now.evening());
        if !self.late(now) || asked || !quiet || !sees || !facts.phone {
            return Vec::new();
        }
        self.asked = Some(now.evening());
        self.id = now.unix;
        self.why = facts.why();
        self.named = facts.open.clone();
        self.backup = false;
        self.ended = None;
        self.plan = Plan::Asks;
        vec![Act::Tell]
    }

    /// The answer of a phone. One for another question changes nothing: the phone is told how
    /// it stands.
    pub fn answer(
        &mut self,
        id: u64,
        off: bool,
        anyway: bool,
        now: &Moment,
        facts: &Facts,
    ) -> Vec<Act> {
        if id != self.id || matches!(self.plan, Plan::Rests | Plan::Off { .. }) {
            return vec![Act::Tell];
        }
        if !off || self.is_old(now) {
            return self.end();
        }
        match self.plan {
            Plan::Asks => {
                self.yes = now.unix;
                self.anyway = false;
                self.plan = Plan::Waits;
                let acts = self.step(now, facts);
                if acts.is_empty() {
                    vec![Act::Tell]
                } else {
                    acts
                }
            }
            // what is not saved and what runs in a terminal is lost, the phone said so; nothing
            // else is: it waits for that, or for whoever is there
            Plan::Stays { anyway: true, .. } if anyway => {
                self.looked = now.unix;
                self.anyway = true;
                match self.last_look(now, facts) {
                    Some(acts) => acts,
                    None => self.off(now, facts),
                }
            }
            _ => vec![Act::Tell],
        }
    }

    /// Stopped at the desktop, or by the phone.
    pub fn end(&mut self) -> Vec<Act> {
        if self.plan == Plan::Rests {
            return Vec::new();
        }
        self.plan = Plan::Rests;
        self.let_go(vec![Act::Tell])
    }

    /// The system did not turn off, for this reason.
    pub fn refused(&mut self, text: &str) -> Vec<Act> {
        self.stays(text, false)
    }

    fn stays(&mut self, text: &str, anyway: bool) -> Vec<Act> {
        self.anyway = false;
        self.plan = Plan::Stays {
            text: text.to_owned(),
            anyway,
        };
        self.let_go(vec![Act::Tell])
    }

    /// The desktop goes on, so the list of open apps is followed again.
    fn let_go(&mut self, mut acts: Vec<Act>) -> Vec<Act> {
        if std::mem::take(&mut self.held) {
            acts.push(Act::List);
        }
        acts
    }

    fn count(&mut self, now: &Moment) -> Vec<Act> {
        self.plan = Plan::Counts {
            until: now.unix + COUNTDOWN,
        };
        vec![Act::Tell]
    }

    fn off(&mut self, now: &Moment, facts: &Facts) -> Vec<Act> {
        self.ended = match (self.backup, facts.backup) {
            (false, _) => None,
            (true, Seen::No) => Some(facts.backup_end.unwrap_or(BackupEnd::Failed)),
            (true, Seen::Yes | Seen::Unknown) => Some(BackupEnd::Unfinished),
        };
        self.plan = Plan::Off { since: now.unix };
        self.held = true;
        vec![Act::Tell, Act::TurnOff]
    }

    /// What it is on for right now; told when that changed.
    fn because(&mut self, why: (Why, String)) -> Vec<Act> {
        if self.why == why {
            return Vec::new();
        }
        self.why = why;
        vec![Act::Tell]
    }

    /// While it counts and closes: whoever comes back stops it at once, and what began again is
    /// waited for.
    fn last_look(&mut self, now: &Moment, facts: &Facts) -> Option<Vec<Act>> {
        if let Some(text) = facts.used() {
            return Some(self.stays(text, false));
        }
        match self.hindrance(now, facts)? {
            Hindrance::Stay { text, anyway } => Some(self.stays(&text, anyway)),
            Hindrance::Wait((why, text)) => {
                self.plan = Plan::Waits;
                self.why = (why, text.to_owned());
                Some(vec![Act::Tell])
            }
        }
    }

    fn hindrance(&mut self, now: &Moment, facts: &Facts) -> Option<Hindrance> {
        let patient = now.unix < self.yes + PATIENCE;
        // with a way out it is a question again
        let stay = |text: &str, anyway| {
            let text = if anyway {
                facts.asks(text)
            } else {
                text.to_owned()
            };
            Some(Hindrance::Stay { text, anyway })
        };
        // seen once is enough: a short one may be over at the next look
        self.backup |= facts.backup == Seen::Yes;
        // whoever came back may have begun something else there
        self.anyway &= facts.used().is_none();
        let let_go;
        let facts = if self.anyway {
            let_go = Facts {
                terminal: Seen::No,
                editor: false,
                ..facts.clone()
            };
            &let_go
        } else {
            facts
        };
        // it waits for nothing that does not end by itself, and says so while somebody may read it
        if facts.editor {
            return stay(EDITOR, true);
        }
        let ends = [
            (facts.update, Why::Update),
            (facts.backup, Why::Backup),
            (facts.terminal, Why::Terminal),
        ];
        if patient && let Some((_, why)) = ends.into_iter().find(|(seen, _)| *seen == Seen::Yes) {
            return Some(Hindrance::Wait((why, sentence(why))));
        }
        if facts.update == Seen::Yes {
            return stay("The update is still running.", false);
        }
        if facts.terminal == Seen::Yes {
            return stay(sentence(Why::Terminal), true);
        }
        if let Some(text) = facts.used() {
            return stay(text, false);
        }
        if facts.outside == Seen::Yes {
            return stay(OUTSIDE, false);
        }
        // it may see it at the next look; if not, it stays on
        let unseen = facts.unseen()?;
        if patient {
            Some(Hindrance::Wait(unseen))
        } else {
            stay(unseen.1, false)
        }
    }
}
