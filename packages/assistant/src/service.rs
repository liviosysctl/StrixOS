//! The service of the session: one socket, `$XDG_RUNTIME_DIR/<id>/assistant.sock`, one JSON object
//! per line, as every service of Strix (service/socket.rs).
//!
//! A call: `{"id": 7, "method": "items", "params": {"kind": "todo"}}`. Its answer:
//! `{"id": 7, "result": ...}` or `{"id": 7, "error": "..."}`.
//!
//! Each subject has its module, and its `handle` says which methods there are: `account` the
//! sign-in, `lab` the to-dos, the calendar, the docs and the homelab of the Strix app. `news` shows
//! the messages of the homelab as notifications.

mod account;
mod http;
mod lab;
mod news;
mod params;
mod socket;
#[cfg(test)]
mod tests;

use crate::config::{self, Config};
use account::Account;
use params::Params;
use serde_json::Value;
use std::{sync::Arc, thread};

pub use socket::call;

pub type Res = Result<Value, String>;

pub struct Service {
    cfg: Config,
    account: Account,
}

impl Service {
    fn new(cfg: Config, account: Account) -> Self {
        Self { cfg, account }
    }

    fn handle(self: &Arc<Self>, p: &Params) -> Res {
        account::handle(self, p)
            .or_else(|| lab::handle(self, p))
            .unwrap_or_else(|| Err(format!("unknown method {}", p.method)))
    }
}

pub fn serve() -> Result<(), String> {
    let cfg = Config::load()?;
    let listener = socket::listen()?;
    if cfg.app.is_none() {
        eprintln!(
            "warning: {} does not say where the homelab is; signing in is not possible",
            config::file().display()
        );
    }
    let service = Arc::new(Service::new(cfg, Account::load()));
    let watching = Arc::clone(&service);
    thread::spawn(move || news::watch(&watching));
    socket::serve(&service, listener);
    Ok(())
}
