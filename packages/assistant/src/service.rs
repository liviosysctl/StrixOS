//! The service of the session: one socket, `$XDG_RUNTIME_DIR/<id>/assistant.sock`, one JSON object
//! per line, as every service of Strix (service/socket.rs).
//!
//! A call: `{"id": 7, "method": "say", "params": {"talk": "…", "text": "was steht heute an?"}}`.
//! Its answer: `{"id": 7, "result": ...}` or `{"id": 7, "error": "..."}`. Beside them come the
//! events of the staff service, `{"event": "delta", "data": {...}}` (service/stream.rs).
//!
//! Each subject has its module, and its `handle` says which methods there are:
//! `account` the sign-in, `talks` the staff and what is said, `desk` what they do on this desktop,
//! `files`, `clipboard` and `window` what goes into a talk and comes out of it, `dictation`,
//! `workplace` their desktops on the lab, `projects`, and `lab` the to-dos, the calendar and the homelab of the Strix app.

mod account;
mod cache;
mod clipboard;
mod desk;
mod dictation;
mod files;
mod http;
mod lab;
mod news;
mod params;
mod projects;
mod socket;
mod stream;
mod talks;
#[cfg(test)]
mod tests;
mod window;
mod workplace;

use crate::{
    config::{self, Config},
    desktop::cursors,
};
use account::Account;
use params::Params;
use serde_json::Value;
use std::{sync::Arc, thread};

pub use socket::{Line, call};

pub type Res = Result<Value, String>;

pub struct Service {
    cfg: Config,
    account: Account,
    clients: socket::Clients,
    link: stream::Link,
    desk: desk::Desk,
    dictation: dictation::Dictation,
}

impl Service {
    fn new(cfg: Config, account: Account) -> Self {
        Self {
            cfg,
            account,
            clients: Default::default(),
            link: Default::default(),
            desk: Default::default(),
            dictation: Default::default(),
        }
    }

    fn handle(self: &Arc<Self>, p: &Params) -> Res {
        account::handle(self, p)
            .or_else(|| talks::handle(self, p))
            .or_else(|| desk::handle(self, p))
            .or_else(|| files::handle(self, p))
            .or_else(|| clipboard::handle(self, p))
            .or_else(|| window::handle(self, p))
            .or_else(|| dictation::handle(self, p))
            .or_else(|| workplace::handle(self, p))
            .or_else(|| projects::handle(self, p))
            .or_else(|| lab::handle(self, p))
            .unwrap_or_else(|| Err(format!("unknown method {}", p.method)))
    }
}

pub fn serve() -> Result<(), String> {
    let cfg = Config::load()?;
    let listener = socket::listen()?;
    if cfg.glados.is_none() {
        eprintln!(
            "warning: {} does not say where the homelab is; signing in is not possible",
            config::file().display()
        );
    }
    // A task of a service that ended in the middle of it is over
    cursors::clear();
    let service = Arc::new(Service::new(cfg, Account::load()));
    let listening = Arc::clone(&service);
    thread::spawn(move || stream::keep(&listening));
    let watching = Arc::clone(&service);
    thread::spawn(move || news::watch(&watching));
    socket::serve(&service, listener);
    Ok(())
}
