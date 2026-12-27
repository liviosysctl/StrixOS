//! The first page, the lists and one document, each from the service or, while it is out of reach,
//! from what was kept; and the one way to change something.

use std::time::Duration;

use serde_json::{Value, json};

use crate::http::{Fault, check};
use crate::{Change, Lab, PATIENCE, VIEWS, lock};

impl Lab {
    /// A page of the service, such as `/api/home`.
    pub async fn get(&self, path: &str) -> Result<Value, Fault> {
        let round = self.kept.round();
        let response = self
            .ask(|http, token| {
                http.get(format!("{}{path}", self.app))
                    .bearer_auth(token)
                    .timeout(PATIENCE)
            })
            .await?;
        let said = check(response).await?.json().await?;
        // signed out while it was on its way: nobody gets it any more
        if self.kept.round() == round {
            Ok(said)
        } else {
            Err(Fault::SignedOut)
        }
    }

    /// The same, and it is kept under this name; what was kept, with the reason why, when the
    /// service does not give it.
    pub async fn page(&self, name: &str, path: &str) -> Value {
        let round = self.kept.round();
        let said = self.get(path).await.and_then(|data| {
            let kept = self.kept.put_of(round, name, &data);
            kept.ok_or(Fault::SignedOut)
        });
        match said {
            Ok(page) => page.answer(false),
            Err(fault) => {
                let mut answer = match self.kept.get(name) {
                    Some(page) => page.answer(true),
                    None => json!({ "data": null, "at": null, "kept": true }),
                };
                answer["error"] = fault.json();
                answer
            }
        }
    }

    pub(crate) async fn home(&self) -> Value {
        let home = self.page("home", "/api/home").await;
        if home["kept"] == false {
            self.tell(Change::Home(home["data"].clone()));
        }
        self.events.emit("home", home.clone());
        if home["kept"] == false {
            self.learn_name().await;
        }
        home
    }

    /// The first page is out of date.
    pub fn look_again(&self) {
        self.stale.notify_one();
    }

    /// This document changed, here or elsewhere.
    pub(crate) fn touched(&self, id: i64) {
        lock(&self.touched).insert(id);
        self.look_again();
    }

    /// Reads what changed and the first page again, once for many changes that come together.
    pub(crate) async fn freshen(self: std::sync::Arc<Self>) {
        loop {
            self.stale.notified().await;
            tokio::time::sleep(Duration::from_millis(250)).await;
            if !self.session.signed_in() {
                continue;
            }
            let touched = std::mem::take(&mut *lock(&self.touched));
            for id in touched {
                let mut answer = self.document(id).await;
                answer["id"] = json!(id);
                self.events.emit("document", answer);
                self.tell(Change::Document(id));
            }
            self.home().await;
        }
    }

    pub(crate) async fn documents(&self, params: &Value) -> Value {
        let view = match params["view"].as_str() {
            Some(view) if VIEWS.contains(&view) => view,
            _ => VIEWS[0],
        };
        let sought = params["q"].as_str().unwrap_or_default().trim();
        let page = params["page"].as_u64().unwrap_or(1).max(1);
        let query = [
            ("view", view.to_owned()),
            ("q", sought.to_owned()),
            ("page", page.to_string()),
        ];
        let url = reqwest::Url::parse_with_params(&format!("{}/api/documents", self.app), &query)
            .map_or_else(
                |_| "/api/documents".into(),
                |url| format!("{}?{}", url.path(), url.query().unwrap_or_default()),
            );
        if sought.is_empty() && page == 1 {
            return self.page(&format!("documents-{view}"), &url).await;
        }
        match self.get(&url).await {
            Ok(data) => json!({ "data": data, "kept": false }),
            // out of reach: what is still here is searched instead
            Err(fault) => {
                let found = if page > 1 {
                    Vec::new()
                } else {
                    self.search_kept(sought)
                };
                json!({ "data": { "documents": found, "more": false }, "kept": true, "error": fault.json() })
            }
        }
    }

    fn search_kept(&self, sought: &str) -> Vec<Value> {
        let sought = sought.to_lowercase();
        let mut found = self.kept.documents();
        found.retain(|document| {
            let text = format!(
                "{} {}",
                document["title"].as_str().unwrap_or_default(),
                document["from"].as_str().unwrap_or_default()
            )
            .to_lowercase();
            sought.split_whitespace().all(|word| text.contains(word))
        });
        found
    }

    /// One document: `data`, and `gone` when there is no such document any more.
    pub(crate) async fn document(&self, id: i64) -> Value {
        match self.get(&format!("/api/documents/{id}")).await {
            Ok(data) => {
                self.kept.changed(&data);
                json!({ "data": data, "kept": false })
            }
            Err(Fault::Gone(_)) => {
                self.kept.gone(id);
                json!({ "data": null, "kept": false, "gone": true })
            }
            Err(fault) => {
                let known = self
                    .kept
                    .documents()
                    .into_iter()
                    .find(|d| d["id"].as_i64() == Some(id));
                json!({ "data": known, "kept": true, "error": fault.json() })
            }
        }
    }

    /// Changes a document (`paid`, `amount`, `currency`, `due` or `kind`); the document as it is then.
    pub async fn change(&self, id: i64, patch: &Value) -> Result<Value, Fault> {
        let response = self
            .ask(|http, token| {
                http.patch(format!("{}/api/documents/{id}", self.app))
                    .bearer_auth(token)
                    .timeout(PATIENCE)
                    .json(patch)
            })
            .await?;
        let document: Value = check(response).await?.json().await?;
        self.kept.changed(&document);
        let answer = json!({ "id": id, "data": document, "kept": false });
        self.events.emit("document", answer);
        self.tell(Change::Document(id));
        self.look_again();
        Ok(document)
    }
}
