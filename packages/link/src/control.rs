//! The local socket a user interface talks to, on the desktop (Quickshell) and on the phone
//! (the app's window) alike: one JSON object per line.
//!
//! A call: `{"id": 7, "method": "status", "params": {}}`.
//! Its answer: `{"id": 7, "result": ...}` or `{"id": 7, "error": "..."}`.
//! A message of the service itself: `{"event": "devices", "data": ...}`.
//!
//! Only processes of the same user may connect.

use std::future::Future;
use std::sync::Arc;

use serde_json::{Value, json};
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};
use tokio::net::{UnixListener, UnixStream};
use tokio::sync::{broadcast, mpsc};

/// Answers the calls of an interface.
pub trait Handler: Send + Sync + 'static {
    fn call(
        &self,
        method: String,
        params: Value,
    ) -> impl Future<Output = Result<Value, String>> + Send;
}

/// Sends events to every connected interface.
#[derive(Clone)]
pub struct Events {
    tx: broadcast::Sender<String>,
}

impl Default for Events {
    fn default() -> Self {
        Self {
            tx: broadcast::channel(256).0,
        }
    }
}

impl Events {
    pub fn emit(&self, event: &str, data: Value) {
        let _ = self
            .tx
            .send(json!({ "event": event, "data": data }).to_string());
    }
}

/// Binds a socket file, replacing a stale one; the folder is made readable by the owner only.
pub fn bind_path(path: &std::path::Path) -> std::io::Result<UnixListener> {
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir)?;
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            std::fs::set_permissions(dir, std::fs::Permissions::from_mode(0o700))?;
        }
    }
    let _ = std::fs::remove_file(path);
    UnixListener::bind(path)
}

/// Binds a socket in the abstract namespace (Linux and Android): no file, gone with the process.
#[cfg(any(target_os = "linux", target_os = "android"))]
pub fn bind_abstract(name: &str) -> std::io::Result<UnixListener> {
    #[cfg(target_os = "android")]
    use std::os::android::net::SocketAddrExt;
    #[cfg(target_os = "linux")]
    use std::os::linux::net::SocketAddrExt;
    let addr = std::os::unix::net::SocketAddr::from_abstract_name(name.as_bytes())?;
    let listener = std::os::unix::net::UnixListener::bind_addr(&addr)?;
    listener.set_nonblocking(true)?;
    UnixListener::from_std(listener)
}

/// Accepts interfaces until the listener fails.
pub async fn serve<H: Handler>(listener: UnixListener, events: Events, handler: Arc<H>) {
    let own_uid = unsafe { libc::getuid() };
    loop {
        let Ok((stream, _)) = listener.accept().await else {
            continue;
        };
        if !stream.peer_cred().is_ok_and(|c| c.uid() == own_uid) {
            continue;
        }
        tokio::spawn(client(stream, events.tx.subscribe(), handler.clone()));
    }
}

async fn client<H: Handler>(
    stream: UnixStream,
    mut events: broadcast::Receiver<String>,
    handler: Arc<H>,
) {
    let (read, mut write) = stream.into_split();
    let (answers, mut answered) = mpsc::channel::<String>(64);
    let writer = tokio::spawn(async move {
        loop {
            let line = tokio::select! {
                line = answered.recv() => match line { Some(l) => l, None => break },
                event = events.recv() => match event {
                    Ok(l) => l,
                    Err(broadcast::error::RecvError::Lagged(_)) => continue,
                    Err(_) => break,
                },
            };
            if write
                .write_all(format!("{line}\n").as_bytes())
                .await
                .is_err()
            {
                break;
            }
        }
    });
    let mut lines = BufReader::new(read).lines();
    while let Ok(Some(line)) = lines.next_line().await {
        let Ok(call) = serde_json::from_str::<Value>(&line) else {
            continue;
        };
        let id = call.get("id").cloned().unwrap_or(Value::Null);
        let method = call
            .get("method")
            .and_then(Value::as_str)
            .unwrap_or_default()
            .to_owned();
        let params = call.get("params").cloned().unwrap_or(Value::Null);
        let (handler, answers) = (handler.clone(), answers.clone());
        tokio::spawn(async move {
            let answer = match handler.call(method, params).await {
                Ok(result) => json!({ "id": id, "result": result }),
                Err(error) => json!({ "id": id, "error": error }),
            };
            let _ = answers.send(answer.to_string()).await;
        });
    }
    writer.abort();
}
