//! The sign-in of this desktop at Authelia: the device flow (RFC 8628), as on a TV. The service
//! asks for a code, Livio confirms it in the browser with both factors, the service gets an access
//! token (for the Strix app and for GLaDOS) and a refresh token that keeps it signed in. Both are
//! kept in a file only Livio can read.

use crate::config::{Config, state_dir};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::{
    fs,
    io::Write,
    os::unix::fs::{OpenOptionsExt, PermissionsExt},
    time::{Duration, SystemTime, UNIX_EPOCH},
};

#[derive(Serialize, Deserialize, Clone)]
pub struct Token {
    pub access: String,
    pub refresh: Option<String>,
    /// Seconds since 1970
    pub until: u64,
    #[serde(default)]
    pub user: String,
}

/// How long the sign-in server may take. Every call to the lab waits behind a refresh, so one
/// without an end would hold them all up.
const ANSWER: Duration = Duration::from_secs(15);

/// A sign-in that waits for Livio
#[derive(Clone, Serialize)]
pub struct Pending {
    pub code: String,
    pub url: String,
    pub url_complete: String,
    #[serde(skip)]
    pub device_code: String,
    #[serde(skip)]
    pub interval: u64,
    #[serde(skip)]
    pub until: u64,
}

pub fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

fn token_file() -> std::path::PathBuf {
    state_dir().join("token.json")
}

pub fn load() -> Option<Token> {
    serde_json::from_str(&fs::read_to_string(token_file()).ok()?).ok()
}

pub fn store(t: &Token) -> Result<(), String> {
    let dir = state_dir();
    fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    let _ = fs::set_permissions(&dir, fs::Permissions::from_mode(0o700));
    let path = token_file();
    let tmp = path.with_extension("tmp");
    let mut f = fs::OpenOptions::new()
        .create(true)
        .write(true)
        .truncate(true)
        .mode(0o600)
        .open(&tmp)
        .map_err(|e| e.to_string())?;
    f.write_all(
        serde_json::to_string(t)
            .map_err(|e| e.to_string())?
            .as_bytes(),
    )
    .map_err(|e| e.to_string())?;
    fs::rename(&tmp, &path).map_err(|e| e.to_string())
}

pub fn forget() {
    let _ = fs::remove_file(token_file());
}

fn endpoints(cfg: &Config) -> Result<(String, String), String> {
    let issuer = cfg.issuer.as_deref().ok_or("no issuer in assistant.toml")?;
    Ok((
        format!("{issuer}/api/oidc/device-authorization"),
        format!("{issuer}/api/oidc/token"),
    ))
}

fn client(cfg: &Config) -> &str {
    cfg.client.as_deref().unwrap_or("strix-devices")
}

/// The name in a token (a JWT; its signature is checked by the servers). Authelia's access
/// tokens carry only the subject; the ID token has the user name.
fn user_of(jwt: &str) -> String {
    let Some(part) = jwt.split('.').nth(1) else {
        return String::new();
    };
    let Some(bytes) = base64url(part) else {
        return String::new();
    };
    let v: Value = serde_json::from_slice(&bytes).unwrap_or(Value::Null);
    v["preferred_username"]
        .as_str()
        .or(v["sub"].as_str())
        .unwrap_or("")
        .to_string()
}

#[test]
fn subjects() {
    assert!(looks_like_subject("289afe18-090a-4dc6-aff8-8d853cafcbe3"));
    assert!(!looks_like_subject("Livio"));
}

fn base64url(s: &str) -> Option<Vec<u8>> {
    let mut out = vec![];
    let mut buf = 0u32;
    let mut bits = 0;
    for c in s.bytes() {
        let v = match c {
            b'A'..=b'Z' => c - b'A',
            b'a'..=b'z' => c - b'a' + 26,
            b'0'..=b'9' => c - b'0' + 52,
            b'-' | b'+' => 62,
            b'_' | b'/' => 63,
            b'=' => continue,
            _ => return None,
        } as u32;
        buf = (buf << 6) | v;
        bits += 6;
        if bits >= 8 {
            bits -= 8;
            out.push((buf >> bits) as u8);
        }
    }
    Some(out)
}

fn token_from(v: &Value, old: Option<&Token>) -> Result<Token, String> {
    let access = v["access_token"]
        .as_str()
        .ok_or("no access token in the answer")?
        .to_string();
    Ok(Token {
        user: v["id_token"]
            .as_str()
            .map(user_of)
            .filter(|u| !u.is_empty())
            .or(old.map(|t| t.user.clone()))
            .unwrap_or_else(|| user_of(&access)),
        access,
        refresh: v["refresh_token"]
            .as_str()
            .map(str::to_string)
            .or(old.and_then(|t| t.refresh.clone())),
        until: now() + v["expires_in"].as_u64().unwrap_or(300),
    })
}

/// A subject, not a name: Authelia's subjects are UUIDs
fn looks_like_subject(user: &str) -> bool {
    user.len() == 36 && user.chars().all(|c| c.is_ascii_hexdigit() || c == '-')
}

/// The user name from the userinfo endpoint, when the ID token did not carry it (Authelia puts
/// `preferred_username` there and not into the ID token by default)
fn with_name(cfg: &Config, mut t: Token) -> Token {
    if !t.user.is_empty() && !looks_like_subject(&t.user) {
        return t;
    }
    let Some(issuer) = cfg.issuer.as_deref() else {
        return t;
    };
    let info = ureq::get(&format!("{issuer}/api/oidc/userinfo"))
        .timeout(ANSWER)
        .set("Authorization", &format!("Bearer {}", t.access))
        .call()
        .ok()
        .and_then(|r| r.into_json::<Value>().ok());
    if let Some(name) = info
        .as_ref()
        .and_then(|v| v["preferred_username"].as_str().or(v["name"].as_str()))
        .filter(|n| !n.is_empty())
    {
        t.user = name.to_string();
    }
    t
}

fn post_form(url: &str, form: &[(&str, &str)]) -> Result<Value, (u16, Value)> {
    match ureq::post(url).timeout(ANSWER).send_form(form) {
        Ok(r) => r.into_json().map_err(|e| (0, Value::String(e.to_string()))),
        Err(ureq::Error::Status(code, r)) => Err((code, r.into_json().unwrap_or(Value::Null))),
        Err(e) => Err((0, Value::String(e.to_string()))),
    }
}

pub fn start(cfg: &Config) -> Result<Pending, String> {
    let (device, _) = endpoints(cfg)?;
    let v = post_form(
        &device,
        &[
            ("client_id", client(cfg)),
            ("scope", "openid profile offline_access strix"),
        ],
    )
    .map_err(|(c, v)| format!("device authorization {c}: {v}"))?;
    Ok(Pending {
        code: v["user_code"].as_str().unwrap_or("").into(),
        url: v["verification_uri"].as_str().unwrap_or("").into(),
        url_complete: v["verification_uri_complete"]
            .as_str()
            .or(v["verification_uri"].as_str())
            .unwrap_or("")
            .into(),
        device_code: v["device_code"]
            .as_str()
            .ok_or("no device code in the answer")?
            .into(),
        interval: v["interval"].as_u64().unwrap_or(5).max(2),
        until: now() + v["expires_in"].as_u64().unwrap_or(600),
    })
}

pub enum Poll {
    Waiting,
    SlowDown,
    Done(Token),
    Failed(String),
}

pub fn poll(cfg: &Config, p: &Pending) -> Poll {
    let Ok((_, token)) = endpoints(cfg) else {
        return Poll::Failed("no issuer".into());
    };
    if now() > p.until {
        return Poll::Failed("the code ran out; sign in again".into());
    }
    let form = [
        ("grant_type", "urn:ietf:params:oauth:grant-type:device_code"),
        ("device_code", p.device_code.as_str()),
        ("client_id", client(cfg)),
    ];
    match post_form(&token, &form) {
        Ok(v) => match token_from(&v, None) {
            Ok(t) => Poll::Done(with_name(cfg, t)),
            Err(e) => Poll::Failed(e),
        },
        Err((_, v)) => match v["error"].as_str() {
            Some("authorization_pending") => Poll::Waiting,
            Some("slow_down") => Poll::SlowDown,
            Some(other) => Poll::Failed(format!(
                "{other}: {}",
                v["error_description"].as_str().unwrap_or("")
            )),
            None => Poll::Waiting,
        },
    }
}

/// Why a refresh failed. `rejected`: the server answered and will not take the refresh token any
/// more, so the sign-in is over. Anything else (no network yet after a start, the server down)
/// says nothing about the sign-in: it stays, and the next call tries again.
pub struct RefreshError {
    pub rejected: bool,
    pub message: String,
}

pub fn refresh(cfg: &Config, t: &Token) -> Result<Token, RefreshError> {
    let fail = |rejected: bool, message: String| RefreshError { rejected, message };
    let (_, token) = endpoints(cfg).map_err(|e| fail(false, e))?;
    let r = t
        .refresh
        .as_deref()
        .ok_or_else(|| fail(true, "no refresh token; sign in again".into()))?;
    let v = post_form(
        &token,
        &[
            ("grant_type", "refresh_token"),
            ("refresh_token", r),
            ("client_id", client(cfg)),
        ],
    )
    .map_err(|(c, v)| fail(rejected(c), format!("refresh {c}: {v}")))?;
    token_from(&v, Some(t))
        .map(|t| with_name(cfg, t))
        .map_err(|e| fail(false, e))
}

/// The answers with which a server ends a sign-in: 400 (invalid_grant) and 401. A 5xx, a proxy's
/// 502 or no answer at all (0) are the server's trouble, not the token's.
fn rejected(status: u16) -> bool {
    status == 400 || status == 401
}

#[test]
fn only_a_refusal_ends_the_sign_in() {
    assert!(rejected(400));
    assert!(rejected(401));
    // No answer, a proxy without its server, the server in trouble: the sign-in stays
    assert!(!rejected(0));
    assert!(!rejected(502));
    assert!(!rejected(503));
}
