//! The line to the PC: short words over USB, one in a row. Nothing here ever waits for the other side.

use alloc::vec::Vec;
use esp_hal::{
    Blocking,
    usb::usb_serial_jtag::{UsbSerialJtag, UsbSerialJtagRx, UsbSerialJtagTx},
};
use strix_butler::Butler;

/// The longest line that is taken; what is longer is no line of ours
const LONGEST: usize = 64;
/// So much may wait for a PC that does not listen; what is more is forgotten
const WAITS: usize = 256;

pub struct Line {
    ear: UsbSerialJtagRx<'static, Blocking>,
    mouth: UsbSerialJtagTx<'static, Blocking>,
    held: [u8; LONGEST],
    length: usize,
    /// The line became too long: nothing counts until the next one
    lost: bool,
    waiting: Vec<u8>,
}
impl Line {
    pub fn new(port: UsbSerialJtag<'static, Blocking>) -> Self {
        let (ear, mouth) = port.split();
        Self {
            ear,
            mouth,
            held: [0; LONGEST],
            length: 0,
            lost: false,
            waiting: Vec::with_capacity(WAITS),
        }
    }
    /// Takes what came in since the last time
    pub fn take(&mut self, butler: &mut Butler, mut asked: impl FnMut(&mut Self)) {
        self.send();
        let mut some = [0u8; 64];
        // So much at a time that a line that never ends does not stop the picture
        for _ in 0..8 {
            let count = self.ear.read_buffered(&mut some).unwrap_or(0);
            if count == 0 {
                return;
            }
            for &byte in &some[..count] {
                match byte {
                    b'\n' | b'\r' => {
                        let (length, lost) = (
                            core::mem::take(&mut self.length),
                            core::mem::take(&mut self.lost),
                        );
                        if length == 0 || lost {
                            continue;
                        }
                        let held = self.held;
                        match core::str::from_utf8(&held[..length]) {
                            Ok("who") => asked(self),
                            Ok(line) => {
                                if let Err(wrong) = butler.tell(line) {
                                    self.say("wrong ");
                                    self.say(wrong);
                                    self.say("\n");
                                }
                            }
                            Err(_) => {}
                        }
                    }
                    _ if self.length < LONGEST => {
                        self.held[self.length] = byte;
                        self.length += 1;
                    }
                    _ => self.lost = true,
                }
            }
        }
    }
    /// Says something as soon as somebody listens
    pub fn say(&mut self, words: &str) {
        if self.waiting.len() + words.len() <= WAITS {
            self.waiting.extend_from_slice(words.as_bytes());
        }
    }
    /// Gives the PC as much as it takes at once, and never waits for it
    fn send(&mut self) {
        if !self.waiting.is_empty() && self.mouth.write_ready() {
            let sent = self.mouth.write(&self.waiting).unwrap_or(0);
            self.waiting.drain(..sent);
        }
        if self.waiting.is_empty() {
            self.mouth.try_flush();
        }
    }
}
