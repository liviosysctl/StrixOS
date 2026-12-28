//! The two objects on the session bus, and the windows that are open for them.
//!
//! Everything runs in one thread: it waits for the bus and for windows that end, whichever comes
//! first, so any number of questions can be open at once.

use std::ffi::{OsStr, OsString};
use std::mem;
use std::time::{Duration, Instant};

use dbus::Message;
use dbus::arg::PropMap;
use dbus::channel::default_reply;
use dbus::message::MessageType;

use crate::ask::Ask;
use crate::bus::{self, Bus, Taken, refusal};
use crate::gtk::{self, Gtk};
use crate::window::{self, End, START, Shown, Window};
use crate::{notice, screen, uri};

const DESKTOP: &str = "/org/freedesktop/portal/desktop";
const CHOOSER: &str = "org.freedesktop.impl.portal.FileChooser";
pub const REQUEST: &str = "org.freedesktop.impl.portal.Request";
/// The name of the backend is this and the distribution's id
const BACKEND: &str = "org.freedesktop.impl.portal.desktop";

const FOLDERS: &str = "/org/freedesktop/FileManager1";
/// The interface, and the name it is found by
const MANAGER: &str = "org.freedesktop.FileManager1";

const PROPERTIES: &str = "org.freedesktop.DBus.Properties";
const INTROSPECTABLE: &str = "org.freedesktop.DBus.Introspectable";

/// How a question ends, as the portal counts it
const CHOSEN: u32 = 0;
const CANCELLED: u32 = 1;
const OTHERWISE: u32 = 2;

/// For a window that was asked to end
const GRACE: Duration = Duration::from_secs(2);

/// Who waits for an answer
pub struct Caller {
    /// The object it closes the question by
    pub handle: String,
    /// Its own name on the bus
    name: String,
    /// The answer, still without its content
    reply: Message,
}

/// A question the window asks
struct Dialog {
    caller: Caller,
    ask: Ask,
    window: Window,
    /// Until then it has to be on the screen; None once that is settled
    start: Option<Instant>,
    /// The same question for the dialog of GTK
    question: Message,
}

struct Service {
    /// What the distribution is called
    id: String,
    bus: Bus,
    /// The program behind it all, `FILES_COMMAND`
    program: OsString,
    host: String,
    dialogs: Vec<Dialog>,
    /// The questions that could not be asked with a window
    gtk: Gtk,
    /// Windows that were asked to end, and when they are made to
    closing: Vec<(Window, Instant)>,
    /// Windows nobody waits for; only their end is taken note of
    shown: Vec<Shown>,
}

/// Serves until the session ends. `id` is what the distribution is called, `host` the machine.
pub fn run(id: &str, program: OsString, host: String) -> Result<(), String> {
    let bus = Bus::new()?;
    // Another file manager may have this one
    bus.own(MANAGER, Taken::Wait)?;
    // The service manager waits for this one: it comes last, when everything else is there
    let backend = format!("{BACKEND}.{id}");
    if !bus.own(&backend, Taken::Leave)? {
        return Err(format!("{backend} is taken: another one is running"));
    }
    Service {
        id: id.to_owned(),
        bus,
        program,
        host,
        dialogs: Vec::new(),
        gtk: Gtk::default(),
        closing: Vec::new(),
        shown: Vec::new(),
    }
    .serve()
}

impl Service {
    fn serve(&mut self) -> Result<(), String> {
        loop {
            while let Some(message) = self.bus.next() {
                self.take(message);
            }
            self.look();
            if self.bus.wait(self.next())? {
                self.close(|_| true);
                self.bus.flush();
                return Ok(());
            }
        }
    }

    /// The next moment at which there is something to do without anything happening
    fn next(&self) -> Option<Instant> {
        let closing = self.closing.iter().map(|c| c.1);
        let starting = self.dialogs.iter().filter_map(|d| d.start);
        closing.chain(starting).chain(self.gtk.next()).min()
    }

    fn take(&mut self, message: Message) {
        match message.msg_type() {
            MessageType::MethodCall => {
                if let Some(reply) = self.call(&message)
                    && !message.get_no_reply()
                {
                    self.bus.send(reply);
                }
            }
            MessageType::Signal => {
                if let Some(name) = bus::left(&message) {
                    // It takes its windows with it
                    self.close(|caller| caller.name == name);
                }
            }
            MessageType::MethodReturn | MessageType::Error => match self.gtk.take(message) {
                Some((caller, Ok(content))) => {
                    self.bus.forget(&caller.name);
                    self.bus.send(caller.reply.append_ref(&content));
                }
                Some((caller, Err(error))) => {
                    eprintln!("nor is the dialog of GTK to be had: {error}");
                    self.answer(caller, OTHERWISE, PropMap::new());
                }
                None => {}
            },
        }
    }

    /// Does what is called; None when the answer comes later
    fn call(&mut self, call: &Message) -> Option<Message> {
        let (path, interface, method) = (call.path()?, call.interface(), call.member()?);
        match (&*path, interface.as_deref().unwrap_or_default(), &*method) {
            (DESKTOP, CHOOSER, method) => match Ask::read(method, call) {
                Some(Ok((handle, ask))) => {
                    self.open(call, handle, ask);
                    None
                }
                Some(Err(wrong)) => Some(refusal(call, "InvalidArgs", &wrong)),
                None => default_reply(call),
            },
            (handle, REQUEST, "Close") if self.close(|c| c.handle == handle) => {
                Some(call.method_return())
            }
            (FOLDERS, MANAGER, "ShowFolders") => Some(self.show(call, true)),
            (FOLDERS, MANAGER, "ShowItems" | "ShowItemProperties") => Some(self.show(call, false)),
            (DESKTOP | FOLDERS, PROPERTIES, "GetAll") => {
                Some(call.return_with_args((PropMap::new(),)))
            }
            (DESKTOP, INTROSPECTABLE, "Introspect") => {
                Some(call.return_with_args((include_str!("chooser.xml"),)))
            }
            (FOLDERS, INTROSPECTABLE, "Introspect") => {
                Some(call.return_with_args((include_str!("manager.xml"),)))
            }
            _ => default_reply(call),
        }
    }

    /// Opens the window for a question; the caller is answered when it ends
    fn open(&mut self, call: &Message, handle: String, ask: Ask) {
        let caller = Caller {
            handle,
            name: call.sender().map(|s| s.to_string()).unwrap_or_default(),
            reply: call.method_return(),
        };
        let question = gtk::question(call);
        self.bus.follow(&caller.name);
        match Window::open(&self.program, &ask) {
            Ok(window) => self.dialogs.push(Dialog {
                caller,
                ask,
                window,
                start: Some(Instant::now() + START),
                question,
            }),
            Err(e) => self.pass_on(
                caller,
                question,
                &format!("the window could not start: {e}"),
            ),
        }
    }

    /// The window is not to be had: the dialog of GTK asks the same
    fn pass_on(&mut self, caller: Caller, question: Message, why: &str) {
        eprintln!("{why}; the dialog of GTK asks instead");
        self.gtk.ask(&self.bus, caller, question);
    }

    fn answer(&self, caller: Caller, response: u32, results: PropMap) {
        self.bus.forget(&caller.name);
        self.bus.send(caller.reply.append2(response, results));
    }

    /// Closes the questions of these callers; false when there is none
    fn close(&mut self, these: impl Fn(&Caller) -> bool) -> bool {
        let mut callers = self.gtk.close(&self.bus, &these);
        let closed = self.dialogs.extract_if(.., |d| these(&d.caller));
        for Dialog { caller, window, .. } in closed.collect::<Vec<_>>() {
            self.end(window);
            callers.push(caller);
        }
        let any = !callers.is_empty();
        for caller in callers {
            self.answer(caller, OTHERWISE, PropMap::new());
        }
        any
    }

    /// Asks a window to end, whose answer nobody waits for any more
    fn end(&mut self, window: Window) {
        window.close(false);
        self.closing.push((window, Instant::now() + GRACE));
    }

    /// Looks which windows have ended, and answers for them
    fn look(&mut self) {
        let now = Instant::now();
        for mut dialog in mem::take(&mut self.dialogs) {
            if let Some(end) = dialog.window.ended() {
                self.finish(dialog, end);
            } else if dialog.start.is_none_or(|end| now < end) {
                self.dialogs.push(dialog);
            } else if screen::has(dialog.window.group()) == Some(false) {
                self.end(dialog.window);
                self.pass_on(dialog.caller, dialog.question, "no window came up");
            } else {
                dialog.start = None;
                self.dialogs.push(dialog);
            }
        }
        self.closing.retain_mut(|(window, end)| {
            if window.ended().is_some() {
                return false;
            }
            if now >= *end {
                window.close(true);
                *end = now + GRACE;
            }
            true
        });
        self.gtk.look(&self.bus);

        let mut faults = Vec::new();
        self.shown.retain_mut(|window| match window.ended() {
            Some(end) => {
                faults.extend(end.err());
                false
            }
            None => true,
        });
        for why in faults {
            self.tell(&why);
        }
    }

    /// Answers for a window that has ended, or passes its question on when that says nothing
    fn finish(&mut self, dialog: Dialog, end: End) {
        let results = outcome(&dialog, end);
        // The question is gone from the disk before anybody hears of its answer
        drop(dialog.window);
        match results {
            Ok(Some(results)) => self.answer(dialog.caller, CHOSEN, results),
            Ok(None) => self.answer(dialog.caller, CANCELLED, PropMap::new()),
            Err(why) => self.pass_on(dialog.caller, dialog.question, &why),
        }
    }

    /// Tells the person that no window comes
    fn tell(&self, why: &str) {
        eprintln!("{why}");
        self.bus.send(notice::message(&self.id));
    }

    /// Shows files in their folder, or folders each in a window of its own
    fn show(&mut self, call: &Message, folders: bool) -> Message {
        let (uris, token) = match call.read2::<Vec<&str>, &str>() {
            Ok(given) => given,
            Err(e) => return refusal(call, "InvalidArgs", &e.to_string()),
        };
        let paths = uris.iter().filter_map(|u| uri::path(u, &self.host));
        let paths: Vec<OsString> = paths.map(OsString::from).collect();
        if paths.is_empty() {
            return refusal(call, "InvalidArgs", "no file:// address of this machine");
        }
        let how = (!folders).then_some(OsStr::new("--show"));
        let arguments: Vec<&OsStr> = how
            .into_iter()
            .chain(paths.iter().map(OsString::as_os_str))
            .collect();
        match window::show(&self.program, &arguments, token) {
            Ok(window) => self.shown.push(window),
            Err(e) => {
                self.tell(&format!("the window could not start: {e}"));
                // The program may know another way
                return refusal(call, "Failed", &e.to_string());
            }
        }
        call.method_return()
    }
}

/// What the program gets for a window that has ended: the results, None when the person chose
/// nothing. `Err` when it cannot be told what the person wants: the window has failed.
fn outcome(dialog: &Dialog, end: End) -> Result<Option<PropMap>, String> {
    let wrong = |what: String| format!("the answer of the window: {what}");
    // An answer counts however the window has ended after it
    match dialog.window.answer().map_err(|e| wrong(e.to_string()))? {
        Some(answer) => dialog.ask.results(&answer).map_err(wrong),
        None => end.map(|()| None),
    }
}
