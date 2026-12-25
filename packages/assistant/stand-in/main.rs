//! A stand-in for the lab: one small server that speaks what the staff service (docs/talks.md of
//! StrixApp), the backend of the Strix app (docs/projects.md) and Authelia speak to this desktop,
//! with made-up data and answers that are written slowly. For the chat window in the headless rig,
//! and for the tests of the assistant. It keeps nothing: started again, everything is as before.
//!
//!   stand-in [PORT]     prints its address; port 0 or none takes a free one
//!
//! STAND_IN_PACE=45 is the number of milliseconds between two words; 0 answers at once.

mod app;
mod desk;
mod hands;
mod house;
mod http;
mod livio;
mod script;
mod server;
mod staff;
mod workplace;
mod writer;

use std::{env, process::ExitCode, time::Duration};

fn main() -> ExitCode {
    let port = env::args().nth(1).and_then(|p| p.parse().ok()).unwrap_or(0);
    let pace = env::var("STAND_IN_PACE")
        .ok()
        .and_then(|p| p.parse().ok())
        .unwrap_or(45);
    match server::start(port, Duration::from_millis(pace)) {
        Ok(running) => {
            println!("{}", running.url);
            running.stay();
            ExitCode::SUCCESS
        }
        Err(e) => {
            eprintln!("{e}");
            ExitCode::FAILURE
        }
    }
}
