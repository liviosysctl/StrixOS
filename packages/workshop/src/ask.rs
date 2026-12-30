//! What stands on a card, and which words answer it.

use serde::{Deserialize, Serialize};

fn always() -> bool {
    true
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(tag = "kind", rename_all = "lowercase", deny_unknown_fields)]
pub enum Ask {
    /// The four lines of every approval
    Yes {
        title: String,
        changes: String,
        notice: String,
        checked: String,
        back: String,
        /// Hash and subject
        #[serde(default)]
        commits: Vec<(String, String)>,
        /// It asks for the password. Only a card that says otherwise does without
        #[serde(default = "always")]
        sealed: bool,
        #[serde(default)]
        from: String,
        #[serde(default)]
        session: String,
    },
    /// A secret that goes straight into the keyring under this name
    Key {
        title: String,
        what: String,
        made: String,
        goes: String,
        name: String,
        #[serde(default)]
        from: String,
        #[serde(default)]
        session: String,
    },
    Question {
        title: String,
        #[serde(default)]
        text: String,
        options: Vec<Choice>,
        #[serde(default)]
        from: String,
        #[serde(default)]
        session: String,
    },
    Look {
        title: String,
        pictures: Vec<Picture>,
        #[serde(default)]
        from: String,
        #[serde(default)]
        session: String,
    },
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Choice {
    pub title: String,
    #[serde(default)]
    pub note: String,
    #[serde(default)]
    pub recommended: bool,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Picture {
    pub title: String,
    pub path: String,
}

impl Ask {
    pub fn parse(text: &str) -> Result<Self, String> {
        let ask: Self = serde_json::from_str(text).map_err(|e| e.to_string())?;
        match &ask {
            Self::Question { options, .. } if !(2..=4).contains(&options.len()) => {
                Err("a question has two to four answers".to_owned())
            }
            Self::Key { name, .. } if !kept_as(name) => Err(
                "the name of a key has small letters, digits, dashes and underscores".to_owned(),
            ),
            Self::Look { pictures, .. } if pictures.is_empty() => {
                Err("there is no picture to look at".to_owned())
            }
            _ if ask.words().iter().any(|w| w.trim().is_empty()) => {
                Err("a line of the card is empty".to_owned())
            }
            _ => Ok(ask),
        }
    }

    /// What has to stand on it, so that a person knows what they answer
    fn words(&self) -> Vec<&str> {
        match self {
            Self::Yes {
                title,
                changes,
                notice,
                checked,
                back,
                ..
            } => vec![title, changes, notice, checked, back],
            Self::Key {
                title,
                what,
                made,
                goes,
                ..
            } => vec![title, what, made, goes],
            Self::Question { title, options, .. } => std::iter::once(title.as_str())
                .chain(options.iter().map(|o| o.title.as_str()))
                .collect(),
            Self::Look {
                title, pictures, ..
            } => std::iter::once(title.as_str())
                .chain(pictures.iter().map(|p| p.title.as_str()))
                .collect(),
        }
    }

    pub fn title(&self) -> &str {
        match self {
            Self::Yes { title, .. }
            | Self::Key { title, .. }
            | Self::Question { title, .. }
            | Self::Look { title, .. } => title,
        }
    }

    /// Whether this word from the window answers it. That a key is kept only the window's program says, once it is
    pub fn takes(&self, word: &str) -> bool {
        match self {
            Self::Yes { .. } => matches!(word, "yes" | "no"),
            Self::Key { .. } => word == "no",
            Self::Question { options, .. } => {
                word.parse::<usize>().is_ok_and(|n| n < options.len())
            }
            Self::Look { .. } => matches!(word, "good" | "wrong"),
        }
    }
}

/// As the keyring wants the names of its keys
fn kept_as(name: &str) -> bool {
    let small = |b: u8| b.is_ascii_lowercase() || b.is_ascii_digit();
    name.len() <= 64
        && name.bytes().next().is_some_and(small)
        && name.bytes().all(|b| small(b) || matches!(b, b'-' | b'_'))
}
