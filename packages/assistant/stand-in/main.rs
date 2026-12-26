//! A stand-in for the lab: one small server that speaks what the backend of the Strix app and
//! Authelia speak to this desktop, with made-up data. For the Strix app in the headless rig, and for
//! the tests of the service. It keeps nothing: started again, everything is as before.
//!
//!   stand-in [PORT]     prints its address; port 0 or none takes a free one

mod app;
mod house;
mod http;
mod server;

use std::{env, process::ExitCode};

fn main() -> ExitCode {
    let port = env::args().nth(1).and_then(|p| p.parse().ok()).unwrap_or(0);
    match server::start(port) {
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
