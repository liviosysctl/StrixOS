//! A job followed in a terminal: its service is started, and what it tells is printed until it
//! ends. The window Strix starts the same services and reads the same files.

use crate::events::{Event, Follower};
use crate::job::Kind;
use crate::machine::setting;
use crate::{Failure, Outcome, run};
use std::path::PathBuf;
use std::thread::sleep;
use std::time::Duration;

/// Starts the service and prints how it goes. The job itself needs no terminal: it goes on when
/// this program is left.
pub fn follow(unit: &str, kind: Kind, subject: &str) -> Outcome {
    let events = setting("EVENTS_FILE").ok_or_else(|| "EVENTS_FILE is not set".to_string())?;
    let mut follower = Follower::new(PathBuf::from(events));
    // What was told before belongs to another job
    follower.next();
    if !run::ok("systemctl", &["start", "--no-block", unit]) {
        return Err(Failure::new(1, "It was not started."));
    }
    println!("This goes on when you leave with Ctrl+C.");
    let mut mine = false;
    loop {
        // Asked before the events are read: what a service told before it ended is not missed
        let runs = run::read(
            "systemctl",
            &["show", "--property=ActiveState", "--value", unit],
        );
        for event in follower.next().into_iter().flatten() {
            match event {
                Event::Start {
                    kind: told,
                    subject: about,
                    ..
                } => mine = told == kind && about == subject,
                _ if !mine => {}
                Event::Stage(stage) => println!("{}", stage.title()),
                Event::Line(line) => println!("  {line}"),
                Event::End { code: 0, .. } => return Ok(0),
                Event::End { code, message, .. } => return Err(Failure::new(code, message)),
                Event::Target { .. } | Event::Progress(_) | Event::Restart(_) => {}
            }
        }
        if matches!(runs.as_str(), "" | "inactive" | "failed") {
            return Err(Failure::new(1, "It ended without saying why."));
        }
        sleep(Duration::from_millis(300));
    }
}

/// The name of a unit made from a template and what it is about, as `%I` gives it back: a dash
/// stands for a slash there, and some letters are not allowed
pub fn instance(template: &str, about: &str) -> String {
    let mut name = String::new();
    for (at, byte) in about.bytes().enumerate() {
        match byte {
            b'.' if at > 0 => name.push('.'),
            b'0'..=b'9' | b'a'..=b'z' | b'A'..=b'Z' | b'_' => name.push(byte as char),
            _ => name.push_str(&format!("\\x{byte:02x}")),
        }
    }
    format!("{template}@{name}.service")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_package_is_named_so_that_systemd_gives_it_back() {
        let unit = |about| instance("strix-store-install", about);
        assert_eq!(unit("gimp"), "strix-store-install@gimp.service");
        assert_eq!(
            unit("kdePackages.kate"),
            "strix-store-install@kdePackages.kate.service"
        );
        assert_eq!(
            unit("google-chrome"),
            r"strix-store-install@google\x2dchrome.service"
        );
        assert_eq!(unit("gtk+3"), r"strix-store-install@gtk\x2b3.service");
    }
}
