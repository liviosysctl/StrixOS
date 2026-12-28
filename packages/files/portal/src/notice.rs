//! The message on the desktop when somebody wanted to see a folder and no window comes: without it
//! nothing at all would happen. The reason stands in the log.

use dbus::Message;
use dbus::arg::PropMap;
use dbus::channel::{BusType, Channel};

/// How `<id>-files` ends when its window could not start and the person has been told
pub const TOLD: u8 = 69;

/// The call that shows it. Nobody waits for an answer.
pub fn message(id: &str) -> Message {
    let name = "org.freedesktop.Notifications";
    let mut call = Message::call_with_args(
        name,
        "/org/freedesktop/Notifications",
        name,
        "Notify",
        (
            "Files",
            0u32,
            format!("{id}-files"),
            "Files could not open",
            "Its window did not start. The log says why.",
            Vec::<&str>::new(),
            PropMap::new(),
            -1i32,
        ),
    );
    call.set_no_reply(true);
    call
}

/// Shows it from a program that is not on the bus
pub fn show(id: &str) {
    match Channel::get_private(BusType::Session) {
        Ok(bus) => {
            // It fails only without memory
            let _ = bus.send(message(id));
            bus.flush();
        }
        Err(e) => eprintln!("bus: {e}"),
    }
}
