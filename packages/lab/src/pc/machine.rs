//! What the machine says: that it goes to sleep and wakes, and that a network is there again. Both
//! come over the system's D-Bus; without it the line to the service is only slower to come back.

use std::sync::Arc;

use futures_util::StreamExt;
use lab::Lab;
use zbus::{Connection, Proxy};

/// NetworkManager's states from "connected to a network" upwards.
const CONNECTED: u32 = 50;

/// Opens the line to the service while the machine is awake.
pub async fn follow(lab: Arc<Lab>) {
    lab.front(true);
    if let Err(e) = listen(&lab).await {
        eprintln!("cannot hear of sleep and networks: {e}");
    }
}

async fn listen(lab: &Lab) -> zbus::Result<()> {
    let system = Connection::system().await?;
    let login = "org.freedesktop.login1";
    let logind = Proxy::new(
        &system,
        login,
        "/org/freedesktop/login1",
        "org.freedesktop.login1.Manager",
    )
    .await?;
    let network = "org.freedesktop.NetworkManager";
    let manager = Proxy::new(&system, network, "/org/freedesktop/NetworkManager", network).await?;
    let mut sleeps = logind.receive_signal("PrepareForSleep").await?;
    let mut networks = manager.receive_signal("StateChanged").await?;
    loop {
        tokio::select! {
            Some(signal) = sleeps.next() => {
                let asleep: bool = signal.body().deserialize()?;
                lab.front(!asleep);
            }
            Some(signal) = networks.next() => {
                let state: u32 = signal.body().deserialize()?;
                if state >= CONNECTED {
                    lab.network();
                }
            }
            else => return Ok(()),
        }
    }
}
