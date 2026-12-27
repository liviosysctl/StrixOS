//! The service: listens for the phone, keeps the paired devices, and answers the shell.

mod evening;
mod exchange;
mod locked;
mod tell;
mod unlock;
mod watch;

use std::collections::HashMap;
use std::process::ExitCode;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant, SystemTime};

use link::{
    Brand, Endpoint, Event, Fingerprint, Hello, Identity, Incoming, IncomingFile, Invite, Kind,
    Media, Message, Power, Session, Topic, UpdateState, Verdict, control, discovery, touch,
};
use serde_json::{Value, json};
use tokio::sync::Notify;

use crate::clipboard::Clipboard;
use crate::evening::{Machine, Seen, kept::Kept};
use crate::inbox::Inbox;
use crate::input::{Action, Input};
use crate::macros::{self, Book};
use crate::notices::Choices;
use crate::store::Store;
use crate::waiting::Waiting;
use crate::{media, net, paths, system, trial};
use locked::Presence;
use unlock::Unlocks;

/// How long a pairing code on the screen stays valid.
const INVITE_TTL: Duration = Duration::from_secs(300);
/// A phone that lets go of an address so soon has reached the desktop at another one.
const RACE: Duration = Duration::from_secs(3);

struct Phone {
    session: Arc<Session>,
    battery: Option<(u8, bool)>,
    since: Instant,
    /// What it watches, and when it last said so (watch.rs).
    watching: HashMap<Topic, Instant>,
    /// The last it was told of something that is not done now, and when (locked.rs).
    refused: Option<(String, Instant)>,
}

pub struct Daemon {
    brand: Brand,
    hello: Hello,
    fingerprint: Fingerprint,
    port: u16,
    store: Mutex<Store>,
    invite: Mutex<Option<(Invite, Instant)>>,
    phones: Mutex<HashMap<Fingerprint, Phone>>,
    events: control::Events,
    clipboard: Clipboard,
    input: Input,
    media: Mutex<Option<Media>>,
    art: Mutex<Option<(String, String)>>,
    theme: Mutex<Option<Value>>,
    transfers: AtomicU64,
    /// Whether somebody is there and the lock screen is up, as the shell says (locked.rs)
    presence: Mutex<Presence>,
    /// The question in the evening and its plan, what is kept of it, and a bell to look again
    evening: Mutex<Machine>,
    evening_kept: Mutex<Kept>,
    evening_rung: Notify,
    /// The service that lists the open apps is stopped; whoever changes that holds this
    list_rests: tokio::sync::Mutex<bool>,
    /// The shell said who is there
    present: Notify,
    /// The phone's finger for the lock screen (unlock.rs)
    unlocks: Mutex<Unlocks>,
    update: Mutex<Option<UpdateState>>,
    /// The number of the next notice. They rise over a restart too.
    notices: AtomicU64,
    /// The notices no phone has yet, and a signal for when one is added (tell.rs)
    waiting: Mutex<Waiting>,
    noted: tokio::sync::watch::Sender<()>,
    /// Rung when a phone connects or asks for the update: what follows the update looks again.
    arrived: Notify,
    /// Rung when a phone begins to watch the monitor, or the desks or macro keys.
    watched_monitor: Notify,
    watched_desks: Notify,
    macros: Mutex<Book>,
    inbox: Mutex<Inbox>,
    /// A phone is the microphone of the desktop (exchange.rs).
    microphone: AtomicBool,
    /// Which kinds of notice go to the phone (tell.rs)
    choices: Mutex<Choices>,
}

/// Runs the service. A trial (trial.rs) has a `port` of its own and stays unannounced: phones at
/// home look for the real one.
pub async fn run(port: Option<u16>) -> ExitCode {
    let port = port.unwrap_or(link::PORT);
    let brand = Brand::new(&paths::id());
    let state = paths::state();
    let identity = match Identity::load_or_create(&state.join("identity.json")) {
        Ok(identity) => identity,
        Err(e) => {
            eprintln!("no key: {e}");
            return ExitCode::FAILURE;
        }
    };
    let endpoint = match Endpoint::server(identity, brand.clone(), port) {
        Ok(endpoint) => endpoint,
        Err(e) => {
            eprintln!("cannot listen on port {port}: {e}");
            return ExitCode::FAILURE;
        }
    };
    let port = endpoint.port().unwrap_or(port);
    let fingerprint = endpoint.fingerprint();
    let name = net::host_name();
    let _announcement = (!trial::runs()).then(|| {
        discovery::Announcement::start(&brand, fingerprint, &name, port)
            .map_err(|e| eprintln!("not announced on the network: {e}"))
    });
    let kept = Kept::load(state.join("evening.json"));
    // what this desktop can do beyond what both ends always can
    let mut features = link::features();
    features.push(link::EVENING.to_owned());
    if paths::unlock().exists() {
        features.push(link::UNLOCK.to_owned());
    }
    let daemon = Arc::new(Daemon {
        hello: Hello {
            name,
            kind: Kind::Desktop,
            version: env!("CARGO_PKG_VERSION").into(),
            protocol: link::PROTOCOL,
            pair: None,
            wake: net::wake(),
            // Filled in for each connection: the addresses of that moment
            addresses: Vec::new(),
            features,
        },
        brand,
        fingerprint,
        port,
        store: Mutex::new(Store::load(state.join("devices.json"))),
        invite: Mutex::new(None),
        phones: Mutex::new(HashMap::new()),
        events: control::Events::default(),
        clipboard: Clipboard::default(),
        input: Input::start(),
        media: Mutex::new(None),
        art: Mutex::new(None),
        theme: Mutex::new(None),
        transfers: AtomicU64::new(1),
        presence: Mutex::new(Presence::default()),
        evening: Mutex::new(Machine::new(kept.from(), kept.asked())),
        evening_kept: Mutex::new(kept),
        evening_rung: Notify::new(),
        list_rests: tokio::sync::Mutex::new(false),
        present: Notify::new(),
        unlocks: Mutex::new(Unlocks::default()),
        update: Mutex::new(None),
        notices: AtomicU64::new(1000 * tell::now()),
        waiting: Mutex::new(Waiting::default()),
        noted: tokio::sync::watch::Sender::new(()),
        arrived: Notify::new(),
        watched_monitor: Notify::new(),
        watched_desks: Notify::new(),
        macros: Mutex::new(Book::default()),
        inbox: Mutex::new(Inbox::load(paths::data().join("inbox"))),
        microphone: AtomicBool::new(false),
        choices: Mutex::new(Choices::load(state.join("notices.json"))),
    });
    let listener = match control::bind_path(&paths::socket()) {
        Ok(listener) => listener,
        Err(e) => {
            eprintln!("cannot open {}: {e}", paths::socket().display());
            return ExitCode::FAILURE;
        }
    };
    tokio::spawn(control::serve(
        listener,
        daemon.events.clone(),
        daemon.clone(),
    ));
    let _watcher = Clipboard::watch();
    tokio::spawn(daemon.clone().follow_media());
    tokio::spawn(daemon.clone().follow_theme());
    tokio::spawn(daemon.clone().follow_update());
    tokio::spawn(daemon.clone().follow_monitor());
    tokio::spawn(daemon.clone().follow_desks());
    tokio::spawn(daemon.clone().guard());
    tokio::spawn(daemon.clone().follow_evening());

    let Ok(mut term) = tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate())
    else {
        return ExitCode::FAILURE;
    };
    loop {
        tokio::select! {
            incoming = endpoint.incoming() => match incoming {
                Some(incoming) => { tokio::spawn(daemon.clone().connection(incoming)); }
                None => break,
            },
            _ = term.recv() => break,
            _ = tokio::signal::ctrl_c() => break,
        }
    }
    endpoint.close();
    let _ = std::fs::remove_file(paths::socket());
    ExitCode::SUCCESS
}

impl Daemon {
    fn valid_invite(&self) -> Option<Invite> {
        let mut invite = self.invite.lock().ok()?;
        match &*invite {
            Some((current, made)) if made.elapsed() < INVITE_TTL => Some(current.clone()),
            Some(_) => {
                *invite = None;
                None
            }
            None => None,
        }
    }

    async fn connection(self: Arc<Self>, incoming: Incoming) {
        let (mut from, began) = (incoming.remote_address(), Instant::now());
        from.set_ip(from.ip().to_canonical());
        let (conn, fingerprint) = match Endpoint::accept(incoming).await {
            Ok(accepted) => accepted,
            Err(e) if e.let_go() && began.elapsed() < RACE => return,
            Err(e) => {
                let after = tell::took(began.elapsed().as_secs());
                return eprintln!("no connection with {from} after {after}: {e}");
            }
        };
        let known = self
            .store
            .lock()
            .is_ok_and(|s| s.get(&fingerprint).is_some());
        let invite = self.valid_invite();
        let mut paired = false;
        let hello = Hello {
            addresses: net::addresses(self.port),
            ..self.hello.clone()
        };
        let result = link::accept(conn, fingerprint, hello, |peer| {
            if known {
                return Verdict::Known;
            }
            match (&invite, peer.pair.as_deref()) {
                (Some(invite), Some(token)) if invite.accepts(token) => {
                    paired = true;
                    Verdict::Paired
                }
                (_, Some(_)) => Verdict::Refused("the pairing code is no longer valid".into()),
                _ => Verdict::Refused("this phone is not paired with the desktop".into()),
            }
        })
        .await;
        let (session, mut events) = match result {
            Ok(opened) => opened,
            Err(e) => return eprintln!("{} refused: {e}", fingerprint.short()),
        };
        let name = session.peer.name.clone();
        if let Ok(mut store) = self.store.lock() {
            if paired {
                store.add(fingerprint, &name);
            } else {
                store.rename(&fingerprint, &name);
            }
        }
        if paired {
            if let Ok(mut invite) = self.invite.lock() {
                *invite = None;
            }
            self.events.emit("paired", json!({ "name": name }));
            system::notify(
                "Phone paired",
                &format!("{name} is now paired with this desktop."),
                "phone",
                &[],
                |_| {},
            );
        }
        let session = Arc::new(session);
        let replaced = self.phones.lock().ok().and_then(|mut phones| {
            phones.insert(
                fingerprint,
                Phone {
                    session: session.clone(),
                    battery: None,
                    since: Instant::now(),
                    watching: HashMap::new(),
                    refused: None,
                },
            )
        });
        if let Some(old) = replaced {
            old.session.close("replaced");
        }
        self.emit_status();
        eprintln!("{name} connected from {from}");
        // the touchpad first: it must not wait for what greeting the phone takes
        if session.peer.supports("touch") {
            tokio::spawn(self.clone().touch_in(session.clone()));
        }
        tokio::spawn(self.clone().hand_over(fingerprint, session.clone()));
        self.greet(&session).await;
        self.unlock_greet(&session, fingerprint).await;
        self.arrived.notify_one();
        self.evening_rung.notify_one();

        let reason = loop {
            let event = match events.next().await {
                Ok(event) => event,
                Err(reason) => break reason,
            };
            match event {
                Event::Message(message) => self.message(&session, fingerprint, message).await,
                Event::File(file) => {
                    let (daemon, session) = (self.clone(), session.clone());
                    match (file.header.inbox, file.header.scan) {
                        (Some(entry), _) => tokio::spawn(async move {
                            daemon.file_in(session, fingerprint, file, entry).await;
                        }),
                        (None, Some(photo)) => tokio::spawn(async move {
                            daemon.scan_in(session, fingerprint, file, photo).await;
                        }),
                        (None, None) => tokio::spawn(daemon.receive(session, file)),
                    };
                }
                Event::Sound(sound) => {
                    let (daemon, session) = (self.clone(), session.clone());
                    tokio::spawn(async move {
                        daemon.sound_in(session, fingerprint, sound).await;
                    });
                }
            }
        };
        let after = tell::took(began.elapsed().as_secs());
        eprintln!("{name} left {from} after {after}: {reason}");
        if let Ok(mut phones) = self.phones.lock()
            && phones
                .get(&fingerprint)
                .is_some_and(|p| Arc::ptr_eq(&p.session, &session))
        {
            phones.remove(&fingerprint);
            self.unlock_gone(fingerprint);
        }
        self.emit_status();
    }

    /// The touchpad's steps as they come, past the message stream (link::touch). When the phone
    /// goes, what its finger still held is let go.
    async fn touch_in(self: Arc<Self>, session: Arc<Session>) {
        let mut applied = touch::Applied::default();
        while let Ok(datagram) = session.read_datagram().await {
            for touch in applied.take(&datagram) {
                self.input.send(Action::from(touch));
            }
        }
        for touch in applied.release() {
            self.input.send(Action::from(touch));
        }
    }

    /// What a phone needs to know right after connecting.
    async fn greet(&self, session: &Session) {
        let theme = self.theme.lock().ok().and_then(|t| t.clone());
        if let Some(tokens) = theme {
            let _ = session.send(&Message::Theme { tokens }).await;
        }
        let current = self.media.lock().ok().and_then(|m| m.clone());
        let art = self.art.lock().ok().and_then(|a| a.clone());
        if let (Some(media), Some((id, data))) = (&current, art)
            && media.art.as_deref() == Some(id.as_str())
        {
            let _ = session.send(&Message::MediaArt { id, data }).await;
        }
        let _ = session.send(&Message::Media { media: current }).await;
        let (level, muted) = media::volume().await;
        let _ = session.send(&Message::Volume { level, muted }).await;
        let update = self.update.lock().ok().and_then(|u| u.clone());
        if let Some(state) = update
            && session.peer.supports("update")
        {
            let _ = session.send(&Message::Update { state }).await;
        }
        if session.peer.supports("locked") {
            let on = self.is_locked();
            let _ = session.send(&Message::Locked { on }).await;
        }
        self.evening_greet(session).await;
        if session.peer.supports("power") {
            let on = system::awake(&paths::id(), None).await == Seen::Yes;
            let _ = session.send(&Message::Awake { on: Some(on) }).await;
        }
    }

    async fn message(
        self: &Arc<Self>,
        session: &Arc<Session>,
        fingerprint: Fingerprint,
        message: Message,
    ) {
        if !self.may(session, fingerprint, &message).await {
            return;
        }
        match message {
            Message::Battery { level, charging } => {
                if let Ok(mut phones) = self.phones.lock()
                    && let Some(phone) = phones.get_mut(&fingerprint)
                {
                    phone.battery = Some((level, charging));
                }
                self.emit_status();
            }
            Message::Clipboard { text } => self.clipboard.set(&text).await,
            Message::Text { text } => {
                self.clipboard.set(&text).await;
                let title = format!("Text from {}, copied", session.peer.name);
                system::notify(&title, &text, "edit-paste", &[], |_| {});
            }
            Message::Open { url } => {
                if !system::open(&url) {
                    eprintln!("not opened: {url}");
                }
            }
            Message::Power { action } => {
                // what comes next must not wait until the machine has gone to sleep
                let (daemon, session) = (self.clone(), session.clone());
                tokio::spawn(async move { daemon.power(&session, fingerprint, action).await });
            }
            Message::EveningAnswer { id, off, anyway } => {
                let daemon = self.clone();
                tokio::spawn(async move { daemon.evening_answer(id, off, anyway).await });
            }
            Message::UnlockKey { id, key, why } => {
                let why = || why.unwrap_or_else(|| "The phone made no key.".into());
                self.finger_said(fingerprint, id, key.ok_or_else(why));
            }
            Message::UnlockAnswer { id, signature, why } => {
                let why = || Self::finger_refused(why.as_deref());
                self.finger_said(fingerprint, id, signature.ok_or_else(why));
            }
            Message::UnlockForget => {
                let daemon = self.clone();
                tokio::spawn(async move { daemon.unlock_forgotten(fingerprint).await });
            }
            Message::MediaControl { control } => {
                media::control(control).await;
                if matches!(
                    control,
                    link::MediaControl::Volume { .. } | link::MediaControl::Mute
                ) {
                    let (level, muted) = media::volume().await;
                    self.to_phones(&Message::Volume { level, muted }).await;
                }
            }
            Message::Pointer { dx, dy } => self.input.send(Action::Pointer { dx, dy }),
            Message::Scroll { dx, dy } => self.input.send(Action::Scroll { dx, dy }),
            Message::Button { button, pressed } => {
                self.input.send(Action::Button { button, pressed })
            }
            Message::Type { text } => self.input.send(Action::Type(text)),
            Message::Key { key, modifiers } => self.input.send(Action::Key { key, modifiers }),
            Message::UpdateControl { control } => self.update_control(control).await,
            Message::Subscribe { topic, on } => self.subscribe(fingerprint, topic, on),
            Message::Kill { pid, started } => self.end_process(pid, started),
            Message::DeskControl { control } => self.desk_control(&control),
            Message::Macro { id } => self.macro_key(&id),
            Message::Awake { on } => self.awake(on).await,
            Message::Note { id, text } => self.note_in(session, fingerprint, id, &text).await,
            Message::ClipsAsk => self.clips_asked(session).await,
            Message::ClipTake { id } => self.clip_taken(session, &id).await,
            Message::Find { id, query } => self.find_asked(session, id, &query).await,
            Message::FileOpen { path } => self.found_file(&path, false).await,
            Message::FileSend { path } => self.found_file(&path, true).await,
            Message::Received { id } => {
                self.events.emit(
                    "transfer",
                    json!({ "direction": "out", "peer_id": id, "state": "delivered" }),
                );
            }
            _ => {}
        }
    }

    /// Locks, sleeps, turns off or restarts for the phone, which hears why when it does not.
    async fn power(&self, session: &Session, phone: Fingerprint, action: Power) {
        if let Err(reason) = system::power(action).await {
            let what = match action {
                Power::Lock => "lock",
                Power::Sleep => "go to sleep",
                Power::Shutdown => "turn off",
                Power::Reboot => "restart",
            };
            let why = format!("The PC did not {what}. {reason}");
            self.not_done(session, phone, &why).await;
        }
    }

    async fn receive(self: Arc<Self>, session: Arc<Session>, file: IncomingFile) {
        let id = self.transfers.fetch_add(1, Ordering::Relaxed);
        let name = file.header.safe_name();
        let size = file.header.size;
        let events = self.events.clone();
        let mut last = Instant::now();
        let progress_name = name.clone();
        let progress = move |done: u64| {
            if last.elapsed() >= Duration::from_millis(200) || done == size {
                last = Instant::now();
                events.emit(
                    "transfer",
                    json!({ "id": id, "direction": "in", "name": progress_name, "done": done, "size": size, "state": "running" }),
                );
            }
        };
        match link::receive::save(file, &paths::downloads(), progress).await {
            Ok((header, path)) => {
                let _ = session.send(&Message::Received { id: header.id }).await;
                let shown = path
                    .file_name()
                    .map_or(name.clone(), |n| n.to_string_lossy().into_owned());
                self.events.emit(
                    "transfer",
                    json!({ "id": id, "direction": "in", "name": shown, "path": path, "size": size, "state": "done" }),
                );
                let folder = path
                    .parent()
                    .map(|p| p.display().to_string())
                    .unwrap_or_default();
                let file_path = path.display().to_string();
                system::notify(
                    &shown,
                    &format!("from {}", session.peer.name),
                    "document-save",
                    &[("open", "Open"), ("folder", "Show in folder")],
                    move |key| match key.as_str() {
                        "open" => system::spawn("xdg-open", &[&file_path]),
                        "folder" => system::spawn("xdg-open", &[&folder]),
                        _ => {}
                    },
                );
            }
            Err(e) => {
                self.events.emit(
                    "transfer",
                    json!({ "id": id, "direction": "in", "name": name, "state": "failed", "error": e.to_string() }),
                );
            }
        }
    }

    /// The phone that connected last.
    fn phone(&self) -> Option<Arc<Session>> {
        let phones = self.phones.lock().ok()?;
        phones
            .values()
            .max_by_key(|p| p.since)
            .map(|p| p.session.clone())
    }

    async fn to_phones(&self, message: &Message) {
        let sessions: Vec<Arc<Session>> = self
            .phones
            .lock()
            .map(|p| p.values().map(|p| p.session.clone()).collect())
            .unwrap_or_default();
        for session in sessions {
            let _ = session.send(message).await;
        }
    }

    fn status(&self) -> Value {
        // before the phones are held: it looks at them too
        let unlock = self.unlock_status();
        let phones = self.phones.lock();
        let devices: Vec<Value> = self
            .store
            .lock()
            .map(|store| {
                store
                    .devices()
                    .iter()
                    .map(|device| {
                        let live = phones
                            .as_ref()
                            .ok()
                            .and_then(|p| p.get(&device.fingerprint));
                        let address = live.map(|p| p.session.address());
                        let via = address.map(|a| {
                            if link::is_tailnet(&a.ip()) {
                                "tailnet"
                            } else {
                                "home"
                            }
                        });
                        let unlock_why = Self::unlock_why(live);
                        json!({
                            "unlock": unlock_why.is_none(),
                            "unlock_why": unlock_why,
                            "fingerprint": device.fingerprint.encode(),
                            "short": device.fingerprint.short(),
                            "name": device.name,
                            "connected": live.is_some(),
                            "battery": live.and_then(|p| p.battery).map(|b| b.0),
                            "charging": live.and_then(|p| p.battery).is_some_and(|b| b.1),
                            "address": address.map(|a| a.to_string()),
                            "via": via,
                        })
                    })
                    .collect()
            })
            .unwrap_or_default();
        let pairing = self.invite.lock().ok().and_then(|i| {
            i.as_ref().map(|(invite, made)| {
                let uri = invite.uri(&self.brand);
                json!({
                    "uri": uri,
                    "rows": qr_rows(&uri),
                    "expires_in": INVITE_TTL.saturating_sub(made.elapsed()).as_secs(),
                })
            })
        });
        json!({
            "name": self.hello.name,
            "fingerprint": self.fingerprint.short(),
            "devices": devices,
            "pairing": pairing,
            "microphone": self.microphone.load(Ordering::SeqCst),
            "unlock": unlock,
        })
    }

    fn emit_status(&self) {
        self.events.emit("status", self.status());
    }

    fn pair_start(&self) -> Value {
        let invite = Invite::new(self.fingerprint, net::addresses(self.port));
        if let Ok(mut current) = self.invite.lock() {
            *current = Some((invite, Instant::now()));
        }
        self.emit_status();
        self.status()["pairing"].clone()
    }

    async fn send_files(&self, paths: Vec<String>) -> Result<Value, String> {
        let session = self.phone().ok_or("no phone is connected")?;
        let mut count = 0;
        for path in paths {
            let meta = tokio::fs::metadata(&path)
                .await
                .map_err(|e| format!("{path}: {e}"))?;
            if !meta.is_file() {
                return Err(format!("{path} is not a file"));
            }
            let file = tokio::fs::File::open(&path)
                .await
                .map_err(|e| format!("{path}: {e}"))?;
            let name = std::path::Path::new(&path)
                .file_name()
                .map_or_else(|| "file".into(), |n| n.to_string_lossy().into_owned());
            let id = self.transfers.fetch_add(1, Ordering::Relaxed);
            let (session, events, size) = (session.clone(), self.events.clone(), meta.len());
            count += 1;
            tokio::spawn(async move {
                let progress_events = events.clone();
                let progress_name = name.clone();
                let mut last = Instant::now();
                let result = session
                    .send_file(&name, size, None, file, move |done| {
                        if last.elapsed() >= Duration::from_millis(200) || done == size {
                            last = Instant::now();
                            progress_events.emit(
                                "transfer",
                                json!({ "id": id, "direction": "out", "name": progress_name, "done": done, "size": size, "state": "running" }),
                            );
                        }
                    })
                    .await;
                let state = match result {
                    Ok(peer_id) => {
                        json!({ "id": id, "peer_id": peer_id, "direction": "out", "name": name, "size": size, "state": "sent" })
                    }
                    Err(e) => {
                        json!({ "id": id, "direction": "out", "name": name, "state": "failed", "error": e.to_string() })
                    }
                };
                events.emit("transfer", state);
            });
        }
        Ok(json!({ "sending": count }))
    }

    async fn follow_media(self: Arc<Self>) {
        loop {
            if let Some(mut follow) = media::Follow::start() {
                while let Some(state) = follow.next().await {
                    self.set_media(state).await;
                }
            }
            tokio::time::sleep(Duration::from_secs(10)).await;
        }
    }

    async fn set_media(&self, state: Option<Media>) {
        if let Some(id) = state.as_ref().and_then(|m| m.art.clone()) {
            let cached = self
                .art
                .lock()
                .ok()
                .and_then(|a| a.as_ref().map(|(i, _)| i.clone()));
            if cached.as_deref() != Some(id.as_str())
                && let Some(url) = media::art_url().await
                && let Some(data) = media::art(&url).await
            {
                if let Ok(mut art) = self.art.lock() {
                    *art = Some((id.clone(), data.clone()));
                }
                self.to_phones(&Message::MediaArt { id, data }).await;
            }
        }
        if let Ok(mut current) = self.media.lock() {
            *current = state.clone();
        }
        self.to_phones(&Message::Media { media: state }).await;
    }

    /// Hands the theme engine's colours to the phones whenever the plate changes.
    async fn follow_theme(self: Arc<Self>) {
        let path = paths::theme();
        let mut seen: Option<SystemTime> = None;
        loop {
            let modified = tokio::fs::metadata(&path)
                .await
                .and_then(|m| m.modified())
                .ok();
            if modified.is_some() && modified != seen {
                seen = modified;
                let tokens = tokio::fs::read_to_string(&path)
                    .await
                    .ok()
                    .and_then(|text| serde_json::from_str::<Value>(&text).ok());
                if let Some(tokens) = tokens {
                    if let Ok(mut theme) = self.theme.lock() {
                        *theme = Some(tokens.clone());
                    }
                    self.to_phones(&Message::Theme { tokens }).await;
                }
            }
            tokio::time::sleep(Duration::from_secs(3)).await;
        }
    }
}

impl control::Handler for Daemon {
    async fn call(&self, method: String, params: Value) -> Result<Value, String> {
        let text = |key: &str| params.get(key).and_then(Value::as_str).map(str::to_owned);
        match method.as_str() {
            "status" => {
                self.look_unlock().await;
                Ok(self.status())
            }
            "pair.start" => Ok(self.pair_start()),
            "pair.stop" => {
                if let Ok(mut invite) = self.invite.lock() {
                    *invite = None;
                }
                self.emit_status();
                Ok(Value::Null)
            }
            "forget" => {
                let fingerprint = text("fingerprint")
                    .and_then(|f| Fingerprint::decode(&f))
                    .ok_or("which device?")?;
                self.unlock_forgotten(fingerprint).await;
                let removed = self.store.lock().is_ok_and(|mut s| s.remove(&fingerprint));
                let live = self
                    .phones
                    .lock()
                    .ok()
                    .and_then(|mut p| p.remove(&fingerprint));
                if let Some(phone) = live {
                    phone.session.close("forgotten");
                }
                if let Ok(mut waiting) = self.waiting.lock() {
                    waiting.forget(&fingerprint);
                }
                self.emit_status();
                Ok(json!(removed))
            }
            "ring" => {
                self.to_phones(&Message::Ring).await;
                Ok(Value::Null)
            }
            // Settings › Phone: which kinds of notice go to the phone, and the macro keys
            "notices" => Ok(self.choices.lock().map_err(|_| "broken")?.told()),
            "notices.set" => {
                let kind = text("kind").ok_or("which kind?")?;
                let on = params
                    .get("on")
                    .and_then(Value::as_bool)
                    .ok_or("on or off?")?;
                let mut choices = self.choices.lock().map_err(|_| "broken")?;
                choices.set(&kind, on)?;
                Ok(choices.told())
            }
            "macros" => macros::listed(),
            "macros.save" => macros::save(params.get("keys").cloned().unwrap_or(Value::Null)),
            "macros.reset" => macros::reset(),
            "ring.stop" => {
                self.to_phones(&Message::RingStop).await;
                Ok(Value::Null)
            }
            "send.files" => {
                let paths: Vec<String> = params
                    .get("paths")
                    .and_then(Value::as_array)
                    .map(|a| {
                        a.iter()
                            .filter_map(Value::as_str)
                            .map(str::to_owned)
                            .collect()
                    })
                    .unwrap_or_default();
                self.send_files(paths).await
            }
            "send.clipboard" => {
                let text = Clipboard::current()
                    .await
                    .ok_or("the clipboard holds no text")?;
                self.phone().ok_or("no phone is connected")?;
                self.to_phones(&Message::Clipboard { text }).await;
                Ok(Value::Null)
            }
            "send.text" => {
                let text = text("text").ok_or("no text")?;
                self.to_phones(&Message::Text { text }).await;
                Ok(Value::Null)
            }
            "send.url" => {
                let url = text("url").ok_or("no link")?;
                self.to_phones(&Message::Open { url }).await;
                Ok(Value::Null)
            }
            "clipboard.changed" => {
                if !self.is_locked()
                    && let Some(text) = text("text")
                    && let Some(text) = self.clipboard.changed(text).await
                {
                    self.to_phones(&Message::Clipboard { text }).await;
                }
                Ok(Value::Null)
            }
            "presence" => {
                self.presence(&params);
                Ok(Value::Null)
            }
            "notice.command" => Ok(json!(self.command_ended(&params).await)),
            "notice.desktop" => Ok(json!(self.desktop_notified(&params).await)),
            "notice.login" => Ok(json!(self.logged_in(&params).await)),
            evening if evening == "evening" || evening.starts_with("evening.") => {
                self.evening_call(evening, &params).await
            }
            unlock if unlock == "unlock" || unlock.starts_with("unlock.") => {
                self.unlock_call(unlock, &params).await
            }
            inbox if inbox == "inbox" || inbox.starts_with("inbox.") => {
                self.inbox_call(inbox, &params).await
            }
            other => Err(format!("unknown call {other}")),
        }
    }
}

/// The QR code of `text` as rows of 0 and 1, drawn by the shell in the theme's colours. With the
/// least error correction: a screen has no damage to make up for, and fewer modules are larger
/// ones for the camera of the phone.
fn qr_rows(text: &str) -> Vec<String> {
    let Ok(code) = qrcode::QrCode::with_error_correction_level(text.as_bytes(), qrcode::EcLevel::L)
    else {
        return Vec::new();
    };
    let width = code.width();
    code.to_colors()
        .chunks(width)
        .map(|row| {
            row.iter()
                .map(|c| if *c == qrcode::Color::Dark { '1' } else { '0' })
                .collect()
        })
        .collect()
}
