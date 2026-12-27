//! What a phone may do while the desktop is locked. Whoever holds the unlocked phone gets no
//! more out of the desktop than whoever stands before its lock screen: its state, the media keys,
//! sleep and power, the password field; what the phone sends is kept in the inbox. No files, no
//! clipboard, no windows, no macro keys, no other version of the system.

use link::{Key, Message, Modifier, UpdateControl};

/// What happens to a message of the phone while the desktop is locked.
#[derive(Debug, PartialEq, Eq)]
pub enum Verdict {
    /// As always.
    Do,
    /// The text goes into the inbox instead of onto the clipboard or into the browser.
    Keep { text: String, what: &'static str },
    /// Not now; the sentence is for the phone.
    No(&'static str),
}

const FILES: &str = "The PC is locked. Unlock it to get to its files.";
const CLIPBOARD: &str = "The PC is locked. Unlock it to use its clipboard.";
const WINDOWS: &str = "The PC is locked. Unlock it to get to its windows.";
const MACROS: &str = "The PC is locked. Unlock it to use the macro keys.";
const PROGRAMS: &str = "The PC is locked. Unlock it to end a program.";
const VERSION: &str = "The PC is locked. Unlock it to change its version.";
const KEYS: &str = "The PC is locked. It only takes the password now.";
pub const MICROPHONE: &str = "The PC is locked. Unlock it to use the phone as its microphone.";

/// Every message by its name, without a wildcard: a new one has to be decided here before the
/// link builds again.
pub fn judge(message: &Message) -> Verdict {
    use Verdict::{Do, Keep, No};
    match message {
        Message::Find { .. } | Message::FileOpen { .. } | Message::FileSend { .. } => No(FILES),
        Message::Clipboard { .. } | Message::ClipsAsk | Message::ClipTake { .. } => No(CLIPBOARD),
        Message::DeskControl { .. } => No(WINDOWS),
        Message::Macro { .. } => No(MACROS),
        Message::Kill { .. } => No(PROGRAMS),
        Message::UpdateControl {
            control: UpdateControl::Start | UpdateControl::Switch { .. },
        } => No(VERSION),
        Message::Key { key, modifiers } if !for_the_password(key, modifiers) => No(KEYS),
        Message::Open { url } => Keep {
            text: url.clone(),
            what: "The link",
        },
        Message::Text { text } => Keep {
            text: text.clone(),
            what: "The text",
        },

        // the lock screen has a password field, the pointer and the media keys itself; what a
        // subscription gets while locked says `follow_desks` and `follow_monitor`
        Message::Key { .. }
        | Message::Type { .. }
        | Message::Pointer { .. }
        | Message::Scroll { .. }
        | Message::Button { .. }
        | Message::MediaControl { .. }
        | Message::Subscribe { .. }
        // turning off, sleeping, staying awake and looking for an update hand nothing out and
        // change nothing that stays
        | Message::Power { .. }
        | Message::Awake { .. }
        | Message::UpdateControl {
            control: UpdateControl::Look,
        }
        | Message::EveningAnswer { .. }
        | Message::UnlockKey { .. }
        | Message::UnlockAnswer { .. }
        | Message::UnlockForget
        | Message::Battery { .. }
        | Message::Note { .. }
        | Message::Received { .. } => Do,

        // what only a desktop says, and what is not known, does nothing anyway
        Message::Hello(_)
        | Message::Paired
        | Message::Refused { .. }
        | Message::Ring
        | Message::RingStop
        | Message::Theme { .. }
        | Message::Media { .. }
        | Message::MediaArt { .. }
        | Message::Volume { .. }
        | Message::Notice(_)
        | Message::Update { .. }
        | Message::Stats { .. }
        | Message::Desks { .. }
        | Message::Macros { .. }
        | Message::Kept { .. }
        | Message::Clips { .. }
        | Message::Found { .. }
        | Message::Scanned { .. }
        | Message::Locked { .. }
        | Message::NotDone { .. }
        | Message::Evening { .. }
        | Message::UnlockEnrol { .. }
        | Message::UnlockAsk { .. }
        | Message::UnlockDone { .. }
        | Message::Unknown => Do,
    }
}

/// The keys a password is typed and corrected with. Ctrl, Alt and Super stay out: with them come
/// the consoles (Ctrl Alt F2) and whatever hotkey works on the lock screen.
fn for_the_password(key: &Key, modifiers: &[Modifier]) -> bool {
    let plain = modifiers.iter().all(|m| *m == Modifier::Shift);
    plain
        && matches!(
            key,
            Key::Enter
                | Key::Backspace
                | Key::Delete
                | Key::Escape
                | Key::Space
                | Key::Left
                | Key::Right
                | Key::Home
                | Key::End
                | Key::Char(_)
        )
}

/// Whether the desktop counts as locked, from what the shell said last (`None`: nothing since the
/// link started) and what the compositor says now (`None`: it does not answer). Either of them is
/// enough for a yes; when nobody knows, it is locked.
pub fn is_locked(told: Option<bool>, seen: Option<bool>) -> bool {
    match (told, seen) {
        (Some(true), _) | (_, Some(true)) | (None, None) => true,
        (Some(false), _) | (_, Some(false)) => false,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use link::{DeskControl, MediaControl, Power};

    #[test]
    fn nothing_leaves_a_locked_desktop() {
        let path = || "Documents/plan.pdf".to_owned();
        let window = || "0xaa".to_owned();
        for message in [
            Message::Find {
                id: 1,
                query: "plan".into(),
            },
            Message::FileOpen { path: path() },
            Message::FileSend { path: path() },
            Message::ClipsAsk,
            Message::ClipTake { id: "1".into() },
            Message::Clipboard { text: "x".into() },
            Message::Macro { id: "3".into() },
            Message::Kill { pid: 1, started: 1 },
            Message::UpdateControl {
                control: UpdateControl::Start,
            },
            Message::UpdateControl {
                control: UpdateControl::Switch { generation: 41 },
            },
            Message::DeskControl {
                control: DeskControl::Close { window: window() },
            },
        ] {
            assert!(
                matches!(judge(&message), Verdict::No(why) if why.starts_with("The PC is locked.")),
                "{message:?}"
            );
        }
    }

    #[test]
    fn what_the_lock_screen_offers_stays() {
        for message in [
            Message::Power {
                action: Power::Sleep,
            },
            Message::Power {
                action: Power::Shutdown,
            },
            Message::UpdateControl {
                control: UpdateControl::Look,
            },
            Message::MediaControl {
                control: MediaControl::Next,
            },
            Message::Type {
                text: "a password".into(),
            },
            Message::Note {
                id: 1,
                text: "buy milk".into(),
            },
            Message::Battery {
                level: 80,
                charging: false,
            },
        ] {
            assert_eq!(judge(&message), Verdict::Do, "{message:?}");
        }
    }

    #[test]
    fn a_link_is_kept_and_not_opened() {
        let verdict = judge(&Message::Open {
            url: "https://example.org".into(),
        });
        assert!(matches!(verdict, Verdict::Keep { text, .. } if text == "https://example.org"));
    }

    #[test]
    fn only_the_keys_of_a_password_go_through() {
        let key = |key: Key, modifiers: &[Modifier]| {
            judge(&Message::Key {
                key,
                modifiers: modifiers.to_vec(),
            }) == Verdict::Do
        };
        assert!(key(Key::Enter, &[]) && key(Key::Backspace, &[]));
        assert!(key(Key::Char('a'), &[Modifier::Shift]));
        assert!(!key(Key::F(2), &[Modifier::Ctrl, Modifier::Alt]));
        assert!(!key(Key::F(2), &[]));
        assert!(!key(Key::Char('v'), &[Modifier::Ctrl]));
        assert!(!key(Key::Enter, &[Modifier::Super]));
        assert!(!key(Key::Tab, &[]));
    }

    #[test]
    fn in_doubt_it_is_locked() {
        assert!(is_locked(None, None));
        assert!(is_locked(Some(true), None));
        // the shell fell over and started anew behind a lock the compositor still holds
        assert!(is_locked(Some(false), Some(true)));
        // the shell knows first when it locks
        assert!(is_locked(Some(true), Some(false)));
        assert!(!is_locked(Some(false), Some(false)));
        assert!(!is_locked(Some(false), None));
        assert!(!is_locked(None, Some(false)));
    }
}
