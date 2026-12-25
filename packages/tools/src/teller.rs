//! Tells how a job goes, in its two files (job.rs). Only one job runs at a time (lock.rs): one
//! that has to wait says so. A job that is killed cannot say how it ended; its service calls
//! `--ended` afterwards, which says it.

use crate::events::{Event, Sink, Stage};
use crate::job::{Kind, State, now, write_whole};
use crate::lock::{self, Lock};
use crate::machine::{Machine, setting};
use crate::{Failure, Outcome};
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

/// How often the state is written while only the progress or the log moves
const PACE: Duration = Duration::from_millis(400);

/// The state beside the events: update.json for update.events
fn state_file(events: &Path) -> PathBuf {
    events.with_extension("json")
}

/// Tells how a job goes, in both files
pub struct Teller {
    sink: Sink,
    state: State,
    file: PathBuf,
    written: Instant,
}

impl Teller {
    pub fn create(events: &Path, start: Event) -> std::io::Result<Teller> {
        let mut teller = Teller {
            sink: Sink::create(events)?,
            state: State::default(),
            file: state_file(events),
            written: Instant::now(),
        };
        teller.tell(&start);
        Ok(teller)
    }

    pub fn tell(&mut self, event: &Event) {
        self.sink.send(event);
        self.state.take(event);
        let small = matches!(event, Event::Progress(_) | Event::Line(_));
        if small && self.written.elapsed() < PACE {
            return;
        }
        self.written = Instant::now();
        // As with the events: a full disk never stops a job
        let _ = write_whole(&self.file, &format!("{}\n", self.state.json()));
    }

    /// How the job ended
    pub fn end(&mut self, outcome: &Outcome) {
        let (code, message) = match outcome {
            Ok(code) => (*code, String::new()),
            Err(failure) => (failure.code, failure.message.clone()),
        };
        self.tell(&Event::End {
            code,
            message,
            at: now(),
        });
    }
}

/// The run of the service this program belongs to
fn invocation() -> String {
    setting("INVOCATION_ID").unwrap_or_default()
}

/// Takes the lock for a job and, when it runs as a service, opens the files it tells in. While
/// another rebuild holds the lock, that is its first step.
pub fn begin(
    machine: &Machine,
    service: Option<(Kind, &str)>,
) -> Result<(Lock, Option<Teller>), Failure> {
    let (Some((kind, subject)), Some(events)) = (service, setting("EVENTS_FILE")) else {
        return Ok((lock::take(machine)?, None));
    };
    let events = Path::new(&events);
    let open = || {
        let start = Event::Start {
            run: invocation(),
            kind,
            subject: subject.to_string(),
            at: now(),
        };
        Teller::create(events, start)
    };
    if let Some(lock) = lock::free(machine)? {
        return Ok((lock, Some(open()?)));
    }
    // The other one may tell in the same files: what it says is not written over
    if State::read(events).is_some_and(|state| !state.over()) {
        let lock = lock::take(machine)?;
        return Ok((lock, Some(open()?)));
    }
    let mut teller = open()?;
    teller.tell(&Event::Stage(Stage::Wait));
    match lock::take(machine) {
        Ok(lock) => Ok((lock, Some(teller))),
        Err(failure) => {
            let outcome = Err(failure);
            teller.end(&outcome);
            outcome.map(|_: u8| unreachable!("it was an error"))
        }
    }
}

/// `--ended`: what the service calls after every job (ExecStopPost). One that was killed could
/// not say how it ended; this says it.
pub fn ended() -> Outcome {
    if let Some(events) = setting("EVENTS_FILE") {
        let result = setting("SERVICE_RESULT").unwrap_or_default();
        let signal = setting("EXIT_STATUS").unwrap_or_default();
        close(Path::new(&events), &invocation(), &result, &signal)?;
    }
    Ok(0)
}

fn close(events: &Path, run: &str, result: &str, signal: &str) -> std::io::Result<()> {
    // Another job may tell in the files by now
    let Some(state) = State::read(events).filter(|state| state.run == run && !state.over()) else {
        return Ok(());
    };
    let (code, message) = match (result, signal) {
        ("oom-kill", _) => (1, "The computer ran out of memory."),
        (_, "TERM" | "INT") => (130, "It was stopped."),
        _ => (1, "It ended without saying why."),
    };
    let mut teller = Teller {
        sink: Sink::append(events)?,
        state,
        file: state_file(events),
        written: Instant::now(),
    };
    teller.end(&Err(Failure::new(code, message)));
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::job::tests::start;
    use crate::scratch::Scratch;
    use serde_json::Value;
    use std::fs;

    #[test]
    fn the_state_stands_beside_the_events() {
        let dir = Scratch::new().unwrap();
        let events = dir.path().join("store.events");
        let read = || -> Value {
            serde_json::from_str(&fs::read_to_string(dir.path().join("store.json")).unwrap())
                .unwrap()
        };
        let mut teller = Teller::create(&events, start(Kind::Install)).unwrap();
        assert_eq!(read()["kind"], "install");
        assert_eq!(read()["subject"], "gimp");
        assert!(read()["end"].is_null());
        teller.tell(&Event::Stage(Stage::Build));
        assert_eq!(read()["steps"][1]["state"], "now");
        teller.end(&Err(Failure::new(3, "gimp could not be built.")));
        assert_eq!(read()["end"]["code"], 3);
        assert_eq!(State::read(&events).unwrap(), teller.state);
    }

    #[test]
    fn a_job_that_was_killed_gets_its_end_and_only_that_one() {
        let dir = Scratch::new().unwrap();
        let events = dir.path().join("update.events");
        assert!(State::read(&events).is_none());
        close(&events, "one", "signal", "KILL").unwrap();

        let mut teller = Teller::create(&events, start(Kind::Update)).unwrap();
        teller.tell(&Event::Stage(Stage::Build));
        let end = || State::read(&events).unwrap().end;
        // The run that ends is not the one that tells here
        close(&events, "two", "signal", "TERM").unwrap();
        assert_eq!(end(), None);
        close(&events, "one", "success", "TERM").unwrap();
        assert_eq!(end(), Some((130, "It was stopped.".into())));
        // An end that was told stays
        close(&events, "one", "oom-kill", "KILL").unwrap();
        assert_eq!(end().unwrap().0, 130);
    }
}
