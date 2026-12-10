use std::net::{Ipv4Addr, Ipv6Addr, SocketAddr};
use std::sync::Arc;
use std::time::Duration;

use quinn::crypto::rustls::{QuicClientConfig, QuicServerConfig};

use crate::tls::{AnyClient, PinnedServer, provider};
use crate::{Brand, Error, Fingerprint, Identity, Result};

/// Name in the TLS handshake; nothing checks it, the fingerprint decides.
const SERVER_NAME: &str = "link.invalid";

/// A connection the desktop has not looked at yet.
pub type Incoming = quinn::Incoming;

/// One UDP socket for all connections of a device.
pub struct Endpoint {
    inner: quinn::Endpoint,
    identity: Identity,
    brand: Brand,
}

impl Endpoint {
    /// The desktop: listens on `port` on every address, IPv6 and IPv4.
    pub fn server(identity: Identity, brand: Brand, port: u16) -> Result<Self> {
        let provider = provider();
        let mut crypto = rustls::ServerConfig::builder_with_provider(provider.clone())
            .with_protocol_versions(&[&rustls::version::TLS13])?
            .with_client_cert_verifier(Arc::new(AnyClient::new(&provider)))
            .with_single_cert(vec![identity.cert()], identity.key())?;
        crypto.alpn_protocols = vec![brand.alpn()];
        let crypto =
            QuicServerConfig::try_from(crypto).map_err(|e| Error::Protocol(e.to_string()))?;
        let mut config = quinn::ServerConfig::with_crypto(Arc::new(crypto));
        config.transport_config(transport());
        let inner = quinn::Endpoint::server(
            config.clone(),
            SocketAddr::from((Ipv6Addr::UNSPECIFIED, port)),
        )
        .or_else(|_| {
            quinn::Endpoint::server(config, SocketAddr::from((Ipv4Addr::UNSPECIFIED, port)))
        })?;
        Ok(Self {
            inner,
            identity,
            brand,
        })
    }

    /// The phone: only dials out.
    pub fn client(identity: Identity, brand: Brand) -> Result<Self> {
        let inner = quinn::Endpoint::client(SocketAddr::from((Ipv6Addr::UNSPECIFIED, 0)))
            .or_else(|_| quinn::Endpoint::client(SocketAddr::from((Ipv4Addr::UNSPECIFIED, 0))))?;
        Ok(Self {
            inner,
            identity,
            brand,
        })
    }

    pub fn fingerprint(&self) -> Fingerprint {
        self.identity.fingerprint()
    }

    pub fn port(&self) -> Option<u16> {
        self.inner.local_addr().ok().map(|a| a.port())
    }

    /// The next connection that knocks, or `None` once the endpoint is closed.
    pub async fn incoming(&self) -> Option<Incoming> {
        self.inner.accept().await
    }

    /// Completes the handshake of a knocking connection and tells who it is.
    pub async fn accept(incoming: Incoming) -> Result<(quinn::Connection, Fingerprint)> {
        let conn = incoming.await?;
        let fingerprint = peer_fingerprint(&conn)
            .ok_or_else(|| Error::Protocol("the device showed no certificate".into()))?;
        Ok((conn, fingerprint))
    }

    /// Connects to the device with this fingerprint at `addr`; nobody else is accepted.
    pub async fn connect(
        &self,
        addr: SocketAddr,
        expected: Fingerprint,
    ) -> Result<quinn::Connection> {
        let provider = provider();
        let mut crypto = rustls::ClientConfig::builder_with_provider(provider.clone())
            .with_protocol_versions(&[&rustls::version::TLS13])?
            .dangerous()
            .with_custom_certificate_verifier(Arc::new(PinnedServer::new(expected, &provider)))
            .with_client_auth_cert(vec![self.identity.cert()], self.identity.key())?;
        crypto.alpn_protocols = vec![self.brand.alpn()];
        let crypto =
            QuicClientConfig::try_from(crypto).map_err(|e| Error::Protocol(e.to_string()))?;
        let mut config = quinn::ClientConfig::new(Arc::new(crypto));
        config.transport_config(transport());
        let addr = match addr {
            // an IPv6 socket reaches IPv4 addresses only in their mapped form
            SocketAddr::V4(v4) if self.inner.local_addr()?.is_ipv6() => {
                SocketAddr::from((v4.ip().to_ipv6_mapped(), v4.port()))
            }
            other => other,
        };
        let conn = tokio::time::timeout(
            Duration::from_secs(6),
            self.inner.connect_with(config, addr, SERVER_NAME)?,
        )
        .await??;
        Ok(conn)
    }

    pub fn close(&self) {
        self.inner.close(0u32.into(), b"bye");
    }
}

fn transport() -> Arc<quinn::TransportConfig> {
    let mut transport = quinn::TransportConfig::default();
    transport.keep_alive_interval(Some(Duration::from_secs(10)));
    transport.max_idle_timeout(Some(
        quinn::IdleTimeout::try_from(Duration::from_secs(35)).expect("35 s is a valid timeout"),
    ));
    // Only the touchpad sends datagrams, some 60 bytes each: this holds a good second of them
    // while the network stalls, so the pointer catches up afterwards, but not megabytes
    transport.datagram_send_buffer_size(16 * 1024);
    Arc::new(transport)
}

fn peer_fingerprint(conn: &quinn::Connection) -> Option<Fingerprint> {
    let identity = conn.peer_identity()?;
    let certs = identity
        .downcast::<Vec<rustls::pki_types::CertificateDer<'static>>>()
        .ok()?;
    certs.first().map(|cert| Fingerprint::of(cert))
}
