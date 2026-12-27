//! The local socket a user interface talks to, on the desktop (Quickshell) and on the phone
//! (the app's window) alike: one JSON object per line.
//!
//! A call: `{"id": 7, "method": "status", "params": {}}`.
//! Its answer: `{"id": 7, "result": ...}` or `{"id": 7, "error": "..."}`.
//! A call without an id is a notification: it has no answer, and it is done before the next line
//! is read, so notifications keep their order. Only what is done at once may come so (the steps
//! of the touchpad); calls run side by side.
//! A message of the service itself: `{"event": "devices", "data": ...}`.
//!
//! Only processes of the same user may connect.

use std::future::Future;
use std::io::{BufRead, Write};
use std::path::Path;
use std::sync::Arc;
use std::time::Duration;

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

    /// Whether any interface is connected right now.
    pub fn heard(&self) -> bool {
        self.tx.receiver_count() > 0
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
        let method = call
            .get("method")
            .and_then(Value::as_str)
            .unwrap_or_default()
            .to_owned();
        let params = call.get("params").cloned().unwrap_or(Value::Null);
        let Some(id) = call.get("id").cloned() else {
            let _ = handler.call(method, params).await;
            continue;
        };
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

/// Puts one call to the service behind `path`, for a command that has no runtime.
pub fn send(
    path: &Path,
    method: &str,
    params: Value,
    patience: Duration,
) -> Result<std::os::unix::net::UnixStream, String> {
    let mut stream = std::os::unix::net::UnixStream::connect(path)
        .map_err(|_| format!("the service is not running ({})", path.display()))?;
    let _ = stream.set_read_timeout(Some(patience));
    let _ = stream.set_write_timeout(Some(patience));
    let request = json!({ "id": 1, "method": method, "params": params });
    stream
        .write_all(format!("{request}\n").as_bytes())
        .map_err(|e| e.to_string())?;
    Ok(stream)
}

/// The same, and waits for what it answers.
pub fn ask(path: &Path, method: &str, params: Value, patience: Duration) -> Result<Value, String> {
    let stream = send(path, method, params, patience)?;
    for line in std::io::BufReader::new(stream).lines() {
        let line = line.map_err(|e| e.to_string())?;
        let Ok(answer) = serde_json::from_str::<Value>(&line) else {
            continue;
        };
        if answer.get("id") != Some(&json!(1)) {
            continue;
        }
        if let Some(error) = answer.get("error").and_then(Value::as_str) {
            return Err(error.to_owned());
        }
        return Ok(answer.get("result").cloned().unwrap_or(Value::Null));
    }
    Err("the service closed the connection".into())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::Mutex;
    use tokio::io::AsyncReadExt;

    /// Keeps what it was called with.
    #[derive(Default)]
    struct Book(Mutex<Vec<String>>);

    impl Handler for Book {
        async fn call(&self, method: String, params: Value) -> Result<Value, String> {
            self.0.lock().unwrap().push(format!("{method} {params}"));
            Ok(Value::Null)
        }
    }

    #[tokio::test]
    async fn notifications_keep_their_order_and_get_no_answer() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("socket");
        let book = Arc::new(Book::default());
        tokio::spawn(serve(
            bind_path(&path).unwrap(),
            Events::default(),
            book.clone(),
        ));
        let mut stream = UnixStream::connect(&path).await.unwrap();
        let mut lines = String::new();
        for i in 0..50 {
            lines.push_str(&format!("{{\"method\":\"touch\",\"params\":[{i}]}}\n"));
        }
        lines.push_str("{\"id\":1,\"method\":\"status\"}\n");
        stream.write_all(lines.as_bytes()).await.unwrap();
        let mut answer = [0u8; 64];
        let n = stream.read(&mut answer).await.unwrap();
        assert_eq!(&answer[..n], b"{\"id\":1,\"result\":null}\n");
        let book = book.0.lock().unwrap();
        let expected: Vec<String> = (0..50).map(|i| format!("touch [{i}]")).collect();
        assert_eq!(book[..50], expected[..]);
    }
}
