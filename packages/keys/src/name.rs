//! What a key may be called, and what Nix may use it for. A name is a file name of the machine's
//! side and an attribute in the keyring, and apps write it in their configuration: lower case
//! letters, digits, dashes and underscores (OpenSSH calls its keys id_ed25519), starting with a
//! letter or a digit, so it never needs quoting.

use crate::Result;

pub fn check(name: &str) -> Result<()> {
    let first = name.chars().next();
    let fits = (1..=64).contains(&name.len())
        && first.is_some_and(|c| c.is_ascii_lowercase() || c.is_ascii_digit())
        && name
            .chars()
            .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || matches!(c, '-' | '_'));
    if fits {
        Ok(())
    } else {
        Err(format!(
            "\"{name}\" cannot be a name: lower case letters, digits, dashes and underscores, at most 64."
        ))
    }
}

/// The host Nix sends a token to, as access-tokens names it: a name or an address, with a port
/// if it needs one. Empty means Nix does not use the key.
pub fn check_host(host: &str) -> Result<()> {
    let fits = host.len() <= 253
        && host
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '-' | ':'));
    if fits {
        Ok(())
    } else {
        Err(format!("\"{host}\" is not a host Nix can send a token to."))
    }
}

/// A token Nix gets: access-tokens is one line of host=token pairs parted by spaces
pub fn check_token(value: &str) -> Result<()> {
    if value.is_empty() || value.chars().any(char::is_whitespace) {
        Err("A token for Nix is one word, without spaces or line breaks.".into())
    } else {
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn names() {
        for good in [
            "github-strix-app",
            "claude-api",
            "ssh-forgejo",
            "id_ed25519",
            "a",
            "9x",
        ] {
            assert!(check(good).is_ok(), "{good}");
        }
        let long = "a".repeat(65);
        for bad in [
            "",
            "-a",
            "_a",
            "A",
            "a b",
            "a/b",
            "a.b",
            "../x",
            "ä",
            long.as_str(),
        ] {
            assert!(check(bad).is_err(), "{bad}");
        }
    }

    #[test]
    fn hosts_and_tokens() {
        assert!(check_host("github.com").is_ok());
        assert!(check_host("git.example.org:3000").is_ok());
        assert!(check_host("").is_ok());
        assert!(check_host("a b").is_err());
        assert!(check_host("x=y").is_err());
        assert!(check_token("ghp_abc123").is_ok());
        assert!(check_token("two words").is_err());
        assert!(check_token("line\nbreak").is_err());
    }
}
