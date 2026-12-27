use serde::{Deserialize, Serialize};

use crate::evening::Evening;
use crate::exchange::{Clip, FoundFile};
use crate::update::{UpdateControl, UpdateState};
use crate::watch::{Desk, DeskControl, Macros, Stats, Topic};

/// Everything the two ends say to each other on the message stream.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum Message {
    /// First message of both ends.
    Hello(Hello),
    /// The desktop took the phone's pairing token and keeps its key from now on.
    Paired,
    /// The desktop does not let the phone in; the connection closes after this.
    Refused {
        reason: String,
    },

    /// Phone: its battery, on connect and whenever it changes.
    Battery {
        level: u8,
        charging: bool,
    },
    /// Desktop: make the phone ring until it is found, or stop it.
    Ring,
    RingStop,

    /// Either end: the text that was copied.
    Clipboard {
        text: String,
    },
    /// Either end: open a link in the browser of the other.
    Open {
        url: String,
    },
    /// Either end: a piece of text to keep (shown, ready to copy).
    Text {
        text: String,
    },

    /// Phone: lock the desktop or put it to sleep.
    Power {
        action: Power,
    },
    /// Desktop: the colours of its theme, the theme engine's tokens.json as it is.
    Theme {
        tokens: serde_json::Value,
    },

    /// Desktop: what plays; `None` when nothing does.
    Media {
        media: Option<Media>,
    },
    /// Desktop: the cover of what plays, base64; empty when it has none.
    MediaArt {
        id: String,
        data: String,
    },
    /// Desktop: volume of its speakers, 0 to 1, on connect and after every change from the phone.
    Volume {
        level: f32,
        muted: bool,
    },
    /// Phone: control the player or the volume of the desktop.
    MediaControl {
        control: MediaControl,
    },

    /// Phone as touchpad: move the pointer by so many pixels.
    Pointer {
        dx: f64,
        dy: f64,
    },
    /// Phone as touchpad: scroll, in pixels.
    Scroll {
        dx: f64,
        dy: f64,
    },
    Button {
        button: MouseButton,
        pressed: bool,
    },
    /// Phone as keyboard: text to type as it is.
    Type {
        text: String,
    },
    /// Phone as keyboard: one key, held with modifiers, pressed and released.
    Key {
        key: Key,
        modifiers: Vec<Modifier>,
    },

    /// The file with this id arrived and was saved.
    Received {
        id: u64,
    },

    /// Desktop: something the phone shows as a notification (feature "notices").
    Notice(Notice),

    /// Desktop: where its distribution stands, on connect and whenever that changes (feature
    /// "update").
    Update {
        state: UpdateState,
    },
    /// Phone: start the update, go to another installed version, or look for a newer one.
    UpdateControl {
        control: UpdateControl,
    },

    /// Phone: watch a topic, or stop; renewed every few seconds while its view is open.
    Subscribe {
        topic: Topic,
        on: bool,
    },
    /// Desktop: how busy it is, every two seconds to a phone that watches (feature "monitor").
    Stats {
        stats: Stats,
    },
    /// Phone: end a process, named by its pid and when it started.
    Kill {
        pid: u32,
        started: u64,
    },
    /// Desktop: its desks and their windows, whenever they change (feature "desks").
    Desks {
        desks: Vec<Desk>,
    },
    /// Phone: bring a desk to the front, focus, close or move a window.
    DeskControl {
        control: DeskControl,
    },
    /// Desktop: the macro keys for the window in front (feature "macros").
    Macros {
        macros: Macros,
    },
    /// Phone: press a macro key.
    Macro {
        id: String,
    },
    /// Staying awake, when nothing dims, locks or sleeps by itself (feature "power"). Phone: set
    /// it, or ask with `None`. Desktop: how it is.
    Awake {
        on: Option<bool>,
    },

    /// Phone: a text or a link for the inbox of the desktop, with the phone's number for it
    /// (feature "inbox"). The phone keeps it until the desktop says `Kept`, so it also arrives
    /// when it was written while the desktop was off.
    Note {
        id: u64,
        text: String,
    },
    /// Desktop: the inbox keeps the note or the file with this number of the phone.
    Kept {
        id: u64,
    },

    /// Phone: ask for the clipboard history (feature "clips").
    ClipsAsk,
    /// Desktop: its clipboard history, newest first.
    Clips {
        clips: Vec<Clip>,
    },
    /// Phone: take an entry: a text comes as `Clipboard`, a picture as a file.
    ClipTake {
        id: String,
    },

    /// Phone: look for files in the home folder whose names hold these words (feature "files").
    Find {
        id: u64,
        query: String,
    },
    /// Desktop: what the search with this id found, last written first.
    Found {
        id: u64,
        files: Vec<FoundFile>,
    },
    /// Phone: open a found file on the desktop, or have it sent to the phone.
    FileOpen {
        path: String,
    },
    FileSend {
        path: String,
    },

    /// Desktop: the text it read in the photo with this number (`FileHeader::scan`), now on its
    /// clipboard; empty when it found none (feature "scan").
    Scanned {
        id: u64,
        text: String,
    },

    /// Desktop: whether its lock screen is up, on connect and whenever that changes (feature
    /// "locked"). Until it is unlocked it hands out no files, no clipboard and no windows and takes
    /// no macro keys; the empty answers of the views then mean nothing.
    Locked {
        on: bool,
    },
    /// Desktop: it did not do what the phone just asked for, or did something else with it, with a
    /// sentence to show (feature "locked").
    NotDone {
        why: String,
    },

    /// Desktop: it is late and nobody is there, or how the plan of this evening stands; `None` when
    /// there is nothing (any more). On connect and whenever it changes (feature "evening").
    Evening {
        evening: Option<Evening>,
    },
    /// Phone: turn off when all is done, or leave it on; `off: false` also cancels a plan that
    /// runs. `anyway`: after `Stays`, although something is not saved.
    EveningAnswer {
        id: u64,
        off: bool,
        #[serde(default)]
        anyway: bool,
    },

    /// Desktop: make the key that unlocks this desktop (feature "unlock").
    UnlockEnrol {
        id: u64,
    },
    /// Phone: its public key (SPKI, base64), or why there is none, as a sentence.
    UnlockKey {
        id: u64,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        key: Option<String>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        why: Option<String>,
    },
    /// Desktop: somebody pressed Enter at the lock screen. Sign this text within so many seconds
    /// ([`crate::unlock::Challenge`]).
    UnlockAsk {
        id: u64,
        text: String,
        seconds: u32,
    },
    /// Phone: the signature (DER, base64), or why not: "no", "finger" (the key died), "busy".
    UnlockAnswer {
        id: u64,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        signature: Option<String>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        why: Option<String>,
    },
    /// Desktop: the question with this id is over, take it away.
    UnlockDone {
        id: u64,
        unlocked: bool,
    },
    /// Either end: the key is withdrawn; the other one deletes its half.
    UnlockForget,

    /// What a newer version of the other end says and this one does not know yet; it is skipped.
    #[serde(other)]
    Unknown,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Hello {
    /// Name of the device as its owner sees it, e.g. the host name or the phone model.
    pub name: String,
    pub kind: Kind,
    /// Version of the program, to show; the protocol is what has to match.
    pub version: String,
    pub protocol: u32,
    /// Phone, first connection only: the token of the QR code.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pair: Option<String>,
    /// Desktop: how to wake it from sleep on its home network.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub wake: Option<Wake>,
    /// Desktop: where it can be reached at this moment, the home network first, then Tailscale.
    /// The phone keeps them in place of those of the pairing code, so a desktop that joins a
    /// tailnet after pairing, or gets another address at home, is still found.
    /// Phone: its own addresses in the networks it is in, without those of a VPN (the port says
    /// nothing). The desktop asks for the finger only where one of them is the address it sees:
    /// then nothing in between passes on what comes from elsewhere.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub addresses: Vec<std::net::SocketAddr>,
    /// What this end understands beyond the first version of the protocol ([`crate::FEATURES`]);
    /// the other end sends the messages of a feature only to an end that names it.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub features: Vec<String>,
}

impl Hello {
    pub fn supports(&self, feature: &str) -> bool {
        self.features.iter().any(|f| f == feature)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Kind {
    Desktop,
    Phone,
}

/// The network card that wakes the desktop: its MAC address and the broadcast address of its network.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Wake {
    pub mac: String,
    pub broadcast: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Power {
    Lock,
    Sleep,
    /// Feature "power".
    Shutdown,
    Reboot,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Media {
    /// Name of the player, e.g. "Spotify".
    pub player: String,
    pub title: String,
    pub artist: String,
    pub album: String,
    pub playing: bool,
    pub position_ms: Option<u64>,
    pub length_ms: Option<u64>,
    pub can_next: bool,
    pub can_previous: bool,
    pub can_seek: bool,
    /// Id of the cover; the cover itself follows as MediaArt when it changes.
    pub art: Option<String>,
    /// Address of a cover on the web, which the phone loads itself.
    pub art_url: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(tag = "action", rename_all = "snake_case")]
pub enum MediaControl {
    PlayPause,
    Next,
    Previous,
    Seek { position_ms: u64 },
    Volume { level: f32 },
    Mute,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum MouseButton {
    Left,
    Right,
    Middle,
}

/// Keys the phone's keyboard lacks or that work only together with a modifier.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Key {
    Enter,
    Backspace,
    Delete,
    Tab,
    Escape,
    Space,
    Up,
    Down,
    Left,
    Right,
    Home,
    End,
    PageUp,
    PageDown,
    /// F1 to F12.
    F(u8),
    /// A letter or digit, for shortcuts like Ctrl C.
    Char(char),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Modifier {
    Shift,
    Ctrl,
    Alt,
    Super,
}

/// Something that happened on the desktop while its owner was not looking at it.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Notice {
    pub id: u64,
    pub kind: NoticeKind,
    pub title: String,
    pub body: String,
    /// Where it comes from: the program that notified, or the address of who logged in.
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub source: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum NoticeKind {
    /// A command in a terminal that ran for a while has ended.
    Command,
    /// A notification of the desktop that came while it was locked.
    Desktop,
    /// Somebody logged in over SSH.
    Login,
    /// The update of the distribution ended, or could not start.
    Update,
    /// The disk is almost full or the processor runs hot (feature "monitor").
    Warning,
}

/// Goes before the bytes of every file.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FileHeader {
    pub id: u64,
    /// File name only, never a path.
    pub name: String,
    pub size: u64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub mime: Option<String>,
    /// Phone: the file is for the inbox of the desktop, with the phone's number for it; the
    /// desktop answers `Kept` with that number instead of `Received`.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub inbox: Option<u64>,
    /// Phone: a photo whose text the desktop reads onto its clipboard, with the phone's number
    /// for it; the desktop answers `Scanned` with that number instead of `Received`.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub scan: Option<u64>,
}

/// Live sound on a one-way stream of its own (the phone's microphone, feature "mic"): signed
/// 16-bit samples, little-endian, the channels interleaved, until the stream ends.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct Sound {
    pub rate: u32,
    pub channels: u8,
}

impl FileHeader {
    /// The name without anything that could leave the folder it is saved in.
    pub fn safe_name(&self) -> String {
        let base = self.name.rsplit(['/', '\\']).next().unwrap_or_default();
        let cleaned: String = base
            .chars()
            .filter(|c| !c.is_control())
            .collect::<String>()
            .trim()
            .trim_start_matches('.')
            .to_owned();
        if cleaned.is_empty() {
            format!("file-{}", self.id)
        } else {
            cleaned
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn what_a_newer_version_says_is_skipped() {
        let message: Message =
            serde_json::from_str(r#"{"type": "teleport", "to": "the moon"}"#).unwrap();
        assert_eq!(message, Message::Unknown);
    }

    #[test]
    fn what_is_asked_and_answered_keeps_its_shape_on_the_wire() {
        use crate::{EveningState, Why};
        let round = |message: Message, wire: &str| {
            assert_eq!(serde_json::to_string(&message).unwrap(), wire);
            assert_eq!(serde_json::from_str::<Message>(wire).unwrap(), message);
        };
        round(
            Message::Locked { on: true },
            r#"{"type":"locked","on":true}"#,
        );
        round(
            Message::Evening {
                evening: Some(Evening {
                    id: 7,
                    state: EveningState::Asks,
                    why: Why::Backup,
                    text: "Its backup is running.".into(),
                    until: None,
                    backup: None,
                    anyway: false,
                }),
            },
            r#"{"type":"evening","evening":{"id":7,"state":"asks","why":"backup","text":"Its backup is running."}}"#,
        );
        round(
            Message::UnlockAnswer {
                id: 3,
                signature: None,
                why: Some("finger".into()),
            },
            r#"{"type":"unlock_answer","id":3,"why":"finger"}"#,
        );
        round(Message::UnlockForget, r#"{"type":"unlock_forget"}"#);
        // an answer without `anyway` is a plain one
        assert_eq!(
            serde_json::from_str::<Message>(r#"{"type":"evening_answer","id":7,"off":true}"#)
                .unwrap(),
            Message::EveningAnswer {
                id: 7,
                off: true,
                anyway: false
            }
        );
    }

    #[test]
    fn a_window_is_named_by_its_action_on_the_wire() {
        let close = Message::DeskControl {
            control: DeskControl::Close {
                window: "0x55d0".into(),
            },
        };
        let wire = serde_json::to_string(&close).unwrap();
        assert_eq!(
            wire,
            r#"{"type":"desk_control","control":{"action":"close","window":"0x55d0"}}"#
        );
        assert_eq!(serde_json::from_str::<Message>(&wire).unwrap(), close);
    }

    #[test]
    fn a_hello_of_the_first_version_names_no_features() {
        let hello: Hello = serde_json::from_str(
            r#"{"name": "phone", "kind": "phone", "version": "0.10.0", "protocol": 1}"#,
        )
        .unwrap();
        assert!(!hello.supports("notices"));
        let now = Hello {
            features: crate::features(),
            ..hello
        };
        assert!(now.supports("notices") && now.supports("update"));
        assert!(serde_json::to_string(&now).unwrap().contains("features"));
    }

    #[test]
    fn a_hello_carries_the_addresses_of_the_desktop_only_when_it_has_some() {
        let phone: Hello = serde_json::from_str(
            r#"{"name": "phone", "kind": "phone", "version": "0.12.0", "protocol": 1}"#,
        )
        .unwrap();
        assert!(phone.addresses.is_empty());
        assert!(!serde_json::to_string(&phone).unwrap().contains("addresses"));
        let desktop = Hello {
            kind: Kind::Desktop,
            addresses: vec![
                "192.168.1.20:47474".parse().unwrap(),
                "100.101.102.103:47474".parse().unwrap(),
            ],
            ..phone
        };
        let wire = serde_json::to_string(&desktop).unwrap();
        assert!(wire.contains(r#""addresses":["192.168.1.20:47474","100.101.102.103:47474"]"#));
        assert_eq!(serde_json::from_str::<Hello>(&wire).unwrap(), desktop);
    }

    #[test]
    fn a_notice_keeps_its_kind_on_the_wire() {
        let notice = Message::Notice(Notice {
            id: 3,
            kind: NoticeKind::Login,
            title: "SSH login".into(),
            body: "somebody logged in".into(),
            source: String::new(),
        });
        let wire = serde_json::to_string(&notice).unwrap();
        assert!(wire.contains(r#""type":"notice""#) && wire.contains(r#""kind":"login""#));
        assert_eq!(serde_json::from_str::<Message>(&wire).unwrap(), notice);
    }
}
