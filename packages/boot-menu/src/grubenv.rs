//! GRUB's environment block (`grub/grubenv`): what `load_env` reads at every start and
//! `save_env` writes back. A file of exactly 1024 bytes: a comment line, one `name=value` per
//! line, and `#` up to the end. GRUB writes it in place, so it must exist with that size before
//! GRUB can save anything in it. Variables this program does not know stay as they are.

use std::fs;
use std::io::ErrorKind;
use std::path::Path;

const SIZE: usize = 1024;
const HEADER: &str = "# GRUB Environment Block\n";

#[derive(Debug, Default, Clone, PartialEq)]
pub struct Env {
    vars: Vec<(String, String)>,
}

impl Env {
    pub fn parse(text: &str) -> Env {
        let vars = text
            .lines()
            .filter(|line| !line.starts_with('#'))
            .filter_map(|line| line.split_once('='))
            .map(|(name, value)| (name.to_string(), value.to_string()))
            .collect();
        Env { vars }
    }

    /// The block as GRUB reads it; None when the variables do not fit in 1024 bytes
    pub fn render(&self) -> Option<String> {
        let mut text = String::from(HEADER);
        for (name, value) in &self.vars {
            text.push_str(name);
            text.push('=');
            text.push_str(value);
            text.push('\n');
        }
        (text.len() <= SIZE).then(|| {
            let padding = SIZE - text.len();
            text + &"#".repeat(padding)
        })
    }

    pub fn get(&self, name: &str) -> Option<&str> {
        self.vars
            .iter()
            .find(|(n, _)| n == name)
            .map(|(_, v)| v.as_str())
            .filter(|v| !v.is_empty())
    }

    pub fn set(&mut self, name: &str, value: &str) {
        match self.vars.iter_mut().find(|(n, _)| n == name) {
            Some(var) => var.1 = value.to_string(),
            None => self.vars.push((name.to_string(), value.to_string())),
        }
    }

    pub fn remove(&mut self, name: &str) {
        self.vars.retain(|(n, _)| n != name);
    }

    /// The block at `path`; an empty one when there is none yet
    pub fn read(path: &Path) -> Result<Env, String> {
        match fs::read_to_string(path) {
            Ok(text) => Ok(Env::parse(&text)),
            Err(e) if e.kind() == ErrorKind::NotFound => Ok(Env::default()),
            Err(e) => Err(format!("cannot read {}: {e}", path.display())),
        }
    }

    /// Writes the block when it differs from what is there
    pub fn write(&self, path: &Path) -> Result<(), String> {
        let text = self
            .render()
            .ok_or_else(|| format!("the variables do not fit into {}", path.display()))?;
        if fs::read_to_string(path).is_ok_and(|old| old == text) {
            return Ok(());
        }
        let new = path.with_extension("new");
        fs::write(&new, &text)
            .and_then(|()| fs::rename(&new, path))
            .map_err(|e| format!("cannot write {}: {e}", path.display()))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn is_exactly_one_kilobyte_and_keeps_what_it_does_not_know() {
        let mut env = Env::parse("# GRUB Environment Block\nsaved_entry=Windows\n######");
        env.set("strix_left", "2");
        let text = env.render().unwrap();
        assert_eq!(text.len(), 1024);
        assert!(text.starts_with("# GRUB Environment Block\nsaved_entry=Windows\nstrix_left=2\n#"));
        assert_eq!(Env::parse(&text), env);
    }

    #[test]
    fn an_empty_value_counts_as_unset_and_a_removed_one_is_gone() {
        let mut env = Env::parse("next_entry=\nstrix_good=a>b\n");
        assert_eq!(env.get("next_entry"), None);
        assert_eq!(env.get("strix_good"), Some("a>b"));
        env.set("strix_good", "c>d");
        assert_eq!(env.get("strix_good"), Some("c>d"));
        env.remove("strix_good");
        assert_eq!(env.get("strix_good"), None);
    }

    #[test]
    fn refuses_what_does_not_fit() {
        let mut env = Env::default();
        env.set("long", &"x".repeat(1100));
        assert!(env.render().is_none());
    }
}
