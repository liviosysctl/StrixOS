//! The desktop's addresses for the pairing code, and its network card for Wake-on-LAN.

use std::net::{IpAddr, SocketAddr};

use link::Wake;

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

pub fn host_name() -> String {
    hostname::get()
        .ok()
        .and_then(|h| h.into_string().ok())
        .unwrap_or_else(|| "desktop".into())
}
