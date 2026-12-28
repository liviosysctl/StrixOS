//! The way back: the dialog of GTK (xdg-desktop-portal-gtk) asks when the window of Files is not to
//! be had, so that no program is left without one. The bus starts it. It gets the call as it came,
//! and the program gets its answer as it is.

use std::time::{Duration, Instant};

use dbus::Message;
use dbus::arg::RefArg;

use crate::bus::Bus;
use crate::service::{Caller, REQUEST};

const GTK: &str = "org.freedesktop.impl.portal.desktop.gtk";

/// It hears of a question and of its end one after the other, but may refuse the end because it has
/// not looked at the question yet. So often it is told again, each time after this pause.
const TRIES: u32 = 50;
const PAUSE: Duration = Duration::from_millis(100);

/// What it says to a question: the content of its answer, or the name of an error
type Answer = Result<Vec<Box<dyn RefArg>>, String>;

/// The dialogs of GTK that are open for somebody, and those that are told to close
#[derive(Default)]
pub struct Gtk {
    open: Vec<Dialog>,
    leaving: Vec<Leaving>,
}

struct Dialog {
    caller: Caller,
    /// The number of the call that asks
    question: u32,
}

/// One nobody waits for any more
struct Leaving {
    handle: String,
    question: u32,
    /// The number of the last call that told it to close
    close: u32,
    tries: u32,
    /// When it is told again
    again: Option<Instant>,
}

/// The same call for GTK, kept for the case that it is needed. Nothing in it is looked at.
pub fn question(call: &Message) -> Message {
    let mut same = call.duplicate().expect("memory for a message");
    same.set_sender(None);
    same.set_destination(Some(GTK.into()));
    same.set_auto_start(true);
    same.set_no_reply(false);
    same
}

impl Gtk {
    /// Lets it ask. Its answer may take as long as the person does: nothing here has a time limit.
    pub fn ask(&mut self, bus: &Bus, caller: Caller, question: Message) {
        let question = bus.send(question);
        self.open.push(Dialog { caller, question });
    }

    /// Closes the dialogs of these callers and gives the callers back
    pub fn close(&mut self, bus: &Bus, these: impl Fn(&Caller) -> bool) -> Vec<Caller> {
        let closed = self.open.extract_if(.., |d| these(&d.caller));
        let leave = |Dialog { caller, question }: Dialog| {
            self.leaving.push(Leaving {
                handle: caller.handle.clone(),
                question,
                close: close(bus, &caller.handle),
                tries: TRIES,
                again: None,
            });
            caller
        };
        closed.map(leave).collect()
    }

    /// Takes an answer from the bus; the caller it is for comes back with it
    pub fn take(&mut self, mut message: Message) -> Option<(Caller, Answer)> {
        let number = message.get_reply_serial()?;
        let error = message.as_result().err();
        let error = error.map(|e| e.name().unwrap_or("an error without a name").to_owned());

        if let Some(at) = self.open.iter().position(|d| d.question == number) {
            let answer = error.map_or_else(|| Ok(message.iter_init().collect()), Err);
            return Some((self.open.swap_remove(at).caller, answer));
        }
        self.leaving.retain_mut(|dialog| {
            if dialog.question == number {
                return false;
            }
            if dialog.close != number {
                return true;
            }
            let Some(error) = &error else {
                return false;
            };
            if dialog.tries == 0 {
                eprintln!("the dialog of GTK does not close: {error}");
                return false;
            }
            dialog.tries -= 1;
            dialog.again = Some(Instant::now() + PAUSE);
            true
        });
        None
    }

    /// When `look` has something to do
    pub fn next(&self) -> Option<Instant> {
        self.leaving.iter().filter_map(|dialog| dialog.again).min()
    }

    /// Tells those again to close that did not want to
    pub fn look(&mut self, bus: &Bus) {
        for dialog in &mut self.leaving {
            if dialog.again.is_some_and(|time| Instant::now() >= time) {
                dialog.again = None;
                dialog.close = close(bus, &dialog.handle);
            }
        }
    }
}

fn close(bus: &Bus, handle: &str) -> u32 {
    bus.send(Message::call_with_args(GTK, handle, REQUEST, "Close", ()))
}
