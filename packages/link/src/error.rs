use std::io;

pub type Result<T, E = Error> = std::result::Result<T, E>;

#[derive(Debug, thiserror::Error)]
pub enum Error {
    #[error("{0}")]
    Io(#[from] io::Error),
    #[error("tls: {0}")]
    Tls(#[from] rustls::Error),
    #[error("key: {0}")]
    Key(#[from] rcgen::Error),
    #[error("cannot connect: {0}")]
    Connect(#[from] quinn::ConnectError),
    #[error("connection: {0}")]
    Connection(#[from] quinn::ConnectionError),
    #[error("cannot send: {0}")]
    Write(#[from] quinn::WriteError),
    #[error("cannot read: {0}")]
    Read(#[from] quinn::ReadExactError),
    #[error("stream closed: {0}")]
    Closed(#[from] quinn::ClosedStream),
    #[error("no answer: {0}")]
    Stopped(#[from] quinn::StoppedError),
    #[error("message: {0}")]
    Json(#[from] serde_json::Error),
    #[error("discovery: {0}")]
    Discovery(#[from] mdns_sd::Error),
    #[error("refused: {0}")]
    Refused(String),
    #[error("protocol: {0}")]
    Protocol(String),
    #[error("timed out")]
    Timeout,
}

impl Error {
    /// The other end let go of the connection before it stood. A phone tries every address of
    /// the desktop at once, keeps the first that answers and lets go of the others.
    pub fn let_go(&self) -> bool {
        matches!(self, Self::Connection(quinn::ConnectionError::ConnectionClosed(close))
            if close.error_code == quinn::TransportErrorCode::APPLICATION_ERROR)
    }
}

impl From<tokio::time::error::Elapsed> for Error {
    fn from(_: tokio::time::error::Elapsed) -> Self {
        Self::Timeout
    }
}
