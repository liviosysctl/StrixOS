//! The two tokens: the one that is shown to the service for an hour, and the one that gets the
//! next. The second is good for one use, which is what most of the care here is about.

use std::sync::Arc;
use std::time::Duration;

use jiff::Timestamp;
use serde::{Deserialize, Serialize};
use serde_json::Value;

use crate::Lab;
use crate::http::{Fault, check};

/// A token is renewed this long before it runs out.
const MARGIN: i64 = 30;

/// Without `Debug`, so that no line of a journal ever shows them.
#[derive(Clone, Serialize, Deserialize)]
pub struct Tokens {
    pub access: String,
    pub refresh: Option<String>,
    /// Seconds since 1970 when `access` runs out.
    pub until: i64,
    pub user: String,
}

/// The user's name in an ID token. It came from Authelia over TLS a moment ago, and nothing but the
/// name on the screen hangs on it, so its signature is not checked.
pub fn name_in(id_token: &str) -> Option<String> {
    let part = id_token.split('.').nth(1)?;
    let bytes = data_encoding::BASE64URL_NOPAD
        .decode(part.trim_end_matches('=').as_bytes())
        .ok()?;
    let claims: Value = serde_json::from_slice(&bytes).ok()?;
    ["preferred_username", "name"]
        .iter()
        .find_map(|key| claims.get(key)?.as_str().map(str::to_owned))
}

pub fn tokens_of(answer: &Value, before: Option<&Tokens>) -> Option<Tokens> {
    let text = |key: &str| answer.get(key).and_then(Value::as_str).map(str::to_owned);
    let seconds = answer
        .get("expires_in")
        .and_then(Value::as_i64)
        .unwrap_or(300);
    Some(Tokens {
        access: text("access_token")?,
        refresh: text("refresh_token").or_else(|| before.and_then(|b| b.refresh.clone())),
        until: Timestamp::now().as_second() + seconds,
        user: text("id_token")
            .and_then(|token| name_in(&token))
            .or_else(|| before.map(|b| b.user.clone()))
            .unwrap_or_default(),
    })
}

/// Authelia itself says that this refresh token is worth nothing any more (RFC 6749, 5.2).
fn is_over(fault: &Fault) -> bool {
    match fault {
        Fault::SignedOut => true,
        Fault::Refused(why) => why.starts_with("invalid_") || why == "unauthorized_client",
        _ => false,
    }
}

impl Lab {
    /// A token that is good now; renewed first where it ran out.
    pub(crate) async fn access(&self) -> Result<String, Fault> {
        let tokens = self.session.tokens()?;
        if Timestamp::now().as_second() + MARGIN < tokens.until {
            return Ok(tokens.access);
        }
        self.renew(&tokens.access).await
    }

    /// Another token than `old`, which the service no longer takes. It goes on when nobody waits
    /// for it any more, as when a window closes: given up halfway the sign-in would be lost.
    pub(crate) async fn renew(&self, old: &str) -> Result<String, Fault> {
        let lab = self.me.upgrade().ok_or(Fault::SignedOut)?;
        let old = old.to_owned();
        self.runtime
            .spawn(async move { lab.renew_one(&old).await })
            .await
            .unwrap_or_else(|_| Err(Fault::silent()))
    }

    /// Only one is asked for at a time: Authelia gives a new refresh token with each, and the one
    /// before is worth nothing then.
    async fn renew_one(self: Arc<Self>, old: &str) -> Result<String, Fault> {
        let _one = self.session.renewing.lock().await;
        let tokens = self.session.tokens()?;
        if tokens.access != old {
            return Ok(tokens.access);
        }
        let Some(refresh) = tokens.refresh.clone() else {
            self.expired(old);
            return Err(Fault::SignedOut);
        };
        match self.refresh(&refresh).await {
            Ok(answer) => {
                let new = tokens_of(&answer, Some(&tokens)).ok_or_else(Fault::silent)?;
                // the owner signed out meanwhile, or in again
                let access = new.access.clone();
                match self.session.keep_if(new, |state| state.holds(old)) {
                    Ok(()) => Ok(access),
                    Err(unwanted) => {
                        self.revoke(unwanted).await;
                        self.session.tokens().map(|tokens| tokens.access)
                    }
                }
            }
            Err(fault) if is_over(&fault) => {
                self.expired(old);
                Err(Fault::SignedOut)
            }
            // a strange answer on the way is no reason to throw a sign-in away
            Err(Fault::Refused(_) | Fault::Gone(_)) => Err(Fault::silent()),
            Err(fault) => Err(fault),
        }
    }

    async fn refresh(&self, refresh: &str) -> Result<Value, Fault> {
        let form = [
            ("grant_type", "refresh_token"),
            ("refresh_token", refresh),
            ("client_id", &self.client),
        ];
        let response = self
            .http
            .post(format!("{}/api/oidc/token", self.auth))
            .timeout(Duration::from_secs(20))
            .form(&form)
            .send()
            .await?;
        check(response).await?.json().await.map_err(Fault::from)
    }

    /// Tells Authelia, if it can be reached, that this sign-in is over.
    pub(crate) async fn revoke(&self, tokens: Tokens) {
        let Some(refresh) = tokens.refresh else {
            return;
        };
        let form = [("token", refresh.as_str()), ("client_id", &self.client)];
        let _ = self
            .http
            .post(format!("{}/api/oidc/revocation", self.auth))
            .timeout(Duration::from_secs(5))
            .form(&form)
            .send()
            .await;
    }

    /// Takes over the sign-in of an app before this one: tries its refresh token once.
    pub async fn adopt(&self, refresh: &str, user: &str) -> bool {
        if self.session.signed_in() {
            return true;
        }
        let before = Tokens {
            access: String::new(),
            refresh: Some(refresh.to_owned()),
            until: 0,
            user: user.to_owned(),
        };
        let (tokens, is_new) = match self.refresh(refresh).await {
            Ok(answer) if let Some(tokens) = tokens_of(&answer, Some(&before)) => (tokens, true),
            // out of reach: it is kept as it is and tried with the next call that needs it
            Err(Fault::Offline | Fault::Down(_)) => (before, false),
            _ => {
                let _ = self.end(Some("updated"), |state| state.tokens.is_none());
                return false;
            }
        };
        // the owner may have signed in anew meanwhile
        let _ = self
            .session
            .keep_if(tokens, |state| state.tokens.is_none() && !state.shut);
        self.tell_account();
        if is_new {
            self.after_sign_in();
        }
        true
    }
}
