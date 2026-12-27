//! The link between the desktop and the phone.
//!
//! Both ends hold a key of their own and know each other's by its fingerprint: the phone learns
//! the desktop's from the QR code it scans while pairing, the desktop learns the phone's from the
//! connection that brings the one-time token of that QR code. After that every connection is
//! QUIC with TLS 1.3, each side pinned to the other's key; nobody else gets in, and nothing
//! passes a server outside the two devices.
//!
//! One bidirectional stream carries the messages ([`Message`]), one length-prefixed JSON object
//! each; every file travels on a unidirectional stream of its own, a header first and then the
//! bytes, so a large file never holds up the messages. Live sound from the phone's microphone
//! takes such a stream too, with a header of its own. The touchpad goes in datagrams, which
//! nothing holds up ([`touch`]).

mod brand;
pub mod control;
pub mod discovery;
mod endpoint;
mod error;
mod evening;
mod exchange;
mod identity;
mod message;
mod pairing;
pub mod receive;
mod session;
mod tls;
pub mod touch;
pub mod unlock;
mod update;
pub mod wake;
mod watch;
mod wire;

pub use brand::Brand;
pub use endpoint::{Endpoint, Incoming};
pub use error::{Error, Result};
pub use evening::{BackupEnd, Evening, EveningState, Why};
pub use exchange::{Clip, FoundFile};
pub use identity::{Fingerprint, Identity, write_private};
pub use message::{
    FileHeader, Hello, Key, Kind, Media, MediaControl, Message, Modifier, MouseButton, Notice,
    NoticeKind, Power, Sound, Wake,
};
pub use pairing::Invite;
pub use session::{
    Event, Events, IncomingFile, IncomingSound, Session, SoundOut, Verdict, accept, open,
};
pub use update::{Generation, UpdateControl, UpdateEnd, UpdateRun, UpdateState};
pub use watch::{Desk, DeskControl, Disk, MacroKey, Macros, Process, Stats, Topic, Window};

/// Version of the protocol; both ends must speak the same one.
pub const PROTOCOL: u32 = 1;

/// What both ends of this version understand beyond the first one; each says so in its hello.
/// "notices": notifications of the desktop on the phone. "update": the distribution's update.
/// "monitor": how busy the desktop is, ending a process, warnings. "desks": desks and windows.
/// "macros": the macro keys. "power": shut down, restart, stay awake. "inbox": notes and files
/// kept for the desktop. "clips": its clipboard history. "files": finding files in its home.
/// "scan": the text in a photo, read onto the desktop's clipboard. "mic": the phone as the
/// desktop's microphone. "touch": the touchpad in datagrams ([`touch`]). "locked": the desktop says
/// whether its lock screen is up, and what it does not do meanwhile.
pub const FEATURES: [&str; 13] = [
    "notices", "update", "monitor", "desks", "macros", "power", "inbox", "clips", "files", "scan",
    "mic", "touch", "locked",
];

/// Late in the evening the desktop asks whether to turn off ([`Evening`]). Not among [`FEATURES`]:
/// a phone names it only once it shows the question.
pub const EVENING: &str = "evening";

/// The finger on the phone opens the lock screen of the desktop ([`unlock`]). Not among
/// [`FEATURES`]: a phone names it only when it can make such a key.
pub const UNLOCK: &str = "unlock";

/// [`FEATURES`] as a hello carries them.
pub fn features() -> Vec<String> {
    FEATURES.iter().map(|f| (*f).to_owned()).collect()
}

/// UDP port the desktop listens on.
pub const PORT: u16 = 47474;

/// Whether an address belongs to Tailscale: 100.64.0.0/10 (CGNAT) or fd7a:115c:a1e0::/48.
pub fn is_tailnet(ip: &std::net::IpAddr) -> bool {
    let cgnat = |v4: std::net::Ipv4Addr| v4.octets()[0] == 100 && (v4.octets()[1] & 0xc0) == 64;
    match ip {
        std::net::IpAddr::V4(v4) => cgnat(*v4),
        std::net::IpAddr::V6(v6) => {
            v6.to_ipv4_mapped().is_some_and(cgnat) || v6.segments()[..3] == [0xfd7a, 0x115c, 0xa1e0]
        }
    }
}
