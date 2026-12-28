//! The two objects on the session bus, and the windows that are open for them.
//!
//! Everything runs in one thread: it waits for the bus and for windows that end, whichever comes
//! first, so any number of questions can be open at once.

use std::ffi::{OsStr, OsString};
use std::fs;
use std::iter;
use std::process::Child;
use std::time::{Duration, Instant};

use dbus::Message;
use dbus::arg::PropMap;
use dbus::channel::default_reply;
use dbus::message::MessageType;

use crate::ask::Ask;
use crate::bus::{self, Bus, Taken, refusal};
use crate::uri;
use crate::window::{self, Window};

const DESKTOP: &str = "/org/freedesktop/portal/desktop";
const CHOOSER: &str = "org.freedesktop.impl.portal.FileChooser";
const REQUEST: &str = "org.freedesktop.impl.portal.Request";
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

/// A question that is open
struct Dialog {
    ask: Ask,
    window: Window,
    /// The object the caller closes it by
    handle: String,
    /// The caller's own name on the bus
    caller: String,
    /// What the caller gets, still without its content
    reply: Message,
}

struct Service {
    bus: Bus,
    /// The program behind it all, `FILES_COMMAND`
    program: OsString,
    host: String,
    dialogs: Vec<Dialog>,
    /// Windows that were asked to end, and when they are made to
    closing: Vec<(Window, Instant)>,
    /// Windows nobody waits for; only their end is taken note of
    shown: Vec<Child>,
}

/// Serves until the session ends. `id` is what the distribution is called.
pub fn run(id: &str, program: OsString) -> Result<(), String> {
    let bus = Bus::new()?;
    // Another file manager may have this one
    bus.own(MANAGER, Taken::Wait)?;
    // The service manager waits for this one: it comes last, when everything else is there
    let backend = format!("{BACKEND}.{id}");
    if !bus.own(&backend, Taken::Leave)? {
        return Err(format!("{backend} is taken: another one is running"));
    }
    let host = fs::read_to_string("/proc/sys/kernel/hostname").unwrap_or_default();
    Service {
        bus,
        program,
        host: host.trim().to_owned(),
        dialogs: Vec::new(),
        closing: Vec::new(),
        shown: Vec::new(),
    }
    .serve()
}

impl Service {
    fn serve(&mut self) -> Result<(), String> {
        loop {
            while let Some(message) = self.bus.next() {
                self.take(&message);
            }
            self.look();
            if self.bus.wait(self.closing.iter().map(|c| c.1).min())? {
                self.close(|_| true);
                self.bus.flush();
                return Ok(());
            }
        }
    }

    fn take(&mut self, message: &Message) {
        if message.msg_type() == MessageType::MethodCall {
            if let Some(reply) = self.call(message)
                && !message.get_no_reply()
            {
                self.bus.send(reply);
            }
        } else if let Some(caller) = bus::left(message) {
            // It takes its windows with it
            self.close(|d| d.caller == caller);
        }
    }

    /// Does what is called; None when the answer comes later
    fn call(&mut self, call: &Message) -> Option<Message> {
        let (path, interface, method) = (call.path()?, call.interface(), call.member()?);
        match (&*path, interface.as_deref().unwrap_or_default(), &*method) {
            (DESKTOP, CHOOSER, method) => match Ask::read(method, call) {
                Some(Ok((handle, ask))) => self.open(call, handle, ask),
                Some(Err(wrong)) => Some(refusal(call, "InvalidArgs", &wrong)),
                None => default_reply(call),
            },
            (handle, REQUEST, "Close") if self.close(|d| d.handle == handle) => {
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
    fn open(&mut self, call: &Message, handle: String, ask: Ask) -> Option<Message> {
        let reply = call.method_return();
        let window = match Window::open(&self.program, &ask) {
            Ok(window) => window,
            Err(e) => {
                eprintln!("{}: {e}", self.program.display());
                return Some(reply.append2(OTHERWISE, PropMap::new()));
            }
        };
        let caller = call.sender().map(|s| s.to_string()).unwrap_or_default();
        self.bus.follow(&caller);
        self.dialogs.push(Dialog {
            ask,
            window,
            handle,
            caller,
            reply,
        });
        None
    }

    /// Closes the windows of these questions; false when there is none
    fn close(&mut self, these: impl Fn(&Dialog) -> bool) -> bool {
        let closed: Vec<Dialog> = self.dialogs.extract_if(.., |d| these(d)).collect();
        let any = !closed.is_empty();
        for dialog in closed {
            dialog.window.close(false);
            self.bus.forget(&dialog.caller);
            self.bus
                .send(dialog.reply.append2(OTHERWISE, PropMap::new()));
            self.closing.push((dialog.window, Instant::now() + GRACE));
        }
        any
    }

    /// Looks which windows have ended, and answers for them
    fn look(&mut self) {
        let ended = self.dialogs.extract_if(.., |d| d.window.ended());
        for dialog in ended {
            let (response, results) = outcome(&dialog);
            self.bus.forget(&dialog.caller);
            // The question is gone from the disk before anybody hears of its answer
            drop(dialog.window);
            self.bus.send(dialog.reply.append2(response, results));
        }
        self.closing.retain_mut(|(window, end)| {
            if window.ended() {
                return false;
            }
            if Instant::now() >= *end {
                window.close(true);
                *end = Instant::now() + GRACE;
            }
            true
        });
        self.shown.retain_mut(|child| !window::ended(child));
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
        let paths = paths.iter().map(OsString::as_os_str);
        let starts: Vec<Vec<&OsStr>> = if folders {
            paths.map(|path| vec![path]).collect()
        } else {
            vec![iter::once(OsStr::new("--show")).chain(paths).collect()]
        };
        for arguments in starts {
            match window::show(&self.program, &arguments, token) {
                Ok(child) => self.shown.push(child),
                Err(e) => {
                    let wrong = format!("{}: {e}", self.program.display());
                    eprintln!("{wrong}");
                    return refusal(call, "Failed", &wrong);
                }
            }
        }
        call.method_return()
    }
}

/// How a question ended whose window has: the number, and the results for the program
fn outcome(dialog: &Dialog) -> (u32, PropMap) {
    let answer = dialog.window.answer().map_err(|e| e.to_string());
    let results = answer.and_then(|answer| match answer {
        Some(answer) => dialog.ask.results(&answer),
        None => Ok(None),
    });
    match results {
        Ok(Some(results)) => (CHOSEN, results),
        Ok(None) => (CANCELLED, PropMap::new()),
        Err(wrong) => {
            eprintln!("the answer of the window: {wrong}");
            (OTHERWISE, PropMap::new())
        }
    }
}
