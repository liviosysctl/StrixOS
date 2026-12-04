//! Wake-on-LAN: the magic packet is six bytes 0xff and the MAC address sixteen times, sent to
//! the broadcast address of the desktop's network. It works only from that network.

use std::net::{Ipv4Addr, SocketAddr};

use crate::{Error, Result, Wake};

pub fn parse_mac(mac: &str) -> Option<[u8; 6]> {
    let parts: Vec<u8> = mac
        .split([':', '-'])
        .map(|p| u8::from_str_radix(p, 16))
        .collect::<std::result::Result<_, _>>()
        .ok()?;
    parts.try_into().ok()
}

pub fn magic_packet(mac: [u8; 6]) -> [u8; 102] {
    let mut packet = [0xffu8; 102];
    for chunk in packet[6..].chunks_exact_mut(6) {
        chunk.copy_from_slice(&mac);
    }
    packet
}

pub async fn wake(target: &Wake) -> Result<()> {
    let mac = parse_mac(&target.mac).ok_or_else(|| Error::Protocol("not a MAC address".into()))?;
    let broadcast: Ipv4Addr = target
        .broadcast
        .parse()
        .map_err(|_| Error::Protocol("not a broadcast address".into()))?;
    let socket = tokio::net::UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0)).await?;
    socket.set_broadcast(true)?;
    let packet = magic_packet(mac);
    // port 9 (discard) is the usual one, 7 (echo) the old one; some cards listen only on one
    for port in [9, 7] {
        socket
            .send_to(&packet, SocketAddr::from((broadcast, port)))
            .await?;
    }
    Ok(())
}
