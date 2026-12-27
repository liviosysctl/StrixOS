//! What is kept: the enrolled phone, and the counts since the password. A file that is missing or
//! cannot be read means "off" or "the password first", never "open".

use std::fs::{File, OpenOptions};
use std::io::{Result, Write};
use std::os::unix::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};

use data_encoding::BASE64;
use serde::de::DeserializeOwned;
use serde::{Deserialize, Serialize};

/// The start of every public key on the curve P-256 as Android writes it (SPKI, uncompressed);
/// the 64 bytes of the point follow.
const P256: [u8; 27] = [
    0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01, 0x06, 0x08, 0x2a,
    0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07, 0x03, 0x42, 0x00, 0x04,
];

/// The one phone that may unlock, and for whom.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Phone {
    pub uid: u32,
    pub name: String,
    /// The fingerprints of the link's two ends, as the link writes them.
    pub phone: String,
    pub pc: String,
    /// Its public key: SPKI, base64.
    pub key: String,
    /// When it was enrolled, seconds since 1970: the verifier's own, whatever the message says.
    #[serde(default)]
    pub since: u64,
}

impl Phone {
    /// The point of the key, for the check; `None` for anything but a key on P-256.
    pub fn point(&self) -> Option<Vec<u8>> {
        let key = BASE64.decode(self.key.as_bytes()).ok()?;
        (key.len() == P256.len() + 64 && key.starts_with(&P256))
            .then(|| key[P256.len() - 1..].to_vec())
    }

    /// The first eight digits of the key's SHA-256, for the journal.
    pub fn short(&self) -> String {
        let key = BASE64.decode(self.key.as_bytes()).unwrap_or_default();
        let hash = ring::digest::digest(&ring::digest::SHA256, &key);
        data_encoding::HEXLOWER.encode(&hash.as_ref()[..4])
    }

    /// Whether every part is what it should be. The name goes into the journal, the fingerprints
    /// into the text that is signed: neither may bring a line of its own.
    pub fn is_sound(&self) -> bool {
        let fingerprint = |text: &str| {
            text.len() == 52
                && text
                    .bytes()
                    .all(|b| b.is_ascii_lowercase() || (b'2'..=b'7').contains(&b))
        };
        let name = !self.name.is_empty()
            && self.name.chars().count() <= 64
            && !self.name.chars().any(char::is_control);
        name && fingerprint(&self.phone) && fingerprint(&self.pc) && self.point().is_some()
    }
}

/// How long the password is ago and how often the phone was asked in vain.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct Counts {
    /// The start of the machine the next line counts from (boot_id).
    pub boot: String,
    /// When the password was typed, in seconds since that start.
    pub password_at: u64,
    /// Questions since then that ended without a good signature.
    pub misses: u32,
    /// The last unlock, seconds since 1970, to show.
    #[serde(default)]
    pub last: Option<u64>,
}

/// The folder of the service, for root only.
pub struct Folder(PathBuf);

impl Folder {
    pub fn new(path: impl Into<PathBuf>) -> Self {
        Self(path.into())
    }

    pub fn phone(&self) -> Option<Phone> {
        read::<Phone>(&self.0.join("phone.json")).filter(Phone::is_sound)
    }

    pub fn counts(&self) -> Counts {
        read(&self.0.join("state.json")).unwrap_or_default()
    }

    pub fn keep_phone(&self, phone: &Phone) -> Result<()> {
        write(&self.0, "phone.json", phone)
    }

    pub fn keep_counts(&self, counts: &Counts) -> Result<()> {
        write(&self.0, "state.json", counts)
    }

    pub fn forget_phone(&self) -> Result<()> {
        match std::fs::remove_file(self.0.join("phone.json")) {
            Err(e) if e.kind() != std::io::ErrorKind::NotFound => Err(e),
            _ => File::open(&self.0)?.sync_all(),
        }
    }
}

fn read<T: DeserializeOwned>(path: &Path) -> Option<T> {
    serde_json::from_slice(&std::fs::read(path).ok()?).ok()
}

/// Whole or not at all, and on the disk before anybody hears of it.
fn write(dir: &Path, name: &str, value: &impl Serialize) -> Result<()> {
    let new = dir.join(format!(".{name}"));
    let mut file = OpenOptions::new()
        .write(true)
        .create(true)
        .truncate(true)
        .mode(0o600)
        .open(&new)?;
    file.write_all(&serde_json::to_vec(value)?)?;
    file.sync_all()?;
    std::fs::rename(&new, dir.join(name))?;
    File::open(dir)?.sync_all()
}
