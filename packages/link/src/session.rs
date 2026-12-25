use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{Duration, Instant};

use tokio::io::{AsyncRead, AsyncReadExt, AsyncWrite, AsyncWriteExt};
use tokio::sync::{Mutex, mpsc};

use serde::{Deserialize, Serialize};

use crate::{Error, FileHeader, Fingerprint, Hello, Message, Result, Sound, wire};

const HANDSHAKE: Duration = Duration::from_secs(8);
const CHUNK: usize = 256 * 1024;
/// However fast the network is, QUIC takes a few milliseconds to call a packet lost; and when the
/// answer took long, as with a phone that slept, it knows at once.
const LOSS: (Duration, Duration) = (Duration::from_millis(10), Duration::from_secs(2));

/// What the desktop decides about a device that knocks.
pub enum Verdict {
    /// A paired device.
    Known,
    /// Its pairing token was right; it is paired from now on.
    Paired,
    Refused(String),
}

/// The sending half of a connection; cheap to share between tasks.
pub struct Session {
    conn: quinn::Connection,
    control: Mutex<quinn::SendStream>,
    next_file: AtomicU64,
    pub peer: Hello,
    pub fingerprint: Fingerprint,
}

/// The receiving half: messages and files as they come.
pub struct Events {
    conn: quinn::Connection,
    messages: mpsc::Receiver<Result<Message>>,
}

pub enum Event {
    Message(Message),
    File(IncomingFile),
    Sound(IncomingSound),
}

/// What a one-way stream starts with: live sound, or else the header of a file. Sound goes only
/// to a peer whose hello names "mic", so an older one never sees it.
#[derive(Serialize, Deserialize)]
#[serde(untagged)]
enum Opening {
    Sound { sound: Sound },
    File(FileHeader),
}

/// What a file is sent for, besides the Downloads of the other end.
#[derive(Clone, Copy)]
enum Purpose {
    Download,
    /// The inbox of the desktop, with the phone's number for the entry.
    Inbox(u64),
    /// Reading its text onto the desktop's clipboard, with the phone's number for the photo.
    Scan(u64),
}

/// The phone's side of the handshake: says hello (with the pairing token the first time) and
/// waits for the desktop's.
pub async fn open(
    conn: quinn::Connection,
    fingerprint: Fingerprint,
    hello: Hello,
) -> Result<(Session, Events)> {
    tokio::time::timeout(HANDSHAKE, async {
        let (mut send, mut recv) = conn.open_bi().await?;
        wire::write(&mut send, &Message::Hello(hello)).await?;
        loop {
            match wire::read::<_, Message>(&mut recv).await? {
                Some(Message::Paired) => continue,
                Some(Message::Hello(peer)) => {
                    check_protocol(&peer)?;
                    return Ok(start(conn.clone(), send, recv, peer, fingerprint));
                }
                Some(Message::Refused { reason }) => return Err(Error::Refused(reason)),
                Some(other) => return Err(unexpected(&other)),
                None => return Err(Error::Refused("the desktop closed the connection".into())),
            }
        }
    })
    .await?
}

/// The desktop's side: reads the phone's hello, lets `decide` judge it and answers.
pub async fn accept(
    conn: quinn::Connection,
    fingerprint: Fingerprint,
    hello: Hello,
    decide: impl FnOnce(&Hello) -> Verdict,
) -> Result<(Session, Events)> {
    tokio::time::timeout(HANDSHAKE, async {
        let (mut send, mut recv) = conn.accept_bi().await?;
        let peer = match wire::read::<_, Message>(&mut recv).await? {
            Some(Message::Hello(peer)) => peer,
            Some(other) => return Err(unexpected(&other)),
            None => {
                return Err(Error::Protocol(
                    "the device left before saying hello".into(),
                ));
            }
        };
        if let Err(e) = check_protocol(&peer) {
            refuse(&mut send, &e.to_string()).await;
            return Err(e);
        }
        match decide(&peer) {
            Verdict::Known => {}
            Verdict::Paired => wire::write(&mut send, &Message::Paired).await?,
            Verdict::Refused(reason) => {
                refuse(&mut send, &reason).await;
                return Err(Error::Refused(reason));
            }
        }
        wire::write(&mut send, &Message::Hello(hello)).await?;
        Ok(start(conn.clone(), send, recv, peer, fingerprint))
    })
    .await?
}

fn check_protocol(peer: &Hello) -> Result<()> {
    match peer.protocol.cmp(&crate::PROTOCOL) {
        std::cmp::Ordering::Equal => Ok(()),
        std::cmp::Ordering::Less => Err(Error::Refused(format!("{} needs an update", peer.name))),
        std::cmp::Ordering::Greater => Err(Error::Refused("this device needs an update".into())),
    }
}

async fn refuse(send: &mut quinn::SendStream, reason: &str) {
    let _ = wire::write(
        send,
        &Message::Refused {
            reason: reason.to_owned(),
        },
    )
    .await;
    let _ = send.finish();
    let _ = send.stopped().await;
}

fn unexpected(message: &Message) -> Error {
    Error::Protocol(format!("unexpected message in the handshake: {message:?}"))
}

fn start(
    conn: quinn::Connection,
    send: quinn::SendStream,
    mut recv: quinn::RecvStream,
    peer: Hello,
    fingerprint: Fingerprint,
) -> (Session, Events) {
    // Messages go ahead of files and of the question `deliver` asks
    let _ = send.set_priority(1);
    // Frames are read in a task of their own: a half-read frame must never be dropped because
    // a file stream arrived at the same moment.
    let (tx, messages) = mpsc::channel(64);
    tokio::spawn(async move {
        loop {
            // Read as plain JSON first: a message this version cannot make sense of (a newer
            // field of a known one) is skipped like one it does not know, never the end of
            // the connection
            let next = match wire::read::<_, serde_json::Value>(&mut recv).await {
                Ok(Some(frame)) => Ok(serde_json::from_value(frame).unwrap_or(Message::Unknown)),
                Ok(None) => break,
                Err(e) => Err(e),
            };
            let failed = next.is_err();
            if tx.send(next).await.is_err() || failed {
                break;
            }
        }
    });
    let session = Session {
        conn: conn.clone(),
        control: Mutex::new(send),
        next_file: AtomicU64::new(1),
        peer,
        fingerprint,
    };
    (session, Events { conn, messages })
}

impl Session {
    pub async fn send(&self, message: &Message) -> Result<()> {
        let mut control = self.control.lock().await;
        wire::write(&mut *control, message).await
    }

    /// Sends a message and returns once the other end has it. After an error the connection is
    /// gone, and nobody can say whether the message still got there.
    ///
    /// A message has no answer, and QUIC tells that all of a stream arrived only at its end,
    /// which the message stream reaches with the connection. So a stream of its own follows the
    /// message and asks. The message left before it: when the answer is here, the message is
    /// there too, or QUIC finds within about a round trip that it was lost, sends it again, and
    /// so the question is asked again.
    pub async fn deliver(&self, message: &Message) -> Result<()> {
        let lost = || self.conn.stats().path.lost_packets;
        let mut before = lost();
        self.send(message).await?;
        if !self.peer.supports("mic") {
            // An older phone would take the question for a broken file and hang up
            return Ok(());
        }
        loop {
            let asked = Instant::now();
            self.ask().await?;
            let round = self.rtt().max(asked.elapsed()).mul_f32(1.25);
            tokio::time::sleep(LOSS.0 + round.min(LOSS.1)).await;
            if let Some(reason) = self.conn.close_reason() {
                return Err(reason.into());
            }
            let now = lost();
            if now == before {
                return Ok(());
            }
            before = now;
        }
    }

    /// Whether the other end is there: a stream for sound without a sample, which a phone takes
    /// and lets go of, as the desktop has no sound for it. Returns once all of it arrived.
    async fn ask(&self) -> Result<()> {
        let silence = Sound {
            rate: 48_000,
            channels: 1,
        };
        let mut out = self.open_sound(silence).await?;
        out.stream.finish()?;
        out.stream.stopped().await?;
        Ok(())
    }

    /// Returns when the connection is gone, with the reason.
    pub async fn closed(&self) -> Error {
        self.conn.closed().await.into()
    }

    /// Sends a file of `size` bytes read from `reader`; `progress` hears the bytes sent so far.
    /// Returns the id the other end will confirm with `Received`.
    pub async fn send_file<R: AsyncRead + Unpin>(
        &self,
        name: &str,
        size: u64,
        mime: Option<String>,
        reader: R,
        progress: impl FnMut(u64),
    ) -> Result<u64> {
        self.send_as(name, size, mime, Purpose::Download, reader, progress)
            .await
    }

    /// Sends a file for the inbox of the desktop; the desktop confirms it with `Kept` and the
    /// number `entry`, which the phone gave it.
    pub async fn send_inbox_file<R: AsyncRead + Unpin>(
        &self,
        entry: u64,
        name: &str,
        size: u64,
        mime: Option<String>,
        reader: R,
    ) -> Result<()> {
        self.send_as(name, size, mime, Purpose::Inbox(entry), reader, |_| {})
            .await
            .map(|_| ())
    }

    /// Sends a photo whose text the desktop reads onto its clipboard; it answers `Scanned` with
    /// the number `photo`, which the phone gave it.
    pub async fn send_scan<R: AsyncRead + Unpin>(
        &self,
        photo: u64,
        name: &str,
        size: u64,
        mime: Option<String>,
        reader: R,
    ) -> Result<()> {
        self.send_as(name, size, mime, Purpose::Scan(photo), reader, |_| {})
            .await
            .map(|_| ())
    }

    /// Opens a stream for live sound; what is written to it plays on the other end until it is
    /// finished or dropped.
    pub async fn open_sound(&self, sound: Sound) -> Result<SoundOut> {
        let mut stream = self.conn.open_uni().await?;
        wire::write(&mut stream, &Opening::Sound { sound }).await?;
        Ok(SoundOut { stream })
    }

    async fn send_as<R: AsyncRead + Unpin>(
        &self,
        name: &str,
        size: u64,
        mime: Option<String>,
        purpose: Purpose,
        mut reader: R,
        mut progress: impl FnMut(u64),
    ) -> Result<u64> {
        let id = self.next_file.fetch_add(1, Ordering::Relaxed);
        let header = FileHeader {
            id,
            name: name.to_owned(),
            size,
            mime,
            inbox: match purpose {
                Purpose::Inbox(entry) => Some(entry),
                _ => None,
            },
            scan: match purpose {
                Purpose::Scan(photo) => Some(photo),
                _ => None,
            },
        };
        let mut stream = self.conn.open_uni().await?;
        wire::write(&mut stream, &header).await?;
        let mut buffer = vec![0u8; CHUNK];
        let mut sent = 0u64;
        while sent < size {
            let want = usize::try_from(size - sent).map_or(CHUNK, |left| left.min(CHUNK));
            let n = reader.read(&mut buffer[..want]).await?;
            if n == 0 {
                return Err(Error::Protocol(format!("{name} ended early")));
            }
            stream.write_all(&buffer[..n]).await?;
            sent += n as u64;
            progress(sent);
        }
        stream.finish()?;
        Ok(id)
    }

    /// Sends a datagram (the touchpad's, see [`crate::touch`]): once, past everything that waits
    /// on the streams, and never again if it is lost.
    pub fn send_datagram(&self, datagram: Vec<u8>) -> Result<()> {
        self.conn
            .send_datagram(datagram.into())
            .map_err(|e| Error::Protocol(e.to_string()))
    }

    /// The next datagram of the other end; an error once the connection is gone.
    pub async fn read_datagram(&self) -> Result<bytes::Bytes> {
        Ok(self.conn.read_datagram().await?)
    }

    pub fn close(&self, reason: &str) {
        self.conn.close(0u32.into(), reason.as_bytes());
    }

    pub fn address(&self) -> std::net::SocketAddr {
        self.conn.remote_address()
    }

    /// Round trip time as QUIC measures it.
    pub fn rtt(&self) -> Duration {
        self.conn.rtt()
    }
}

impl Events {
    /// The next message or file; an error once the connection is gone.
    pub async fn next(&mut self) -> Result<Event> {
        tokio::select! {
            message = self.messages.recv() => match message {
                Some(message) => Ok(Event::Message(message?)),
                None => Err(self.conn.closed().await.into()),
            },
            stream = self.conn.accept_uni() => {
                let mut stream = stream?;
                let opening = wire::read::<_, Opening>(&mut stream)
                    .await?
                    .ok_or_else(|| Error::Protocol("a stream without a header".into()))?;
                Ok(match opening {
                    Opening::Sound { sound } => Event::Sound(IncomingSound { sound, stream }),
                    Opening::File(header) => Event::File(IncomingFile { header, stream }),
                })
            }
        }
    }
}

/// A file on its way in; it is read only by `save`.
pub struct IncomingFile {
    pub header: FileHeader,
    stream: quinn::RecvStream,
}

impl IncomingFile {
    /// Writes the file to `writer`; `progress` hears the bytes received so far. Fails if the
    /// sender stops early or sends more than it announced.
    pub async fn save<W: AsyncWrite + Unpin>(
        mut self,
        writer: &mut W,
        mut progress: impl FnMut(u64),
    ) -> Result<FileHeader> {
        let size = self.header.size;
        let mut buffer = vec![0u8; CHUNK];
        let mut received = 0u64;
        loop {
            let Some(n) = self
                .stream
                .read(&mut buffer)
                .await
                .map_err(std::io::Error::from)?
            else {
                break;
            };
            received += n as u64;
            if received > size {
                return Err(Error::Protocol(format!(
                    "{} is larger than announced",
                    self.header.name
                )));
            }
            writer.write_all(&buffer[..n]).await?;
            progress(received);
        }
        writer.flush().await?;
        if received != size {
            return Err(Error::Protocol(format!(
                "{} arrived incomplete",
                self.header.name
            )));
        }
        Ok(self.header)
    }

    /// Refuses the file; the sender sees its stream stopped.
    pub fn reject(mut self) {
        let _ = self.stream.stop(1u32.into());
    }
}

/// Live sound on its way out; see [`Session::open_sound`].
pub struct SoundOut {
    stream: quinn::SendStream,
}

impl SoundOut {
    /// Sends samples as [`Sound`] describes them; fails once the other end stopped listening.
    pub async fn write(&mut self, samples: &[u8]) -> Result<()> {
        Ok(self.stream.write_all(samples).await?)
    }

    /// Ends the sound; the other end reads it to the last sample.
    pub fn finish(mut self) {
        let _ = self.stream.finish();
    }
}

/// Live sound on its way in.
pub struct IncomingSound {
    pub sound: Sound,
    stream: quinn::RecvStream,
}

impl IncomingSound {
    /// The next samples into `buffer`: how many bytes, or `None` once the sender finished.
    pub async fn read(&mut self, buffer: &mut [u8]) -> Result<Option<usize>> {
        self.stream
            .read(buffer)
            .await
            .map_err(|e| Error::Io(std::io::Error::from(e)))
    }

    /// Stops listening; the sender's next write fails.
    pub fn stop(mut self) {
        let _ = self.stream.stop(2u32.into());
    }
}

#[cfg(test)]
mod tests {
    use super::Opening;

    #[test]
    fn a_file_header_of_the_first_version_still_opens_a_file() {
        let header = r#"{"id": 3, "name": "notes.txt", "size": 12}"#;
        match serde_json::from_str::<Opening>(header).unwrap() {
            Opening::File(file) => assert_eq!((file.id, file.scan), (3, None)),
            Opening::Sound { .. } => panic!("a file is no sound"),
        }
        let sound = r#"{"sound": {"rate": 48000, "channels": 1}}"#;
        assert!(matches!(
            serde_json::from_str::<Opening>(sound).unwrap(),
            Opening::Sound { .. }
        ));
    }
}
