use std::fmt;
use std::path::Path;

use data_encoding::{BASE32_NOPAD, BASE64};
use rcgen::{CertificateParams, DistinguishedName, DnType, KeyPair, PKCS_ED25519, SerialNumber};
use rustls::pki_types::{CertificateDer, PrivateKeyDer, PrivatePkcs8KeyDer};
use serde::{Deserialize, Deserializer, Serialize, Serializer};
use sha2::{Digest, Sha256};

use crate::{Error, Result};

/// SHA-256 of a device's certificate: what the other end pins.
#[derive(Clone, Copy, PartialEq, Eq, Hash)]
pub struct Fingerprint([u8; 32]);

impl Fingerprint {
    pub fn of(cert: &[u8]) -> Self {
        Self(Sha256::digest(cert).into())
    }

    /// Lowercase base32 without padding, 52 characters.
    pub fn encode(&self) -> String {
        BASE32_NOPAD.encode(&self.0).to_lowercase()
    }

    pub fn decode(text: &str) -> Option<Self> {
        let bytes = BASE32_NOPAD.decode(text.to_uppercase().as_bytes()).ok()?;
        Some(Self(bytes.try_into().ok()?))
    }

    /// The first eight characters in two groups, to tell devices apart on screen.
    pub fn short(&self) -> String {
        let text = self.encode();
        format!("{}-{}", &text[..4], &text[4..8])
    }
}

impl fmt::Debug for Fingerprint {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "Fingerprint({})", self.short())
    }
}

impl fmt::Display for Fingerprint {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.encode())
    }
}

impl Serialize for Fingerprint {
    fn serialize<S: Serializer>(&self, s: S) -> std::result::Result<S::Ok, S::Error> {
        s.serialize_str(&self.encode())
    }
}

impl<'de> Deserialize<'de> for Fingerprint {
    fn deserialize<D: Deserializer<'de>>(d: D) -> std::result::Result<Self, D::Error> {
        let text = String::deserialize(d)?;
        Self::decode(&text).ok_or_else(|| serde::de::Error::custom("not a fingerprint"))
    }
}

/// The key of this device and its self-signed certificate. Both are kept as they are: making
/// the certificate again could give other bytes after an update of rcgen, and with them another
/// fingerprint that every paired device would refuse.
#[derive(Clone)]
pub struct Identity {
    key: Vec<u8>,
    cert: Vec<u8>,
    fingerprint: Fingerprint,
}

#[derive(Serialize, Deserialize)]
struct Stored {
    key: String,
    cert: String,
}

impl Identity {
    pub fn generate() -> Result<Self> {
        let key = KeyPair::generate_for(&PKCS_ED25519)?;
        let mut params = CertificateParams::new(Vec::<String>::new())?;
        let mut name = DistinguishedName::new();
        name.push(DnType::CommonName, "link");
        params.distinguished_name = name;
        params.serial_number = Some(SerialNumber::from(vec![1]));
        let cert = params.self_signed(&key)?.der().to_vec();
        Ok(Self::from_parts(key.serialize_der(), cert))
    }

    fn from_parts(key: Vec<u8>, cert: Vec<u8>) -> Self {
        let fingerprint = Fingerprint::of(&cert);
        Self {
            key,
            cert,
            fingerprint,
        }
    }

    /// Reads the identity from `path`, or makes one and writes it there (readable by the owner only).
    pub fn load_or_create(path: &Path) -> Result<Self> {
        if let Ok(text) = std::fs::read_to_string(path) {
            let stored: Stored = serde_json::from_str(&text)?;
            let key = BASE64
                .decode(stored.key.as_bytes())
                .map_err(|_| broken(path))?;
            let cert = BASE64
                .decode(stored.cert.as_bytes())
                .map_err(|_| broken(path))?;
            return Ok(Self::from_parts(key, cert));
        }
        let identity = Self::generate()?;
        let stored = Stored {
            key: BASE64.encode(&identity.key),
            cert: BASE64.encode(&identity.cert),
        };
        if let Some(dir) = path.parent() {
            std::fs::create_dir_all(dir)?;
        }
        write_private(path, serde_json::to_string(&stored)?.as_bytes())?;
        Ok(identity)
    }

    pub fn fingerprint(&self) -> Fingerprint {
        self.fingerprint
    }

    pub(crate) fn cert(&self) -> CertificateDer<'static> {
        CertificateDer::from(self.cert.clone())
    }

    pub(crate) fn key(&self) -> PrivateKeyDer<'static> {
        PrivateKeyDer::Pkcs8(PrivatePkcs8KeyDer::from(self.key.clone()))
    }
}

fn broken(path: &Path) -> Error {
    Error::Protocol(format!("{} is damaged", path.display()))
}

/// Writes a file only the owner can read.
pub fn write_private(path: &Path, bytes: &[u8]) -> std::io::Result<()> {
    use std::io::Write;
    let mut options = std::fs::OpenOptions::new();
    options.write(true).create(true).truncate(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600);
    }
    let tmp = path.with_extension("tmp");
    let mut file = options.open(&tmp)?;
    file.write_all(bytes)?;
    file.sync_all()?;
    std::fs::rename(tmp, path)
}
