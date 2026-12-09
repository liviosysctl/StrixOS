//! What the phone fetches from the desktop on request: entries of its clipboard history and
//! files found in the owner's home folder.

use serde::{Deserialize, Serialize};

/// One entry of the desktop's clipboard history.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Clip {
    /// What the phone sends back to take it.
    pub id: String,
    /// The start of a text, or what a picture is ("png 640x480, 12 KiB").
    pub preview: String,
    pub image: bool,
}

/// A file the search on the desktop found.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FoundFile {
    /// Where it is, from the owner's home folder: "Documents/pitch.pdf".
    pub path: String,
    /// Bytes.
    pub size: u64,
    /// When it was last written, in seconds since 1970.
    pub modified: u64,
}
