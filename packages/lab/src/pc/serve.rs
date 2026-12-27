//! The user service: holds the sign-in and the line to the homelab, and answers the shell, the app
//! and the command over `lab.sock`. Beside what every device has (`Lab::call`) it knows
//!
//!   status                 the account and the first page as last known, without asking anybody
//!   paid {id, on}          ticks a bill, or takes the tick off again
//!   paid.elsewhere         the bills paid on another device that no window has shown; each once
//!
//! and tells of `account`, `home`, `document`, `morning`, `paid.elsewhere` (there are such) and
//! `shell.browse` (a sign-in wants this page in the browser).

use std::os::unix::fs::PermissionsExt;
use std::sync::Arc;

use lab::{Change, Lab, Setup};
use link::control::{self, Events, Handler};
use serde_json::{Value, json};
use tokio::signal::unix::{SignalKind, signal};
use tokio::sync::broadcast::error::RecvError;

use crate::elsewhere::Elsewhere;
use crate::keyring::Keyring;
use crate::{config, machine, paths};

struct Desk {
    lab: Arc<Lab>,
    elsewhere: Elsewhere,
}

/// The tokens stand in the memory of this process: no core dump keeps it, and no other program of
/// the same user reads it. The unit says the same for a crash before this (modules/desktop/lab.nix).
fn keep_memory_to_itself() -> Result<(), String> {
    // SAFETY: this call takes plain numbers and changes nothing but a flag of this process
    if unsafe { libc::prctl(libc::PR_SET_DUMPABLE, 0, 0, 0, 0) } == 0 {
        return Ok(());
    }
    let why = std::io::Error::last_os_error();
    Err(format!("cannot keep its memory to itself: {why}"))
}

pub fn run(keyring: Keyring) -> Result<(), String> {
    keep_memory_to_itself()?;
    let path = paths::config();
    let Some(homelab) = config::read(&path)? else {
        println!("no homelab is set up in {}", path.display());
        return Ok(());
    };
    let runtime = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .enable_all()
        .build()
        .map_err(|e| e.to_string())?;
    runtime.block_on(serve(homelab, keyring))
}

async fn serve(homelab: config::Homelab, keyring: Keyring) -> Result<(), String> {
    let state = paths::state();
    let owner_only = std::fs::Permissions::from_mode(0o700);
    std::fs::create_dir_all(&state)
        .and_then(|()| std::fs::set_permissions(&state, owner_only))
        .map_err(|e| format!("cannot use {}: {e}", state.display()))?;
    // two with the same sign-in would end it for each other
    let only = std::fs::File::create(state.join("lock")).map_err(|e| e.to_string())?;
    only.try_lock()
        .map_err(|_| "it runs already for this user".to_owned())?;

    let trial = keyring.is_trial();
    let events = Events::default();
    let lab = Lab::start(
        Setup {
            dir: state.clone(),
            lists: paths::lists(),
            auth: homelab.issuer,
            app: homelab.app,
            client: homelab.client,
            device: "pc",
            vault: Box::new(keyring),
            authorities: rustls_native_certs::load_native_certs()
                .certs
                .iter()
                .map(|authority| authority.to_vec())
                .collect(),
            outside: "shell",
        },
        events.clone(),
    );
    let desk = Arc::new(Desk {
        lab: lab.clone(),
        elsewhere: Elsewhere::load(state.join("seen.json")),
    });
    tokio::spawn(desk.clone().follow());
    if trial {
        lab.front(true);
    } else {
        tokio::spawn(machine::follow(lab.clone()));
    }

    let socket = paths::socket();
    let listener = control::bind_path(&socket)
        .map_err(|e| format!("cannot listen at {}: {e}", socket.display()))?;
    let mut end = signal(SignalKind::terminate()).map_err(|e| e.to_string())?;
    tokio::select! {
        () = control::serve(listener, events, desk) => {}
        _ = end.recv() => {}
        _ = tokio::signal::ctrl_c() => {}
    }
    let _ = std::fs::remove_file(socket);
    // the machine may be going off: a new token that is on its way is waited for
    lab.rest().await;
    Ok(())
}

impl Desk {
    /// Compares each new first page with the bills that were open.
    async fn follow(self: Arc<Self>) {
        let mut changes = self.lab.changes();
        loop {
            match changes.recv().await {
                Ok(Change::Home(home)) => self.look_up(&home).await,
                Ok(_) => {}
                Err(RecvError::Lagged(_)) => self.lab.look_again(),
                Err(RecvError::Closed) => return,
            }
        }
    }

    async fn look_up(&self, home: &Value) {
        let mut news = false;
        for id in self.elsewhere.compare(home) {
            let found = self.lab.call("document", &json!({ "id": id })).await;
            if let Some(Ok(answer)) = found
                && answer["kept"] == false
            {
                news |= self.elsewhere.ended(id, &answer["data"]);
            }
        }
        if news {
            self.lab.events().emit("paid.elsewhere", Value::Null);
        }
    }

    async fn pay(&self, params: &Value) -> Result<Value, String> {
        let id = params["id"].as_i64().ok_or("no document")?;
        let on = params["on"].as_bool().ok_or("neither paid nor unpaid")?;
        let paid = self.lab.change(id, &json!({ "paid": on })).await;
        paid.map_err(|fault| fault.text())
    }
}

impl Handler for Desk {
    async fn call(&self, method: String, params: Value) -> Result<Value, String> {
        match method.as_str() {
            "status" => Ok(self.lab.status()),
            "paid" => self.pay(&params).await,
            "paid.elsewhere" => Ok(json!(self.elsewhere.take())),
            _ => {
                let answer = self.lab.call(&method, &params).await;
                if method == "account.sign_out" {
                    self.elsewhere.clear();
                }
                answer.unwrap_or_else(|| Err(format!("unknown method: {method}")))
            }
        }
    }
}
