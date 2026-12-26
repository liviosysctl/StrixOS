//! The service of the Strix app on the PC: `<id>-assistant serve` runs in the session,
//! `<id>-assistant <method> [json]` makes one call to it, for scripts.

mod auth;
mod config;
mod service;

use std::{env, process::ExitCode};

fn main() -> ExitCode {
    let args: Vec<String> = env::args().skip(1).collect();
    let result = match args.first().map(String::as_str) {
        Some("serve") => service::serve(),
        Some(method) => {
            let params = args
                .get(1)
                .map(|p| serde_json::from_str(p).map_err(|e| e.to_string()))
                .transpose();
            params
                .and_then(|p| service::call(method, p.unwrap_or_else(|| serde_json::json!({}))))
                .map(|v| println!("{v}"))
        }
        None => Err("usage: <id>-assistant serve | <method> [json]".into()),
    };
    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("{e}");
            ExitCode::FAILURE
        }
    }
}
