//! The listener: which part answers which path, the stream, and the sign-in of Authelia.

use crate::{
    app,
    house::House,
    http::{Reply, Request},
    staff, workplace,
};
use serde_json::json;
use std::{
    io::{self, Write},
    net::{TcpListener, TcpStream},
    sync::{
        Arc,
        atomic::{AtomicU32, Ordering},
    },
    thread::{self, JoinHandle},
    time::Duration,
};

pub struct Running {
    pub url: String,
    thread: JoinHandle<()>,
}

impl Running {
    #[allow(dead_code)]
    pub fn stay(self) {
        let _ = self.thread.join();
    }
}

pub fn start(port: u16, pace: Duration) -> io::Result<Running> {
    let listener = TcpListener::bind(("127.0.0.1", port))?;
    let url = format!("http://{}", listener.local_addr()?);
    let house = Arc::new(House::new(pace));
    let at_work = Arc::clone(&house);
    thread::spawn(move || workplace::work(&at_work));
    // How often the sign-in was asked after: the first two times it still waits
    let asked = Arc::new(AtomicU32::new(0));
    let thread = thread::spawn(move || {
        for stream in listener.incoming().flatten() {
            let (house, asked) = (Arc::clone(&house), Arc::clone(&asked));
            thread::spawn(move || {
                if let Some(request) = Request::read(&stream) {
                    serve(&house, &asked, &request, &stream);
                }
            });
        }
    });
    Ok(Running { url, thread })
}

fn serve(house: &Arc<House>, asked: &AtomicU32, r: &Request, stream: &TcpStream) {
    let path: Vec<&str> = r.path.iter().map(String::as_str).collect();
    let reply = match path.as_slice() {
        ["api", "oidc", what] => sign_in(asked, what, r),
        _ if r.header("authorization").is_none() => Reply::error(401, "Sign in first"),
        ["stream"] => return listen(house, stream),
        ["api", rest @ ..] => app::route(house, r, rest),
        ["workplace", rest @ ..] => workplace::route(house, r, rest),
        _ => staff::route(house, r),
    };
    reply.write(stream);
}

/// The stream of docs/talks.md, with a comment line every 20 seconds
fn listen(house: &House, mut stream: &TcpStream) {
    let hear = house.listen();
    let head =
        "HTTP/1.1 200 X\r\nContent-Type: text/event-stream\r\nConnection: close\r\n\r\n: here\n\n";
    let mut line = head.to_string();
    while stream.write_all(line.as_bytes()).is_ok() {
        line = hear
            .recv_timeout(Duration::from_secs(20))
            .unwrap_or_else(|_| ": still here\n\n".into());
    }
}

/// The device flow of Authelia: a code, two looks in vain, then a token for a day
fn sign_in(asked: &AtomicU32, what: &str, r: &Request) -> Reply {
    let form = String::from_utf8_lossy(&r.body);
    match what {
        "device-authorization" => {
            asked.store(0, Ordering::Relaxed);
            let page = "http://127.0.0.1/sign-in";
            Reply::ok(
                json!({ "device_code": "made-up", "user_code": "WDJB-MJHT", "verification_uri": page,
                "verification_uri_complete": format!("{page}?user_code=WDJB-MJHT"), "interval": 2, "expires_in": 600 }),
            )
        }
        "token" if form.contains("device_code") && asked.fetch_add(1, Ordering::Relaxed) < 2 => {
            Reply::Json(400, json!({ "error": "authorization_pending" }))
        }
        "token" => Reply::ok(
            json!({ "access_token": "made-up", "refresh_token": "made-up", "expires_in": 86400 }),
        ),
        "userinfo" => Reply::ok(json!({ "preferred_username": "Livio" })),
        _ => Reply::error(404, "The stand-in does not know that route"),
    }
}
