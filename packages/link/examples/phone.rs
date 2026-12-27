//! A phone for trials: it speaks the protocol as the app does, without a screen. What it hears
//! goes out as one JSON object a line, what comes in the same way is said to the desktop.
//!
//!   phone DIR pair URI [FLAG...]   pairs with the code of `<id>-link pair`; DIR keeps its key
//!   phone DIR run [FLAG...]     connects and stays until the desktop ends the connection
//!     --evening yes|no          answers the question of the evening
//!     --finger WHAT             has a key that unlocks the desktop, and answers with it:
//!                               yes; no; wrong (signs something else); foreign (another key);
//!                               again (what it signed first); never. What a line `finger WHAT` on
//!                               its stdin says goes from then on
//!     --without FEATURE         does not name a feature, as an older app
//!     --at IP:PORT              goes to this address instead of the one it paired at
//!     --names IP                says that this is its own address, instead of those it has

use std::net::{IpAddr, SocketAddr};
use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::sync::Arc;

use data_encoding::BASE64;
use link::unlock::Challenge;
use link::{Brand, Endpoint, EveningState, Event, Hello, Identity, Invite, Kind, Message};
use rcgen::{KeyPair, PKCS_ECDSA_P256_SHA256, PublicKeyData, SigningKey};
use tokio::io::{AsyncBufReadExt, BufReader};

struct Phone {
    dir: PathBuf,
    brand: Brand,
    without: Vec<String>,
    evening: Option<bool>,
    at: Option<SocketAddr>,
    names: Option<IpAddr>,
    finger: Option<Finger>,
}

/// The key a real phone has in its secure part, and what its owner does when it is asked for.
struct Finger {
    does: String,
    key: KeyPair,
    first: Option<String>,
}

impl Finger {
    /// The key is kept as the pairing is: a phone that restarts has the same one.
    fn new(dir: &Path, does: &str) -> Result<Self, String> {
        let path = dir.join("finger.key");
        let key = match std::fs::read(&path) {
            Ok(der) => KeyPair::try_from(der),
            Err(_) => KeyPair::generate_for(&PKCS_ECDSA_P256_SHA256),
        };
        let key = key.map_err(|e| e.to_string())?;
        std::fs::create_dir_all(dir).map_err(|e| e.to_string())?;
        std::fs::write(&path, key.serialize_der()).map_err(|e| e.to_string())?;
        Ok(Self {
            does: does.to_owned(),
            key,
            first: None,
        })
    }

    fn public(&self) -> String {
        BASE64.encode(&self.key.subject_public_key_info())
    }

    fn sign(&mut self, text: &str) -> Option<String> {
        let sign =
            |key: &KeyPair, text: &str| Some(BASE64.encode(&key.sign(text.as_bytes()).ok()?));
        let signature = match self.does.as_str() {
            "wrong" => sign(&self.key, &text.replace("nonce", "Nonce")),
            "foreign" => sign(&KeyPair::generate_for(&PKCS_ECDSA_P256_SHA256).ok()?, text),
            "again" => self.first.clone(),
            _ => sign(&self.key, text),
        };
        self.first = self.first.take().or_else(|| signature.clone());
        signature
    }

    /// As the app: it signs only what a desktop writes, for this phone.
    fn answer(&mut self, id: u64, text: &str) -> Option<Message> {
        let no = |why: &str| Message::UnlockAnswer {
            id,
            signature: None,
            why: Some(why.to_owned()),
        };
        match self.does.as_str() {
            "never" => None,
            "no" => Some(no("no")),
            _ if Challenge::parse(text).is_none() => Some(no("no")),
            _ => Some(Message::UnlockAnswer {
                id,
                signature: self.sign(text),
                why: None,
            }),
        }
    }
}

fn say(value: &impl serde::Serialize) {
    println!("{}", serde_json::to_string(value).unwrap_or_default());
}

impl Phone {
    fn new(dir: &Path, flags: &[String]) -> Result<Self, String> {
        let brand = Brand::new(&std::env::var("LINK_ID").unwrap_or_else(|_| "strix".into()));
        let mut phone = Self {
            dir: dir.to_owned(),
            brand,
            without: Vec::new(),
            evening: None,
            at: None,
            names: None,
            finger: None,
        };
        for flag in flags.chunks(2) {
            let [name, value] = flag else {
                return Err(format!("{} takes a word", flag[0]));
            };
            match name.as_str() {
                "--evening" => phone.evening = Some(value == "yes"),
                "--finger" => phone.finger = Some(Finger::new(dir, value)?),
                "--without" => phone.without.push(value.clone()),
                "--at" => phone.at = Some(value.parse().map_err(|_| "--at IP:PORT")?),
                "--names" => phone.names = Some(value.parse().map_err(|_| "--names IP")?),
                other => return Err(format!("unknown flag {other}")),
            }
        }
        Ok(phone)
    }

    fn hello(&self, pair: Option<String>) -> Hello {
        let mut features = link::features();
        features.push(link::EVENING.to_owned());
        if self.finger.is_some() {
            features.push(link::UNLOCK.to_owned());
        }
        features.retain(|feature| !self.without.contains(feature));
        let own = || {
            let cards = if_addrs::get_if_addrs().unwrap_or_default();
            let ips = cards.into_iter().map(|card| card.ip());
            ips.filter(|ip| !ip.is_loopback() && !link::is_tailnet(ip))
                .collect()
        };
        let own: Vec<IpAddr> = self.names.map_or_else(own, |ip| vec![ip]);
        Hello {
            name: "Trial phone".into(),
            kind: Kind::Phone,
            version: "trial".into(),
            protocol: link::PROTOCOL,
            pair,
            wake: None,
            addresses: own.into_iter().map(|ip| SocketAddr::new(ip, 0)).collect(),
            features,
        }
    }

    async fn open(
        &self,
        invite: &Invite,
        pair: bool,
    ) -> Result<(Endpoint, link::Session, link::Events), String> {
        let identity = Identity::load_or_create(&self.dir.join("identity.json"));
        let identity = identity.map_err(|e| e.to_string())?;
        let endpoint = Endpoint::client(identity, self.brand.clone()).map_err(|e| e.to_string())?;
        let mut last = "the code names no address".to_owned();
        for address in self.at.iter().chain(&invite.addrs) {
            let hello = self.hello(pair.then(|| invite.token.clone()));
            let opened = match endpoint.connect(*address, invite.fingerprint).await {
                Ok(conn) => link::open(conn, invite.fingerprint, hello).await,
                Err(e) => Err(e),
            };
            match opened {
                Ok((session, events)) => return Ok((endpoint, session, events)),
                Err(e) => last = format!("{address}: {e}"),
            }
        }
        Err(last)
    }

    async fn pair(&self, uri: &str) -> Result<(), String> {
        let invite = Invite::parse(uri, &self.brand).map_err(|e| e.to_string())?;
        std::fs::create_dir_all(&self.dir).map_err(|e| e.to_string())?;
        let (_endpoint, session, _) = self.open(&invite, true).await?;
        std::fs::write(self.dir.join("desktop"), uri).map_err(|e| e.to_string())?;
        session.close("paired");
        // the desktop hears of the end before this one goes
        tokio::time::sleep(std::time::Duration::from_millis(300)).await;
        Ok(())
    }

    async fn run(&mut self) -> Result<(), String> {
        let uri = std::fs::read_to_string(self.dir.join("desktop"));
        let uri = uri.map_err(|_| "not paired yet")?;
        let invite = Invite::parse(&uri, &self.brand).map_err(|e| e.to_string())?;
        let (_endpoint, session, mut events) = self.open(&invite, false).await?;
        let session = Arc::new(session);
        let mut lines = BufReader::new(tokio::io::stdin()).lines();
        let mut typing = true;
        loop {
            tokio::select! {
                event = events.next() => match event {
                    Ok(Event::Message(message)) => {
                        say(&message);
                        if let Some(answer) = self.answer(&message) {
                            session.send(&answer).await.map_err(|e| e.to_string())?;
                        }
                    }
                    Ok(Event::File(file)) => say(&serde_json::json!({ "file": file.header.name })),
                    Ok(Event::Sound(sound)) => sound.stop(),
                    Err(reason) => {
                        say(&serde_json::json!({ "ended": reason.to_string() }));
                        return Ok(());
                    }
                },
                line = lines.next_line(), if typing => match line {
                    Ok(Some(line)) if line.starts_with("finger ") => {
                        if let Some(finger) = &mut self.finger {
                            line["finger ".len()..].clone_into(&mut finger.does);
                        }
                    }
                    Ok(Some(line)) => match serde_json::from_str::<Message>(&line) {
                        Ok(message) => session.send(&message).await.map_err(|e| e.to_string())?,
                        Err(e) => eprintln!("not a message: {e}"),
                    },
                    // nobody types: it only listens from now on
                    _ => typing = false,
                },
            }
        }
    }

    /// What it says by itself.
    fn answer(&mut self, message: &Message) -> Option<Message> {
        match message {
            Message::UnlockEnrol { id } => Some(Message::UnlockKey {
                id: *id,
                key: Some(self.finger.as_ref()?.public()),
                why: None,
            }),
            Message::UnlockAsk { id, text, .. } => self.finger.as_mut()?.answer(*id, text),
            Message::Evening {
                evening: Some(evening),
            } if evening.state == EveningState::Asks => Some(Message::EveningAnswer {
                id: evening.id,
                off: self.evening?,
                anyway: false,
            }),
            _ => None,
        }
    }
}

#[tokio::main]
async fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let done = match args.as_slice() {
        [dir, what, uri, flags @ ..] if what == "pair" => match Phone::new(Path::new(dir), flags) {
            Ok(phone) => phone.pair(uri).await,
            Err(e) => Err(e),
        },
        [dir, what, flags @ ..] if what == "run" => match Phone::new(Path::new(dir), flags) {
            Ok(mut phone) => phone.run().await,
            Err(e) => Err(e),
        },
        _ => Err("phone DIR pair URI [FLAG...] | phone DIR run [FLAG...]".into()),
    };
    match done {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("{e}");
            ExitCode::FAILURE
        }
    }
}
