//! What goes between the two on request: notes and files for the inbox of the desktop, entries
//! of its clipboard history, and files found in the home folder.

use std::sync::Arc;

use link::{Fingerprint, IncomingFile, Message, Session};
use serde_json::Value;

use super::Daemon;
use crate::clips::{self, Taken};
use crate::inbox::Kind;
use crate::{find, system};

fn origin(fingerprint: Fingerprint, entry: u64) -> String {
    format!("{}:{entry}", fingerprint.encode())
}

impl Daemon {
    fn inbox_changed(&self) {
        if let Ok(inbox) = self.inbox.lock() {
            self.events.emit("inbox", inbox.told());
        }
    }

    /// A text or a link for the inbox. The phone hears that it is kept, also when it was kept
    /// before and only the answer got lost.
    pub(super) async fn note_in(
        &self,
        session: &Session,
        fingerprint: Fingerprint,
        id: u64,
        text: &str,
    ) {
        let new = self.inbox.lock().is_ok_and(|mut inbox| {
            inbox.add_note(&origin(fingerprint, id), &session.peer.name, text)
        });
        if new {
            self.inbox_changed();
        }
        let _ = session.send(&Message::Kept { id }).await;
    }

    /// A file for the inbox: saved beside the list, not in Downloads.
    pub(super) async fn file_in(
        &self,
        session: Arc<Session>,
        fingerprint: Fingerprint,
        file: IncomingFile,
        entry: u64,
    ) {
        let origin = origin(fingerprint, entry);
        let (known, dir) = match self.inbox.lock() {
            Ok(inbox) => (inbox.has(&origin), inbox.files()),
            Err(_) => return file.reject(),
        };
        if known {
            file.reject();
        } else {
            match link::receive::save(file, &dir, |_| {}).await {
                Ok((_, path)) => {
                    if let Ok(mut inbox) = self.inbox.lock() {
                        inbox.add_file(&origin, &session.peer.name, &path);
                    }
                    self.inbox_changed();
                }
                // the phone keeps it and sends it again with the next connection
                Err(e) => return eprintln!("a file for the inbox did not arrive: {e}"),
            }
        }
        let _ = session.send(&Message::Kept { id: entry }).await;
    }

    /// What the shell asks of the inbox: list it, mark it seen, open or copy an item, remove
    /// one or all.
    pub(super) async fn inbox_call(&self, method: &str, params: &Value) -> Result<Value, String> {
        let id = params["id"].as_u64();
        let item = || {
            let inbox = self.inbox.lock().map_err(|_| "the inbox is broken")?;
            inbox
                .get(id.ok_or("which item?")?)
                .cloned()
                .ok_or("no such item")
        };
        match method {
            "inbox" => {}
            "inbox.seen" => {
                if let Ok(mut inbox) = self.inbox.lock() {
                    inbox.seen();
                }
            }
            "inbox.remove" => {
                let removed = self
                    .inbox
                    .lock()
                    .is_ok_and(|mut inbox| inbox.remove(id.unwrap_or(0)));
                if !removed {
                    return Err("no such item".into());
                }
            }
            "inbox.clear" => {
                if let Ok(mut inbox) = self.inbox.lock() {
                    inbox.clear();
                }
            }
            "inbox.open" => {
                let item = item()?;
                match (item.kind, &item.path) {
                    (Kind::Link, _) => {
                        system::open(&item.text);
                    }
                    (Kind::File, Some(path)) => {
                        system::spawn("xdg-open", &[&path.display().to_string()]);
                    }
                    _ => return Err("a note has nothing to open".into()),
                }
                return Ok(Value::Null);
            }
            "inbox.copy" => {
                self.clipboard.set(&item()?.text).await;
                return Ok(Value::Null);
            }
            other => return Err(format!("unknown call {other}")),
        }
        self.inbox_changed();
        Ok(self.inbox.lock().map_or(Value::Null, |inbox| inbox.told()))
    }

    pub(super) async fn clips_asked(&self, session: &Session) {
        let clips = clips::list().await;
        let _ = session.send(&Message::Clips { clips }).await;
    }

    /// The phone takes an entry of the clipboard history: a text goes onto its clipboard, a
    /// picture arrives as a file.
    pub(super) async fn clip_taken(&self, session: &Session, id: &str) {
        match clips::take(id).await {
            Some(Taken::Text(text)) => {
                let _ = session.send(&Message::Clipboard { text }).await;
            }
            Some(Taken::Image(bytes, ending)) => {
                let name = format!("Clipboard {id}.{ending}");
                let mime = Some(format!("image/{ending}"));
                let size = bytes.len() as u64;
                let sent = session
                    .send_file(&name, size, mime, std::io::Cursor::new(bytes), |_| {})
                    .await;
                if let Err(e) = sent {
                    eprintln!("{name} was not sent: {e}");
                }
            }
            None => eprintln!("no entry {id} in the clipboard history"),
        }
    }

    pub(super) async fn find_asked(&self, session: &Session, id: u64, query: &str) {
        let files = find::search(query).await;
        let _ = session.send(&Message::Found { id, files }).await;
    }

    /// Opens a found file on the desktop, or sends it to the phone. Only what `find::resolve`
    /// hands out: a plain file under the home folder, nothing hidden.
    pub(super) async fn found_file(&self, path: &str, send: bool) {
        let Some(file) = find::resolve(path) else {
            return eprintln!("not a file the phone may have: {path}");
        };
        let file = file.display().to_string();
        if send {
            if let Err(e) = self.send_files(vec![file]).await {
                eprintln!("{path} was not sent: {e}");
            }
        } else {
            system::spawn("xdg-open", &[&file]);
        }
    }
}
