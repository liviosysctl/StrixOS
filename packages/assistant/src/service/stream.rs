//! What happens at the staff service, as it happens: one long `GET /stream` of server-sent events
//! that stays open for all clients of the socket together. When it breaks it is opened again,
//! waiting longer each time; the clients are told with the event `link` whether it stands, and ask
//! for their lists again when it does, since nothing is replayed.

use super::{Service, http::Call, http::Server};
use serde_json::{Value, json};
use std::{
    io::{BufRead, BufReader, Read},
    sync::{Arc, Condvar, Mutex},
    time::{Duration, Instant},
};

/// The server sends a comment every 20 seconds: silence for this long is a line that broke
const SILENCE: Duration = Duration::from_secs(50);
const SOONEST: Duration = Duration::from_secs(1);
const LATEST: Duration = Duration::from_secs(30);
/// A stream that stood for this long was a good one: the next break waits from the start again
const STOOD: Duration = Duration::from_secs(10);

#[derive(Default)]
pub struct Link {
    up: Mutex<bool>,
    /// Somebody reached the server meanwhile, or signed in: try now
    again: Mutex<bool>,
    woken: Condvar,
}

impl Link {
    pub fn is_up(&self) -> bool {
        self.up.lock().map(|u| *u).unwrap_or(false)
    }

    /// The server answered another call, so there is no need to wait any longer
    pub fn reached(&self) {
        if !self.is_up()
            && let Ok(mut again) = self.again.lock()
        {
            *again = true;
            self.woken.notify_all();
        }
    }

    /// Whether somebody reached the server before the time was over
    fn wait(&self, long: Duration) -> bool {
        let Ok(again) = self.again.lock() else {
            return false;
        };
        let waited = self.woken.wait_timeout_while(again, long, |a| !*a);
        waited.is_ok_and(|(mut again, _)| std::mem::take(&mut *again))
    }
}

/// Keeps the stream open for as long as the service runs
pub fn keep(service: &Arc<Service>) {
    let mut pause = SOONEST;
    loop {
        if service.account.is_signed_in() {
            let since = Instant::now();
            if let Err(e) = listen(service) {
                eprintln!("the stream of the staff: {e}");
            }
            set(service, false);
            if since.elapsed() > STOOD {
                pause = SOONEST;
            }
        }
        pause = if service.link.wait(pause) {
            SOONEST
        } else {
            (pause * 2).min(LATEST)
        };
    }
}

pub fn set(service: &Service, up: bool) {
    let changed = service
        .link
        .up
        .lock()
        .is_ok_and(|mut was| std::mem::replace(&mut *was, up) != up);
    if changed {
        service.clients.tell("link", &json!({ "up": up }));
    }
}

fn listen(service: &Arc<Service>) -> Result<(), String> {
    let mut call = Call::new("GET", "/stream");
    call.silence = Some(SILENCE);
    let answer = service.send(Server::Staff, &call)?;
    set(service, true);
    let signed_in = || service.account.is_signed_in();
    read(answer.into_reader(), signed_in, |event, data| {
        let data = service.happened(event, data);
        service.clients.tell(event, &data);
    })
}

/// The events of a stream, one after the other, until it ends or nobody is signed in any more
fn read(
    stream: impl Read,
    signed_in: impl Fn() -> bool,
    mut heard: impl FnMut(&str, Value),
) -> Result<(), String> {
    let (mut event, mut data) = (String::new(), String::new());
    for line in BufReader::new(stream).lines() {
        let line = line.map_err(|e| e.to_string())?;
        if !signed_in() {
            return Ok(());
        }
        if line.is_empty() {
            if let Ok(v) = serde_json::from_str(&data) {
                heard(&event, v);
            }
            event.clear();
            data.clear();
        } else if let Some(name) = line.strip_prefix("event:") {
            event = name.trim().into();
        } else if let Some(more) = line.strip_prefix("data:") {
            data.push_str(more.strip_prefix(' ').unwrap_or(more));
        }
    }
    Err("it ended".into())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn events_come_one_by_one() {
        let text = ": here\n\nevent: delta\ndata: {\"text\":\"a \"}\n\n: still here\n\nevent: gone\ndata:{\"talk\":\ndata: \"t\"}\n\nevent: half\ndata: {";
        let mut heard = vec![];
        let end = read(
            text.as_bytes(),
            || true,
            |e, d| heard.push((e.to_string(), d)),
        );
        assert!(end.is_err());
        let nobody = |_: &str, _: Value| panic!("signed out, and still told");
        assert!(read(text.as_bytes(), || false, nobody).is_ok());
        assert_eq!(
            heard,
            [
                ("delta".to_string(), json!({ "text": "a " })),
                ("gone".to_string(), json!({ "talk": "t" }))
            ]
        );
    }

    #[test]
    fn who_reached_the_server_ends_the_waiting() {
        let link = Link::default();
        link.reached();
        let since = Instant::now();
        assert!(link.wait(Duration::from_secs(5)));
        assert!(!link.wait(Duration::from_millis(10)));
        assert!(since.elapsed() < Duration::from_secs(1));
    }
}
