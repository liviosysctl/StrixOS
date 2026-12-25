//! A mouse that is only there, for the rig, which has none: hold SECONDS
#[path = "../src/pointer.rs"]
#[allow(dead_code)]
mod pointer;
fn main() {
    let s = std::env::args().nth(1).and_then(|a| a.parse().ok()).unwrap_or(30);
    pointer::hold(std::time::Duration::from_secs(s)).expect("a pointer");
}
