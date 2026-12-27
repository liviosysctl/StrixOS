//! The desktop's addresses for the pairing code, and its network card for Wake-on-LAN.

use std::net::{IpAddr, Ipv4Addr, SocketAddr};

use link::Wake;

use crate::trial;

/// Where a phone can reach this desktop: the IPv4 addresses on the home network first, then
/// the Tailscale address for the road. Link-local and loopback addresses are left out.
pub fn addresses(port: u16) -> Vec<SocketAddr> {
    let Ok(interfaces) = if_addrs::get_if_addrs() else {
        return Vec::new();
    };
    let mut home = Vec::new();
    let mut tailnet = Vec::new();
    for interface in interfaces {
        let ip = interface.ip();
        if ip.is_loopback() {
            continue;
        }
        match ip {
            IpAddr::V4(v4) if v4.is_link_local() => continue,
            IpAddr::V6(_) if !link::is_tailnet(&ip) => continue,
            _ => {}
        }
        let addr = SocketAddr::new(ip, port);
        if link::is_tailnet(&ip) {
            tailnet.push(addr)
        } else {
            home.push(addr)
        }
    }
    home.sort();
    tailnet.sort();
    home.into_iter().chain(tailnet).collect()
}

/// The card that carries the home network (not Tailscale, not a bridge of a VM): its MAC and
/// the broadcast address of its network.
pub fn wake() -> Option<Wake> {
    let interfaces = if_addrs::get_if_addrs().ok()?;
    interfaces.into_iter().find_map(|interface| {
        let if_addrs::IfAddr::V4(v4) = &interface.addr else {
            return None;
        };
        if v4.ip.is_loopback() || v4.ip.is_link_local() || link::is_tailnet(&IpAddr::V4(v4.ip)) {
            return None;
        }
        let name = &interface.name;
        if ["virbr", "incusbr", "docker", "veth", "br-", "tailscale"]
            .iter()
            .any(|p| name.starts_with(p))
        {
            return None;
        }
        let mac = std::fs::read_to_string(format!("/sys/class/net/{name}/address")).ok()?;
        let broadcast = v4.broadcast?;
        Some(Wake {
            mac: mac.trim().to_owned(),
            broadcast: broadcast.to_string(),
        })
    })
}

/// Where a phone is, as far as its packets tell.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Place {
    /// In the network of one of this desktop's own cards, with nothing in between.
    Home,
    /// Somewhere: Tailscale carries it. That it may take a direct way through the network at home
    /// is no proof: whoever is in there can pass on the packets of a phone that is far away.
    Tailnet,
    /// The packets come from the network at home, but not from an address of the phone: a router
    /// or a server of a VPN passes them on, and the phone may be anywhere.
    Behind,
    Away,
}

/// `named` is what the phone calls its own addresses (its greeting, which only it can write).
pub fn place(seen: &IpAddr, named: &[SocketAddr]) -> Place {
    let seen = trial::phone(*seen).to_canonical();
    // the phone of a trial is on the same machine
    if trial::runs() && seen.is_loopback() {
        return Place::Home;
    }
    let cards = if_addrs::get_if_addrs().unwrap_or_default();
    let near = cards.iter().any(|card| match (&card.addr, seen) {
        (if_addrs::IfAddr::V4(own), IpAddr::V4(ip)) => {
            own.ip != ip && same_network(ip, own.ip, own.netmask) && is_a_card(&card.name)
        }
        _ => false,
    });
    place_of(&seen, near, named)
}

fn place_of(seen: &IpAddr, near: bool, named: &[SocketAddr]) -> Place {
    if link::is_tailnet(seen) {
        Place::Tailnet
    } else if !near {
        Place::Away
    } else if named.iter().any(|own| own.ip().to_canonical() == *seen) {
        Place::Home
    } else {
        Place::Behind
    }
}

fn same_network(ip: Ipv4Addr, own: Ipv4Addr, mask: Ipv4Addr) -> bool {
    let part = |ip: Ipv4Addr| u32::from(ip) & u32::from(mask);
    // a mask of nothing, or of everything (a tunnel's own address), is no network
    let network = !mask.is_unspecified() && mask != Ipv4Addr::BROADCAST;
    network && part(ip) == part(own) && !ip.is_loopback() && !link::is_tailnet(&IpAddr::V4(ip))
}

/// A card one can touch, or a bridge with one in it: tunnels and the networks of virtual machines
/// have none.
fn is_a_card(name: &str) -> bool {
    let of = |name: &str| trial::file(&format!("/sys/class/net/{name}"));
    let touched = |name: &str| of(name).join("device").exists();
    let ports = std::fs::read_dir(of(name).join("brif"));
    touched(name)
        || ports.is_ok_and(|ports| {
            ports
                .flatten()
                .any(|port| touched(&port.file_name().to_string_lossy()))
        })
}

pub fn host_name() -> String {
    hostname::get()
        .ok()
        .and_then(|h| h.into_string().ok())
        .unwrap_or_else(|| "desktop".into())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_the_same_network_is_home() {
        let ip = |text: &str| text.parse::<Ipv4Addr>().unwrap();
        let home = |phone: &str, own: &str, mask: &str| same_network(ip(phone), ip(own), ip(mask));
        assert!(home("192.168.1.20", "192.168.1.10", "255.255.255.0"));
        assert!(!home("192.168.2.20", "192.168.1.10", "255.255.255.0"));
        // Tailscale, also where a card's network would hold it
        assert!(!home("100.101.102.103", "100.101.102.1", "255.255.255.0"));
        // the address of a tunnel stands for itself, and no mask is no network
        assert!(!home("10.8.0.2", "10.8.0.2", "255.255.255.255"));
        assert!(!home("203.0.113.5", "192.168.1.10", "0.0.0.0"));
        assert!(!home("127.0.0.1", "127.0.0.1", "255.0.0.0"));
    }

    #[test]
    fn a_phone_is_at_home_where_it_says_itself_that_it_is() {
        let ip = |text: &str| text.parse::<IpAddr>().unwrap();
        let named = |all: &[&str]| -> Vec<SocketAddr> {
            all.iter()
                .map(|text| SocketAddr::new(ip(text), 0))
                .collect()
        };
        let own = named(&["::ffff:192.168.1.20", "100.101.102.103"]);
        let place = |seen: &str, near, named: &[SocketAddr]| place_of(&ip(seen), near, named);
        assert_eq!(place("192.168.1.20", true, &own), Place::Home);
        // the server that passes on what comes in over a VPN, and the router
        assert_eq!(place("192.168.1.5", true, &own), Place::Behind);
        assert_eq!(place("192.168.1.20", true, &[]), Place::Behind);
        // a friend's network with the same numbers is not the one of the desktop's card
        assert_eq!(place("192.168.1.20", false, &own), Place::Away);
        // Tailscale names an address of the phone too, and says nothing about the place
        assert_eq!(place("100.101.102.103", true, &own), Place::Tailnet);
        assert_eq!(place("fd7a:115c:a1e0::1", true, &own), Place::Tailnet);
    }
}
