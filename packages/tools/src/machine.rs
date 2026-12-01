//! What every tool knows about the machine: where its configuration is, what it is called in
//! the flake, and who may change it. All of it comes from the environment
//! (modules/core/tools.nix).

use crate::Failure;
use std::env;
use std::path::PathBuf;

pub struct Machine {
    /// /etc/nixos
    pub config_dir: PathBuf,
    /// The name of the machine in its flake and of the distribution among its inputs
    pub attr: String,
    /// Held while a rebuild runs
    pub lock_file: PathBuf,
}

/// A variable of the environment that is set and not empty
pub fn setting(name: &str) -> Option<String> {
    env::var(name).ok().filter(|value| !value.is_empty())
}

fn required(name: &str) -> Result<String, Failure> {
    setting(name).ok_or_else(|| Failure::new(1, format!("{name} is not set")))
}

impl Machine {
    pub fn from_env() -> Result<Machine, Failure> {
        // DISTRO_CONFIG_DIR is only for tests, normally it is always /etc/nixos
        let config_dir = match setting("DISTRO_CONFIG_DIR") {
            Some(dir) => dir,
            None => required("DEFAULT_CONFIG_DIR")?,
        };
        Ok(Machine {
            config_dir: PathBuf::from(config_dir),
            attr: required("CONFIG_ATTR")?,
            lock_file: PathBuf::from(required("LOCK_FILE")?),
        })
    }

    /// `/etc/nixos#<attr>`, the machine as nixos-rebuild is given it
    pub fn flake(&self) -> String {
        format!("{}#{}", self.config_dir.display(), self.attr)
    }

    /// `/etc/nixos#nixosConfigurations.<attr>` and what follows it
    pub fn system(&self, path: &str) -> String {
        format!(
            "{}#nixosConfigurations.{}{path}",
            self.config_dir.display(),
            self.attr
        )
    }
}

pub fn require_root() -> Result<(), Failure> {
    // SAFETY: geteuid has no preconditions and cannot fail
    if unsafe { libc::geteuid() } == 0 {
        Ok(())
    } else {
        Err(Failure::new(1, "Run this with sudo (or pkexec)."))
    }
}
