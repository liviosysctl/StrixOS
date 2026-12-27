//! A homelab for trials, made up from end to end: `homelab ADDRESS:PORT`. It takes orders, also to
//! misbehave: `POST /_/approve`, `/_/break-down`, `/_/mend-down`, `/_/pay/1/phone`; `GET /_/count`.

#[path = "../tests/standin/mod.rs"]
mod standin;

#[tokio::main]
async fn main() {
    let address = std::env::args().nth(1).unwrap_or("127.0.0.1:47800".into());
    let listener = tokio::net::TcpListener::bind(&address)
        .await
        .expect("the address is free");
    standin::Homelab::new().serve(listener).await;
}
