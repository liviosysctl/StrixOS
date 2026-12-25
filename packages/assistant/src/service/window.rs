//! A picture of the window behind the chat goes into a talk. Only on the call, only of that one
//! window: what lies over it, the chat above all, is not in it.

use super::{Params, Res, Service};
use crate::desktop::{
    hyprland::{self, Window},
    picture,
};
use std::sync::Arc;

pub fn handle(service: &Arc<Service>, p: &Params) -> Option<Res> {
    (p.method == "window_send").then(|| {
        let all = hyprland::windows()?;
        let window = behind(&all).ok_or("there is no window behind the chat")?;
        let name = if window.title.trim().is_empty() {
            &window.class
        } else {
            &window.title
        };
        // The title says to Livio which window it was
        let name = format!(
            "{}.png",
            super::cache::plain(&name.replace(['/', '\\'], " "))
        );
        service.send_bytes(
            &name,
            "image/png",
            picture::of(window, None)?,
            p.text("talk"),
        )
    })
}

fn is_chat(w: &Window) -> bool {
    w.class == "org.quickshell" && w.title == "Chat"
}

/// Of the windows on the screen the one Livio was in last, before the chat
fn behind(all: &[Window]) -> Option<&Window> {
    all.iter()
        .filter(|w| w.visible && !is_chat(w))
        .min_by_key(|w| w.since)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn it_is_never_the_chat() {
        let window = |class: &str, title: &str, since: i64, visible: bool| Window {
            class: class.into(),
            title: title.into(),
            since,
            visible,
            ..Window::default()
        };
        let all = [
            window("org.quickshell", "Chat", 0, true),
            window("elsewhere", "On another workspace", 1, false),
            window("zen", "A page", 3, true),
            window("org.quickshell", "Settings", 2, true),
        ];
        assert_eq!(behind(&all).unwrap().title, "Settings");
        assert!(behind(&all[..2]).is_none());
    }
}
