//! Wake-on-LAN: the magic packet, six bytes 0xff and the address of the network port sixteen
//! times, sent to the broadcast address of the network.

use std::net::UdpSocket;

/// `aa:bb:cc:dd:ee:ff` or `aa-bb-cc-dd-ee-ff`
pub fn parse_mac(text: &str) -> Option<[u8; 6]> {
    let parts: Vec<&str> = text.split([':', '-']).collect();
    if parts.len() != 6 {
        return None;
    }
    let mut mac = [0u8; 6];
    for (byte, part) in mac.iter_mut().zip(parts) {
        if part.len() != 2 {
            return None;
        }
        *byte = u8::from_str_radix(part, 16).ok()?;
    }
    Some(mac)
}

pub fn packet(mac: [u8; 6]) -> Vec<u8> {
    let mut packet = vec![0xff; 6];
    for _ in 0..16 {
        packet.extend_from_slice(&mac);
    }
    packet
}

pub fn send(mac: [u8; 6], broadcast: &str) -> Result<(), String> {
    let socket = UdpSocket::bind("0.0.0.0:0").map_err(|e| format!("cannot open a socket: {e}"))?;
    socket
        .set_broadcast(true)
        .map_err(|e| format!("cannot send to the broadcast address: {e}"))?;
    socket
        .send_to(&packet(mac), (broadcast, 9))
        .map_err(|e| format!("cannot send to {broadcast}: {e}"))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{packet, parse_mac};

    #[test]
    fn addresses_with_colons_or_dashes() {
        let mac = [0x00, 0x1a, 0x2b, 0x3c, 0x4d, 0xef];
        assert_eq!(parse_mac("00:1a:2b:3c:4d:ef"), Some(mac));
        assert_eq!(parse_mac("00-1A-2B-3C-4D-EF"), Some(mac));
        assert_eq!(parse_mac("00:1a:2b:3c:4d"), None);
        assert_eq!(parse_mac("00:1a:2b:3c:4d:zz"), None);
        assert_eq!(parse_mac("001:a:2b:3c:4d:ef"), None);
    }

    #[test]
    fn the_magic_packet() {
        let mac = [1, 2, 3, 4, 5, 6];
        let packet = packet(mac);
        assert_eq!(packet.len(), 6 + 16 * 6);
        assert_eq!(&packet[..6], &[0xff; 6]);
        assert!(packet[6..].chunks(6).all(|chunk| chunk == mac));
    }
}
