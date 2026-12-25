//! Notices on their way to the phones. One counts as told only when a phone has it; until then it
//! waits here for that phone, in memory: the newest few, for some hours.

use std::collections::{HashMap, VecDeque};
use std::time::{Duration, SystemTime};

use link::{Fingerprint, Notice};
use tokio::sync::mpsc;

/// More than this do not wait for a phone; the oldest go first.
const MOST: usize = 10;
/// After this long nobody wants to hear of it any more.
const KEPT: Duration = Duration::from_secs(6 * 60 * 60);
/// The phone shows a notice as if it had just happened: one that waited longer says when it was.
const LATE: Duration = Duration::from_secs(60);

struct Entry {
    notice: Notice,
    at: SystemTime,
    told: mpsc::Sender<()>,
}

#[derive(Default)]
pub struct Waiting {
    phones: HashMap<Fingerprint, VecDeque<Entry>>,
}

fn age(at: SystemTime) -> Duration {
    at.elapsed().unwrap_or_default()
}

/// The time of day here, "17:54".
fn clock(at: SystemTime) -> String {
    let since = at.duration_since(SystemTime::UNIX_EPOCH);
    let seconds = since.map_or(0, |since| since.as_secs()) as libc::time_t;
    // SAFETY: localtime_r fills the struct it is given; all of its fields may be zero before
    let time = unsafe {
        let mut time: libc::tm = std::mem::zeroed();
        libc::localtime_r(&seconds, &mut time);
        time
    };
    format!("{:02}:{:02}", time.tm_hour, time.tm_min)
}

impl Waiting {
    /// Keeps a notice for every phone in `phones`. What this returns hears when the first of
    /// them has it, and ends when none will.
    pub fn add(
        &mut self,
        phones: impl IntoIterator<Item = Fingerprint>,
        notice: &Notice,
    ) -> mpsc::Receiver<()> {
        let (told, heard) = mpsc::channel(1);
        for phone in phones {
            let entries = self.phones.entry(phone).or_default();
            entries.push_back(Entry {
                notice: notice.clone(),
                at: SystemTime::now(),
                told: told.clone(),
            });
            while entries.len() > MOST {
                entries.pop_front();
            }
        }
        heard
    }

    /// The oldest notice that waits for `phone`, as it is sent now. It stays until `done`.
    pub fn next(&mut self, phone: &Fingerprint) -> Option<Notice> {
        let entries = self.phones.get_mut(phone)?;
        entries.retain(|entry| age(entry.at) < KEPT);
        let entry = entries.front()?;
        let mut notice = entry.notice.clone();
        if age(entry.at) >= LATE {
            let from = match notice.source.as_str() {
                "" => String::new(),
                source => format!("{source}, "),
            };
            notice.source = from + &clock(entry.at);
        }
        Some(notice)
    }

    /// `phone` needs this notice no more: it has it, or it shows none of its kind.
    pub fn done(&mut self, phone: &Fingerprint, id: u64, told: bool) {
        let Some(entries) = self.phones.get_mut(phone) else {
            return;
        };
        if let Some(at) = entries.iter().position(|entry| entry.notice.id == id)
            && let Some(entry) = entries.remove(at)
            && told
        {
            let _ = entry.told.try_send(());
        }
    }

    pub fn forget(&mut self, phone: &Fingerprint) {
        self.phones.remove(phone);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use link::{Identity, NoticeKind};

    fn phone() -> Fingerprint {
        Identity::generate().unwrap().fingerprint()
    }

    fn notice(id: u64) -> Notice {
        Notice {
            id,
            kind: NoticeKind::Command,
            title: format!("command {id}"),
            body: String::new(),
            source: "desk".into(),
        }
    }

    #[test]
    fn a_notice_waits_until_its_phone_has_it() {
        let (one, other) = (phone(), phone());
        let mut waiting = Waiting::default();
        let mut heard = waiting.add([one, other], &notice(1));
        waiting.add([one], &notice(2));
        // asked again it is the same one: only `done` lets the next one come
        assert_eq!(waiting.next(&one), Some(notice(1)));
        assert_eq!(waiting.next(&one), Some(notice(1)));
        assert!(heard.try_recv().is_err());

        waiting.done(&one, 1, true);
        assert!(heard.try_recv().is_ok());
        assert_eq!(waiting.next(&one), Some(notice(2)));
        assert_eq!(waiting.next(&other), Some(notice(1)));
        waiting.done(&other, 1, true);
        assert_eq!(waiting.next(&other), None);
    }

    #[test]
    fn nobody_waits_for_a_notice_no_phone_will_get() {
        let phone = phone();
        let mut waiting = Waiting::default();
        let ended = |heard: &mut mpsc::Receiver<()>| {
            matches!(
                heard.try_recv(),
                Err(mpsc::error::TryRecvError::Disconnected)
            )
        };
        assert!(ended(&mut waiting.add([], &notice(1))));
        let mut unwanted = waiting.add([phone], &notice(2));
        waiting.done(&phone, 2, false);
        assert!(ended(&mut unwanted));
        let mut forgotten = waiting.add([phone], &notice(3));
        waiting.forget(&phone);
        assert!(ended(&mut forgotten));
    }

    #[test]
    fn only_the_newest_few_wait_and_only_some_hours() {
        let phone = phone();
        let mut waiting = Waiting::default();
        for id in 1..=MOST as u64 + 2 {
            waiting.add([phone], &notice(id));
        }
        assert_eq!(waiting.next(&phone).unwrap().id, 3);
        for entry in waiting.phones.get_mut(&phone).unwrap().iter_mut().take(4) {
            entry.at -= KEPT;
        }
        assert_eq!(waiting.next(&phone).unwrap().id, 7);
    }

    #[test]
    fn a_late_notice_says_when_it_was() {
        let phone = phone();
        let mut waiting = Waiting::default();
        waiting.add([phone], &notice(1));
        waiting.phones.get_mut(&phone).unwrap()[0].at -= 2 * LATE;
        let source = waiting.next(&phone).unwrap().source;
        let time = source.strip_prefix("desk, ").unwrap();
        assert!(time.len() == 5 && time.as_bytes()[2] == b':', "{source}");
    }
}
