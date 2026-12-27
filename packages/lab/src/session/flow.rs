//! The sign-in itself: the device flow of Authelia, as a TV signs in. The device shows a code, the
//! browser opens, the owner confirms there.

use std::sync::Arc;
use std::time::Duration;

use jiff::Timestamp;
use serde_json::{Value, json};

use super::Asking;
use super::tokens::tokens_of;
use crate::http::{Fault, check};
use crate::{Lab, lock};

const SCOPES: &str = "openid profile offline_access strix";

/// What Authelia gives for a sign-in that was asked for.
struct Start {
    code: String,
    device: String,
    url: String,
    /// Seconds between two questions, and until the code runs out
    pause: u64,
    expires: u64,
}

impl Start {
    fn read(answer: &Value) -> Option<Self> {
        let text = |key: &str| {
            let text = answer.get(key).and_then(Value::as_str)?;
            (!text.is_empty()).then(|| text.to_owned())
        };
        let number = |key: &str, or: u64| answer.get(key).and_then(Value::as_u64).unwrap_or(or);
        Some(Self {
            code: text("user_code")?,
            device: text("device_code")?,
            url: text("verification_uri_complete").or_else(|| text("verification_uri"))?,
            pause: number("interval", 5).max(1),
            expires: number("expires_in", 600),
        })
    }
}

impl Lab {
    /// Starts the sign-in; how it goes comes with the event `account`.
    pub(crate) fn sign_in(self: &Arc<Self>) {
        let turn = {
            let mut state = lock(&self.session.state);
            if state.starting {
                return;
            }
            state.starting = true;
            state.asking = None;
            state.error = None;
            state.turn += 1;
            state.turn
        };
        self.tell_account();
        let lab = self.clone();
        self.runtime.spawn(async move {
            let done = lab.device_flow(turn).await;
            {
                let mut state = lock(&lab.session.state);
                if state.turn != turn {
                    return;
                }
                state.starting = false;
                state.asking = None;
                state.error = done.as_ref().err().cloned();
            }
            lab.tell_account();
            if done.is_ok() {
                lab.after_sign_in();
            }
        });
    }

    /// Asks for the page with the code again while a sign-in waits for it.
    pub(crate) fn sign_in_browse(&self) {
        let url = lock(&self.session.state)
            .asking
            .as_ref()
            .map(|a| a.url.clone());
        if let Some(url) = url {
            self.ask_outside("browse", json!({ "url": url }));
        }
    }

    /// Gives up a sign-in that still waits for its code.
    pub(crate) fn sign_in_stop(&self) {
        {
            let mut state = lock(&self.session.state);
            state.turn += 1;
            state.starting = false;
            state.asking = None;
            state.error = None;
        }
        self.tell_account();
    }

    /// Nobody gave up this sign-in or began another.
    fn is_turn(&self, turn: u64) -> bool {
        lock(&self.session.state).turn == turn
    }

    async fn device_flow(self: &Arc<Self>, turn: u64) -> Result<(), String> {
        let answer = self.ask_code().await.map_err(|fault| match fault {
            Fault::SignedOut | Fault::Refused(_) | Fault::Gone(_) => {
                "The homelab does not let this app sign in.".to_owned()
            }
            other => other.text(),
        })?;
        let start =
            Start::read(&answer).ok_or("The homelab answered the sign-in with something else.")?;
        let until = Timestamp::now().as_second() + start.expires as i64;
        {
            let mut state = lock(&self.session.state);
            if state.turn != turn {
                return Ok(());
            }
            state.asking = Some(Asking {
                code: start.code,
                url: start.url.clone(),
            });
        }
        self.tell_account();
        self.ask_outside("browse", json!({ "url": start.url }));
        let form = [
            ("grant_type", "urn:ietf:params:oauth:grant-type:device_code"),
            ("device_code", &start.device),
            ("client_id", &self.client),
        ];
        let mut pause = start.pause;
        while Timestamp::now().as_second() < until {
            tokio::time::sleep(Duration::from_secs(pause)).await;
            if !self.is_turn(turn) {
                return Ok(());
            }
            // a network that is gone for a moment is no reason to give up: the code still counts
            let Ok(response) = self
                .http
                .post(format!("{}/api/oidc/token", self.auth))
                .timeout(Duration::from_secs(20))
                .form(&form)
                .send()
                .await
            else {
                continue;
            };
            let good = response.status().is_success();
            let answer: Value = response.json().await.unwrap_or(Value::Null);
            if good {
                let tokens = tokens_of(&answer, None)
                    .ok_or("The homelab answered the sign-in with something else.")?;
                // given up in this very moment
                if let Err(unwanted) = self.session.keep_if(tokens, |state| state.turn == turn) {
                    self.revoke(unwanted).await;
                }
                return Ok(());
            }
            match answer.get("error").and_then(Value::as_str) {
                Some("authorization_pending") | None => {}
                Some("slow_down") => pause += 5,
                Some("access_denied") => {
                    return Err("The sign-in was refused in the browser.".into());
                }
                Some("expired_token") => break,
                Some(_) => return Err("The sign-in did not work. Try it again.".into()),
            }
        }
        Err("The code ran out. Try it again.".into())
    }

    async fn ask_code(&self) -> Result<Value, Fault> {
        let form = [("client_id", self.client.as_str()), ("scope", SCOPES)];
        let response = self
            .http
            .post(format!("{}/api/oidc/device-authorization", self.auth))
            .timeout(Duration::from_secs(20))
            .form(&form)
            .send()
            .await?;
        check(response).await?.json().await.map_err(Fault::from)
    }
}
