//! The phones this desktop trusts, in devices.json next to its key.

use std::path::PathBuf;

use link::Fingerprint;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Device {
    pub fingerprint: Fingerprint,
    pub name: String,
    /// Seconds since the epoch.
    pub paired: u64,
}

pub struct Store {
    path: PathBuf,
    devices: Vec<Device>,
}

impl Store {
    pub fn load(path: PathBuf) -> Self {
        let devices = std::fs::read_to_string(&path)
            .ok()
            .and_then(|text| serde_json::from_str(&text).ok())
            .unwrap_or_default();
        Self { path, devices }
    }

    fn save(&self) {
        let text = serde_json::to_string_pretty(&self.devices).unwrap_or_default();
        if let Some(dir) = self.path.parent() {
            let _ = std::fs::create_dir_all(dir);
        }
        if let Err(e) = link::write_private(&self.path, text.as_bytes()) {
            eprintln!("cannot save {}: {e}", self.path.display());
        }
    }

    pub fn devices(&self) -> &[Device] {
        &self.devices
    }

    pub fn get(&self, fingerprint: &Fingerprint) -> Option<&Device> {
        self.devices.iter().find(|d| d.fingerprint == *fingerprint)
    }

    pub fn add(&mut self, fingerprint: Fingerprint, name: &str) {
        self.devices.retain(|d| d.fingerprint != fingerprint);
        let paired = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map_or(0, |d| d.as_secs());
        self.devices.push(Device {
            fingerprint,
            name: name.to_owned(),
            paired,
        });
        self.save();
    }

    /// Keeps the name the phone gives itself.
    pub fn rename(&mut self, fingerprint: &Fingerprint, name: &str) {
        if let Some(device) = self
            .devices
            .iter_mut()
            .find(|d| d.fingerprint == *fingerprint)
            && device.name != name
        {
            device.name = name.to_owned();
            self.save();
        }
    }

    pub fn remove(&mut self, fingerprint: &Fingerprint) -> bool {
        let before = self.devices.len();
        self.devices.retain(|d| d.fingerprint != *fingerprint);
        let removed = self.devices.len() != before;
        if removed {
            self.save();
        }
        removed
    }
}
