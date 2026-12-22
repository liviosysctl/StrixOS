//! The assistant on the PC (StrixPlan, strix/assistant.md). Started as `glados` it is the
//! terminal; as `<id>-assistant serve` the service of the session; `<id>-assistant <method>
//! [json]` makes one call to the service, for scripts.

mod aperture;
mod auth;
mod cli;
mod config;
mod desktop;
mod names;
mod render;
mod server;

use std::{env, path::Path, process::ExitCode};

fn main() -> ExitCode {
    let mut args = env::args();
    let argv0 = args.next().unwrap_or_default();
    let args: Vec<String> = args.collect();
    let name = Path::new(&argv0)
        .file_name()
        .and_then(|n| n.to_str())
        .unwrap_or("");
    let result = if name == "glados" {
        cli::run(args)
    } else {
        match args.first().map(String::as_str) {
            Some("serve") => server::serve(),
            Some(method) => {
                let params = args
                    .get(1)
                    .map(|p| serde_json::from_str(p).map_err(|e| e.to_string()))
                    .transpose();
                params
                    .and_then(|p| server::call(method, p.unwrap_or_else(|| serde_json::json!({}))))
                    .map(|v| println!("{v}"))
            }
            None => Err("usage: <id>-assistant serve | <method> [json]".into()),
        }
    };
    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("{e}");
            ExitCode::FAILURE
        }
    }
}
