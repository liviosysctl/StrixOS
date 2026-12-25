//! Both ends on this machine: pairing, a refused stranger, messages, a file, a photo to read,
//! live sound, the touchpad past a message stream that is held up, and a message that counts only
//! when the phone has it, over a network that loses packets and goes away.

use std::net::{Ipv4Addr, SocketAddr};
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::time::Duration;

use link::{
    Brand, Endpoint, Event, Fingerprint, Hello, Identity, Invite, Kind, Message, Sound, Verdict,
};
use tokio::sync::Mutex;

fn hello(name: &str, kind: Kind, pair: Option<String>) -> Hello {
    Hello {
        name: name.into(),
        kind,
        version: "test".into(),
        protocol: link::PROTOCOL,
        pair,
        wake: None,
        addresses: Vec::new(),
        features: link::features(),
    }
}

struct Desktop {
    endpoint: Endpoint,
    invite: Invite,
    paired: Mutex<Vec<Fingerprint>>,
}

impl Desktop {
    fn new() -> Self {
        let endpoint =
            Endpoint::server(Identity::generate().unwrap(), Brand::new("test"), 0).unwrap();
        let addr = SocketAddr::from((Ipv4Addr::LOCALHOST, endpoint.port().unwrap()));
        let invite = Invite::new(endpoint.fingerprint(), vec![addr]);
        Self {
            endpoint,
            invite,
            paired: Mutex::new(Vec::new()),
        }
    }

    /// Accepts one connection the way the service does.
    async fn serve_one(&self) -> link::Result<(link::Session, link::Events)> {
        let incoming = self.endpoint.incoming().await.unwrap();
        let (conn, fingerprint) = Endpoint::accept(incoming).await?;
        let mut paired = self.paired.lock().await;
        let known = paired.contains(&fingerprint);
        let invite = self.invite.clone();
        let mut newly = false;
        let result = link::accept(
            conn,
            fingerprint,
            hello("desk", Kind::Desktop, None),
            |peer| {
                if known {
                    Verdict::Known
                } else if peer.pair.as_deref().is_some_and(|t| invite.accepts(t)) {
                    newly = true;
                    Verdict::Paired
                } else {
                    Verdict::Refused("not paired".into())
                }
            },
        )
        .await;
        if newly {
            paired.push(fingerprint);
        }
        result
    }
}

#[tokio::test]
async fn pair_talk_and_send_a_file() {
    let desktop = Desktop::new();
    let brand = Brand::new("test");
    let uri = desktop.invite.uri(&brand);
    let invite = Invite::parse(&uri, &brand).unwrap();
    assert_eq!(invite, desktop.invite);

    let phone = Endpoint::client(Identity::generate().unwrap(), brand.clone()).unwrap();

    // first connection: pairs with the token of the QR code
    let (server, client) = tokio::join!(desktop.serve_one(), async {
        let conn = phone.connect(invite.addrs[0], invite.fingerprint).await?;
        link::open(
            conn,
            invite.fingerprint,
            hello("phone", Kind::Phone, Some(invite.token.clone())),
        )
        .await
    });
    let (desk_session, mut desk_events) = server.unwrap();
    let (phone_session, mut phone_events) = client.unwrap();
    assert_eq!(desk_session.peer.name, "phone");
    assert_eq!(phone_session.peer.kind, Kind::Desktop);
    assert_eq!(desktop.paired.lock().await.len(), 1);

    // a message from the desktop
    desk_session
        .send(&Message::Clipboard {
            text: "hallo".into(),
        })
        .await
        .unwrap();
    match phone_events.next().await.unwrap() {
        Event::Message(Message::Clipboard { text }) => assert_eq!(text, "hallo"),
        _ => panic!("expected the clipboard"),
    }

    // a file from the desktop, larger than one chunk
    let data: Vec<u8> = (0..700_000u32).map(|i| (i % 251) as u8).collect();
    let sender = async {
        desk_session
            .send_file(
                "../../etc/notes.txt",
                data.len() as u64,
                None,
                data.as_slice(),
                |_| {},
            )
            .await
            .unwrap()
    };
    let receiver = async {
        match phone_events.next().await.unwrap() {
            Event::File(file) => {
                assert_eq!(file.header.safe_name(), "notes.txt");
                let mut out = Vec::new();
                file.save(&mut out, |_| {}).await.unwrap();
                out
            }
            _ => panic!("expected a file"),
        }
    };
    let (_, received) = tokio::join!(sender, receiver);
    assert_eq!(received, data);

    // a photo to read and live sound from the phone, each on a stream of its own
    let photo = b"not really a jpeg".to_vec();
    phone_session
        .send_scan(7, "photo.jpg", photo.len() as u64, None, photo.as_slice())
        .await
        .unwrap();
    match desk_events.next().await.unwrap() {
        Event::File(file) => {
            assert_eq!((file.header.scan, file.header.inbox), (Some(7), None));
            let mut out = Vec::new();
            file.save(&mut out, |_| {}).await.unwrap();
            assert_eq!(out, photo);
        }
        _ => panic!("expected the photo"),
    }
    let sound = Sound {
        rate: 48_000,
        channels: 1,
    };
    let samples: Vec<u8> = (0..9600u32).map(|i| (i % 200) as u8).collect();
    let mut out = phone_session.open_sound(sound).await.unwrap();
    out.write(&samples[..4800]).await.unwrap();
    out.write(&samples[4800..]).await.unwrap();
    out.finish();
    match desk_events.next().await.unwrap() {
        Event::Sound(mut incoming) => {
            assert_eq!(incoming.sound, sound);
            let mut heard = Vec::new();
            let mut buffer = [0u8; 1024];
            while let Some(n) = incoming.read(&mut buffer).await.unwrap() {
                heard.extend_from_slice(&buffer[..n]);
            }
            assert_eq!(heard, samples);
        }
        _ => panic!("expected sound"),
    }
    drop(desk_session);

    // second connection: known, no token needed
    phone_session.close("again");
    let (server, client) = tokio::join!(desktop.serve_one(), async {
        let conn = phone.connect(invite.addrs[0], invite.fingerprint).await?;
        link::open(conn, invite.fingerprint, hello("phone", Kind::Phone, None)).await
    });
    assert!(server.is_ok() && client.is_ok());
}

/// A phone paired and connected to `desktop`: the desktop's session and events, the phone's.
async fn connected(
    desktop: &Desktop,
) -> (link::Session, link::Events, link::Session, link::Events) {
    connected_over(desktop, desktop.invite.addrs[0]).await
}

async fn connected_over(
    desktop: &Desktop,
    addr: SocketAddr,
) -> (link::Session, link::Events, link::Session, link::Events) {
    let invite = desktop.invite.clone();
    let phone = Endpoint::client(Identity::generate().unwrap(), Brand::new("test")).unwrap();
    let (server, client) = tokio::join!(desktop.serve_one(), async {
        let conn = phone.connect(addr, invite.fingerprint).await?;
        link::open(
            conn,
            invite.fingerprint,
            hello("phone", Kind::Phone, Some(invite.token.clone())),
        )
        .await
    });
    let (desk_session, desk_events) = server.unwrap();
    let (phone_session, phone_events) = client.unwrap();
    (desk_session, desk_events, phone_session, phone_events)
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn the_touchpad_passes_a_message_stream_that_is_held_up() {
    use link::touch::{Applied, Step, Steps, Touch};
    use std::time::Instant;

    let desktop = Desktop::new();
    let (desk_session, _desk_events, phone_session, _phone_events) = connected(&desktop).await;
    assert!(desk_session.peer.supports("touch"));
    let phone_session = Arc::new(phone_session);

    // the desktop reads none of the messages: the stream fills up to its window and stays full
    let filler = {
        let session = phone_session.clone();
        tokio::spawn(async move {
            let text = Message::Text {
                text: "x".repeat(60_000),
            };
            while session.send(&text).await.is_ok() {}
        })
    };
    tokio::time::sleep(Duration::from_millis(100)).await;

    const COUNT: usize = 300;
    let started = Instant::now();
    let reader = tokio::spawn(async move {
        let mut applied = Applied::default();
        let mut arrived = Vec::new();
        while arrived.len() < COUNT {
            let datagram = desk_session.read_datagram().await.unwrap();
            for touch in applied.take(&datagram) {
                if let Touch::Move { dx, .. } = touch {
                    arrived.push((dx as usize, started.elapsed()));
                }
            }
        }
        arrived
    });
    let mut steps = Steps::default();
    let mut sent = Vec::new();
    for i in 1..=COUNT {
        sent.push(started.elapsed());
        let step = Step {
            dx: i as f32,
            ..Step::default()
        };
        phone_session.send_datagram(steps.push(step)).unwrap();
        tokio::time::sleep(Duration::from_millis(1)).await;
    }
    let arrived = tokio::time::timeout(Duration::from_secs(5), reader)
        .await
        .expect("every step arrives while the stream is held up")
        .unwrap();
    filler.abort();

    let order: Vec<usize> = arrived.iter().map(|(i, _)| *i).collect();
    assert_eq!(order, (1..=COUNT).collect::<Vec<_>>());
    let mut delays: Vec<Duration> = arrived.iter().map(|(i, at)| *at - sent[i - 1]).collect();
    delays.sort();
    let (median, worst) = (delays[COUNT / 2], delays[COUNT - 1]);
    eprintln!("touch over loopback: median {median:?}, worst {worst:?}");
    // the worst is up to the machine that builds; the median is not
    assert!(median < Duration::from_millis(10), "median {median:?}");
}

/// The network between a phone and the desktop, which can lose what the desktop sends and be gone.
#[derive(Default)]
struct Network {
    gone: AtomicBool,
    /// So many of the next packets of the desktop get lost
    loses: AtomicU64,
}

impl Network {
    /// Starts it; the phone reaches the desktop at the address this returns.
    async fn start(self: &Arc<Self>, desktop: SocketAddr) -> SocketAddr {
        let here = SocketAddr::from((Ipv4Addr::LOCALHOST, 0));
        let phones = Arc::new(tokio::net::UdpSocket::bind(here).await.unwrap());
        let desktops = Arc::new(tokio::net::UdpSocket::bind(here).await.unwrap());
        desktops.connect(desktop).await.unwrap();
        let addr = phones.local_addr().unwrap();
        let network = self.clone();
        tokio::spawn(async move {
            let (mut up, mut down) = (vec![0u8; 65_536], vec![0u8; 65_536]);
            let mut phone = None;
            loop {
                tokio::select! {
                    Ok((n, from)) = phones.recv_from(&mut up) => {
                        phone = Some(from);
                        if !network.gone.load(Ordering::SeqCst) {
                            let _ = desktops.send(&up[..n]).await;
                        }
                    }
                    Ok(n) = desktops.recv(&mut down) => {
                        let loses = network.loses.load(Ordering::SeqCst);
                        if loses > 0 {
                            network.loses.store(loses - 1, Ordering::SeqCst);
                        } else if let Some(phone) = phone
                            && !network.gone.load(Ordering::SeqCst)
                        {
                            let _ = phones.send_to(&down[..n], phone).await;
                        }
                    }
                }
            }
        });
        addr
    }
}

/// What the app on the phone does: it takes messages, and has no use for sound. Counts the texts.
fn app(mut events: link::Events) -> Arc<AtomicU64> {
    let texts = Arc::new(AtomicU64::new(0));
    let counted = texts.clone();
    tokio::spawn(async move {
        while let Ok(event) = events.next().await {
            match event {
                Event::Message(Message::Text { .. }) => {
                    counted.fetch_add(1, Ordering::SeqCst);
                }
                Event::Sound(sound) => sound.stop(),
                _ => panic!("only texts come here"),
            }
        }
    });
    texts
}

/// Waits until the phone counted so many texts, and no more.
async fn has(texts: &AtomicU64, count: u64) {
    let counted = async {
        while texts.load(Ordering::SeqCst) != count {
            tokio::time::sleep(Duration::from_millis(1)).await;
        }
    };
    let counted = tokio::time::timeout(Duration::from_secs(5), counted).await;
    let texts = texts.load(Ordering::SeqCst);
    assert!(counted.is_ok(), "the phone has {texts} texts, not {count}");
}

/// A text too long for one packet: the question after it leaves in another one.
fn text() -> Message {
    Message::Text {
        text: "x".repeat(4_000),
    }
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_message_is_delivered_when_the_phone_has_it() {
    let desktop = Desktop::new();
    let network = Arc::new(Network::default());
    let addr = network.start(desktop.invite.addrs[0]).await;
    let (desk, _desk_events, _phone, phone_events) = connected_over(&desktop, addr).await;
    let texts = app(phone_events);

    // Whichever packets get lost: once a text counts as delivered the phone has it, also when the
    // network is gone from then on
    let mut had = 0;
    for loses in 0..=6 {
        for _ in 0..5 {
            network.loses.store(loses, Ordering::SeqCst);
            desk.deliver(&text()).await.unwrap();
            network.gone.store(true, Ordering::SeqCst);
            had += 1;
            has(&texts, had).await;
            network.gone.store(false, Ordering::SeqCst);
        }
    }

    // While the network is gone it is not there, although it was sent
    network.gone.store(true, Ordering::SeqCst);
    let desk = Arc::new(desk);
    let delivery = tokio::spawn({
        let desk = desk.clone();
        async move { desk.deliver(&text()).await }
    });
    tokio::time::sleep(Duration::from_millis(700)).await;
    assert!(!delivery.is_finished());
    has(&texts, had).await;
    network.gone.store(false, Ordering::SeqCst);
    delivery.await.unwrap().unwrap();
    has(&texts, had + 1).await;

    // A phone that comes back with another connection ends the one that waited in vain
    network.gone.store(true, Ordering::SeqCst);
    let delivery = tokio::spawn({
        let desk = desk.clone();
        async move { desk.deliver(&text()).await }
    });
    tokio::time::sleep(Duration::from_millis(100)).await;
    desk.close("replaced");
    assert!(delivery.await.unwrap().is_err());
    has(&texts, had + 1).await;
}

#[tokio::test]
async fn an_address_the_phone_lets_go_of_is_no_failure() {
    let desktop = Desktop::new();
    let phone = Endpoint::client(Identity::generate().unwrap(), Brand::new("test")).unwrap();
    let addr = desktop.invite.addrs[0];
    // The phone took another address while this one was still being tried
    let incoming = tokio::select! {
        _ = phone.connect(addr, desktop.invite.fingerprint) => panic!("nobody answered yet"),
        incoming = desktop.endpoint.incoming() => incoming.unwrap(),
    };
    let error = Endpoint::accept(incoming).await.err().unwrap();
    assert!(error.let_go(), "{error}");
    assert!(error.to_string().contains("during the handshake"));
}

#[tokio::test]
async fn a_stranger_is_refused() {
    let desktop = Desktop::new();
    let stranger = Endpoint::client(Identity::generate().unwrap(), Brand::new("test")).unwrap();
    let (server, client) = tokio::join!(desktop.serve_one(), async {
        let conn = stranger
            .connect(desktop.invite.addrs[0], desktop.invite.fingerprint)
            .await?;
        link::open(
            conn,
            desktop.invite.fingerprint,
            hello("x", Kind::Phone, Some("wrong".into())),
        )
        .await
    });
    assert!(matches!(server, Err(link::Error::Refused(_))));
    assert!(matches!(client, Err(link::Error::Refused(_))));
}

#[tokio::test]
async fn the_phone_trusts_only_the_pinned_desktop() {
    let desktop = Desktop::new();
    let phone = Endpoint::client(Identity::generate().unwrap(), Brand::new("test")).unwrap();
    let other = Identity::generate().unwrap().fingerprint();
    let (_, client) = tokio::join!(
        async {
            tokio::time::timeout(std::time::Duration::from_secs(3), desktop.serve_one()).await
        },
        phone.connect(desktop.invite.addrs[0], other)
    );
    assert!(client.is_err());
}

#[test]
fn magic_packet() {
    let mac = link::wake::parse_mac("aa:bb:cc:dd:ee:ff").unwrap();
    let packet = link::wake::magic_packet(mac);
    assert_eq!(&packet[..6], &[0xff; 6]);
    assert_eq!(&packet[96..], &mac);
}
