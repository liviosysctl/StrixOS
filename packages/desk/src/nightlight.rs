//! `<id>-nightlight`: warmer colours in the evening. How warm and from when to when is in
//! ~/.config/<id>/nightlight.json; the dock and Settings › Display write it. The hours switch the
//! light, and by hand it stays as it is until the next of them.
//!
//!   on|off|toggle    by hand
//!   state            on or off
//!   show             the settings as JSON, with whether it is on
//!   set warmth N     how warm it is, in kelvin: 6000 is hardly to be seen, 2500 is a candle
//!   set from|to H:M  the hours it is on by itself
//!   try N            looks at a warmth without keeping it
//!   apply            the file has changed (<id>-history undo)
//!   run              start hyprsunset and switch it at those hours (the user service)
//!
//! A ~/.config/hypr/hyprsunset.conf of one's own has its hours in its place.

use std::fs;
use std::path::Path;
use std::process::{Command, ExitCode};
use std::thread::sleep;
use std::time::Duration;

use serde_json::{Value, json};

use crate::run::{become_it, config_home, quiet, read, runtime_dir};
use crate::{Call, usage};

const USAGE: &str =
    "on|off|toggle|state|show|set warmth KELVIN|set from|to HOUR:MINUTE|try KELVIN|apply|run";
/// The warmest and the coolest there is
const WARMEST: u64 = 2500;
const COOLEST: u64 = 6000;
/// How often the clock is looked at
const TICK: Duration = Duration::from_secs(15);

#[derive(Clone, Debug, PartialEq)]
struct Settings {
    warmth: u64,
    /// Minutes since midnight
    from: u32,
    to: u32,
}

impl Settings {
    /// The ones of the file over the defaults; what makes no sense in it counts as not set
    fn load(file: &Path) -> Settings {
        let own = written(file);
        let hour = |key: &str, usual| own[key].as_str().and_then(minutes).unwrap_or(usual);
        Settings {
            warmth: own["warmth"]
                .as_u64()
                .map_or(4500, |k| k.clamp(WARMEST, COOLEST)),
            from: hour("from", 20 * 60),
            to: hour("to", 7 * 60),
        }
    }

    fn json(&self) -> Value {
        json!({ "warmth": self.warmth, "from": clock(self.from), "to": clock(self.to) })
    }

    /// Whether the hours want it on at a minute of the day. They may go over midnight; from an
    /// hour to the same hour is never
    fn wanted(&self, minute: u32) -> bool {
        if self.from <= self.to {
            (self.from..self.to).contains(&minute)
        } else {
            minute >= self.from || minute < self.to
        }
    }
}

/// What the file says, null when it is not there or not JSON
fn written(file: &Path) -> Value {
    fs::read_to_string(file)
        .ok()
        .and_then(|text| serde_json::from_str(&text).ok())
        .unwrap_or(Value::Null)
}

/// Writes one setting down, the others stay as they are
fn write(file: &Path, key: &str, value: Value) -> Result<(), String> {
    let error = |e: std::io::Error| format!("{}: {e}", file.display());
    if let Some(folder) = file.parent() {
        fs::create_dir_all(folder).map_err(error)?;
    }
    let mut all = written(file);
    if !all.is_object() {
        all = json!({});
    }
    all[key] = value;
    let new = file.with_extension("json.new");
    fs::write(&new, format!("{all:#}\n")).map_err(error)?;
    fs::rename(&new, file).map_err(error)
}

/// "20:00" and "7:30" as minutes since midnight
fn minutes(text: &str) -> Option<u32> {
    let (hour, minute) = text.split_once(':')?;
    let (hour, minute) = (hour.parse::<u32>().ok()?, minute.parse::<u32>().ok()?);
    (hour < 24 && minute < 60).then_some(hour * 60 + minute)
}

fn clock(minutes: u32) -> String {
    format!("{:02}:{:02}", minutes / 60, minutes % 60)
}

unsafe extern "C" {
    /// The crate libc has it from 0.2.192
    fn tzset();
}

/// The minute of the day where the machine is, also after it has travelled
fn minute_of_the_day() -> u32 {
    // SAFETY: tzset has no preconditions, this program has one thread; time and localtime_r only
    // write the values they are handed
    let parts = unsafe {
        tzset();
        let now = libc::time(std::ptr::null_mut());
        let mut parts: libc::tm = std::mem::zeroed();
        libc::localtime_r(&now, &mut parts);
        parts
    };
    u32::try_from(parts.tm_hour * 60 + parts.tm_min).unwrap_or(0)
}

fn sunset(args: &[&str]) -> bool {
    quiet("hyprctl", &[&["hyprsunset"], args].concat())
}

fn switch(on: bool, warmth: u64) -> bool {
    if on {
        sunset(&["temperature", &warmth.to_string()])
    } else {
        sunset(&["identity"])
    }
}

/// hyprsunset keeps its last temperature while it is off: what counts is whether it leaves the
/// colours alone
fn is_on() -> bool {
    read("hyprctl", &["hyprsunset", "identity", "get"]).is_some_and(|said| said.trim() == "false")
}

/// Switches the light when the hours want something else than the last time somebody asked. The
/// answer is in `asked`, so whoever comes first switches, and by hand it stays until the next hour
fn follow(settings: &Settings, minute: u32, asked: &Path, switch: impl Fn(bool) -> bool) -> bool {
    let wanted = settings.wanted(minute);
    let word = if wanted { "on" } else { "off" };
    if fs::read_to_string(asked).is_ok_and(|last| last.trim() == word) {
        return false;
    }
    // Not there yet (the session has just begun): the next look at the clock tries again
    switch(wanted) && fs::write(asked, word).is_ok()
}

pub fn run(call: &Call, args: &[String]) -> Result<ExitCode, String> {
    let args: Vec<&str> = args.iter().map(String::as_str).collect();
    let file = config_home().join(&call.id).join("nightlight.json");
    let runtime = runtime_dir().join(&call.id).join("nightlight");
    let asked = runtime.join("asked");
    let own = config_home().join("hypr/hyprsunset.conf");
    let settings = Settings::load(&file);
    let done = |done: bool| {
        if done {
            Ok(ExitCode::SUCCESS)
        } else {
            Err("hyprsunset does not answer".to_string())
        }
    };
    match args.as_slice() {
        [] | ["state"] => println!("{}", if is_on() { "on" } else { "off" }),
        ["on"] => return done(switch(true, settings.warmth)),
        ["off"] => return done(switch(false, 0)),
        ["toggle"] => return done(switch(!is_on(), settings.warmth)),
        ["show"] => {
            let mut all = settings.json();
            all["on"] = json!(is_on());
            all["own"] = json!(own.exists());
            println!("{all:#}");
        }
        ["try", kelvin] => {
            let Some(kelvin) = warmth(kelvin) else {
                return Ok(usage(call, USAGE));
            };
            return done(switch(true, kelvin));
        }
        ["set", key, value] => {
            let known = match *key {
                "warmth" => warmth(value).map(|kelvin| json!(kelvin)),
                "from" | "to" => minutes(value).map(|minute| json!(clock(minute))),
                _ => None,
            };
            let Some(new) = known else {
                return Ok(usage(call, USAGE));
            };
            write(&file, key, new)?;
            apply(&Settings::load(&file), &asked, &own);
        }
        ["apply"] => apply(&settings, &asked, &own),
        ["run"] => return keep(&file, &runtime, &asked, &own),
        _ => return Ok(usage(call, USAGE)),
    }
    Ok(ExitCode::SUCCESS)
}

fn warmth(text: &str) -> Option<u64> {
    text.parse()
        .ok()
        .filter(|kelvin| (WARMEST..=COOLEST).contains(kelvin))
}

/// The settings have changed: the hours may want something else now, and the light that is on
/// takes the new warmth
fn apply(settings: &Settings, asked: &Path, own: &Path) {
    let minute = minute_of_the_day();
    let switched =
        !own.exists() && follow(settings, minute, asked, |on| switch(on, settings.warmth));
    if !switched && is_on() {
        switch(true, settings.warmth);
    }
}

/// hyprsunset, and the clock beside it. It has hours of its own, but reads them only when it
/// starts, and every new start would let the screen flash
fn keep(file: &Path, runtime: &Path, asked: &Path, own: &Path) -> Result<ExitCode, String> {
    if own.exists() {
        return become_it("hyprsunset", &[]);
    }
    let settings = Settings::load(file);
    let wanted = settings.wanted(minute_of_the_day());
    // A configuration without hours, in a place that is looked at first (its option for the path
    // of one does not work in 0.4)
    let config = runtime.join("hypr/hyprsunset.conf");
    fs::create_dir_all(runtime.join("hypr"))
        .and_then(|()| fs::write(&config, format!("# See {}\n", file.display())))
        .and_then(|()| fs::write(asked, if wanted { "on" } else { "off" }))
        .map_err(|e| format!("{}: {e}", runtime.display()))?;
    let kelvin = settings.warmth.to_string();
    let args = if wanted {
        vec!["-t", &kelvin]
    } else {
        vec!["-i"]
    };
    let mut child = Command::new("hyprsunset")
        .args(args)
        .env("XDG_CONFIG_HOME", runtime)
        .spawn()
        .map_err(|e| format!("hyprsunset: {e}"))?;
    loop {
        sleep(TICK);
        // The service starts both again
        if let Some(status) = child.try_wait().map_err(|e| e.to_string())? {
            return Err(format!("hyprsunset ended: {status}"));
        }
        let settings = Settings::load(file);
        follow(&settings, minute_of_the_day(), asked, |on| {
            switch(on, settings.warmth)
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::cell::RefCell;
    use std::path::PathBuf;

    fn scratch(name: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("desk-night-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    fn usual() -> Settings {
        Settings {
            warmth: 4500,
            from: 20 * 60,
            to: 7 * 60,
        }
    }

    #[test]
    fn an_hour_is_read_and_written() {
        assert_eq!(minutes("20:00"), Some(1200));
        assert_eq!(minutes("7:05"), Some(425));
        assert_eq!(clock(425), "07:05");
        for wrong in ["", "7", "24:00", "12:60", "-1:00", "a:b"] {
            assert_eq!(minutes(wrong), None, "{wrong}");
        }
    }

    #[test]
    fn the_file_lies_over_the_defaults() {
        let dir = scratch("file");
        let file = dir.join("strix/nightlight.json");
        assert_eq!(Settings::load(&file), usual());
        write(&file, "warmth", json!(3200)).unwrap();
        write(&file, "from", json!("21:30")).unwrap();
        assert_eq!(
            Settings::load(&file),
            Settings {
                warmth: 3200,
                from: 21 * 60 + 30,
                ..usual()
            }
        );
        // Only what was set is written down
        assert_eq!(written(&file), json!({ "warmth": 3200, "from": "21:30" }));
        // By hand: too warm, an hour that does not exist, one that is not there
        fs::write(&file, r#"{"warmth": 100, "from": "25:00"}"#).unwrap();
        assert_eq!(
            Settings::load(&file),
            Settings {
                warmth: WARMEST,
                ..usual()
            }
        );
        fs::write(&file, "not json").unwrap();
        assert_eq!(Settings::load(&file), usual());
    }

    #[test]
    fn the_hours_go_over_midnight() {
        let night = usual();
        assert!(night.wanted(20 * 60) && night.wanted(0) && night.wanted(7 * 60 - 1));
        assert!(!night.wanted(7 * 60) && !night.wanted(12 * 60) && !night.wanted(20 * 60 - 1));
        let afternoon = Settings {
            from: 13 * 60,
            to: 15 * 60,
            ..usual()
        };
        assert!(afternoon.wanted(14 * 60) && !afternoon.wanted(15 * 60) && !afternoon.wanted(0));
        let never = Settings {
            from: 60,
            to: 60,
            ..usual()
        };
        assert!((0..24 * 60).all(|minute| !never.wanted(minute)));
    }

    #[test]
    fn a_warmth_is_one_the_eye_can_live_with() {
        assert_eq!(warmth("2500"), Some(2500));
        assert_eq!(warmth("6000"), Some(6000));
        for wrong in ["2499", "6001", "warm", "-4000", ""] {
            assert_eq!(warmth(wrong), None, "{wrong}");
        }
    }

    #[test]
    fn the_hours_switch_once_and_a_hand_has_its_way_until_the_next() {
        let asked = scratch("asked").join("nightlight");
        let said = RefCell::new(Vec::new());
        let look = |settings: &Settings, minute, answers| {
            follow(settings, minute, &asked, |on| {
                said.borrow_mut().push(on);
                answers
            })
        };
        // hyprsunset is not there yet: it is asked again
        assert!(!look(&usual(), 19 * 60, false));
        assert!(look(&usual(), 19 * 60, true));
        assert!(!look(&usual(), 19 * 60 + 1, true));
        assert_eq!(said.take(), [false, false]);
        // Evening; whatever a hand does after that, the clock keeps out of it until the morning
        assert!(look(&usual(), 20 * 60, true));
        assert!(!look(&usual(), 23 * 60, true));
        assert!(look(&usual(), 7 * 60, true));
        assert_eq!(said.take(), [true, false]);
        // Other hours count at once
        let early = Settings {
            from: 6 * 60,
            ..usual()
        };
        assert!(!look(&early, 7 * 60, true));
        assert!(look(
            &Settings {
                to: 9 * 60,
                ..early
            },
            8 * 60,
            true
        ));
        assert_eq!(said.take(), [true]);
    }
}
