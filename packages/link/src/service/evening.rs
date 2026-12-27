//! "The PC is still on": the question late in the evening and the plan after a yes, as a machine
//! without a clock, processes or network. `daemon/evening.rs` collects what it looks at and does
//! what it says.
//!
//!   rests -> asks -> waits -> counts -> closes -> off
//!                      any of them -> stays, with the reason
//!
//! It lives in memory: when the link starts anew the plan is gone and the desktop stays on. Only
//! the hour and that this evening was asked already are kept (kept.rs).

pub mod kept;
#[cfg(test)]
mod tests;

use std::time::Duration;

use link::{BackupEnd, Evening, EveningState, Why};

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
/// A look that comes this much later: the desktop slept in between, and was woken for a reason.
const SLEPT: u64 = 600;

const USED: &str = "Somebody is using it.";
const OUTSIDE: &str = "Somebody is logged in from outside.";

/// A moment as the desktop's clock shows it.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Moment {
    /// Seconds since 1970.
    pub unix: u64,
    /// The minute of the day here.
    pub minute: u32,
    /// The number of the day here.
    pub day: i64,
}

impl Moment {
    /// Seconds since 1970 where the clock is `offset` seconds ahead of UTC.
    pub fn new(unix: u64, offset: i64) -> Self {
        let here = i64::try_from(unix).unwrap_or_default() + offset;
        Self {
            unix,
            minute: u32::try_from(here.rem_euclid(86400) / 60).unwrap_or_default(),
            day: here.div_euclid(86400),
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

/// What the desktop is doing, all of it looked at right now.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Facts {
    /// Seconds without a key and a pointer, in steps: 0, 300, 1800.
    pub unused: u32,
    pub playing: bool,
    /// Somebody is logged in over the network.
    pub outside: bool,
    /// A phone that shows the question is connected and at home.
    pub phone: bool,
    pub update: bool,
    pub backup: bool,
    pub awake: bool,
    pub terminal: bool,
    /// How the last backup ended.
    pub backup_end: Option<BackupEnd>,
    /// The apps that have a window open.
    pub windows: Vec<String>,
}

impl Facts {
    /// What it is still on for, the first that fits.
    fn why(&self) -> Why {
        match self {
            Self { update: true, .. } => Why::Update,
            Self { backup: true, .. } => Why::Backup,
            Self { awake: true, .. } => Why::Awake,
            Self { terminal: true, .. } => Why::Terminal,
            _ => Why::Nothing,
        }
    }

    fn used(&self) -> bool {
        self.unused < UNUSED_TO_END || self.playing
    }
}

fn sentence(why: Why) -> &'static str {
    match why {
        Why::Update => "An update is running.",
        Why::Backup => "Its backup is running.",
        Why::Awake => "It was told to stay awake.",
        Why::Terminal => "A program is still running in a terminal.",
        Why::Nothing => "Nothing is running on it.",
    }
}

/// What is to be done now.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Act {
    /// The phones and the shell hear how it stands.
    Tell,
    /// The list of open apps for tomorrow is kept as it is, or followed again.
    HoldList(bool),
    /// The windows are asked to close.
    CloseWindows,
    TurnOff,
}

#[derive(Debug, Clone, PartialEq, Eq)]
enum Plan {
    Rests,
    Asks,
    Waits,
    Counts { until: u64 },
    Closes { until: u64 },
    Stays { text: String, anyway: bool },
    Off { since: u64 },
}

/// What stands in the way of turning off.
enum Hindrance {
    Wait(Why),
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
    why: Why,
    /// When the yes came.
    yes: u64,
    /// It waited for a backup, so the phone hears how that ended.
    backup: bool,
    ended: Option<BackupEnd>,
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
            why: Why::Nothing,
            yes: 0,
            backup: false,
            ended: None,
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
            Plan::Asks => (EveningState::Asks, sentence(self.why)),
            Plan::Waits => (EveningState::Waits, sentence(self.why)),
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
            why: self.why,
            text: text.to_owned(),
            until,
            backup: self.ended.filter(|_| off),
            anyway: matches!(self.plan, Plan::Stays { anyway: true, .. }),
        })
    }

    /// A look at the desktop.
    pub fn step(&mut self, now: &Moment, facts: &Facts) -> Vec<Act> {
        let slept = self.looked > 0 && now.unix.saturating_sub(self.looked) > SLEPT;
        self.looked = now.unix;
        let over = self.asked != Some(now.evening());
        match self.plan.clone() {
            Plan::Rests => self.ask(now, facts),
            Plan::Stays { .. } if over => self.end(),
            Plan::Stays { .. } => Vec::new(),
            Plan::Off { since } if now.unix >= since + GOING => {
                self.stays("It did not turn off.", false)
            }
            Plan::Off { .. } => Vec::new(),
            // a yes holds for its evening, and not for the morning after a sleep
            _ if over || slept => self.end(),
            Plan::Asks if !self.late(now) || facts.unused < UNUSED_TO_ASK => self.end(),
            Plan::Asks => self.because(facts.why()),
            Plan::Waits => match self.hindrance(now, facts) {
                Some(Hindrance::Wait(why)) => self.because(why),
                Some(Hindrance::Stay { text, anyway }) => self.stays(&text, anyway),
                None => self.count(now),
            },
            Plan::Counts { until } => match self.last_look(now, facts) {
                Some(acts) => acts,
                None if now.unix < until => Vec::new(),
                None => {
                    self.plan = Plan::Closes {
                        until: now.unix + CLOSING,
                    };
                    self.held = true;
                    vec![Act::Tell, Act::HoldList(true), Act::CloseWindows]
                }
            },
            Plan::Closes { until } => match self.last_look(now, facts) {
                Some(acts) => acts,
                None if facts.windows.is_empty() => self.off(now, facts),
                None if now.unix < until => Vec::new(),
                None => {
                    let text = format!("{} wants to know something first.", facts.windows[0]);
                    self.stays(&text, true)
                }
            },
        }
    }

    fn ask(&mut self, now: &Moment, facts: &Facts) -> Vec<Act> {
        let quiet = facts.unused >= UNUSED_TO_ASK && !facts.playing && !facts.outside;
        if !self.late(now) || self.asked == Some(now.evening()) || !quiet || !facts.phone {
            return Vec::new();
        }
        self.asked = Some(now.evening());
        self.id = now.unix;
        self.why = facts.why();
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
        if !off {
            return self.end();
        }
        match self.plan {
            Plan::Asks => {
                self.yes = now.unix;
                self.looked = now.unix;
                self.plan = Plan::Waits;
                let acts = self.step(now, facts);
                if acts.is_empty() {
                    vec![Act::Tell]
                } else {
                    acts
                }
            }
            // what is not saved is lost, the phone said so; an update is never cut off
            Plan::Stays { anyway: true, .. } if anyway => {
                if facts.used() {
                    self.stays(USED, false)
                } else if facts.update {
                    self.stays("The update is still running.", false)
                } else {
                    self.off(now, facts)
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
        self.plan = Plan::Stays {
            text: text.to_owned(),
            anyway,
        };
        self.let_go(vec![Act::Tell])
    }

    /// The desktop goes on, so the list of open apps is followed again.
    fn let_go(&mut self, mut acts: Vec<Act>) -> Vec<Act> {
        if std::mem::take(&mut self.held) {
            acts.push(Act::HoldList(false));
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
            (true, true) => Some(BackupEnd::Unfinished),
            (true, false) => Some(facts.backup_end.unwrap_or(BackupEnd::Failed)),
        };
        self.plan = Plan::Off { since: now.unix };
        self.held = true;
        vec![Act::Tell, Act::TurnOff]
    }

    /// What it is on for right now; told when that changed.
    fn because(&mut self, why: Why) -> Vec<Act> {
        if self.why == why {
            return Vec::new();
        }
        self.why = why;
        vec![Act::Tell]
    }

    /// While it counts and closes: whoever comes back stops it at once, and what began again is
    /// waited for.
    fn last_look(&mut self, now: &Moment, facts: &Facts) -> Option<Vec<Act>> {
        if facts.used() {
            return Some(self.stays(USED, false));
        }
        match self.hindrance(now, facts)? {
            Hindrance::Stay { text, anyway } => Some(self.stays(&text, anyway)),
            Hindrance::Wait(why) => {
                self.plan = Plan::Waits;
                self.why = why;
                Some(vec![Act::Tell])
            }
        }
    }

    fn hindrance(&mut self, now: &Moment, facts: &Facts) -> Option<Hindrance> {
        let patient = now.unix < self.yes + PATIENCE;
        let stay = |text: &str, anyway| {
            Some(Hindrance::Stay {
                text: text.to_owned(),
                anyway,
            })
        };
        // seen once is enough: a short one may be over at the next look
        self.backup |= facts.backup;
        match facts {
            Facts { update: true, .. } if patient => Some(Hindrance::Wait(Why::Update)),
            Facts { backup: true, .. } if patient => Some(Hindrance::Wait(Why::Backup)),
            Facts { terminal: true, .. } if patient => Some(Hindrance::Wait(Why::Terminal)),
            Facts { update: true, .. } => stay("The update is still running.", false),
            Facts { terminal: true, .. } => stay(sentence(Why::Terminal), true),
            facts if facts.used() => stay(USED, false),
            Facts { outside: true, .. } => stay(OUTSIDE, false),
            _ => None,
        }
    }
}
