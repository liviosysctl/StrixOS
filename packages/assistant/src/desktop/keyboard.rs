//! Typing into a window of the task: it gets the keyboard for as long as it takes, then the window
//! Livio wrote in has it back, and the pointer stands where it stood. It waits until Livio has
//! pressed nothing for a moment, so that no letter of Livio's lands in the wrong window, and
//! it ends when Livio goes elsewhere in the middle of it, since the letters follow the keyboard.

use super::{
    grant::Grant,
    hand,
    hyprland::{self, Window},
    pointer,
};
use crate::run::unless;
use serde_json::Value;
use std::{
    cell::Cell,
    process::Command,
    sync::mpsc::channel,
    thread,
    time::{Duration, Instant},
};
use wayland_client::{
    Connection, Dispatch, QueueHandle, delegate_noop,
    globals::{GlobalListContents, registry_queue_init},
    protocol::{wl_registry, wl_seat::WlSeat},
};
use wayland_protocols::ext::idle_notify::v1::client::{
    ext_idle_notification_v1::{Event, ExtIdleNotificationV1},
    ext_idle_notifier_v1::ExtIdleNotifierV1,
};

/// Nothing was pressed for this long
const REST: Duration = Duration::from_millis(600);
/// How long typing waits for that
const PATIENCE: Duration = Duration::from_secs(8);
const TYPING: Duration = Duration::from_secs(20);
/// How often it looks whether the window still has the keyboard: a few letters at most go astray
const LOOK: Duration = Duration::from_millis(50);
const LEFT: &str = "Livio went to another window in the middle of it, so only the beginning is \
    typed. Look at the window before you go on, and ask when it is not clear";

pub fn write(grant: &Grant, window: &Window, tool: &str, input: &Value) -> Result<String, String> {
    let args = if tool == "desktop_type" {
        match input["text"].as_str() {
            Some(t) if !t.is_empty() && t.len() <= 4000 => vec!["--".to_string(), t.into()],
            _ => return Err("nothing to type, or too much".into()),
        }
    } else {
        keys(input["keys"].as_str().unwrap_or(""))?
    };
    let _one = hand::alone();
    rest(&|| grant.ended())?;
    grant.holds()?;
    grant.unobstructed()?;
    let before = hyprland::active();
    let home = hyprland::pointer();
    hyprland::focus(&window.address)?;
    // Livio took the keyboard elsewhere: another window, or something of Strix that asks for it
    let (looked, left) = (Cell::new(Instant::now()), Cell::new(false));
    let gone = || {
        if tool == "desktop_type" && !left.get() && looked.get().elapsed() > LOOK {
            let here = hyprland::active().as_deref() == Some(&window.address);
            left.set(!here || grant.unobstructed().is_err());
            looked.set(Instant::now());
        }
        left.get()
    };
    let typed = lent(window).and_then(|()| {
        // A text that is being written ends with the task, wherever it is
        let mut wtype = Command::new("wtype");
        let done = unless(wtype.args(&args), TYPING, &|| grant.ended() || gone());
        if grant.ended() {
            return Err(pointer::STOPPED.into());
        }
        if left.get() {
            return Err(LEFT.into());
        }
        done?
            .then_some(())
            .ok_or_else(|| "typing did not work".into())
    });
    // Livio is somewhere of their own choice by now, and stays there
    if let (true, Err(said)) = (left.get(), &typed) {
        return Err(said.clone());
    }
    // Back to Livio whatever came of it. Giving a window the keyboard takes the pointer there too
    if let Some(b) = before.filter(|b| *b != window.address) {
        let _ = hyprland::focus(&b);
    }
    if let (Some(home), Ok(room)) = (home, hyprland::room()) {
        let _ = pointer::put(room, home);
    }
    typed.map(|()| "done; look again to see what it did".into())
}

/// The keyboard is with this window now, and with nothing else
fn lent(window: &Window) -> Result<(), String> {
    let until = Instant::now() + Duration::from_millis(500);
    while hyprland::active().as_deref() != Some(&window.address) {
        if Instant::now() > until {
            return Err("the window did not take the keyboard".into());
        }
        thread::sleep(Duration::from_millis(20));
    }
    Ok(())
}

/// "ctrl+shift+t" as wtype's arguments. Super and what belongs to the desktop stay Livio's: with
/// them a task would get out of the windows it is about.
fn keys(keys: &str) -> Result<Vec<String>, String> {
    let parts: Vec<&str> = keys
        .split('+')
        .map(str::trim)
        .filter(|p| !p.is_empty())
        .collect();
    let (key, mods) = parts.split_last().ok_or("no key")?;
    let mut held = vec![];
    for m in mods {
        held.push(match m.to_ascii_lowercase().as_str() {
            "ctrl" | "control" => "ctrl",
            "shift" => "shift",
            "alt" => "alt",
            "super" | "logo" | "win" | "meta" => {
                return Err(
                    "the keys with Super belong to the desktop; there are tools for that".into(),
                );
            }
            other => return Err(format!("not a modifier: {other}")),
        });
    }
    if !key.chars().all(|c| c.is_ascii_alphanumeric() || c == '_') {
        return Err(format!("not a key name: {key}"));
    }
    let desktop = key.starts_with("XF86")
        || key.starts_with("Super")
        || key.eq_ignore_ascii_case("print")
        || (held.contains(&"alt") && (key.eq_ignore_ascii_case("tab") || held.contains(&"ctrl")));
    if desktop {
        return Err(format!("{keys} belongs to the desktop"));
    }
    let hold = held.iter().flat_map(|m| ["-M".to_string(), (*m).into()]);
    let let_go = held
        .iter()
        .rev()
        .flat_map(|m| ["-m".to_string(), (*m).into()]);
    let press = ["-k".to_string(), (*key).into()];
    Ok(hold.chain(press).chain(let_go).collect())
}

struct Idle(bool);

impl Dispatch<wl_registry::WlRegistry, GlobalListContents> for Idle {
    fn event(
        _: &mut Self,
        _: &wl_registry::WlRegistry,
        _: wl_registry::Event,
        _: &GlobalListContents,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}
impl Dispatch<ExtIdleNotificationV1, ()> for Idle {
    fn event(
        idle: &mut Self,
        _: &ExtIdleNotificationV1,
        event: Event,
        (): &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        idle.0 = matches!(event, Event::Idled);
    }
}
delegate_noop!(Idle: ExtIdleNotifierV1);
delegate_noop!(Idle: ignore WlSeat);

/// Waits until neither a key nor the pointer was touched for a moment
fn rest(stop: &dyn Fn() -> bool) -> Result<(), String> {
    let (tell, hear) = channel();
    // The compositor speaks when it is so; the thread ends with that, or with the connection
    thread::spawn(move || tell.send(idle()));
    let until = Instant::now() + PATIENCE;
    loop {
        if stop() {
            return Err(pointer::STOPPED.into());
        }
        match hear.recv_timeout(Duration::from_millis(50)) {
            Ok(rested) => return rested,
            Err(_) if Instant::now() > until => {
                return Err("Livio is writing; try again later".into());
            }
            Err(_) => {}
        }
    }
}

fn idle() -> Result<(), String> {
    let connection = Connection::connect_to_env().map_err(|e| format!("no Wayland: {e}"))?;
    let (globals, mut queue) =
        registry_queue_init::<Idle>(&connection).map_err(|e| format!("Wayland: {e}"))?;
    let handle = queue.handle();
    let bound = "this desktop does not say when Livio writes".to_string();
    let seat: WlSeat = globals
        .bind(&handle, 1..=1, ())
        .map_err(|_| bound.clone())?;
    // From version 2 on it asks for the input itself: a film that keeps the screen on is no typing
    let notifier: ExtIdleNotifierV1 = globals.bind(&handle, 2..=2, ()).map_err(|_| bound)?;
    let notification =
        notifier.get_input_idle_notification(REST.as_millis() as u32, &seat, &handle, ());
    let mut state = Idle(false);
    while !state.0 {
        queue
            .blocking_dispatch(&mut state)
            .map_err(|e| format!("Wayland: {e}"))?;
    }
    notification.destroy();
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keys_as_wtype_takes_them() {
        assert_eq!(
            keys("ctrl+shift+t").unwrap(),
            [
                "-M", "ctrl", "-M", "shift", "-k", "t", "-m", "shift", "-m", "ctrl"
            ]
        );
        assert_eq!(keys("Return").unwrap(), ["-k", "Return"]);
        assert!(keys("ctrl+;rm").is_err() && keys("hyper+a").is_err() && keys("").is_err());
    }

    #[test]
    fn the_keys_of_the_desktop_stay_livios() {
        for combo in [
            "super+Return",
            "Super_L",
            "ctrl+alt+F2",
            "alt+Tab",
            "alt+shift+Tab",
            "Print",
            "ctrl+alt+Print",
            "XF86AudioMute",
        ] {
            assert!(keys(combo).unwrap_err().contains("desktop"), "{combo}");
        }
        assert!(keys("ctrl+Tab").is_ok() && keys("alt+F4").is_ok() && keys("F5").is_ok());
    }
}
