//! The session bus: names, messages, and one wait for everything that can happen.

use std::ffi::CString;
use std::time::{Duration, Instant};

use dbus::Message;
use dbus::channel::{BusType, Channel};
use dbus::message::MessageType;

use crate::signals::Signals;

const BUS: &str = "org.freedesktop.DBus";
/// For the bus itself, which answers at once
const WAIT: Duration = Duration::from_secs(10);

/// What to do when a name has an owner already
#[derive(Clone, Copy)]
pub enum Taken {
    /// Take it over where the owner allows that, else wait for its end
    Wait = 2,
    /// Do without it
    Leave = 4,
}

pub struct Bus {
    channel: Channel,
    signals: Signals,
}

impl Bus {
    pub fn new() -> Result<Bus, String> {
        let signals = Signals::new().map_err(|e| format!("signals: {e}"))?;
        let mut channel =
            Channel::get_private(BusType::Session).map_err(|e| format!("bus: {e}"))?;
        channel.set_watch_enabled(true);
        Ok(Bus { channel, signals })
    }

    /// Asks for a name; true when it is ours now
    pub fn own(&self, name: &str, taken: Taken) -> Result<bool, String> {
        let request = Message::call_with_args(BUS, "/", BUS, "RequestName", (name, taken as u32));
        let reply = self.channel.send_with_reply_and_block(request, WAIT);
        let reply = reply.map_err(|e| format!("{name}: {e}"))?;
        // 1: ours, 4: ours before
        Ok(matches!(reply.get1::<u32>(), Some(1 | 4)))
    }

    /// The next message that is there
    pub fn next(&self) -> Option<Message> {
        self.channel.pop_message()
    }

    /// Sends a message and gives its number, which an answer names
    pub fn send(&self, message: Message) -> u32 {
        // It fails only without memory; that the bus is gone shows when waiting for it
        self.channel.send(message).unwrap_or_default()
    }

    /// Sends what is still waiting to go out
    pub fn flush(&self) {
        self.channel.flush();
    }

    /// Begins to hear when this program leaves the bus (`left`)
    pub fn follow(&self, program: &str) {
        self.rule("AddMatch", program);
    }

    /// Ends one `follow`
    pub fn forget(&self, program: &str) {
        self.rule("RemoveMatch", program);
    }

    fn rule(&self, method: &str, program: &str) {
        let rule = format!(
            "type='signal',sender='{BUS}',interface='{BUS}',member='NameOwnerChanged',arg0='{program}'"
        );
        let mut call = Message::call_with_args(BUS, "/", BUS, method, (rule,));
        call.set_no_reply(true);
        self.send(call);
    }

    /// Waits until something happens, or until this moment; true when the service is to end
    pub fn wait(&self, until: Option<Instant>) -> Result<bool, String> {
        let watch = self.channel.watch();
        let mut events = 0;
        if watch.read {
            events |= libc::POLLIN;
        }
        if watch.write {
            events |= libc::POLLOUT;
        }
        let on = |fd, events| libc::pollfd {
            fd,
            events,
            revents: 0,
        };
        let mut both = [on(watch.fd, events), on(self.signals.fd(), libc::POLLIN)];
        // One more than the whole milliseconds, so that the time is over then
        let timeout = until.map_or(-1, |end| {
            let left = end.saturating_duration_since(Instant::now());
            i32::try_from(left.as_millis() + 1).unwrap_or(i32::MAX)
        });
        // SAFETY: the array lives here and has two places. An interruption means one more round.
        unsafe { libc::poll(both.as_mut_ptr(), 2, timeout) };
        let there = self.channel.read_write(Some(Duration::ZERO)).is_ok();
        if !there || !self.channel.is_connected() {
            return Err("the bus is gone".to_owned());
        }
        Ok(self.signals.take())
    }
}

/// The name of a program that has left the bus, when that is what the message says
pub fn left(message: &Message) -> Option<&str> {
    let says = message.msg_type() == MessageType::Signal
        && message.sender().is_some_and(|s| &*s == BUS)
        && message.member().is_some_and(|m| &*m == "NameOwnerChanged");
    match message.get3() {
        (Some(name), Some::<&str>(_), Some("")) if says => Some(name),
        _ => None,
    }
}

/// An error of the bus as the answer to a call
pub fn refusal(call: &Message, error: &str, words: &str) -> Message {
    let name = format!("{BUS}.Error.{error}");
    let words = CString::new(words).unwrap_or_default();
    call.error(&name.as_str().into(), &words)
}
