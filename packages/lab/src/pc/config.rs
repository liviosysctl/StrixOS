//! Which homelab this desktop belongs to. The distribution knows none; its owner writes it down:
//!
//!   issuer = "https://auth.example.org"   # Authelia, where the sign-in happens
//!   app = "https://app.example.org"       # the service behind documents and bills
//!   client = "strix-devices"              # the name Authelia knows the devices by, if another

use std::path::Path;

use serde::Deserialize;

#[derive(Debug, PartialEq, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Homelab {
    pub issuer: String,
    pub app: String,
    #[serde(default = "devices")]
    pub client: String,
}

fn devices() -> String {
    "strix-devices".into()
}

/// The homelab in this file; `None` without one.
pub fn read(path: &Path) -> Result<Option<Homelab>, String> {
    let text = match std::fs::read_to_string(path) {
        Ok(text) => text,
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(None),
        Err(e) => return Err(format!("cannot read {}: {e}", path.display())),
    };
    parse(&text)
        .map(Some)
        .map_err(|e| format!("{}: {e}", path.display()))
}

fn parse(text: &str) -> Result<Homelab, String> {
    let mut homelab: Homelab = toml::from_str(text).map_err(|e| e.message().to_owned())?;
    for address in [&mut homelab.issuer, &mut homelab.app] {
        address.truncate(address.trim_end_matches('/').len());
        // a token never crosses a network in the clear
        let here = ["http://127.0.0.1:", "http://localhost:"];
        if !address.starts_with("https://") && !here.iter().any(|h| address.starts_with(h)) {
            return Err(format!("{address} must begin with https://"));
        }
    }
    Ok(homelab)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_homelab_is_reached_over_https_only() {
        let text = |scheme: &str| {
            format!("issuer = \"https://auth.example.org/\"\napp = \"{scheme}://app.example.org\"")
        };
        let homelab = parse(&text("https")).unwrap();
        assert_eq!(homelab.issuer, "https://auth.example.org");
        assert_eq!(homelab.client, "strix-devices");
        assert!(parse(&text("http")).unwrap_err().contains("https://"));
        assert!(parse("issuer = \"https://auth.example.org\"").is_err());
        assert_eq!(read(Path::new("/nonexistent/lab.toml")), Ok(None));
    }
}
