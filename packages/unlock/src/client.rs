//! The other side of the socket: what the lock screen's PAM service, the login and Settings start.

use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::UnixStream;
use std::path::{Path, PathBuf};
use std::time::Duration;

use serde_json::{Value, json};

use crate::ID;
use crate::verify::LIVES;

/// What the lock screen says when nothing better is known.
const SILENT: &str = "The phone did not answer";
/// For everything that is answered at once. A login waits no longer for this.
const SOON: Duration = Duration::from_secs(3);

pub fn socket() -> PathBuf {
    PathBuf::from(format!("/run/{ID}/unlock.sock"))
}

/// The socket of the link of this user (packages/link/src/service/paths.rs). PAM hands on no
/// XDG_RUNTIME_DIR.
pub fn link_of(uid: u32) -> PathBuf {
    PathBuf::from(format!("/run/user/{uid}/{ID}/link.sock"))
}

/// One connection, one call at a time.
pub struct Line {
    reader: BufReader<UnixStream>,
    calls: u64,
}

impl Line {
    pub fn open(path: &Path) -> Result<Self, String> {
        let stream = UnixStream::connect(path)
            .map_err(|_| format!("nothing answers at {}", path.display()))?;
        stream
            .set_write_timeout(Some(SOON))
            .map_err(|e| e.to_string())?;
        Ok(Self {
            reader: BufReader::new(stream),
            calls: 0,
        })
    }

    pub fn call(
        &mut self,
        method: &str,
        params: &Value,
        patience: Duration,
    ) -> Result<Value, String> {
        self.calls += 1;
        let call = json!({ "id": self.calls, "method": method, "params": params });
        let stream = self.reader.get_mut();
        let said = stream
            .set_read_timeout(Some(patience))
            .and_then(|()| stream.write_all(format!("{call}\n").as_bytes()));
        said.map_err(|e| e.to_string())?;
        loop {
            let mut text = String::new();
            // the read ends after `patience`, whatever else the link tells meanwhile: events are
            // rare, and the verifier has a clock of its own
            if self.reader.read_line(&mut text).unwrap_or(0) == 0 {
                return Err(SILENT.into());
            }
            let Ok(answer) = serde_json::from_str::<Value>(&text) else {
                continue;
            };
            if answer["id"] != json!(self.calls) {
                continue;
            }
            return match answer["error"].as_str() {
                Some(error) => Err(error.to_owned()),
                None => Ok(answer["result"].clone()),
            };
        }
    }
}

/// One call to the verifier.
pub fn call(socket: &Path, method: &str, params: &Value) -> Result<Value, String> {
    Line::open(socket)?.call(method, params, SOON)
}

/// Carries the question from the verifier to the link and the signature back. `Ok` only when the
/// verifier said so. The link hears how it ended, for the lock screen and for the phone.
pub fn ask(verifier: &Path, link: &Path) -> Result<(), String> {
    let mut link = Line::open(link).ok();
    let done = carry(verifier, link.as_mut());
    if let Some(link) = &mut link {
        let over = json!({ "unlocked": done.is_ok(), "why": done.as_ref().err() });
        // the lock opens also when the link does not hear of it
        let _ = link.call("unlock.over", &over, Duration::from_secs(1));
    }
    done
}

fn carry(verifier: &Path, link: Option<&mut Line>) -> Result<(), String> {
    let link = link.ok_or(SILENT)?;
    // asked for on this connection, so its end without an answer counts
    let mut verifier = Line::open(verifier)?;
    let question = verifier.call("ask", &Value::Null, SOON)?;
    let answer = link.call("unlock.ask", &question, Duration::from_secs(LIVES))?;
    let answer = json!({ "signature": answer["signature"] });
    let checked = verifier.call("answer", &answer, SOON)?;
    if checked["ok"] == json!(true) {
        Ok(())
    } else {
        Err(SILENT.into())
    }
}
