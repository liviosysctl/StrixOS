//! The socket: one JSON object per line, as on the socket of the link.
//!
//! `{"id": 1, "method": "ask"}` → `{"id": 1, "result": {"text": …, "phone": …}}` or
//! `{"id": 1, "error": "Your password, please", "why": "password"}`.
//!
//! Every user may connect; who it is says the kernel, and what they may says the verifier.

use std::collections::HashMap;
use std::io::{BufRead, BufReader, Read, Result, Write};
use std::os::fd::FromRawFd;
use std::os::unix::net::{UnixListener, UnixStream};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};
use std::time::Duration;

use data_encoding::BASE64;
use nix::sys::socket::{getsockopt, sockopt::PeerCredentials};
use serde_json::{Value, json};

use crate::machine::Machine;
use crate::state::Phone;
use crate::verify::{LIVES, No, Verifier};

/// No line is longer.
const LONGEST: u64 = 4096;
/// One user holds at most this many connections, so none can keep the others out.
const EACH: usize = 4;
/// Whoever has no phone here gets an answer, but nobody waits long for the question.
const STRANGER: Duration = Duration::from_secs(2);

/// The socket systemd opened (modules/desktop/unlock.nix).
pub fn from_systemd() -> Option<UnixListener> {
    let is = |name: &str, value: String| std::env::var(name).is_ok_and(|v| v == value);
    if !is("LISTEN_PID", std::process::id().to_string()) || !is("LISTEN_FDS", "1".into()) {
        return None;
    }
    // SAFETY: systemd hands exactly this one over, and nothing else here takes it
    Some(unsafe { UnixListener::from_raw_fd(3) })
}

pub fn serve<M: Machine>(listener: &UnixListener, verifier: Verifier<M>) -> Result<()> {
    let shared = Arc::new(Shared {
        verifier: Mutex::new(verifier),
        users: Mutex::new(HashMap::new()),
    });
    let lines = AtomicU64::new(1);
    loop {
        let (stream, _) = listener.accept()?;
        let Ok(peer) = getsockopt(&stream, PeerCredentials) else {
            continue;
        };
        let Some(seat) = Seat::take(&shared, peer.uid()) else {
            continue;
        };
        let line = lines.fetch_add(1, Ordering::Relaxed);
        // no thread to be had: the connection closes, nothing is asked
        let _ = std::thread::Builder::new().spawn(move || {
            let _ = client(&seat, line, &stream);
            hold(&seat.shared.verifier).gone(line);
        });
    }
}

struct Shared<M> {
    verifier: Mutex<Verifier<M>>,
    users: Mutex<HashMap<u32, usize>>,
}

/// A panic ends the program (Cargo.toml), so no lock is ever left broken.
fn hold<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(PoisonError::into_inner)
}

/// One connection of a user, given back with it.
struct Seat<M> {
    shared: Arc<Shared<M>>,
    uid: u32,
}

impl<M> Seat<M> {
    fn take(shared: &Arc<Shared<M>>, uid: u32) -> Option<Self> {
        let mut users = hold(&shared.users);
        let taken = users.entry(uid).or_default();
        if *taken >= EACH {
            return None;
        }
        *taken += 1;
        Some(Self {
            shared: shared.clone(),
            uid,
        })
    }
}

impl<M> Drop for Seat<M> {
    fn drop(&mut self) {
        let mut users = hold(&self.shared.users);
        if let Some(taken) = users.get_mut(&self.uid) {
            *taken -= 1;
            if *taken == 0 {
                users.remove(&self.uid);
            }
        }
    }
}

fn client<M: Machine>(seat: &Seat<M>, line: u64, stream: &UnixStream) -> Result<()> {
    let known = {
        let verifier = hold(&seat.shared.verifier);
        verifier.is_root(seat.uid) || verifier.owner() == Some(seat.uid)
    };
    // the phone may take as long as the question lives, and the late answer hears that it is late
    let patience = if known {
        Duration::from_secs(LIVES + 5)
    } else {
        STRANGER
    };
    stream.set_read_timeout(Some(patience))?;
    stream.set_write_timeout(Some(STRANGER))?;
    let mut writer = stream;
    let mut reader = BufReader::new(stream);
    loop {
        let mut text = Vec::new();
        reader.by_ref().take(LONGEST).read_until(b'\n', &mut text)?;
        if text.pop() != Some(b'\n') {
            return Ok(());
        }
        let Ok(call) = serde_json::from_slice::<Value>(&text) else {
            return Ok(());
        };
        let method = call["method"].as_str().unwrap_or_default();
        let answered = answer(seat, line, method, &call["params"]);
        let answer = match answered {
            Ok(result) => json!({ "id": call["id"], "result": result }),
            Err(no) => json!({ "id": call["id"], "error": no.words(), "why": no.why() }),
        };
        writer.write_all(format!("{answer}\n").as_bytes())?;
    }
}

fn answer<M: Machine>(
    seat: &Seat<M>,
    line: u64,
    method: &str,
    params: &Value,
) -> std::result::Result<Value, No> {
    let uid = seat.uid;
    let mut verifier = hold(&seat.shared.verifier);
    match method {
        "status" => Ok(verifier.status(uid)),
        "ask" => {
            let (text, phone) = verifier.ask(uid, line)?;
            Ok(json!({ "text": text, "phone": phone }))
        }
        "answer" => {
            let signature = params["signature"].as_str().unwrap_or_default();
            // what is no base64 is no signature, and still ends the question
            let signature = BASE64.decode(signature.as_bytes()).unwrap_or_default();
            verifier.answer(uid, line, &signature)?;
            Ok(json!({ "ok": true }))
        }
        "password" => verifier.password(uid).map(|()| Value::Null),
        "login" => {
            let who = params["uid"].as_u64().and_then(|uid| uid.try_into().ok());
            verifier.login(uid, who.ok_or(No::Unfit)?).map(Value::from)
        }
        "enrol" => {
            // who may comes before what it is
            verifier.may_enrol(uid)?;
            let phone: Phone = serde_json::from_value(params.clone()).map_err(|_| No::Unfit)?;
            verifier.enrol(uid, phone).map(|()| Value::Null)
        }
        "withdraw" => verifier.withdraw(uid).map(Value::from),
        _ => Err(No::Unfit),
    }
}
