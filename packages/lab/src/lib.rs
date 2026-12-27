//! The homelab from a device: one small service (`strix-app`) that holds the keys to Paperless and
//! the others. Everything an app knows of documents and bills comes through here; no window ever
//! speaks to the homelab itself, and none sees a token.
//!
//! The phone and the desktop take the same code. What is different is handed in (`Setup`): the
//! addresses, where the sign-in is sealed, where the lists lie. What only one of them does (the
//! phone sends scans, the desktop says what was paid while it was off) stays with it: it asks the
//! service through [`Lab::ask`] and hears of everything through [`Lab::changes`].
//!
//! Only one program of a device may hold the sign-in: Authelia gives a new refresh token with each
//! use and ends the whole sign-in when an old one comes again.

mod changes;
pub mod http;
mod kept;
mod read;
mod session;

use std::collections::BTreeSet;
use std::path::PathBuf;
use std::sync::atomic::AtomicBool;
use std::sync::{Arc, Mutex, MutexGuard, PoisonError, Weak};
use std::time::Duration;

use link::control;
use reqwest::{Client, RequestBuilder, Response, StatusCode};
use serde_json::{Value, json};
use tokio::sync::{Notify, broadcast, watch};

use http::Fault;
pub use kept::{Kept, Page};
use session::Session;
pub use session::{NoVault, Shut, Vault};

/// The lists of documents the service has.
pub const VIEWS: [&str; 3] = ["new", "bills", "look"];
/// How long a question to the service may take before what was kept is shown.
pub const PATIENCE: Duration = Duration::from_secs(20);

fn lock<T>(what: &Mutex<T>) -> MutexGuard<'_, T> {
    what.lock().unwrap_or_else(PoisonError::into_inner)
}

/// Where and as what this runs.
pub struct Setup {
    /// The folder for the sealed sign-in
    pub dir: PathBuf,
    /// The folder for the lists that were read last
    pub lists: PathBuf,
    /// The addresses of Authelia and of the service, without a slash at the end
    pub auth: String,
    pub app: String,
    /// The name Authelia knows the app by
    pub client: String,
    /// How the device names itself to the service: `phone` or `pc`
    pub device: &'static str,
    pub vault: Box<dyn Vault>,
    /// The certificate authorities to trust, each in DER
    pub authorities: Vec<Vec<u8>>,
    /// In front of the events that ask the system for something (`browse`), so that whoever can
    /// do it finds them
    pub outside: &'static str,
}

/// What the program around it may want to know.
#[derive(Debug, Clone)]
pub enum Change {
    /// Somebody signed in or out, or the sign-in is over
    Account,
    /// The document of this number changed, here or elsewhere, or is gone
    Document(i64),
    /// The first page, as the service just gave it
    Home(Value),
}

pub struct Lab {
    me: Weak<Lab>,
    device: &'static str,
    outside: &'static str,
    client: String,
    auth: String,
    app: String,
    http: Client,
    events: control::Events,
    changes: broadcast::Sender<Change>,
    runtime: tokio::runtime::Handle,
    session: Session,
    kept: Kept,
    /// Somebody looks, or would: only then the line to the service is open
    front: watch::Sender<bool>,
    /// The service was out of reach at the last try, and that was said
    away: AtomicBool,
    /// Somebody signed in
    signed: Notify,
    /// The network changed: what waited for it may try again at once
    reachable: Notify,
    /// Something changed, the first page is to be read again
    stale: Notify,
    /// The documents that changed since it was read
    touched: Mutex<BTreeSet<i64>>,
}

impl Lab {
    /// Must run inside a runtime. Nothing is listened to before [`Lab::front`].
    pub fn start(setup: Setup, events: control::Events) -> Arc<Self> {
        let https = setup.auth.starts_with("https:") && setup.app.starts_with("https:");
        let lab = Arc::new_cyclic(|me| Self {
            me: me.clone(),
            device: setup.device,
            outside: setup.outside,
            client: setup.client,
            http: http::client(&setup.authorities, https),
            events,
            changes: broadcast::channel(64).0,
            runtime: tokio::runtime::Handle::current(),
            session: Session::load(&setup.dir, setup.vault),
            kept: Kept::new(&setup.lists),
            front: watch::Sender::new(false),
            away: AtomicBool::new(false),
            signed: Notify::new(),
            reachable: Notify::new(),
            stale: Notify::new(),
            touched: Mutex::default(),
            auth: setup.auth,
            app: setup.app,
        });
        tokio::spawn(lab.clone().listen());
        tokio::spawn(lab.clone().freshen());
        tokio::spawn(lab.clone().tend_session());
        lab
    }

    pub fn app(&self) -> &str {
        &self.app
    }

    pub fn kept(&self) -> &Kept {
        &self.kept
    }

    pub fn events(&self) -> &control::Events {
        &self.events
    }

    pub fn changes(&self) -> broadcast::Receiver<Change> {
        self.changes.subscribe()
    }

    /// Whether the line to the service is to be open: while the window of a phone is in front, on
    /// a desktop while it is awake.
    pub fn front(&self, on: bool) {
        self.front
            .send_if_modified(|before| std::mem::replace(before, on) != on);
    }

    /// The device joined another network.
    pub fn network(&self) {
        self.reachable.notify_one();
    }

    /// What a window needs to draw its first picture, without asking anybody.
    pub fn status(&self) -> Value {
        json!({
            "account": self.session.json(),
            "home": self.kept.get("home").map(|page| page.answer(true)),
        })
    }

    fn after_sign_in(&self) {
        self.signed.notify_one();
        self.tell(Change::Account);
        self.look_again();
    }

    fn tell(&self, change: Change) {
        let _ = self.changes.send(change);
    }

    /// Asks whoever runs this for something the system has to do.
    pub fn ask_outside(&self, what: &str, with: Value) {
        self.events.emit(&format!("{}.{what}", self.outside), with);
    }

    /// Asks the service with a token that is good; a token it no longer takes is renewed once.
    pub async fn ask(
        &self,
        make: impl Fn(&Client, &str) -> RequestBuilder,
    ) -> Result<Response, Fault> {
        let token = self.access().await?;
        let make = |token: &str| make(&self.http, token).header("X-Strix-Device", self.device);
        let response = make(&token).send().await?;
        if response.status() != StatusCode::UNAUTHORIZED {
            return Ok(response);
        }
        let token = self.renew(&token).await?;
        let response = make(&token).send().await?;
        if response.status() == StatusCode::UNAUTHORIZED {
            self.expired(&token);
            return Err(Fault::SignedOut);
        }
        Ok(response)
    }

    /// Answers the calls every window has; `None` for a call it does not know.
    pub async fn call(&self, method: &str, params: &Value) -> Option<Result<Value, String>> {
        let lab = self.me.upgrade()?;
        let text = |key: &str| params.get(key).and_then(Value::as_str).unwrap_or_default();
        Some(match method {
            "account" => Ok(self.session.json()),
            "account.sign_in" => {
                lab.sign_in();
                Ok(Value::Null)
            }
            "account.stop" => {
                self.sign_in_stop();
                Ok(Value::Null)
            }
            // the page with the code once more, for who closed it
            "account.browse" => {
                self.sign_in_browse();
                Ok(Value::Null)
            }
            "account.sign_out" => {
                self.sign_out().await;
                Ok(Value::Null)
            }
            "home" => Ok(self.home().await),
            "documents" => Ok(self.documents(params).await),
            "documents.kept" => Ok(self
                .kept
                .get(&format!("documents-{}", text("view")))
                .map_or(Value::Null, |page| page.answer(true))),
            "document" => match params.get("id").and_then(Value::as_i64) {
                Some(id) => Ok(self.document(id).await),
                None => Err("no document".into()),
            },
            _ => return None,
        })
    }
}
