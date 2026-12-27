//! Stands in for the homelab: the sign-in of Authelia and the service `strix-app` on one address,
//! with made-up documents and tokens. As the real one it takes each refresh token once; an old one
//! ends the whole sign-in, so two that hold the same are found out.

#![allow(dead_code)]

use std::collections::{HashMap, HashSet};
use std::sync::{Arc, Mutex, MutexGuard};
use std::time::Duration;

use axum::body::{Body, Bytes};
use axum::extract::{Form, Path, Query, State};
use axum::http::{HeaderMap, StatusCode, header};
use axum::response::{IntoResponse, Response};
use axum::routing::{get, patch, post};
use axum::{Json, Router};
use serde_json::{Value, json};
use tokio::sync::broadcast;

#[derive(Default)]
struct Inner {
    documents: Vec<Value>,
    /// Codes that wait for a yes, and those that have it
    codes: HashMap<String, bool>,
    access: HashSet<String>,
    refresh: HashSet<String>,
    given: u64,
    /// How it misbehaves: `down`, `problem`, `slow` (tokens), `silent`, `pieces`, `hurry`
    /// (asks for more patience), `refused`
    broken: HashSet<String>,
    /// Seconds an access token is good for
    lifetime: i64,
    renewals: u64,
    /// A refresh token that was used up came again
    thefts: u64,
    revoked: Vec<String>,
    lines: u64,
}

#[derive(Clone)]
pub struct Homelab {
    inner: Arc<Mutex<Inner>>,
    changes: broadcast::Sender<Value>,
    /// Ends every open line
    cut: broadcast::Sender<()>,
}

type Answer = Result<Json<Value>, Response>;

fn no(status: StatusCode, sentence: &str) -> Response {
    (status, Json(json!({ "error": sentence }))).into_response()
}

fn bill(id: i64, from: &str, amount: &str, due: &str) -> Value {
    json!({
        "id": id, "title": format!("Bill {id}"), "from": from, "created": "2026-12-20",
        "added": format!("2026-12-2{id}T09:00:00Z"), "pages": 1, "look": null, "belongs_to": null,
        "bill": { "amount": amount, "currency": "CHF", "due": due, "paid": false, "read_from": "qr",
            "reference": null, "number": id.to_string(), "paid_from": null, "paid_at": null },
    })
}

impl Homelab {
    pub fn new() -> Self {
        let mut letter = bill(3, "Health insurance", "0.00", "2027-01-01");
        letter["bill"] = Value::Null;
        let inner = Inner {
            documents: vec![
                bill(1, "Bike shop", "120.00", "2026-12-30"),
                bill(2, "City utilities", "86.40", "2027-01-26"),
                letter,
            ],
            lifetime: 3600,
            ..Inner::default()
        };
        Self {
            inner: Arc::new(Mutex::new(inner)),
            changes: broadcast::channel(64).0,
            cut: broadcast::channel(4).0,
        }
    }

    fn inner(&self) -> MutexGuard<'_, Inner> {
        self.inner.lock().unwrap_or_else(|e| e.into_inner())
    }

    /// Says yes to every sign-in that waits.
    pub fn approve(&self) {
        self.inner().codes.values_mut().for_each(|yes| *yes = true);
    }

    pub fn break_(&self, what: &str) {
        self.inner().broken.insert(what.to_owned());
    }

    pub fn mend(&self, what: &str) {
        self.inner().broken.remove(what);
    }

    pub fn is(&self, what: &str) -> bool {
        self.inner().broken.contains(what)
    }

    /// The tokens that are out are no longer taken; they can be renewed.
    pub fn forget_access(&self) {
        self.inner().access.clear();
    }

    pub fn lifetime(&self, seconds: i64) {
        self.inner().lifetime = seconds;
    }

    /// Ends every open line, as when a token runs out.
    pub fn cut(&self) {
        let _ = self.cut.send(());
    }

    pub fn renewals(&self) -> u64 {
        self.inner().renewals
    }

    pub fn thefts(&self) -> u64 {
        self.inner().thefts
    }

    pub fn revoked(&self) -> usize {
        self.inner().revoked.len()
    }

    /// How often a line for changes was opened.
    pub fn lines(&self) -> u64 {
        self.inner().lines
    }

    /// How many refresh tokens are good at the moment.
    pub fn sign_ins(&self) -> usize {
        self.inner().refresh.len()
    }

    pub fn document(&self, id: i64) -> Value {
        let inner = self.inner();
        let found = inner.documents.iter().find(|d| d["id"] == id);
        found.cloned().unwrap_or(Value::Null)
    }

    /// Ticks a bill, or takes the tick off, from a device.
    pub fn pay(&self, id: i64, on: bool, from: Option<&str>) {
        for document in self.inner().documents.iter_mut().filter(|d| d["id"] == id) {
            document["bill"]["paid"] = json!(on);
            document["bill"]["paid_from"] = json!(from.filter(|_| on));
            document["bill"]["paid_at"] = json!(on.then_some("2026-12-27T10:00:00Z"));
        }
        let _ = self.changes.send(json!({ "document": id }));
    }

    pub fn remove(&self, id: i64) {
        self.inner().documents.retain(|d| d["id"] != id);
        let _ = self.changes.send(json!({ "document": id }));
    }

    /// Something in the calendar or among the to-dos changed.
    pub fn say(&self, what: &str) {
        let _ = self.changes.send(json!({ what: true }));
    }

    pub fn say_morning(&self) {
        let _ = self.changes.send(json!({ "morning": "2026-12-27" }));
    }

    fn tokens(&self) -> Value {
        let mut inner = self.inner();
        inner.given += 1;
        let (access, refresh) = (
            format!("made-up-access-{}", inner.given),
            format!("made-up-refresh-{}", inner.given),
        );
        inner.access.insert(access.clone());
        inner.refresh.insert(refresh.clone());
        json!({
            "access_token": access, "refresh_token": refresh, "expires_in": inner.lifetime,
            // {}: Authelia leaves the name out
            "id_token": "made-up.e30.token",
        })
    }

    /// Lets a request through that carries a good token, and only when the service is there.
    fn admit(&self, headers: &HeaderMap) -> Result<(), Response> {
        if self.is("down") {
            let sentence = "Paperless does not answer right now.";
            return Err(no(StatusCode::SERVICE_UNAVAILABLE, sentence));
        }
        let token = headers
            .get(header::AUTHORIZATION)
            .and_then(|v| v.to_str().ok()?.strip_prefix("Bearer "))
            .unwrap_or_default();
        if self.inner().access.contains(token) {
            Ok(())
        } else {
            Err(no(StatusCode::UNAUTHORIZED, "Sign in again."))
        }
    }

    pub fn router(self) -> Router {
        Router::new()
            .route("/api/oidc/device-authorization", post(device))
            .route("/api/oidc/token", post(token))
            .route("/api/oidc/revocation", post(revoke))
            .route("/api/me", get(me))
            .route("/api/home", get(home))
            .route("/api/documents", get(list))
            .route("/api/documents/{id}", patch(change).get(one))
            .route("/api/changes", get(changes))
            .route("/_/{order}", post(order))
            .route("/_/pay/{id}/{from}", post(pay))
            .route("/_/count", get(count))
            .with_state(self)
    }

    pub async fn serve(self, listener: tokio::net::TcpListener) {
        axum::serve(listener, self.router()).await.expect("serving");
    }
}

/// Orders for who tries it by hand: `approve`, `cut`, `forget`, or something to break or mend.
async fn order(State(lab): State<Homelab>, Path(order): Path<String>) {
    match order.split_once('-') {
        Some(("break", what)) => lab.break_(what),
        Some(("mend", what)) => lab.mend(what),
        _ if order == "approve" => lab.approve(),
        _ if order == "cut" => lab.cut(),
        _ if order == "forget" => lab.forget_access(),
        _ => {}
    }
}

async fn pay(State(lab): State<Homelab>, Path((id, from)): Path<(i64, String)>) {
    lab.pay(id, true, Some(&from));
}

async fn count(State(lab): State<Homelab>) -> Json<Value> {
    Json(json!({
        "renewals": lab.renewals(), "thefts": lab.thefts(), "revoked": lab.revoked(),
        "lines": lab.lines(), "sign_ins": lab.sign_ins(),
    }))
}

async fn device(State(lab): State<Homelab>, Form(form): Form<HashMap<String, String>>) -> Answer {
    if form.get("client_id").map(String::as_str) != Some("strix-devices") {
        return Err(no(StatusCode::UNAUTHORIZED, "invalid_client"));
    }
    let mut inner = lab.inner();
    inner.given += 1;
    let code = format!("MADE-UP{}", inner.given);
    inner.codes.insert(code.clone(), false);
    Ok(Json(json!({
        "device_code": code, "user_code": code, "interval": 1, "expires_in": 600,
        "verification_uri": "http://127.0.0.1/consent",
        "verification_uri_complete": format!("http://127.0.0.1/consent?user_code={code}"),
    })))
}

async fn token(State(lab): State<Homelab>, Form(form): Form<HashMap<String, String>>) -> Answer {
    if lab.is("down") {
        return Err(no(StatusCode::BAD_GATEWAY, "bad gateway"));
    }
    let bad = |why: &str| Err(no(StatusCode::BAD_REQUEST, why));
    let get = |key: &str| form.get(key).map(String::as_str).unwrap_or_default();
    if get("grant_type") == "refresh_token" {
        {
            let mut inner = lab.inner();
            if !inner.refresh.remove(get("refresh_token")) {
                inner.thefts += 1;
                inner.refresh.clear();
                inner.access.clear();
                return bad("invalid_grant");
            }
            inner.renewals += 1;
        }
        let answer = lab.tokens();
        if lab.is("slow") {
            tokio::time::sleep(Duration::from_millis(1500)).await;
        }
        return Ok(Json(answer));
    }
    if lab.is("refused") {
        return bad("access_denied");
    }
    if lab.is("hurry") {
        lab.mend("hurry");
        return bad("slow_down");
    }
    let yes = lab.inner().codes.get(get("device_code")).copied();
    match yes {
        Some(true) => {
            lab.inner().codes.remove(get("device_code"));
            Ok(Json(lab.tokens()))
        }
        Some(false) => bad("authorization_pending"),
        None => bad("expired_token"),
    }
}

async fn revoke(State(lab): State<Homelab>, Form(form): Form<HashMap<String, String>>) {
    let token = form.get("token").cloned().unwrap_or_default();
    let mut inner = lab.inner();
    if inner.refresh.remove(&token) {
        inner.access.clear();
    }
    inner.revoked.push(token);
}

fn is_open(document: &&Value) -> bool {
    document["bill"].is_object() && document["bill"]["paid"] == false
}

async fn me(State(lab): State<Homelab>, headers: HeaderMap) -> Answer {
    lab.admit(&headers)?;
    Ok(Json(json!({ "name": "tester" })))
}

async fn home(State(lab): State<Homelab>, headers: HeaderMap) -> Answer {
    lab.admit(&headers)?;
    let problem = lab.is("problem");
    let inner = lab.inner();
    let bills: Vec<&Value> = if problem {
        Vec::new()
    } else {
        inner.documents.iter().filter(is_open).collect()
    };
    Ok(Json(json!({
        "date": "2026-12-27", "urgent": bills.first(), "bills": bills, "look": 0, "added": [],
        "events": [], "todos": [], "services": [{ "name": "Paperless", "ok": !problem }],
        "problem": problem.then_some("Paperless does not answer."),
    })))
}

async fn list(
    State(lab): State<Homelab>,
    headers: HeaderMap,
    Query(query): Query<HashMap<String, String>>,
) -> Answer {
    lab.admit(&headers)?;
    if lab.is("late") {
        tokio::time::sleep(Duration::from_millis(600)).await;
    }
    let get = |key: &str| query.get(key).map(String::as_str).unwrap_or_default();
    let sought = get("q").to_lowercase();
    let documents: Vec<Value> = lab
        .inner()
        .documents
        .iter()
        .filter(|d| get("view") != "bills" || d["bill"].is_object())
        .filter(|d| get("view") != "look" || !d["look"].is_null())
        .filter(|d| {
            let text = format!("{} {}", d["title"], d["from"]).to_lowercase();
            text.contains(&sought)
        })
        .cloned()
        .collect();
    Ok(Json(json!({ "documents": documents, "more": false })))
}

async fn one(State(lab): State<Homelab>, headers: HeaderMap, Path(id): Path<i64>) -> Answer {
    lab.admit(&headers)?;
    match lab.document(id) {
        Value::Null => Err(no(StatusCode::NOT_FOUND, "This document is gone.")),
        document => Ok(Json(document)),
    }
}

async fn change(
    State(lab): State<Homelab>,
    headers: HeaderMap,
    Path(id): Path<i64>,
    Json(patch): Json<Value>,
) -> Answer {
    lab.admit(&headers)?;
    if !lab.document(id)["bill"].is_object() {
        return Err(no(StatusCode::NOT_FOUND, "This document is gone."));
    }
    let device = headers.get("X-Strix-Device").and_then(|v| v.to_str().ok());
    lab.pay(id, patch["paid"] == true, device);
    Ok(Json(lab.document(id)))
}

async fn changes(State(lab): State<Homelab>, headers: HeaderMap) -> Response {
    if let Err(answer) = lab.admit(&headers) {
        return answer;
    }
    lab.inner().lines += 1;
    let state = (
        lab.changes.subscribe(),
        lab.cut.subscribe(),
        lab,
        Vec::new(),
    );
    let stream = futures_util::stream::unfold(
        state,
        async |(mut changes, mut cut, lab, mut rest): (_, _, Homelab, Vec<String>)| {
            let line = if let Some(piece) = rest.pop() {
                tokio::time::sleep(Duration::from_millis(50)).await;
                piece
            } else {
                loop {
                    let line = tokio::select! {
                        change = changes.recv() => format!("data: {}\n\n", change.ok()?),
                        () = tokio::time::sleep(Duration::from_secs(15)) => ": still here\n\n".into(),
                        _ = cut.recv() => return None,
                    };
                    // a line that is dead without anybody saying so
                    if !lab.is("silent") {
                        break line;
                    }
                }
            };
            let line = if lab.is("pieces") && line.len() > 8 {
                let (first, second) = line.split_at(line.len() / 2);
                rest.push(second.to_owned());
                first.to_owned()
            } else {
                line
            };
            let line = Ok::<_, std::io::Error>(Bytes::from(line));
            Some((line, (changes, cut, lab, rest)))
        },
    );
    (
        [(header::CONTENT_TYPE, "text/event-stream")],
        Body::from_stream(stream),
    )
        .into_response()
}
