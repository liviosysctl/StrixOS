//! Clicks, scrolls and drags in a window of the task: where they go, and whether they may land
//! there now. How the pointer is borrowed for it is pointer.rs's.

use super::{
    cursors,
    grant::Grant,
    hyprland::{self, Layer, Window},
    pointer::{self, Button, Manners, Stroke},
};
use serde_json::Value;
use std::{sync::Mutex, thread, time::Duration};

/// One stroke at a time, whoever does it
static HAND: Mutex<()> = Mutex::new(());
/// The cursor glides to its point first (StaffCursors.qml): it is there when the stroke is done
const GLIDE: Duration = Duration::from_millis(420);

/// Surfaces of the shell that let every click through
const THROUGH: [&str; 6] = [
    "strix-staff-cursors",
    "strix-announcer",
    "strix-announcer-floor",
    "strix-recording",
    "strix-frames",
    "strix-osd",
];

pub fn alone() -> std::sync::MutexGuard<'static, ()> {
    HAND.lock().unwrap_or_else(|broken| broken.into_inner())
}

fn stroke(
    tool: &str,
    input: &Value,
    to: impl Fn() -> Result<(i64, i64), String>,
) -> Result<Stroke, String> {
    let notches = |k: &str| input[k].as_i64().unwrap_or(0).clamp(-50, 50) as i32;
    Ok(match tool {
        "desktop_scroll" => match (notches("down"), notches("right")) {
            (0, 0) => return Err("scroll how far? give down or right in notches".into()),
            (down, right) => Stroke::Scroll { down, right },
        },
        "desktop_drag" => Stroke::Drag { to: to()? },
        _ => Stroke::Click {
            button: match input["button"].as_str().unwrap_or("left") {
                "left" => Button::Left,
                "right" => Button::Right,
                "middle" => Button::Middle,
                other => return Err(format!("a mouse has no button {other}")),
            },
            times: input["times"].as_u64().unwrap_or(1).clamp(1, 3) as u8,
        },
    })
}

pub fn strike(
    grant: &Grant,
    window: &Window,
    tool: &str,
    input: &Value,
    label: &str,
) -> Result<String, String> {
    let at = grant.place(window, &input["x"], &input["y"])?;
    let to = || grant.place(window, &input["to_x"], &input["to_y"]);
    let stroke = stroke(tool, input, to)?;
    let _one = alone();
    // Asked now, so that nobody waits for a stroke that cannot be done, and again right before it:
    // Livio may have moved something in the meantime
    let ready = || {
        grant.holds()?;
        grant.unobstructed()?;
        let all = hyprland::windows()?;
        let now = all.iter().find(|w| w.address == window.address);
        let now = now.ok_or("that window is not there any more")?;
        if (now.at, now.size) != (window.at, window.size) {
            return Err("the window has moved; look at it again".into());
        }
        reaches(&all, &hyprland::layers(), now, at)?;
        match stroke {
            Stroke::Drag { to } => reaches(&all, &hyprland::layers(), now, to),
            _ => Ok(()),
        }
    };
    ready()?;
    cursors::point(&grant.who, at, label);
    thread::sleep(GLIDE);
    let manners = Manners {
        whereabouts: &hyprland::pointer,
        stop: &|| grant.ended(),
        ready: &ready,
    };
    pointer::act(hyprland::room()?, at, stroke, &manners)?;
    Ok("done; look again to see what it did".into())
}

/// Whether a point of this window is the topmost thing there
fn reaches(all: &[Window], layers: &[Layer], w: &Window, at: (i64, i64)) -> Result<(), String> {
    if !w.visible {
        return Err(
            "the window is on a workspace that is not shown; go there with desktop_focus".into(),
        );
    }
    let mine = all.iter().position(|o| o.address == w.address);
    let over = all.iter().enumerate().find(|(i, o)| {
        let above = match (o.floating, w.floating) {
            // Those that float lie over the others; among themselves the later one is on top
            (true, true) => Some(*i) > mine,
            (true, false) => true,
            (false, _) => o.fullscreen && !w.fullscreen,
        };
        o.address != w.address && o.visible && o.holds(at) && above
    });
    if let Some((_, o)) = over {
        let name = if o.title.is_empty() {
            &o.class
        } else {
            &o.title
        };
        return Err(format!("the window \"{name}\" lies over that point"));
    }
    match layers
        .iter()
        .find(|l| l.holds(at) && !THROUGH.contains(&l.name.as_str()))
    {
        Some(l) if l.name == "strix-staff-bar" => Err(
            "the bar with Livio's Stop button lies over that point and stays; scroll the window \
             until what you want is elsewhere"
                .into(),
        ),
        Some(_) => {
            Err("something of Strix lies over that point; try again in a few seconds".into())
        }
        None => Ok(()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn window(address: &str, at: (i64, i64), floating: bool) -> Window {
        Window {
            address: address.into(),
            title: address.into(),
            at,
            size: (100, 100),
            visible: true,
            floating,
            ..Window::default()
        }
    }

    #[test]
    fn what_lies_over_a_point_is_not_clicked() {
        let under = window("under", (0, 0), false);
        let chat = window("Chat", (50, 50), true);
        let newer = window("newer", (50, 50), true);
        let all = [under.clone(), chat.clone(), newer.clone()];
        assert!(reaches(&all, &[], &under, (10, 10)).is_ok());
        let said = reaches(&all, &[], &under, (60, 60)).unwrap_err();
        assert!(said.contains("\"Chat\" lies over"), "{said}");
        assert!(reaches(&all, &[], &newer, (60, 60)).is_ok());
        assert!(reaches(&all, &[], &chat, (60, 60)).is_err());
        let mut away = under.clone();
        away.visible = false;
        assert!(reaches(&all, &[], &away, (10, 10)).is_err());
        let layer = |name: &str| Layer {
            name: name.into(),
            at: (0, 0),
            size: (20, 20),
        };
        assert!(reaches(&all, &[layer("strix-notifications")], &under, (10, 10)).is_err());
        assert!(reaches(&all, &[layer("strix-staff-cursors")], &under, (10, 10)).is_ok());
    }

    #[test]
    fn a_call_as_a_stroke() {
        let to = || Ok((5, 5));
        let click = stroke(
            "desktop_click",
            &json!({ "times": 9, "button": "right" }),
            to,
        );
        let expected = Stroke::Click {
            button: Button::Right,
            times: 3,
        };
        assert_eq!(click.unwrap(), expected);
        assert!(stroke("desktop_click", &json!({ "button": "fourth" }), to).is_err());
        assert!(stroke("desktop_scroll", &json!({}), to).is_err());
        let far = stroke("desktop_scroll", &json!({ "down": -900 }), to);
        assert_eq!(
            far.unwrap(),
            Stroke::Scroll {
                down: -50,
                right: 0
            }
        );
    }
}
