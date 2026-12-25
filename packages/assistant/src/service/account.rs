//! The sign-in of the session: `status`, `login`, `logout`, and the token every request takes.

use super::{Params, Res, Service, stream};
use crate::{
    auth::{self, Pending, Poll, Token},
    config,
};
use serde_json::{Value, json};
use std::{
    sync::{Arc, Mutex},
    thread,
    time::Duration,
};

#[derive(Default)]
pub struct Account {
    token: Mutex<Option<Token>>,
    /// Held while the token is refreshed
    refreshing: Mutex<()>,
    pending: Mutex<Option<Pending>>,
}

impl Account {
    pub fn load() -> Self {
        Self::with(auth::load())
    }

    pub fn with(token: Option<Token>) -> Self {
        Self {
            token: Mutex::new(token),
            ..Self::default()
        }
    }

    fn signed_in(&self) -> Result<Token, String> {
        let slot = self.token.lock().map_err(|_| "broken lock")?;
        Ok(slot.clone().ok_or("not signed in; run `glados login`")?)
    }

    pub fn is_signed_in(&self) -> bool {
        self.token.lock().map(|t| t.is_some()).unwrap_or(false)
    }

    /// The server did not take the token: it is not used again
    pub fn outdated(&self) {
        if let Ok(mut slot) = self.token.lock()
            && let Some(t) = slot.as_mut()
        {
            t.until = 0;
        }
    }

    fn set(&self, token: Option<Token>) {
        if let Ok(mut slot) = self.token.lock() {
            *slot = token;
        }
    }
}

pub fn handle(service: &Arc<Service>, p: &Params) -> Option<Res> {
    Some(match p.method.as_str() {
        "status" => Ok(service.status()),
        "login" => service.login(),
        "logout" => {
            service.account.set(None);
            auth::forget();
            // What the staff say from here on is not for this desktop any more
            stream::set(service, false);
            Ok(service.status())
        }
        _ => return None,
    })
}

impl Service {
    pub fn token(&self) -> Result<String, String> {
        let fresh = |t: &Token| auth::now() + 30 < t.until;
        let t = self.account.signed_in()?;
        if fresh(&t) {
            return Ok(t.access);
        }
        // One refresh at a time: the refresh token is good for one. The token itself is not
        // locked meanwhile, so `status` answers although the sign-in server does not.
        let _one = self.account.refreshing.lock().map_err(|_| "broken lock")?;
        let t = self.account.signed_in()?;
        if fresh(&t) {
            return Ok(t.access);
        }
        match auth::refresh(&self.cfg, &t) {
            Ok(n) => {
                let mut slot = self.account.token.lock().map_err(|_| "broken lock")?;
                if slot.is_none() {
                    return Err("signed out; run `glados login`".into());
                }
                // Kept here even when it cannot be written: the old one is used up
                if let Err(e) = auth::store(&n) {
                    eprintln!("warning: the sign-in is not kept: {e}");
                }
                *slot = Some(n.clone());
                Ok(n.access)
            }
            // Only a refresh token the server refuses ends the sign-in. Without an answer (the
            // network not up yet after a start, the server down) it stays, and the next call
            // tries again: forgetting it there signed Livio out at every other start.
            Err(e) if e.rejected => {
                self.account.set(None);
                auth::forget();
                Err(format!("signed out ({}); run `glados login`", e.message))
            }
            Err(e) => {
                eprintln!("sign-in server: {}", e.message);
                Err("the sign-in server does not answer".into())
            }
        }
    }

    pub fn status(&self) -> Value {
        let token = self.account.token.lock().ok().and_then(|t| t.clone());
        let pending = self.account.pending.lock().ok().and_then(|p| p.clone());
        json!({
            "signed_in": token.is_some(),
            "user": token.map(|t| t.user),
            "login": pending,
            "link": self.link.is_up(),
            "configured": self.cfg.glados.is_some() && self.cfg.app.is_some() && self.cfg.issuer.is_some(),
            "config_file": config::file(),
        })
    }

    fn login(self: &Arc<Self>) -> Res {
        if self.account.is_signed_in() {
            return Ok(self.status());
        }
        let shown =
            |p: &Pending| json!({ "code": p.code, "url": p.url, "url_complete": p.url_complete });
        let waits = self.account.pending.lock().ok().and_then(|p| p.clone());
        if let Some(p) = waits.filter(|p| auth::now() < p.until) {
            return Ok(shown(&p));
        }
        let p = auth::start(&self.cfg)?;
        *self.account.pending.lock().map_err(|_| "broken lock")? = Some(p.clone());
        let me = Arc::clone(self);
        let waiting = p.clone();
        thread::spawn(move || me.wait_for_yes(&waiting));
        Ok(shown(&p))
    }

    /// Asks until Livio confirmed the code in the browser
    fn wait_for_yes(&self, waiting: &Pending) {
        let mut interval = waiting.interval;
        loop {
            thread::sleep(Duration::from_secs(interval));
            match auth::poll(&self.cfg, waiting) {
                Poll::Waiting => {}
                Poll::SlowDown => interval += 5,
                Poll::Done(t) => {
                    if let Err(e) = auth::store(&t) {
                        eprintln!("warning: the sign-in is not kept: {e}");
                    }
                    eprintln!("signed in as {}", t.user);
                    self.account.set(Some(t));
                    self.link.reached();
                    break;
                }
                Poll::Failed(e) => {
                    eprintln!("sign-in failed: {e}");
                    break;
                }
            }
        }
        if let Ok(mut slot) = self.account.pending.lock() {
            *slot = None;
        }
    }
}
