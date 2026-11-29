//! The arguments of both commands: words, options with a value, and what follows `--`.

use crate::run::Failure;

#[derive(Debug, Default, PartialEq)]
pub struct Args {
    pub words: Vec<String>,
    pub options: Vec<(String, String)>,
    /// Everything after `--`, passed on to another program unread
    pub rest: Vec<String>,
}

impl Args {
    /// `--name value` pairs for the names in `known`, words for the rest
    pub fn parse(args: &[String], known: &[&str]) -> Result<Args, Failure> {
        let mut parsed = Args::default();
        let mut iter = args.iter();
        while let Some(arg) = iter.next() {
            if arg == "--" {
                parsed.rest = iter.cloned().collect();
                break;
            }
            if let Some(name) = arg.strip_prefix("--") {
                if !known.contains(&name) {
                    return Err(Failure::Usage(format!("unknown option --{name}")));
                }
                let value = iter
                    .next()
                    .ok_or_else(|| Failure::Usage(format!("--{name} needs a value")))?;
                parsed.options.push((name.to_string(), value.clone()));
            } else {
                parsed.words.push(arg.clone());
            }
        }
        Ok(parsed)
    }

    pub fn option(&self, name: &str) -> Option<&str> {
        self.options
            .iter()
            .rev()
            .find(|(n, _)| n == name)
            .map(|(_, v)| v.as_str())
    }

    /// A number of seconds, or the default
    pub fn seconds(&self, name: &str, default: u64) -> Result<u64, Failure> {
        match self.option(name) {
            None => Ok(default),
            Some(value) => value
                .parse()
                .ok()
                .filter(|&n| n > 0)
                .ok_or_else(|| Failure::Usage(format!("--{name} takes a number of seconds"))),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::Args;

    fn strings(words: &[&str]) -> Vec<String> {
        words.iter().map(|w| w.to_string()).collect()
    }

    #[test]
    fn words_options_and_the_rest() {
        let args = Args::parse(
            &strings(&["switch", "deg-mon-01", "--target", "root@x", "--", "-v"]),
            &["target", "flake"],
        )
        .unwrap();
        assert_eq!(args.words, strings(&["switch", "deg-mon-01"]));
        assert_eq!(args.option("target"), Some("root@x"));
        assert_eq!(args.option("flake"), None);
        assert_eq!(args.rest, strings(&["-v"]));
    }

    #[test]
    fn unknown_or_empty_options_are_refused() {
        assert!(Args::parse(&strings(&["--nope", "x"]), &["target"]).is_err());
        assert!(Args::parse(&strings(&["--target"]), &["target"]).is_err());
        let args = Args::parse(&strings(&["--confirm", "0"]), &["confirm"]).unwrap();
        assert!(args.seconds("confirm", 60).is_err());
        assert_eq!(Args::default().seconds("confirm", 60).unwrap(), 60);
    }
}
