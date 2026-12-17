//! Both ends on this machine: pairing, a refused stranger, messages, a file, a photo to read,
//! live sound, and the touchpad past a message stream that is held up.

use std::net::{Ipv4Addr, SocketAddr};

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
    let invite = desktop.invite.clone();
    let phone = Endpoint::client(Identity::generate().unwrap(), Brand::new("test")).unwrap();
    let (server, client) = tokio::join!(desktop.serve_one(), async {
        let conn = phone.connect(invite.addrs[0], invite.fingerprint).await?;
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
    use std::sync::Arc;
    use std::time::{Duration, Instant};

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
