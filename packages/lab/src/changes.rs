//! What changes elsewhere: the service says it as server-sent events, so a bill that is paid on
//! one device is paid on the other a moment later.

use std::sync::Arc;
use std::sync::atomic::Ordering;
use std::time::Duration;

use reqwest::header::ACCEPT;
use serde_json::{Value, json};

use crate::Lab;
use crate::http::{Fault, check};

/// The service sends a comment every 15 seconds; quiet for longer than this, the line is dead.
const QUIET: Duration = Duration::from_secs(45);

/// Takes complete `data:` lines out of what came so far.
fn lines(buffer: &mut Vec<u8>) -> Vec<Value> {
    let mut found = Vec::new();
    while let Some(end) = buffer.iter().position(|b| *b == b'\n') {
        let line: Vec<u8> = buffer.drain(..=end).collect();
        let line = String::from_utf8_lossy(&line);
        if let Some(data) = line.trim_end().strip_prefix("data:")
            && let Ok(value) = serde_json::from_str(data.trim())
        {
            found.push(value);
        }
    }
    found
}

impl Lab {
    /// Listens for as long as somebody looks and somebody is signed in.
    pub(crate) async fn listen(self: Arc<Self>) {
        let mut front = self.front.subscribe();
        let mut pause = 1;
        loop {
            if !*front.borrow_and_update() || !self.session.signed_in() {
                pause = 1;
                tokio::select! {
                    _ = front.changed() => {}
                    () = self.signed.notified() => {}
                }
                continue;
            }
            tokio::select! {
                heard = self.hear() => {
                    if heard {
                        pause = 1;
                    }
                    tokio::select! {
                        () = tokio::time::sleep(Duration::from_secs(pause)) => {}
                        () = self.reachable.notified() => {}
                        _ = front.changed() => {}
                    }
                    pause = (pause * 2).min(30);
                }
                _ = front.changed() => {}
            }
        }
    }

    /// One connection; true when it stood and something came through it.
    async fn hear(&self) -> bool {
        let answer = self
            .ask(|http, token| {
                http.get(format!("{}/api/changes", self.app))
                    .bearer_auth(token)
                    .header(ACCEPT, "text/event-stream")
                    // the line stays open; how long it may be quiet is watched below
                    .timeout(Duration::from_secs(24 * 3600))
            })
            .await;
        let answer = match answer {
            Ok(response) => check(response).await,
            Err(fault) => Err(fault),
        };
        let mut response = match answer {
            Ok(response) => response,
            Err(fault) => {
                self.out_of_reach(&fault);
                return false;
            }
        };
        self.away.store(false, Ordering::Relaxed);
        // what changed while nobody listened; only now, so nothing falls between. Which documents
        // that were is not known, so a list that is open reads itself again
        self.look_again();
        self.events.emit("document", json!({ "id": null }));
        let mut buffer = Vec::new();
        let mut heard = false;
        while let Ok(Ok(Some(chunk))) = tokio::time::timeout(QUIET, response.chunk()).await {
            heard = true;
            buffer.extend_from_slice(&chunk);
            for change in lines(&mut buffer) {
                if let Some(id) = change["document"].as_i64() {
                    self.touched(id);
                }
                // the events and to-dos of today stand on the first page
                if change["calendar"] == true || change["todos"] == true {
                    self.look_again();
                }
                if change["morning"].is_string() {
                    self.events.emit("morning", change["morning"].clone());
                }
            }
        }
        heard
    }

    /// The first page says itself that the homelab is gone, once, instead of standing there as if
    /// it knew.
    fn out_of_reach(&self, fault: &Fault) {
        if self.away.swap(true, Ordering::Relaxed) {
            return;
        }
        if let Some(page) = self.kept.get("home") {
            let mut said = page.answer(true);
            said["error"] = fault.json();
            self.events.emit("home", said);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn events_come_in_pieces() {
        let mut buffer = b": still here\n\ndata: {\"docum".to_vec();
        assert!(lines(&mut buffer).is_empty());
        buffer.extend_from_slice(b"ent\": 12}\r\n\ndata: {\"morning\":\"2026-12-27\"}\n\nda");
        let found = lines(&mut buffer);
        assert_eq!(found[0]["document"], 12);
        assert_eq!(found[1]["morning"], "2026-12-27");
        assert_eq!(buffer, b"da");
    }
}
