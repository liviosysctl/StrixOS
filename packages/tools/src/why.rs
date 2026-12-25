//! Why a build failed, in one sentence for people: read from the lines of its log while they
//! pass. The log says the same in a hundred lines.

#[derive(Debug, Default)]
pub struct Why {
    disk: bool,
    network: bool,
    /// Nixpkgs does not let the package be built
    refused: Option<&'static str>,
    /// The first build that failed; the ones after it only lacked it
    broke: Option<String>,
    /// Nix complained of something none of these is
    error: bool,
}

/// `foo-1.2` of the first `/nix/store/<hash>-foo-1.2.drv` in the line
fn derivation(line: &str) -> Option<String> {
    let path = &line[line.find("/nix/store/")? + "/nix/store/".len()..];
    let name = path.split_once('-')?.1;
    Some(name[..name.find(".drv")?].to_string())
}

impl Why {
    pub fn read(&mut self, line: &str) {
        let error = line.trim_start().starts_with("error:");
        self.error |= error;
        self.disk |= line.contains("No space left on device");
        self.network |= line.contains("Could not resolve host")
            || line.contains("Network is unreachable")
            || error && line.contains("unable to download");
        for (sign, words) in [
            (
                "is marked as insecure",
                "Nixpkgs marks it as insecure and does not build it.",
            ),
            (
                "is marked as broken",
                "Nixpkgs marks it as broken and does not build it.",
            ),
            (
                "is not available on the requested hostPlatform",
                "It does not exist for this kind of computer.",
            ),
        ] {
            if line.contains(sign) {
                self.refused.get_or_insert(words);
            }
        }
        let failed = line.contains("Cannot build '") || line.contains("builder for '");
        if error && failed && self.broke.is_none() {
            self.broke = derivation(line);
        }
    }

    pub fn sentence(&self) -> Option<String> {
        if self.disk {
            Some("The disk is full.".into())
        } else if self.network {
            Some("The network did not answer.".into())
        } else if let Some(words) = self.refused {
            Some(words.into())
        } else if let Some(name) = &self.broke {
            Some(format!("{name} could not be built."))
        } else {
            self.error.then(|| "Nix ended with an error.".into())
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn why(lines: &[&str]) -> Option<String> {
        let mut why = Why::default();
        for line in lines {
            why.read(line);
        }
        why.sentence()
    }

    #[test]
    fn the_first_build_that_failed_is_the_reason() {
        let lines = [
            "foo-1.2> make: *** [all] Error 1",
            "error: Cannot build '/nix/store/d3lahqzfpvkmv8sa4v79yvgbykyyh3q8-foo-1.2.drv'.",
            "       Reason: builder failed with exit code 2.",
            "error: Cannot build '/nix/store/88h1p4y89nh3p8jvs9sz7prpw4a7zjms-system-path.drv'.",
        ];
        assert_eq!(why(&lines).as_deref(), Some("foo-1.2 could not be built."));
        let old = "error: builder for '/nix/store/88h1p4y89nh3p8jvs9sz7prpw4a7zjms-bar-3.drv' failed with exit code 1";
        assert_eq!(why(&[old]).as_deref(), Some("bar-3 could not be built."));
    }

    #[test]
    fn what_lies_behind_a_failed_build_comes_first() {
        let broke =
            "error: Cannot build '/nix/store/d3lahqzfpvkmv8sa4v79yvgbykyyh3q8-src.tar.gz.drv'.";
        let network = "src.tar.gz> curl: (6) Could not resolve host: example.org";
        assert_eq!(
            why(&[network, broke]).as_deref(),
            Some("The network did not answer.")
        );
        let disk = "foo> cp: error writing 'x': No space left on device";
        assert_eq!(why(&[disk, broke]).as_deref(), Some("The disk is full."));
        // A cache that lacks a path and says so is no failure
        assert_eq!(
            why(&["warning: unable to download 'https://x': HTTP 404"]),
            None
        );
    }

    #[test]
    fn an_error_nobody_knows_is_still_one() {
        let error = "error: could not find a flake.nix file";
        assert_eq!(why(&[error]).as_deref(), Some("Nix ended with an error."));
        let broke = "error: Cannot build '/nix/store/88h1p4y89nh3p8jvs9sz7prpw4a7zjms-bar-3.drv'.";
        assert_eq!(
            why(&[error, broke]).as_deref(),
            Some("bar-3 could not be built.")
        );
    }

    #[test]
    fn what_nixpkgs_refuses_is_said_in_words() {
        let line = "error: Package 'openssl-1.1.1w' in /nix/store/x is marked as insecure, refusing to evaluate.";
        assert!(why(&[line]).unwrap().starts_with("Nixpkgs marks it"));
        assert_eq!(why(&["all is well"]), None);
    }
}
