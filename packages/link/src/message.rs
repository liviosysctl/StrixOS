use serde::{Deserialize, Serialize};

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

/// Goes before the bytes of every file.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FileHeader {
    pub id: u64,
    /// File name only, never a path.
    pub name: String,
    pub size: u64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub mime: Option<String>,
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
