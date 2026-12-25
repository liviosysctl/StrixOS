//! Just enough of HTTP/1.1 for the stand-in: one request per connection.

use serde_json::Value;
use std::{
    io::{BufRead, BufReader, Read, Write},
    net::TcpStream,
};

pub struct Request {
    pub method: String,
    /// The path without its query, cut at the slashes
    pub path: Vec<String>,
    pub query: Vec<(String, String)>,
    pub headers: Vec<(String, String)>,
    pub body: Vec<u8>,
}

impl Request {
    pub fn read(stream: &TcpStream) -> Option<Self> {
        let mut reader = BufReader::new(stream);
        let mut first = String::new();
        reader.read_line(&mut first).ok()?;
        let mut words = first.split_whitespace();
        let method = words.next()?.to_string();
        let target = words.next()?;
        let mut headers = vec![];
        loop {
            let mut line = String::new();
            reader.read_line(&mut line).ok()?;
            let Some((name, value)) = line.trim_end().split_once(':') else {
                break;
            };
            headers.push((name.to_lowercase(), value.trim().to_string()));
        }
        let length = headers
            .iter()
            .find(|(n, _)| n == "content-length")
            .and_then(|(_, v)| v.parse().ok())
            .unwrap_or(0);
        let mut body = vec![0; length];
        reader.read_exact(&mut body).ok()?;
        let (path, query) = target.split_once('?').unwrap_or((target, ""));
        Some(Self {
            method,
            path: path
                .split('/')
                .filter(|p| !p.is_empty())
                .map(plain)
                .collect(),
            query: query
                .split('&')
                .filter_map(|p| p.split_once('='))
                .map(|(k, v)| (plain(k), plain(v)))
                .collect(),
            headers,
            body,
        })
    }

    pub fn asked(&self, name: &str) -> Option<&str> {
        self.query
            .iter()
            .find(|(k, _)| k == name)
            .map(|(_, v)| v.as_str())
            .filter(|v| !v.is_empty())
    }

    pub fn header(&self, name: &str) -> Option<&str> {
        self.headers
            .iter()
            .find(|(k, _)| k == name)
            .map(|(_, v)| v.as_str())
    }

    /// The body as JSON; an empty object where there is none
    pub fn json(&self) -> Value {
        serde_json::from_slice(&self.body).unwrap_or_else(|_| serde_json::json!({}))
    }
}

/// `%20` and `+` as what they stand for
fn plain(text: &str) -> String {
    let bytes = text.as_bytes();
    let mut out = vec![];
    let mut i = 0;
    while i < bytes.len() {
        let hex = (bytes[i] == b'%')
            .then(|| text.get(i + 1..i + 3))
            .flatten()
            .and_then(|h| u8::from_str_radix(h, 16).ok());
        match (hex, bytes[i]) {
            (Some(b), _) => {
                out.push(b);
                i += 2;
            }
            (None, b'+') => out.push(b' '),
            (None, b) => out.push(b),
        }
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

/// A header has room for plain letters only
fn escaped(text: &str) -> String {
    text.bytes()
        .map(|b| match b {
            b if b.is_ascii_alphanumeric() || b"-_.".contains(&b) => char::from(b).to_string(),
            b => format!("%{b:02X}"),
        })
        .collect()
}

pub enum Reply {
    Json(u16, Value),
    /// A screen of a workplace, with its number
    Frame(usize, &'static [u8]),
    Bytes {
        name: String,
        kind: String,
        bytes: Vec<u8>,
    },
}

impl Reply {
    pub fn ok(v: Value) -> Self {
        Self::Json(200, v)
    }

    /// It is done, and there is nothing to say
    pub fn nothing() -> Self {
        Self::Json(204, Value::Null)
    }

    pub fn error(status: u16, sentence: &str) -> Self {
        Self::Json(status, serde_json::json!({ "error": sentence }))
    }

    pub fn write(self, mut stream: &TcpStream) {
        let (status, kind, more, bytes) = match self {
            Self::Frame(number, bytes) => (
                200,
                "image/jpeg".into(),
                format!("X-Frame: {number}\r\n"),
                bytes.to_vec(),
            ),
            Self::Json(204, _) => (204, "text/plain".into(), String::new(), vec![]),
            Self::Json(status, v) => (
                status,
                "application/json".into(),
                String::new(),
                v.to_string().into_bytes(),
            ),
            Self::Bytes { name, kind, bytes } => (
                200,
                kind,
                format!(
                    "Content-Disposition: attachment; filename*=UTF-8''{}\r\n",
                    escaped(&name)
                ),
                bytes,
            ),
        };
        let head = format!(
            "HTTP/1.1 {status} X\r\nContent-Type: {kind}\r\n{more}Content-Length: {}\r\nConnection: close\r\n\r\n",
            bytes.len()
        );
        let _ = stream.write_all(head.as_bytes());
        let _ = stream.write_all(&bytes);
    }
}
