//! How it speaks HTTP: which certificates it trusts, and what a failure means to a person.

use std::error::Error;
use std::io::ErrorKind;
use std::sync::Arc;
use std::time::Duration;

use reqwest::{Client, Response, StatusCode};
use serde_json::{Value, json};

/// Why something with the homelab did not work.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Fault {
    /// Nobody is signed in, or no longer.
    SignedOut,
    /// The homelab is out of reach: no network, or one that does not lead there.
    Offline,
    /// It is there and does not answer as it should; tried again later it may.
    Down(String),
    /// It understood and said no, with a sentence for a person.
    Refused(String),
    /// There is no such thing, or no longer.
    Gone(String),
}

impl Fault {
    pub fn kind(&self) -> &'static str {
        match self {
            Self::SignedOut => "signed_out",
            Self::Offline => "offline",
            Self::Down(_) => "down",
            Self::Refused(_) => "refused",
            Self::Gone(_) => "gone",
        }
    }

    pub fn text(&self) -> String {
        match self {
            Self::SignedOut => "Sign in to the homelab first.".into(),
            Self::Offline => "No connection to the homelab.".into(),
            Self::Down(text) | Self::Refused(text) | Self::Gone(text) => text.clone(),
        }
    }

    pub fn json(&self) -> Value {
        json!({ "kind": self.kind(), "text": self.text() })
    }
}

impl From<reqwest::Error> for Fault {
    fn from(e: reqwest::Error) -> Self {
        let mut next: Option<&(dyn Error + 'static)> = Some(&e);
        while let Some(cause) = next {
            if cause.is::<rustls::Error>() {
                return Self::Down("The homelab could not prove who it is.".into());
            }
            let Some(io) = cause.downcast_ref::<std::io::Error>() else {
                next = cause.source();
                continue;
            };
            if matches!(
                io.kind(),
                ErrorKind::ConnectionRefused
                    | ErrorKind::ConnectionReset
                    | ErrorKind::ConnectionAborted
                    | ErrorKind::UnexpectedEof
            ) {
                return Self::silent();
            }
            // what an io::Error wraps is not its source: that would be the one after it
            next = io.get_ref().map(|inner| inner as &(dyn Error + 'static));
        }
        if e.is_connect() || (e.is_timeout() && e.status().is_none()) {
            Self::Offline
        } else {
            Self::silent()
        }
    }
}

impl Fault {
    /// It does not answer.
    pub fn silent() -> Self {
        Self::Down("The homelab does not answer right now.".into())
    }
}

/// A client for the homelab that trusts these authorities, each in DER. It follows no redirects: a
/// token goes only where it was meant for.
pub fn client(authorities: &[Vec<u8>], https_only: bool) -> Client {
    Client::builder()
        .tls_backend_preconfigured(tls(authorities))
        .https_only(https_only)
        .redirect(reqwest::redirect::Policy::none())
        .connect_timeout(Duration::from_secs(8))
        .user_agent(concat!("strix-app/", env!("CARGO_PKG_VERSION")))
        .build()
        .expect("a client")
}

fn tls(authorities: &[Vec<u8>]) -> rustls::ClientConfig {
    let mut roots = rustls::RootCertStore::empty();
    roots.add_parsable_certificates(authorities.iter().map(|der| der.clone().into()));
    // The link brings ring already, and it builds for Android without a C toolchain of its own;
    // rustls would rather have the key exchange that also holds against a quantum computer
    #[allow(deprecated)]
    let provider = Arc::new(rustls::crypto::ring::default_provider());
    rustls::ClientConfig::builder_with_provider(provider)
        .with_safe_default_protocol_versions()
        .expect("the versions of TLS")
        .with_root_certificates(roots)
        .with_no_client_auth()
}

/// The answer if it is a good one, else what it means. The service says why in `error`.
pub async fn check(response: Response) -> Result<Response, Fault> {
    let status = response.status();
    if status.is_success() {
        return Ok(response);
    }
    if status == StatusCode::UNAUTHORIZED {
        return Err(Fault::SignedOut);
    }
    let sentence = response
        .json::<Value>()
        .await
        .ok()
        .and_then(|body| body.get("error")?.as_str().map(str::to_owned));
    let later = status.is_server_error()
        || status == StatusCode::REQUEST_TIMEOUT
        || status == StatusCode::TOO_MANY_REQUESTS;
    if status == StatusCode::NOT_FOUND {
        return Err(Fault::Gone(sentence.unwrap_or("This is gone.".into())));
    }
    Err(match (later, sentence) {
        (true, Some(sentence)) => Fault::Down(sentence),
        (true, None) => Fault::silent(),
        (false, Some(sentence)) => Fault::Refused(sentence),
        (false, None) => Fault::Refused(format!("The homelab refused it ({}).", status.as_u16())),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Listens once for a phone that wants TLS, with a certificate nobody signed.
    async fn stranger() -> u16 {
        let name = rcgen::generate_simple_self_signed(["127.0.0.1".to_owned()]).unwrap();
        let key = rustls::pki_types::PrivateKeyDer::try_from(name.signing_key.serialize_der());
        #[allow(deprecated)]
        let provider = Arc::new(rustls::crypto::ring::default_provider());
        let config = rustls::ServerConfig::builder_with_provider(provider)
            .with_safe_default_protocol_versions()
            .unwrap()
            .with_no_client_auth()
            .with_single_cert(vec![name.cert.der().clone()], key.unwrap())
            .unwrap();
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let port = listener.local_addr().unwrap().port();
        tokio::spawn(async move {
            let (line, _) = listener.accept().await.unwrap();
            let _ = tokio_rustls::TlsAcceptor::from(Arc::new(config))
                .accept(line)
                .await;
        });
        port
    }

    #[tokio::test]
    async fn a_homelab_with_a_wrong_certificate_is_not_taken_for_a_lost_network() {
        let port = stranger().await;
        let answer = client(&[], true)
            .get(format!("https://127.0.0.1:{port}/api/home"))
            .send()
            .await;
        let fault = Fault::from(answer.expect_err("a stranger was trusted"));
        assert_eq!(fault.text(), "The homelab could not prove who it is.");
    }
}
