//! Finding the desktop on the home network with mDNS. Over Tailscale there is no multicast; the
//! phone dials the addresses it remembers instead: those of the pairing code, and from then on
//! those the desktop names in each hello.

use std::net::SocketAddr;

use mdns_sd::{ServiceDaemon, ServiceEvent, ServiceInfo};

use crate::{Brand, Fingerprint, Result};

/// Key of the TXT record that carries the fingerprint.
const FINGERPRINT: &str = "f";

/// Announces the desktop until it is dropped.
pub struct Announcement {
    daemon: ServiceDaemon,
}

impl Announcement {
    pub fn start(brand: &Brand, fingerprint: Fingerprint, host: &str, port: u16) -> Result<Self> {
        let daemon = ServiceDaemon::new()?;
        let host = format!(
            "{}.local.",
            host.trim_end_matches('.').trim_end_matches(".local")
        );
        let instance = fingerprint.short();
        let info = ServiceInfo::new(
            &brand.service(),
            &instance,
            &host,
            "",
            port,
            &[(FINGERPRINT, fingerprint.encode().as_str())][..],
        )?
        .enable_addr_auto();
        daemon.register(info)?;
        Ok(Self { daemon })
    }
}

impl Drop for Announcement {
    fn drop(&mut self) {
        let _ = self.daemon.shutdown();
    }
}

/// A desktop seen on the network.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Found {
    pub fingerprint: Fingerprint,
    pub addrs: Vec<SocketAddr>,
}

/// Looks for desktops until dropped; `seen` hears every one that answers.
pub struct Search {
    daemon: ServiceDaemon,
}

impl Search {
    pub fn start(brand: &Brand, mut seen: impl FnMut(Found) + Send + 'static) -> Result<Self> {
        let daemon = ServiceDaemon::new()?;
        let events = daemon.browse(&brand.service())?;
        std::thread::spawn(move || {
            while let Ok(event) = events.recv() {
                if let ServiceEvent::ServiceResolved(info) = event {
                    let Some(fingerprint) = info
                        .get_property_val_str(FINGERPRINT)
                        .and_then(Fingerprint::decode)
                    else {
                        continue;
                    };
                    let port = info.get_port();
                    let addrs = info
                        .get_addresses()
                        .iter()
                        .map(|ip| SocketAddr::new(ip.to_ip_addr(), port))
                        .collect();
                    seen(Found { fingerprint, addrs });
                }
            }
        });
        Ok(Self { daemon })
    }
}

impl Drop for Search {
    fn drop(&mut self) {
        let _ = self.daemon.shutdown();
    }
}
