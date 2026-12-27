//! Unlocking the desktop with the finger on the phone (feature "unlock"): what is signed. The
//! verifier on the desktop (packages/unlock) writes the text, the phone checks it before it asks
//! for the finger, and signs exactly these bytes with ECDSA P-256 and SHA-256.

use crate::Fingerprint;

/// The first line: the key never signs anything else.
const PURPOSE: &str = "strix-unlock-1";
/// A text is never longer.
const MAX: usize = 400;

/// What a text to sign says: which desktop asks which phone, for whose session.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Challenge {
    pub pc: Fingerprint,
    pub phone: Fingerprint,
    pub uid: u32,
    /// `<boot id>/<session of logind>`
    pub session: String,
    /// 32 random bytes, 64 hex digits.
    pub nonce: String,
}

impl Challenge {
    /// The six lines, each ended by a line feed.
    pub fn text(&self) -> String {
        format!(
            "{PURPOSE}\npc {}\nphone {}\nuser {}\nsession {}\nnonce {}\n",
            self.pc, self.phone, self.uid, self.session, self.nonce
        )
    }

    /// Reads a text back; only exactly what [`Self::text`] writes.
    pub fn parse(text: &str) -> Option<Self> {
        if text.len() > MAX {
            return None;
        }
        let lines: Vec<&str> = text.split('\n').collect();
        let [PURPOSE, pc, phone, user, session, nonce, ""] = lines[..] else {
            return None;
        };
        let found = Self {
            pc: Fingerprint::decode(pc.strip_prefix("pc ")?)?,
            phone: Fingerprint::decode(phone.strip_prefix("phone ")?)?,
            uid: user.strip_prefix("user ")?.parse().ok()?,
            session: session.strip_prefix("session ")?.to_owned(),
            nonce: nonce.strip_prefix("nonce ")?.to_owned(),
        };
        let nonce = found.nonce.len() == 64
            && found
                .nonce
                .bytes()
                .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b));
        (nonce && found.text() == text).then_some(found)
    }

    /// The phone's look at a text before the finger: it comes from `pc` and is meant for `phone`.
    pub fn is_between(&self, pc: &Fingerprint, phone: &Fingerprint) -> bool {
        self.pc == *pc && self.phone == *phone
    }
}

/// The six digits both ends show while the key is new: the start of the SHA-256 of the public
/// key (SPKI). Whoever stands before both sees that no other key came in between.
pub fn code(key: &[u8]) -> String {
    use sha2::{Digest, Sha256};
    let hash = Sha256::digest(key);
    let number = u32::from_be_bytes([hash[0], hash[1], hash[2], hash[3]]) % 1_000_000;
    format!("{:03} {:03}", number / 1000, number % 1000)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::Identity;

    fn challenge() -> Challenge {
        let end = || Identity::generate().unwrap().fingerprint();
        Challenge {
            pc: end(),
            phone: end(),
            uid: 1000,
            session: "0b1f3c9e-2d1c-4b0a-9e63-5f7d8c1a2b3c/2".into(),
            nonce: "0f".repeat(32),
        }
    }

    #[test]
    fn six_lines_go_out_and_come_back() {
        let challenge = challenge();
        let text = challenge.text();
        assert_eq!(text.lines().count(), 6);
        assert!(text.ends_with('\n') && text.len() < MAX);
        assert_eq!(Challenge::parse(&text), Some(challenge.clone()));
        assert!(challenge.is_between(&challenge.pc, &challenge.phone));
        assert!(!challenge.is_between(&challenge.phone, &challenge.phone));
    }

    /// The verifier writes exactly this (packages/unlock/src/verify/tests.rs has the same file).
    #[test]
    fn the_text_of_the_verifier_is_read() {
        let text = include_str!("unlock.txt");
        let read = Challenge::parse(text).expect("a challenge");
        assert_eq!(read.uid, 1000);
        assert_eq!(read.nonce, "0f".repeat(32));
    }

    #[test]
    fn nothing_else_is_a_challenge() {
        let text = challenge().text();
        for wrong in [
            text.replace("strix-unlock-1", "strix-unlock-2"),
            text.replace("strix-unlock-1", "strix-unlock-1 "),
            text.trim_end().to_owned(),
            format!("{text}more\n"),
            format!("\n{text}"),
            text.replace("user 1000", "user 01000"),
            text.replace("user 1000", "user +1000"),
            text.replace("user 1000", "user -1"),
            text.replace("nonce 0f", "nonce 0F"),
            text.replace("nonce 0f", "nonce "),
            text.replace('\n', "\r\n"),
            text.replace("session ", &format!("session {}", "x".repeat(MAX))),
            text.lines().rev().map(|l| format!("{l}\n")).collect(),
            String::new(),
        ] {
            assert_eq!(Challenge::parse(&wrong), None, "{wrong:?}");
        }
    }

    #[test]
    fn both_ends_show_the_same_six_digits() {
        assert_eq!(code(b"a key"), code(b"a key"));
        assert_ne!(code(b"a key"), code(b"another key"));
        assert_eq!(code(b"a key").len(), 7);
    }
}
