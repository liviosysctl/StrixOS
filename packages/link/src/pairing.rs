use std::net::SocketAddr;

use data_encoding::BASE32_NOPAD;

use crate::{Brand, Error, Fingerprint, Result};

/// What the QR code on the desktop carries: whom to trust, the one-time token that proves the
/// phone saw the screen, and where to find the desktop. Written as
/// `strixlink:pair?f=<fingerprint>&t=<token>&a=<address>,<address>`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Invite {
    pub fingerprint: Fingerprint,
    pub token: String,
    pub addrs: Vec<SocketAddr>,
}

impl Invite {
    /// A fresh invite with a random 128-bit token.
    pub fn new(fingerprint: Fingerprint, addrs: Vec<SocketAddr>) -> Self {
        let mut bytes = [0u8; 16];
        crate::tls::provider()
            .secure_random
            .fill(&mut bytes)
            .expect("the system has a random source");
        let token = BASE32_NOPAD.encode(&bytes).to_lowercase();
        Self {
            fingerprint,
            token,
            addrs,
        }
    }

    pub fn uri(&self, brand: &Brand) -> String {
        let addrs: Vec<String> = self.addrs.iter().map(SocketAddr::to_string).collect();
        format!(
            "{}:pair?f={}&t={}&a={}",
            brand.scheme(),
            self.fingerprint.encode(),
            self.token,
            addrs.join(",")
        )
    }

    pub fn parse(text: &str, brand: &Brand) -> Result<Self> {
        let wrong = || Error::Protocol("this is not a pairing code of the desktop".into());
        let rest = text
            .trim()
            .strip_prefix(&format!("{}:pair?", brand.scheme()))
            .ok_or_else(wrong)?;
        let (mut fingerprint, mut token, mut addrs) = (None, None, Vec::new());
        for pair in rest.split('&') {
            match pair.split_once('=') {
                Some(("f", v)) => fingerprint = Fingerprint::decode(v),
                Some(("t", v)) if !v.is_empty() => token = Some(v.to_owned()),
                Some(("a", v)) => addrs = v.split(',').filter_map(|a| a.parse().ok()).collect(),
                _ => {}
            }
        }
        Ok(Self {
            fingerprint: fingerprint.ok_or_else(wrong)?,
            token: token.ok_or_else(wrong)?,
            addrs,
        })
    }

    /// Whether `offered` is this invite's token, compared in constant time.
    pub fn accepts(&self, offered: &str) -> bool {
        let (a, b) = (self.token.as_bytes(), offered.as_bytes());
        a.len() == b.len() && a.iter().zip(b).fold(0u8, |acc, (x, y)| acc | (x ^ y)) == 0
    }
}
