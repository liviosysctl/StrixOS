/// The distro's id (branding.nix) in every name the protocol shows to the network: the TLS
/// application protocol, the mDNS service and the scheme of the pairing code. Both ends must be
/// built with the same id.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Brand {
    id: String,
}

impl Brand {
    pub fn new(id: &str) -> Self {
        Self { id: id.to_owned() }
    }

    pub fn id(&self) -> &str {
        &self.id
    }

    /// ALPN of the TLS handshake, e.g. `strix-link/1`.
    pub fn alpn(&self) -> Vec<u8> {
        format!("{}-link/{}", self.id, crate::PROTOCOL).into_bytes()
    }

    /// The mDNS service the desktop announces, e.g. `_strixlink._udp.local.`.
    pub fn service(&self) -> String {
        format!("_{}link._udp.local.", self.id)
    }

    /// Scheme of the pairing code, e.g. `strixlink`.
    pub fn scheme(&self) -> String {
        format!("{}link", self.id)
    }
}
